import ApertureReader
import Catalog
import Foundation

/// What the browser shows, wherever it comes from.
struct Photo: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let fileName: String
    let captureDate: String?
    let rating: Int
    var isFlagged = false
    var colorLabel: Int?
    var keywords: [String] = []
    var camera: String?
    var isAdjusted = false
    var isReferenced = false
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
                  rating: entry.version.rating, camera: entry.original.cameraModel,
                  isReferenced: entry.file.storage == .referenced)
        }
    }

    func display(_ photo: Photo) -> DisplayImage {
        FileManager.default.fileExists(atPath: photo.fileName)
            ? .original(URL(fileURLWithPath: photo.fileName)) : .missingOriginal(preview: nil)
    }

    func thumbnail(_ photo: Photo) -> URL? { display(photo).url }
}

struct ApertureSource: PhotoSource {
    let library: ApertureLibrary
    /// Where to look for referenced originals that moved.
    var searchFolders: [URL] = []
    private let masters: [String: ApertureMaster]
    private let versions: [String: ApertureVersion]
    var url: URL { library.url }

    init(library: ApertureLibrary) {
        self.library = library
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
        return selected.compactMap { version in
            guard !version.isInTrash, let master = masters[version.masterUuid], !master.isInTrash, !master.isVideo
            else { return nil }
            return Photo(id: version.uuid, name: version.name, fileName: master.fileName,
                         captureDate: version.captureDate, rating: version.rating, isFlagged: version.isFlagged,
                         colorLabel: version.colorLabel, keywords: version.keywords,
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
}
