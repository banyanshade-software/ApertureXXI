import Foundation

/// Criteria that all have to be met (CLA-6). Nil or empty ones are ignored.
public struct PhotoFilter: Equatable, Sendable {
    public enum Rating: Equatable, Sendable { case atLeast(Int), unrated, rejected }
    public enum Label: Equatable, Sendable { case unlabeled, color(ColorLabel) }

    /// Every word must be found, in any text of the photo, whatever the case and accents.
    public var text = ""
    public var rating: Rating?
    public var isFlagged: Bool?
    public var label: Label?
    public var keyword: String?
    public var camera: String?
    public var lens: String?
    /// "2026" or "2026-05".
    public var period: String?
    /// Rejected photos are hidden by default (CLA-13), unless asked for by `rating`.
    public var includesRejected = false

    public init() {}

    public var isActive: Bool {
        var idle = PhotoFilter()
        idle.includesRejected = includesRejected
        idle.text = words.isEmpty ? text : ""
        return self != idle
    }

    private var words: [String] { Self.fold(text).split(whereSeparator: \.isWhitespace).map(String.init) }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    public func apply(to photos: [Photo]) -> [Photo] {
        let words = words
        return photos.filter { matches($0, words) }
    }

    private func matches(_ photo: Photo, _ words: [String]) -> Bool {
        switch rating {
        case .rejected: if photo.rating >= 0 { return false }
        case .unrated: if photo.rating != 0 { return false }
        case .atLeast(let stars): if photo.rating < stars { return false }
        case nil: if photo.rating < 0, !includesRejected { return false }
        }
        if let isFlagged, photo.isFlagged != isFlagged { return false }
        switch label {
        case .color(let color): if photo.colorLabel != color { return false }
        case .unlabeled: if photo.colorLabel != nil { return false }
        case nil: break
        }
        if let keyword, !photo.keywords.contains(keyword) { return false }
        if let camera, photo.camera != camera { return false }
        if let lens, photo.lens != lens { return false }
        if let period, photo.captureDate?.hasPrefix(period) != true { return false }
        guard !words.isEmpty else { return true } // the slowest test comes last
        let fields = [photo.name, photo.fileName, photo.camera ?? "", photo.lens ?? ""] + photo.keywords + photo.texts
        let folded = Self.fold(fields.joined(separator: "\n"))
        return words.allSatisfy(folded.contains)
    }
}

/// Values found in a set of photos, to offer as criteria.
public struct FilterChoices: Equatable, Sendable {
    public let keywords, cameras, lenses: [String]
    /// Years and months, latest first, each year before its months.
    public let periods: [String]

    public init(_ photos: [Photo]) {
        func sorted(_ values: [String]) -> [String] {
            Set(values).filter { !$0.isEmpty }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }
        keywords = sorted(photos.flatMap(\.keywords))
        cameras = sorted(photos.compactMap(\.camera))
        lenses = sorted(photos.compactMap(\.lens))
        let months = Set(photos.compactMap { $0.captureDate.map { String($0.prefix(7)) } })
        periods = Set(months.map { String($0.prefix(4)) }).sorted(by: >).flatMap { year in
            [year] + months.filter { $0.hasPrefix(year) }.sorted(by: >)
        }
    }
}
