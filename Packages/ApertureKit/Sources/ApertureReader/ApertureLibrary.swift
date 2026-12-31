import Foundation
import GRDB

public enum ApertureError: LocalizedError, Equatable {
    case notALibrary
    case unsupportedVersion(Int?)

    public var errorDescription: String? {
        switch self {
        case .notALibrary: "Cet élément n'est pas une bibliothèque Aperture."
        case .unsupportedVersion(let v):
            "Format de bibliothèque non pris en charge (\(v.map(String.init) ?? "inconnu")). Ouvrez-la d'abord avec Aperture 3.6."
        }
    }
}

/// A snapshot of an Aperture 3 library.
///
/// Nothing is ever written to the library. Even reading may make SQLite create or change files,
/// so the databases are copied to a temporary folder and read from there.
public struct ApertureLibrary: Sendable {
    /// Database version of Aperture 3.6, the only one observed so far.
    static let supportedVersion = 110

    public let url: URL
    public private(set) var folders: [ApertureFolder] = []
    public private(set) var albums: [ApertureAlbum] = []
    public private(set) var masters: [ApertureMaster] = []
    /// Without the hidden version 0.
    public private(set) var versions: [ApertureVersion] = []
    public private(set) var stacks: [ApertureStack] = []

    public init(contentsOf url: URL) throws {
        self.url = url
        let database = url.appendingPathComponent("Database")
        guard let plist = try? Data(contentsOf: database.appendingPathComponent("DataModelVersion.plist")),
              let model = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any]
        else { throw ApertureError.notALibrary }
        let version = model["DatabaseVersion"] as? Int
        guard version == Self.supportedVersion else { throw ApertureError.unsupportedVersion(version) }

