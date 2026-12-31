// Lists the content of an Aperture library, to compare with what Aperture shows.
// Usage: aplib <library.aplibrary> [--search <folder>]...
import ApertureReader
import Foundation

var arguments = Array(CommandLine.arguments.dropFirst())
var searchFolders: [URL] = []
while let index = arguments.firstIndex(of: "--search"), index + 1 < arguments.count {
    searchFolders.append(URL(fileURLWithPath: arguments[index + 1]))
    arguments.removeSubrange(index...(index + 1))
}
guard arguments.count == 1 else {
    FileHandle.standardError.write(Data("Usage : aplib <bibliothèque.aplibrary> [--search <dossier>]...\n".utf8))
    exit(2)
}

do {
    let library = try ApertureLibrary(contentsOf: URL(fileURLWithPath: arguments[0]))
    let names = Dictionary(uniqueKeysWithValues: library.versions.map { ($0.uuid, $0.name) })
    let versions = Dictionary(grouping: library.versions, by: \.masterUuid)
    let folders = Dictionary(uniqueKeysWithValues: library.folders.map { ($0.uuid, $0) })

    func path(_ folder: ApertureFolder) -> String {
        guard let parent = folder.parentUuid.flatMap({ folders[$0] }) else { return folder.name }
        return path(parent) + " > " + folder.name
    }

    for project in library.folders where project.isProject {
        print("\nPROJET  \(path(project))")
        for master in library.masters where master.projectUuid == project.uuid {
            let kind = master.isVideo ? "vidéo" : master.isRaw ? "RAW" : "image"
            let place = master.isReferenced ? "référencé sur « \(master.volumeName ?? "?") »" : "géré"
            let found = library.locate(master, searching: searchFolders)
            print("  \(master.fileName)  [\(kind), \(place)\(found == nil ? ", INTROUVABLE" : "")]")
            if master.isReferenced, let found { print("      trouvé : \(found.path)") }
            for version in versions[master.uuid] ?? [] {
                var details = [version.captureDate ?? "sans date"]
                if version.rating < 0 { details.append("rejetée") }
                if version.rating > 0 { details.append(String(repeating: "★", count: version.rating)) }
                if version.isFlagged { details.append("drapeau") }
                if let label = version.colorLabel { details.append("étiquette n° \(label)") }
                if !version.keywords.isEmpty { details.append("mots-clés : " + version.keywords.joined(separator: ", ")) }
                if version.isInTrash { details.append("CORBEILLE") }
                print("    - \(version.name) : " + details.joined(separator: " · "))
                for (key, value) in version.iptc.sorted(by: { $0.key < $1.key }) { print("        \(key) : \(value)") }
                if version.isAdjusted {
                    let source = version.preview != nil ? "aperçu" : version.thumbnail != nil ? "VIGNETTE seulement" : "AUCUN"
                    print("        retouches : \(version.adjustments.count), rendu Aperture : \(source)")
                }
            }
        }
    }
    print("\nALBUMS  \(library.albums.count)")
    for album in library.albums {
        print("  \(album.name)  [\(album.isSmart ? "intelligent" : "\(album.versionUuids.count) image(s)"), type \(album.type)]")
    }
    print("PILES  \(library.stacks.count)")
    for stack in library.stacks { print("  " + stack.versionUuids.map { names[$0] ?? "?" }.joined(separator: " | ")) }
    let adjusted = library.versions.filter { $0.isAdjusted && !$0.isInTrash }
    print("\nBILAN  \(library.masters.count) originaux, \(library.versions.count) versions, "
        + "\(adjusted.count) retouchées dont \(adjusted.filter { $0.preview == nil }.count) sans aperçu à jour")
} catch {
    FileHandle.standardError.write(Data("Erreur : \(error.localizedDescription)\n".utf8))
    exit(1)
}
