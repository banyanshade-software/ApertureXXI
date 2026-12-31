import Foundation
import GRDB

public enum LibraryError: LocalizedError, Equatable {
    case alreadyExists, notALibrary, networkVolume, newerFormat

    public var errorDescription: String? {
        switch self {
        case .alreadyExists: "Un élément porte déjà ce nom."
        case .notALibrary: "Cet élément n'est pas une photothèque ApertureXXI."
        case .networkVolume: "Les photothèques sur disque réseau ne sont pas prises en charge."
        case .newerFormat: "Cette photothèque a été créée par une version plus récente d'ApertureXXI."
        }
    }
}

public final class PhotoLibrary: Sendable {
    public static let fileExtension = "aperturexxi"
    static let catalogName = "catalog.sqlite"

    public let url: URL
    private let database: DatabasePool

    public static func create(at url: URL) throws -> PhotoLibrary {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: url.path) else { throw LibraryError.alreadyExists }
        try requireLocalVolume(url.deletingLastPathComponent())
        try fm.createDirectory(at: url, withIntermediateDirectories: false)
        for name in ["Originals", "Previews", "Thumbnails", "Backups"] {
            try fm.createDirectory(at: url.appendingPathComponent(name), withIntermediateDirectories: false)
        }
        return try PhotoLibrary(url: url)
    }

    public static func open(at url: URL) throws -> PhotoLibrary {
        guard FileManager.default.fileExists(atPath: url.appendingPathComponent(catalogName).path) else {
            throw LibraryError.notALibrary
        }
        try requireLocalVolume(url)
        return try PhotoLibrary(url: url)
    }

    private init(url: URL) throws {
        self.url = url
        database = try DatabasePool(path: url.appendingPathComponent(Self.catalogName).path)
        let migrator = Schema.migrator
        let (newer, done, applied) = try database.read { db in
            (try migrator.hasBeenSuperseded(db), try migrator.hasCompletedMigrations(db),
             try migrator.appliedMigrations(db))
        }
        if newer { throw LibraryError.newerFormat }
        if !done {
            if !applied.isEmpty { try backUp() }
            try migrator.migrate(database)
        }
    }

    private static func requireLocalVolume(_ url: URL) throws {
        if try url.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal == false {
            throw LibraryError.networkVolume
        }
    }

    /// Copies the catalog with SQLite's backup API, which is safe while the library is in use.
    @discardableResult
    public func backUp() throws -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        let folder = url.appendingPathComponent("Backups")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent("catalog-\(formatter.string(from: Date())).sqlite")
        try database.backup(to: DatabaseQueue(path: destination.path))
        return destination
    }

    // MARK: Projects

    public func addProject(named name: String) throws -> Project {
        let project = Project(name: name)
        try database.write { try project.insert($0) }
        return project
    }

    /// Projects by name, each with its number of versions.
    public func projects() throws -> [(project: Project, versionCount: Int)] {
        try database.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT project.*, COUNT(version.id) AS versionCount FROM project
                LEFT JOIN original ON original.projectId = project.id
                LEFT JOIN version ON version.originalId = original.id
                GROUP BY project.id ORDER BY project.name COLLATE NOCASE
                """)
            return try rows.map { (try Project(row: $0), $0["versionCount"]) }
        }
    }

    // MARK: Originals

    /// Records an original, its files and its first version, all or nothing.
    public func add(_ original: Original, files: [OriginalFile], version: Version) throws {
        try database.write { db in
            try original.insert(db)
            for file in files { try file.insert(db) }
            try version.insert(db)
        }
    }

    public func originals(inProject id: String) throws -> [Original] {
        try database.read {
            try Original.filter(Column("projectId") == id).order(Column("captureDate"), Column("id")).fetchAll($0)
        }
    }

    /// Versions with their original and main file, by capture date. All projects when `id` is nil.
    public func entries(inProject id: String? = nil) throws -> [CatalogEntry] {
        try database.read { db in
            let sql = """
                SELECT version.id AS versionId FROM version JOIN original ON original.id = version.originalId
                \(id == nil ? "" : "WHERE original.projectId = ?")
                ORDER BY original.captureDate, version.name, version.id
                """
            let order = try String.fetchAll(db, sql: sql, arguments: id.map { [$0] } ?? [])
            let versions = Dictionary(uniqueKeysWithValues: try Version.fetchAll(db).map { ($0.id, $0) })
            let originals = Dictionary(uniqueKeysWithValues: try Original.fetchAll(db).map { ($0.id, $0) })
            let files = Dictionary(uniqueKeysWithValues: try OriginalFile
                .filter(Column("role") == OriginalFile.Role.primary.rawValue).fetchAll(db).map { ($0.originalId, $0) })
            return order.compactMap { id in
                guard let version = versions[id], let original = originals[version.originalId],
                      let file = files[original.id] else { return nil }
                return CatalogEntry(version: version, original: original, file: file)
            }
        }
    }

    public func files(ofOriginal id: String) throws -> [OriginalFile] {
        try database.read { try OriginalFile.filter(Column("originalId") == id).order(Column("role").desc).fetchAll($0) }
    }

    public func location(of file: OriginalFile) -> URL {
        file.storage == .managed ? url.appendingPathComponent(file.path) : URL(fileURLWithPath: file.path)
    }

    public func containsFile(size: Int64) throws -> Bool {
        try database.read { try !OriginalFile.filter(Column("size") == size).isEmpty($0) }
    }

    public func containsFile(sha256: String) throws -> Bool {
        try database.read { try !OriginalFile.filter(Column("sha256") == sha256).isEmpty($0) }
    }
}

enum Schema {
    /// Never edit a migration once released: add a new one.
    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "project") { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull()
                t.column("createdAt", .datetime).notNull()
            }
            try db.create(table: "original") { t in
                t.primaryKey("id", .text)
                t.column("projectId", .text).notNull().indexed().references("project", onDelete: .restrict)
                t.column("captureDate", .text).indexed()
                t.column("cameraMake", .text)
                t.column("cameraModel", .text)
                t.column("pixelWidth", .integer)
                t.column("pixelHeight", .integer)
                t.column("importedAt", .datetime).notNull()
            }
            try db.create(table: "originalFile") { t in
                t.primaryKey("id", .text)
                t.column("originalId", .text).notNull().indexed().references("original", onDelete: .cascade)
                t.column("role", .text).notNull()
                t.column("storage", .text).notNull()
                t.column("path", .text).notNull().indexed()
                t.column("bookmark", .blob)
                t.column("size", .integer).notNull().indexed()
                t.column("sha256", .text).notNull().indexed()
                t.uniqueKey(["originalId", "role"])
            }
            try db.create(table: "version") { t in
                t.primaryKey("id", .text)
                t.column("originalId", .text).notNull().indexed().references("original", onDelete: .cascade)
                t.column("name", .text).notNull()
                t.column("rating", .integer).notNull().defaults(to: 0).check { (-1...5).contains($0) }
            }
        }
        return migrator
    }
}
