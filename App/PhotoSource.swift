import ApertureReader
import Catalog
import Companion
import Foundation

/// What the browser shows, wherever it comes from.
struct Photo: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let fileName: String
    let captureDate: String?
    /// -1 is rejected, 0 unrated, 1...5 stars.
    var rating: Int
    var isFlagged = false
    var colorLabel: ColorLabel?
    var keywords: [String] = []
    var camera: String?
    var isAdjusted = false
    var isReferenced = false
}

/// Numbered as in Aperture. Green was checked there, the others follow the order of its menu.
enum ColorLabel: Int, CaseIterable, Sendable {
    case red = 1, orange, yellow, green, blue, purple, gray

    var name: String {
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

struct SourceNode: Identifiable, Sendable {
    enum Kind { case all, folder, project, album, smartAlbum }
    let id: String
    let title: String
    let kind: Kind
    var children: [SourceNode] = []
}

/// The best picture available for a photo.
enum DisplayImage: Sendable {
    case original(URL)
    /// Rendering made by Aperture, whose adjustments cannot be reproduced.
    case apertureRendering(URL, isSmall: Bool)
    /// The original cannot be found: only a preview is left, or nothing.
    case missingOriginal(preview: URL?)

    var url: URL? {
        switch self {
        case .original(let url), .apertureRendering(let url, _): url
        case .missingOriginal(let preview): preview
        }
    }
}

/// `photos`, `display` and `thumbnail` look at the disk: call them off the main thread.
protocol PhotoSource: Sendable {
    var url: URL { get }
    func tree() throws -> [SourceNode]
    func photos(in node: SourceNode) throws -> [Photo]
    func display(_ photo: Photo) -> DisplayImage
    func thumbnail(_ photo: Photo) -> URL?
    /// Saves the rating, flag, label and keywords of the photos, all or nothing.
    func save(_ photos: [Photo]) throws
}

struct CatalogSource: PhotoSource {
    let library: PhotoLibrary
    var url: URL { library.url }

    func tree() throws -> [SourceNode] {
        [SourceNode(id: "all", title: "Toutes les photos", kind: .all)]
            + (try library.projects().map { SourceNode(id: $0.project.id, title: $0.project.name, kind: .project) })
    }

    func photos(in node: SourceNode) throws -> [Photo] {
        try library.entries(inProject: node.kind == .all ? nil : node.id).map { entry in
            Photo(id: entry.version.id, name: entry.version.name,
                  fileName: library.location(of: entry.file).path, captureDate: entry.original.captureDate,
                  rating: entry.version.rating, isFlagged: entry.version.isFlagged,
                  colorLabel: entry.version.colorLabel.flatMap(ColorLabel.init), keywords: entry.keywords,
                  camera: entry.original.cameraModel,
                  isReferenced: entry.file.storage == .referenced)
        }
    }

    func display(_ photo: Photo) -> DisplayImage {
        FileManager.default.fileExists(atPath: photo.fileName)
            ? .original(URL(fileURLWithPath: photo.fileName)) : .missingOriginal(preview: nil)
    }

    func thumbnail(_ photo: Photo) -> URL? { display(photo).url }

    func save(_ photos: [Photo]) throws {
        try library.save(photos.map { ($0.id, $0.rating, $0.isFlagged, $0.colorLabel?.rawValue, $0.keywords) })
    }
}

struct ApertureSource: PhotoSource {
    let library: ApertureLibrary
    /// Where to look for referenced originals that moved.
    var searchFolders: [URL] = []
    private let companion: CompanionStore
    private let masters: [String: ApertureMaster]
    private let versions: [String: ApertureVersion]
    var url: URL { library.url }

    init(library: ApertureLibrary) {
        self.library = library
        companion = CompanionStore(library: library.url)
        masters = Dictionary(uniqueKeysWithValues: library.masters.map { ($0.uuid, $0) })
        versions = Dictionary(uniqueKeysWithValues: library.versions.map { ($0.uuid, $0) })
    }

    func tree() throws -> [SourceNode] {
        let known = Set(library.folders.map(\.uuid))
        func nodes(under parent: String?) -> [SourceNode] {
            let folders = library.folders.filter {
                parent == nil ? !known.contains($0.parentUuid ?? "") : $0.parentUuid == parent
            }.map { SourceNode(id: $0.uuid, title: $0.name, kind: $0.isProject ? .project : .folder,
                               children: nodes(under: $0.uuid)) }
            let albums = library.albums.filter {
                parent == nil ? !known.contains($0.folderUuid ?? "") : $0.folderUuid == parent
            }.map { SourceNode(id: $0.uuid, title: $0.name, kind: $0.isSmart ? .smartAlbum : .album) }
            return folders + albums
        }
        return [SourceNode(id: "all", title: "Toutes les photos", kind: .all)] + nodes(under: nil)
    }

    func photos(in node: SourceNode) throws -> [Photo] {
        let selected: [ApertureVersion]
        switch node.kind {
        case .all: selected = library.versions
        case .album:
            selected = library.albums.first { $0.uuid == node.id }?.versionUuids.compactMap { versions[$0] } ?? []
        case .smartAlbum: selected = [] // criteria not interpreted yet
        case .folder, .project:
            var projects: Set<String> = []
            func collect(_ node: SourceNode) {
                if node.kind == .project { projects.insert(node.id) }
                node.children.forEach(collect)
            }
            collect(node)
            selected = library.versions.filter { projects.contains(masters[$0.masterUuid]?.projectUuid ?? "") }
        }
        let changes = try companion.overrides()
        return selected.compactMap { version in
            guard !version.isInTrash, let master = masters[version.masterUuid], !master.isInTrash, !master.isVideo
            else { return nil }
            let change = changes[version.uuid]
            return Photo(id: version.uuid, name: version.name, fileName: master.fileName,
                         captureDate: version.captureDate, rating: change?.rating ?? version.rating,
                         isFlagged: change?.isFlagged ?? version.isFlagged,
                         colorLabel: (change?.colorLabel ?? version.colorLabel).flatMap(ColorLabel.init),
                         keywords: change?.keywords ?? version.keywords,
                         isAdjusted: version.isAdjusted, isReferenced: master.isReferenced)
        }
    }

    func display(_ photo: Photo) -> DisplayImage {
        guard let version = versions[photo.id], let master = masters[version.masterUuid] else {
            return .missingOriginal(preview: nil)
        }
        if version.isAdjusted {
            if let preview = version.preview { return .apertureRendering(preview, isSmall: false) }
            if let thumbnail = version.thumbnail { return .apertureRendering(thumbnail, isSmall: true) }
        }
        if let original = library.locate(master, searching: searchFolders) { return .original(original) }
        return .missingOriginal(preview: version.renderedImage)
    }

    func thumbnail(_ photo: Photo) -> URL? { versions[photo.id]?.thumbnail ?? display(photo).url }

    /// Only what differs from Aperture is kept: other values will follow later changes made in Aperture.
    func save(_ photos: [Photo]) throws {
        var changes: [String: VersionOverrides] = [:]
        for photo in photos {
            guard let version = versions[photo.id] else { continue }
            changes[photo.id] = VersionOverrides(
                rating: photo.rating == version.rating ? nil : photo.rating,
                isFlagged: photo.isFlagged == version.isFlagged ? nil : photo.isFlagged,
                keywords: Set(photo.keywords) == Set(version.keywords) ? nil : photo.keywords,
                colorLabel: photo.colorLabel?.rawValue == version.colorLabel ? nil : photo.colorLabel?.rawValue ?? 0)
        }
        try companion.save(changes)
    }
}
