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
            var keywords: [String: [String]] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT versionId, keyword FROM versionKeyword ORDER BY keyword") {
                keywords[row["versionId"], default: []].append(row["keyword"])
            }
            return order.compactMap { id in
                guard let version = versions[id], let original = originals[version.originalId],
                      let file = files[original.id] else { return nil }
                return CatalogEntry(version: version, original: original, file: file, keywords: keywords[id] ?? [])
            }
        }
    }

    /// Saves the rating, flag, label and keywords of versions, all or nothing.
    public func save(_ changes: [(versionId: String, rating: Int, isFlagged: Bool, colorLabel: Int?,
                                keywords: [String])]) throws {
        try database.write { db in
            for change in changes {
                try db.execute(sql: "UPDATE version SET rating = ?, isFlagged = ?, colorLabel = ? WHERE id = ?",
                               arguments: [change.rating, change.isFlagged, change.colorLabel, change.versionId])
                try db.execute(sql: "DELETE FROM versionKeyword WHERE versionId = ?", arguments: [change.versionId])
                for keyword in Set(change.keywords) {
                    try db.execute(sql: "INSERT INTO versionKeyword (versionId, keyword) VALUES (?, ?)",
                                   arguments: [change.versionId, keyword])
                }
            }
        }
    }

    public func files(ofOriginal id: String) throws -> [OriginalFile] {
        try database.read { try OriginalFile.filter(Column("originalId") == id).order(Column("role").desc).fetchAll($0) }
    }

    public func location(of file: OriginalFile) -> URL {
        file.storage == .managed ? url.appendingPathComponent(file.path) : URL(fileURLWithPath: file.path)
    }

    /// Where the main file of a version should be.
    public func mainFile(ofVersion id: String) throws -> URL? {
        try database.read { db in
            try OriginalFile.fetchOne(db, sql: """
                SELECT originalFile.* FROM originalFile JOIN version ON version.originalId = originalFile.originalId
                WHERE version.id = ? AND originalFile.role = ?
                """, arguments: [id, OriginalFile.Role.primary.rawValue])
        }.map(location)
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
        migrator.registerMigration("v2") { db in
            try db.alter(table: "version") { $0.add(column: "isFlagged", .boolean).notNull().defaults(to: false) }
            // Flat for now. The keyword hierarchy (CLA-4) will come as its own table.
            try db.create(table: "versionKeyword") { t in
                t.column("versionId", .text).notNull().references("version", onDelete: .cascade)
                t.column("keyword", .text).notNull().indexed()
                t.primaryKey(["versionId", "keyword"])
            }
        }
        migrator.registerMigration("v3") { db in
            try db.alter(table: "version") { t in
                t.add(column: "colorLabel", .integer).check { (1...7).contains($0) }
            }
        }
        migrator.registerMigration("v4") { db in
            try db.alter(table: "original") { $0.add(column: "lensModel", .text) }
        }
        return migrator
    }
}
