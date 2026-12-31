/// What the browser shows, wherever it comes from.
public struct Photo: Identifiable, Hashable, Sendable {
    public let id: String
    public var name: String
    public var fileName: String
    /// "yyyy-MM-dd HH:mm:ss"
    public var captureDate: String?
    /// -1 is rejected, 0 unrated, 1...5 stars.
    public var rating = 0
    public var isFlagged = false
    public var colorLabel: ColorLabel?
    public var keywords: [String] = []
    /// Captions, author and other texts, for searching.
    public var texts: [String] = []
    public var camera: String?
    public var lens: String?
    public var isAdjusted = false
    public var isReferenced = false

    public init(id: String, name: String, fileName: String, captureDate: String? = nil) {
        self.id = id
        self.name = name
        self.fileName = fileName
        self.captureDate = captureDate
    }
}

/// Numbered as in Aperture. Green was checked there, the others follow the order of its menu.
public enum ColorLabel: Int, CaseIterable, Sendable {
    case red = 1, orange, yellow, green, blue, purple, gray

    public var name: String {
        switch self {
        case .red: "Rouge"
        case .orange: "Orange"
        case .yellow: "Jaune"
        case .green: "Vert"
        case .blue: "Bleu"
        case .purple: "Violet"
        case .gray: "Gris"
        }
    }
}
