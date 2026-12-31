import Catalog
import Foundation
import UniformTypeIdentifiers

/// One photograph found on disk, before import.
public struct ImportCandidate: Sendable, Identifiable {
    public var id: URL { primary }
    /// The RAW file of a RAW+JPEG pair, otherwise the only file.
    public let primary: URL
    public let jpeg: URL?
    public let metadata: ImageMetadata
    /// Already in the library, or present earlier in the same scan. Not selected by default.
    public internal(set) var isDuplicate = false
}

public struct ImportFailure: Sendable {
    public let url: URL
    public let message: String
}

public struct ScanResult: Sendable {
    public var candidates: [ImportCandidate] = []
    public var failures: [ImportFailure] = []
}

public struct ImportScanner: Sendable {
    /// Photo libraries are opened or imported as such, never searched as plain folders.
    private static let skippedPackages: Set = [
        "aplibrary", "photoslibrary", "photolibrary", "migratedphotolibrary", PhotoLibrary.fileExtension,
    ]
    private let library: PhotoLibrary

    public init(library: PhotoLibrary) { self.library = library }

    /// Runs synchronously: call it off the main thread. Stops when the current task is cancelled.
    public func scan(_ folder: URL) throws -> ScanResult {
        var result = ScanResult()
        var unreadable: [ImportFailure] = []
        let files = try images(in: folder) { unreadable.append($0) }

        var readable: [(url: URL, isRaw: Bool, metadata: ImageMetadata)] = []
        for (url, isRaw) in files {
            try Task.checkCancellation()
            if let metadata = autoreleasepool(invoking: { ImageMetadata(contentsOf: url) }) {
                readable.append((url, isRaw, metadata))
            } else {
                unreadable.append(ImportFailure(url: url, message: "Image illisible ou format non pris en charge."))
            }
        }

        // Pair each RAW with the JPEG of the same name, folder and capture date.
        func key(_ url: URL) -> String { url.deletingPathExtension().path.lowercased() }
        var jpegs: [String: (url: URL, metadata: ImageMetadata)] = [:]
        for file in readable where !file.isRaw && ["jpg", "jpeg"].contains(file.url.pathExtension.lowercased()) {
            jpegs[key(file.url)] = (file.url, file.metadata)
        }
        var pairs: [URL: URL] = [:]
        var paired: Set<URL> = []
        for file in readable where file.isRaw {
            guard let jpeg = jpegs[key(file.url)], !paired.contains(jpeg.url),
                  jpeg.metadata.captureDate == file.metadata.captureDate else { continue }
            pairs[file.url] = jpeg.url
            paired.insert(jpeg.url)
        }

        result.candidates = readable.filter { !paired.contains($0.url) }.map {
            ImportCandidate(primary: $0.url, jpeg: pairs[$0.url], metadata: $0.metadata)
        }
        try markDuplicates(&result.candidates)
        result.failures = unreadable
        return result
    }

    private func images(in folder: URL, onError: (ImportFailure) -> Void) throws -> [(URL, isRaw: Bool)] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentTypeKey]
        var failures: [ImportFailure] = []
        // Fail loudly if the folder itself cannot be read.
        _ = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) { url, error in
            failures.append(ImportFailure(url: url, message: error.localizedDescription))
            return true
        }
        var found: [(URL, isRaw: Bool)] = []
        while let url = enumerator?.nextObject() as? URL {
            try Task.checkCancellation()
            if Self.skippedPackages.contains(url.pathExtension.lowercased()) {
                enumerator?.skipDescendants()
                continue
            }
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true,
                  let type = values.contentType, type.conforms(to: .image) else { continue }
            found.append((url, type.conforms(to: .rawImage)))
        }
        failures.forEach(onError)
        return found.sorted { $0.0.path.localizedStandardCompare($1.0.path) == .orderedAscending }
    }

    /// Hashing is slow, so only files whose size is already known are read in full.
    private func markDuplicates(_ candidates: inout [ImportCandidate]) throws {
        let sizes = try candidates.map { try fileSize($0.primary) }
        let counts = Dictionary(sizes.map { ($0, 1) }, uniquingKeysWith: +)
        var seen: Set<String> = []
        for index in candidates.indices {
            try Task.checkCancellation()
            let known = try library.containsFile(size: sizes[index])
            guard known || counts[sizes[index]]! > 1 else { continue }
            let hash = try VerifiedCopy.sha256(of: candidates[index].primary)
            let inLibrary = known ? try library.containsFile(sha256: hash) : false
            candidates[index].isDuplicate = inLibrary || seen.contains(hash)
            seen.insert(hash)
        }
    }
}

func fileSize(_ url: URL) throws -> Int64 {
    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    return (attributes[.size] as? NSNumber)?.int64Value ?? 0
}
