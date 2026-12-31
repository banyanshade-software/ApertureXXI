import ApertureReader
import Browse
import Catalog
import Companion
import Foundation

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
            var photo = Photo(id: entry.version.id, name: entry.version.name,
                              fileName: (entry.file.path as NSString).lastPathComponent,
                              captureDate: entry.original.captureDate)
            photo.rating = entry.version.rating
            photo.isFlagged = entry.version.isFlagged
            photo.colorLabel = entry.version.colorLabel.flatMap(ColorLabel.init)
            photo.keywords = entry.keywords
            photo.camera = entry.original.cameraModel
            photo.lens = entry.original.lensModel
            photo.isReferenced = entry.file.storage == .referenced
            return photo
        }
    }

    func display(_ photo: Photo) -> DisplayImage {
        guard let url = try? library.mainFile(ofVersion: photo.id), FileManager.default.fileExists(atPath: url.path)
        else { return .missingOriginal(preview: nil) }
        return .original(url)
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
            var photo = Photo(id: version.uuid, name: version.name, fileName: master.fileName,
                              captureDate: version.captureDate)
            photo.rating = change?.rating ?? version.rating
            photo.isFlagged = change?.isFlagged ?? version.isFlagged
            photo.colorLabel = (change?.colorLabel ?? version.colorLabel).flatMap(ColorLabel.init)
            photo.keywords = change?.keywords ?? version.keywords
            photo.texts = Array(version.iptc.values)
            photo.camera = version.camera
            photo.lens = version.lens
            photo.isAdjusted = version.isAdjusted
            photo.isReferenced = master.isReferenced
            return photo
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
