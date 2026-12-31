import CryptoKit
import Foundation

public enum CopyError: LocalizedError {
    case verificationFailed(String)
    public var errorDescription: String? {
        switch self {
        case .verificationFailed(let name): "La copie de « \(name) » ne correspond pas à l'original."
        }
    }
}

enum VerifiedCopy {
    private static let chunk = 4 << 20

    static func sha256(of url: URL) throws -> String {
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        // Read from the disk rather than from memory, otherwise verifying a copy proves little.
        _ = fcntl(input.fileDescriptor, F_NOCACHE, 1)
        return try hash(input) { _ in }
    }

    /// Copies under a temporary name, reads the copy back, then renames it. Never overwrites.
    static func copy(_ source: URL, to destination: URL) throws -> String {
        let fm = FileManager.default
        let partial = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(UUID().uuidString).partial")
        try Data().write(to: partial, options: .withoutOverwriting)
        do {
            let digest = try write(source, to: partial)
            guard try sha256(of: partial) == digest else {
                throw CopyError.verificationFailed(source.lastPathComponent)
            }
            let dates = try fm.attributesOfItem(atPath: source.path)
                .filter { $0.key == .modificationDate || $0.key == .creationDate }
            try? fm.setAttributes(dates, ofItemAtPath: partial.path)
            try fm.moveItem(at: partial, to: destination)
            return digest
        } catch {
            try? fm.removeItem(at: partial)
            throw error
        }
    }

    private static func write(_ source: URL, to destination: URL) throws -> String {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }
        let digest = try hash(input) { try output.write(contentsOf: $0) }
        try output.synchronize()
        return digest
    }

    private static func hash(_ input: FileHandle, each: (Data) throws -> Void) throws -> String {
        var hasher = SHA256()
        while try autoreleasepool(invoking: {
            guard let data = try input.read(upToCount: chunk), !data.isEmpty else { return false }
            hasher.update(data: data)
            try each(data)
            return true
        }) {}
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
