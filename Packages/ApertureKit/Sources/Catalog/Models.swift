import Foundation
import GRDB

// Identifiers are UUID strings so that they stay unique across libraries.

public struct Project: Codable, Sendable, Identifiable, Equatable, FetchableRecord, PersistableRecord {
    public var id: String
    public var name: String
    public var createdAt: Date

    public init(name: String) {
        id = UUID().uuidString
        self.name = name
        createdAt = Date()
    }
}

/// A photograph as taken. Its files are never modified.
public struct Original: Codable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public var id: String
    public var projectId: String
    /// Camera clock time, "yyyy-MM-dd HH:mm:ss", without time zone: most cameras do not record one.
    public var captureDate: String?
    public var cameraMake: String?
    public var cameraModel: String?
    public var lensModel: String?
    public var pixelWidth: Int?
    public var pixelHeight: Int?
    public var importedAt: Date

    public init(projectId: String, captureDate: String?, cameraMake: String?, cameraModel: String?,
                lensModel: String? = nil, pixelWidth: Int?, pixelHeight: Int?) {
        id = UUID().uuidString
        self.projectId = projectId
        self.captureDate = captureDate
        self.cameraMake = cameraMake
        self.cameraModel = cameraModel
        self.lensModel = lensModel
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        importedAt = Date()
    }
}

/// A file belonging to an original. A RAW+JPEG pair is one original with two files.
public struct OriginalFile: Codable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public enum Role: String, Codable, Sendable { case primary, jpeg }
    public enum Storage: String, Codable, Sendable { case managed, referenced }

    public var id: String
    public var originalId: String
    public var role: Role
    public var storage: Storage
    /// Relative to the library when managed, absolute when referenced.
    public var path: String
    public var bookmark: Data?
    public var size: Int64
    public var sha256: String

    public init(originalId: String, role: Role, storage: Storage, path: String, bookmark: Data?,
                size: Int64, sha256: String) {
        id = UUID().uuidString
        self.originalId = originalId
        self.role = role
        self.storage = storage
        self.path = path
        self.bookmark = bookmark
        self.size = size
        self.sha256 = sha256
    }
}

public struct Version: Codable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public var id: String
    public var originalId: String
    public var name: String
    /// -1 is rejected, 0 unrated, 1...5 stars.
    public var rating: Int
    public var isFlagged = false
    /// 1 to 7, numbered as in Aperture.
    public var colorLabel: Int?

    public init(originalId: String, name: String, rating: Int = 0) {
        id = UUID().uuidString
        self.originalId = originalId
        self.name = name
        self.rating = rating
    }
}

public struct CatalogEntry: Sendable {
    public let version: Version
    public let original: Original
    public let file: OriginalFile
    public let keywords: [String]
}