        let fm = FileManager.default
        let copy = fm.temporaryDirectory.appendingPathComponent("aplib-\(UUID().uuidString)")
        try fm.createDirectory(at: copy, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: copy) }
        let source = database.appendingPathComponent("apdb")
        // Journals must come along: they may hold changes not yet in the main file.
        for file in try fm.contentsOfDirectory(atPath: source.path)
        where ["Library.apdb", "Properties.apdb", "ImageProxies.apdb"].contains(where: file.hasPrefix) {
            try fm.copyItem(at: source.appendingPathComponent(file), to: copy.appendingPathComponent(file))
        }
        func open(_ name: String) throws -> DatabaseQueue {
            let path = copy.appendingPathComponent(name).path
            guard fm.fileExists(atPath: path) else { throw ApertureError.notALibrary }
            return try DatabaseQueue(path: path)
        }

        let previews = try open("ImageProxies.apdb").read(proxies)
        let properties = try open("Properties.apdb")
        let iptc = try properties.read { try Self.texts($0, table: "RKIptcProperty") }
        let exif = try properties.read { try Self.texts($0, table: "RKExifStringProperty") }
        try open("Library.apdb").read { db in
            folders = try Self.folders(db)
            masters = try Self.masters(db)
            versions = try Self.versions(db, proxies: previews, iptc: iptc, exif: exif)
            albums = try Self.albums(db)
            stacks = try Self.stacks(db)
        }
    }

    // MARK: Reading

    private func proxies(_ db: Database) throws -> [String: (preview: URL?, thumbnail: URL?)] {
        func file(_ folder: String, _ path: String?) -> URL? {
            guard let path, !path.isEmpty else { return nil }
            return url.appendingPathComponent(folder).appendingPathComponent(path)
        }
        var result: [String: (preview: URL?, thumbnail: URL?)] = [:]
        for row in try Row.fetchAll(db, sql: """
            SELECT versionUuid, fullSizePreviewUpToDate, fullSizePreviewPath, thumbnailPath FROM RKImageProxyState
            """) {
            let current = (row["fullSizePreviewUpToDate"] as Int?) == 1
            // An outdated preview would show an earlier state of the picture.
            result[row["versionUuid"]] = (current ? file("Previews", row["fullSizePreviewPath"]) : nil,
                                          file("Thumbnails", row["thumbnailPath"]))
        }
        return result
    }

    private static func texts(_ db: Database, table: String) throws -> [Int64: [String: String]] {
        var result: [Int64: [String: String]] = [:]
        for row in try Row.fetchAll(db, sql: """
            SELECT p.versionId, p.propertyKey, s.stringProperty FROM \(table) p
            JOIN RKUniqueString s ON s.modelId = p.stringId WHERE s.stringProperty <> ''
            """) {
            result[row["versionId"], default: [:]][row["propertyKey"]] = row["stringProperty"]
        }
        return result
    }

    private static func folders(_ db: Database) throws -> [ApertureFolder] {
        try Row.fetchAll(db, sql: """
            SELECT uuid, name, parentFolderUuid, folderType FROM RKFolder
            WHERE COALESCE(isMagic, 0) = 0 AND COALESCE(isInTrash, 0) = 0 ORDER BY folderPath
            """).map {
            ApertureFolder(uuid: $0["uuid"], name: $0["name"] ?? "", parentUuid: $0["parentFolderUuid"],
                           isProject: $0["folderType"] == 2)
        }
    }

    private static func masters(_ db: Database) throws -> [ApertureMaster] {
        try Row.fetchAll(db, sql: """
            SELECT m.*, v.name AS volumeName FROM RKMaster m
            LEFT JOIN RKVolume v ON v.uuid = m.fileVolumeUuid ORDER BY m.imageDate, m.modelId
            """).map {
            ApertureMaster(uuid: $0["uuid"], projectUuid: $0["projectUuid"] ?? "", fileName: $0["fileName"] ?? "",
                           imagePath: $0["imagePath"] ?? "", isReferenced: $0["fileIsReference"] == 1,
                           volumeName: $0["volumeName"], fileSize: $0["fileSize"] ?? 0,
                           isRaw: $0["subtype"] == "RAWST", isVideo: $0["type"] == "VIDT",
                           isInTrash: $0["isInTrash"] == 1)
        }
    }

    private static func versions(_ db: Database, proxies: [String: (preview: URL?, thumbnail: URL?)],
                                 iptc: [Int64: [String: String]],
                                 exif: [Int64: [String: String]]) throws -> [ApertureVersion] {
        func grouped<Key: Hashable & DatabaseValueConvertible>(_ sql: String, _ key: String, as type: Key.Type) throws -> [Key: [String]] {
            var result: [Key: [String]] = [:]
            for row in try Row.fetchAll(db, sql: sql) {
                guard let id = row[key] as Key?, let name = row["name"] as String? else { continue }
                result[id, default: []].append(name)
            }
            return result
        }
        let keywords = try grouped("""
            SELECT kv.versionId, k.name FROM RKKeywordForVersion kv
            JOIN RKKeyword k ON k.modelId = kv.keywordId ORDER BY k.name
            """, "versionId", as: Int64.self)
        let adjustments = try grouped("""
            SELECT versionUuid, name FROM RKImageAdjustment
            WHERE isEnabled = 1 AND name <> 'RKRawDecodeOperation' ORDER BY adjIndex, modelId
            """, "versionUuid", as: String.self)

        return try Row.fetchAll(db, sql: """
            SELECT * FROM RKVersion WHERE versionNumber > 0 ORDER BY imageDate, masterUuid, versionNumber
            """).map { row in
            let id: Int64 = row["modelId"], uuid: String = row["uuid"]
            let label = row["colorLabelIndex"] as Int? ?? -1
            return ApertureVersion(
                uuid: uuid, masterUuid: row["masterUuid"] ?? "", name: row["name"] ?? "",
                number: row["versionNumber"], rating: row["mainRating"] ?? 0, isFlagged: row["isFlagged"] == 1,
                colorLabel: label < 0 ? nil : label,
                captureDate: localDate(row["imageDate"], zone: row["imageTimeZoneName"]),
                isAdjusted: row["hasEnabledAdjustments"] == 1, adjustments: adjustments[uuid] ?? [],
                keywords: keywords[id] ?? [], iptc: iptc[id] ?? [:],
                camera: exif[id]?["Model"]?.trimmingCharacters(in: .whitespaces),
                lens: exif[id]?["LensModel"]?.trimmingCharacters(in: .whitespaces), isInTrash: row["isInTrash"] == 1,
                previewFile: proxies[uuid]?.preview, thumbnailFile: proxies[uuid]?.thumbnail)
        }
    }

    private static func albums(_ db: Database) throws -> [ApertureAlbum] {
        var members: [Int64: [String]] = [:]
        for row in try Row.fetchAll(db, sql: """
            SELECT av.albumId, v.uuid FROM RKAlbumVersion av JOIN RKVersion v ON v.modelId = av.versionId
            ORDER BY av.modelId
            """) {
            members[row["albumId"], default: []].append(row["uuid"])
        }
        // Subclass 1 is the implicit album of each folder, 2 a smart album, 3 a user album.
        return try Row.fetchAll(db, sql: """
            SELECT * FROM RKAlbum WHERE albumSubclass IN (2, 3)
            AND COALESCE(isMagic, 0) = 0 AND COALESCE(isInTrash, 0) = 0 ORDER BY name
            """).map {
            let isSmart = $0["albumSubclass"] == 2
            return ApertureAlbum(uuid: $0["uuid"], name: $0["name"] ?? "", folderUuid: $0["folderUuid"],
                                 isSmart: isSmart, type: $0["albumType"] ?? 0,
                                 versionUuids: isSmart ? [] : members[$0["modelId"]] ?? [], query: $0["queryData"])
        }
    }

    private static func stacks(_ db: Database) throws -> [ApertureStack] {
        var order: [String] = [], members: [String: [String]] = [:]
        for row in try Row.fetchAll(db, sql: """
            SELECT stackUuid, versionUuid FROM RKStackContent ORDER BY stackUuid, orderNumber
            """) {
            let stack: String = row["stackUuid"]
            if members[stack] == nil { order.append(stack) }
            members[stack, default: []].append(row["versionUuid"])
        }
        return order.map { ApertureStack(uuid: $0, versionUuids: members[$0]!) }
    }

    /// Aperture stores seconds since 2001 in UTC, and the time zone separately.
    static func localDate(_ seconds: Double?, zone: String?) -> String? {
        guard let seconds else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        formatter.timeZone = zone.flatMap(TimeZone.init(identifier:)) ?? TimeZone(identifier: "UTC")
        return formatter.string(from: Date(timeIntervalSinceReferenceDate: seconds))
    }

    // MARK: Locating originals

    /// Where the file of a master is now, or nil when it cannot be found.
    ///
    /// For referenced files that moved, each search folder is tried with the recorded path, then
    /// without its first folder, and so on. The size must match.
    public func locate(_ master: ApertureMaster, searching folders: [URL] = []) -> URL? {
        func matches(_ file: URL) -> Bool {
            guard let size = try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber
            else { return false }
            return master.fileSize == 0 || size.int64Value == master.fileSize
        }
        guard master.isReferenced else {
            let file = url.appendingPathComponent("Masters").appendingPathComponent(master.imagePath)
            return FileManager.default.fileExists(atPath: file.path) ? file : nil
        }
        var roots = [URL(fileURLWithPath: "/")]
        if let name = master.volumeName { roots.insert(URL(fileURLWithPath: "/Volumes/\(name)"), at: 0) }
        for root in roots {
            let file = root.appendingPathComponent(master.imagePath)
            if matches(file) { return file }
        }
        let parts = master.imagePath.split(separator: "/")
        for folder in folders {
            for start in parts.indices {
                let file = folder.appendingPathComponent(parts[start...].joined(separator: "/"))
                if matches(file) { return file }
            }
        }
        return nil
    }
}
