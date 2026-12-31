import Catalog
import Foundation

public enum ImportStorage: Sendable {
    /// Copy into the library (default).
    case managed
    /// Copy into another folder and reference the copy.
    case copy(to: URL)
    /// Leave the files where they are.
    case inPlace
}

public struct ImportResult: Sendable {
    public var importedCount = 0
    public var failures: [ImportFailure] = []
    public var wasCancelled = false
}

public struct Importer: Sendable {
    private let library: PhotoLibrary

    public init(library: PhotoLibrary) { self.library = library }

    /// Runs synchronously: call it off the main thread. Images already imported are kept on
    /// cancellation, and a failed image does not stop the others.
    public func run(_ candidates: [ImportCandidate], into project: Project, storage: ImportStorage = .managed,
                    progress: (_ done: Int, _ total: Int) -> Void = { _, _ in }) -> ImportResult {
        var result = ImportResult()
        for (index, candidate) in candidates.enumerated() {
            if Task.isCancelled {
                result.wasCancelled = true
                break
            }
            do {
                try add(candidate, to: project, storage: storage)
                result.importedCount += 1
            } catch {
                result.failures.append(ImportFailure(url: candidate.primary, message: error.localizedDescription))
            }
            progress(index + 1, candidates.count)
        }
        return result
    }

    private func add(_ candidate: ImportCandidate, to project: Project, storage: ImportStorage) throws {
        let metadata = candidate.metadata
        let original = Original(projectId: project.id, captureDate: metadata.captureDate,
                                cameraMake: metadata.cameraMake, cameraModel: metadata.cameraModel,
                                lensModel: metadata.lensModel,
                                pixelWidth: metadata.pixelWidth, pixelHeight: metadata.pixelHeight)
        var created: [URL] = []
        do {
            var files = [try place(candidate.primary, role: .primary, of: original, storage, &created)]
            if let jpeg = candidate.jpeg {
                files.append(try place(jpeg, role: .jpeg, of: original, storage, &created))
            }
            let name = candidate.primary.deletingPathExtension().lastPathComponent
            try library.add(original, files: files, version: Version(originalId: original.id, name: name))
        } catch {
            // Only copies made just now are removed, never a source file.
            created.forEach { try? FileManager.default.removeItem(at: $0) }
            throw error
        }
    }

    private func place(_ source: URL, role: OriginalFile.Role, of original: Original, _ storage: ImportStorage,
                       _ created: inout [URL]) throws -> OriginalFile {
        let folder: URL
        switch storage {
        case .inPlace:
            return OriginalFile(originalId: original.id, role: role, storage: .referenced, path: source.path,
                                bookmark: try? source.bookmarkData(), size: try fileSize(source),
                                sha256: try VerifiedCopy.sha256(of: source))
        case .managed: folder = library.url.appendingPathComponent("Originals")
        case .copy(let url): folder = url
        }

        let day = original.captureDate?.prefix(10).replacingOccurrences(of: "-", with: "/") ?? "Sans date"
        let dayFolder = folder.appendingPathComponent(day)
        try FileManager.default.createDirectory(at: dayFolder, withIntermediateDirectories: true)

        let destination = availableURL(for: source.lastPathComponent, in: dayFolder)
        let hash = try VerifiedCopy.copy(source, to: destination)
        created.append(destination)

        var isManaged = false
        if case .managed = storage { isManaged = true }
        return OriginalFile(
            originalId: original.id, role: role, storage: isManaged ? .managed : .referenced,
            path: isManaged ? "Originals/\(day)/\(destination.lastPathComponent)" : destination.path,
            bookmark: isManaged ? nil : try? destination.bookmarkData(), size: try fileSize(destination), sha256: hash)
    }

    /// "IMGP0001.PEF", then "IMGP0001-2.PEF"... Camera counters restart, so names do collide.
    private func availableURL(for name: String, in folder: URL) -> URL {
        let base = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var url = folder.appendingPathComponent(name)
        var number = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base)-\(number)").appendingPathExtension(ext)
            number += 1
        }
        return url
    }
}
