import Foundation

public struct ApertureFolder: Sendable {
    public let uuid: String
    public let name: String
    public let parentUuid: String?
    public let isProject: Bool
}

public struct ApertureAlbum: Sendable {
    public let uuid: String
    public let name: String
    public let folderUuid: String?
    public let isSmart: Bool
    /// 1 for a plain album. Books, slideshows, light tables... have other values.
    public let type: Int
    /// Empty for a smart album: its criteria are in `query`.
    public let versionUuids: [String]
    /// Criteria of a smart album, as an NSKeyedArchiver property list. Not interpreted yet.
    public let query: Data?
}

public struct ApertureMaster: Sendable {
    public let uuid: String
    public let projectUuid: String
    public let fileName: String
    /// Relative to Masters/ when managed, to the volume when referenced.
    public let imagePath: String
    public let isReferenced: Bool
    public let volumeName: String?
    public let fileSize: Int64
    public let isRaw: Bool
    public let isVideo: Bool
    public let isInTrash: Bool
}

public struct ApertureVersion: Sendable {
    public let uuid: String
    public let masterUuid: String
    public let name: String
    /// 0 is the hidden, unedited version Aperture keeps for every master.
    public let number: Int
    /// -1 is rejected, 0 unrated, 1...5 stars.
    public let rating: Int
    public let isFlagged: Bool
    /// Nil without a label. Meaning of each index still to be matched with Aperture's colors.
    public let colorLabel: Int?
    /// "yyyy-MM-dd HH:mm:ss" in the time zone recorded by Aperture.
    public let captureDate: String?
    public let isAdjusted: Bool
    /// Names of the enabled adjustments, in order, RAW decoding excluded.
    public let adjustments: [String]
    public let keywords: [String]
    /// IPTC fields by Aperture's own keys.
    public let iptc: [String: String]
    public let isInTrash: Bool
    /// Absolute locations of files Aperture generated, when they exist.
    public let preview: URL?
    public let thumbnail: URL?

    /// The image showing Aperture's own rendering, best first (APL-5).
    public var renderedImage: URL? { preview ?? thumbnail }
}

public struct ApertureStack: Sendable {
    public let uuid: String
    /// In display order, the pick first.
    public let versionUuids: [String]
}
