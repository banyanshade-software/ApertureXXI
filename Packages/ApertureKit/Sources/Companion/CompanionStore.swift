import Foundation
import GRDB

/// What the user changed for one Aperture version. Nil fields keep Aperture's value.
public struct VersionOverrides: Equatable, Sendable {
    public var rating: Int?
    public var isFlagged: Bool?
    public var keywords: [String]?
    /// Aperture's numbers, 1 to 7. 0 removes the label set in Aperture.
    public var colorLabel: Int?

    public init(rating: Int? = nil, isFlagged: Bool? = nil, keywords: [String]? = nil, colorLabel: Int? = nil) {
        self.rating = rating
        self.isFlagged = isFlagged
        self.keywords = keywords
        self.colorLabel = colorLabel
    }

    var isEmpty: Bool { self == VersionOverrides() }
}

public enum CompanionError: LocalizedError, Equatable {
    case networkVolume, newerFormat, libraryMissing

    public var errorDescription: String? {
        switch self {
        case .networkVolume: "Les bibliothèques sur disque réseau ne peuvent pas être modifiées."
        case .newerFormat: "Les données ApertureXXI de cette bibliothèque viennent d'une version plus récente de l'app."
        case .libraryMissing: "La bibliothèque Aperture est introuvable. Le disque est-il branché ?"
        }
    }
}

/// Work done on an Aperture library, stored in an ApertureXXI folder inside it (APL-11).
///
/// Nothing outside that folder is ever written, and the folder appears only with the first change.
public final class CompanionStore: @unchecked Sendable { // `database` is protected by `lock`
    public static let folderName = "ApertureXXI"

    public let folder: URL
    private let library: URL
    private let lock = NSLock()
    private var database: DatabaseQueue?

    public init(library: URL) {
        self.library = library
        folder = library.appendingPathComponent(Self.folderName)
    }

    /// Changes by Aperture version identifier.
    public func overrides() throws -> [String: VersionOverrides] {
        guard let database = try open(creating: false) else { return [:] }
        return try database.read { db in
            var result: [String: VersionOverrides] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT * FROM versionOverride") {
                let keywords = try (row["keywords"] as String?).map {
                    try JSONDecoder().decode([String].self, from: Data($0.utf8))
                }
                result[row["versionUuid"]] = VersionOverrides(
                    rating: row["rating"], isFlagged: row["isFlagged"], keywords: keywords,
                    colorLabel: row["colorLabel"])
            }
            return result
        }
    }

    /// Replaces the changes of the given versions, all or nothing. Empty ones are removed.
    public func save(_ changes: [String: VersionOverrides]) throws {
        let creating = changes.values.contains { !$0.isEmpty }
        guard let database = try open(creating: creating) else { return }
        try database.write { db in
            for (uuid, change) in changes {
                if change.isEmpty {
                    try db.execute(sql: "DELETE FROM versionOverride WHERE versionUuid = ?", arguments: [uuid])
                    continue
                }
                let keywords = try change.keywords.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }
                try db.execute(sql: """
                    INSERT OR REPLACE INTO versionOverride (versionUuid, rating, isFlagged, keywords, colorLabel, modifiedAt)
                    VALUES (?, ?, ?, ?, ?, ?)
                    """, arguments: [uuid, change.rating, change.isFlagged, keywords, change.colorLabel, Date()])
            }
        }
    }

    private func open(creating: Bool) throws -> DatabaseQueue? {
        lock.lock()
        defer { lock.unlock() }
        if let database { return database }
        let file = folder.appendingPathComponent("catalog.sqlite"), fm = FileManager.default
        if !fm.fileExists(atPath: file.path) {
            guard creating else { return nil }
            // Never recreate a library folder whose disk went away.
            guard fm.fileExists(atPath: library.appendingPathComponent("Database").path) else {
                throw CompanionError.libraryMissing
            }
            guard try library.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal != false else {
                throw CompanionError.networkVolume
            }
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        // A plain journal rather than WAL: outside of a change, everything is in one file, safe to copy.
        let queue = try DatabaseQueue(path: file.path)
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "versionOverride") { t in
                t.primaryKey("versionUuid", .text)
                t.column("rating", .integer).check { (-1...5).contains($0) }
                t.column("isFlagged", .boolean)
                t.column("keywords", .text)
                t.column("modifiedAt", .datetime).notNull()
            }
        }
        migrator.registerMigration("v2") { db in
            try db.alter(table: "versionOverride") { t in
                t.add(column: "colorLabel", .integer).check { (0...7).contains($0) }
            }
        }
        if try queue.read(migrator.hasBeenSuperseded) { throw CompanionError.newerFormat }
        try migrator.migrate(queue)
        database = queue
        return queue
    }
}
