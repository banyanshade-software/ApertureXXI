import CoreGraphics
import Foundation
import ImageIO

/// Loads thumbnails in the background, a few at a time, and keeps recent ones in memory.
public final class ThumbnailLoader: @unchecked Sendable { // NSCache and OperationQueue are thread-safe
    private let cache = NSCache<NSString, CGImage>()
    private let queue = OperationQueue()

    public init(memoryLimit: Int = 256 << 20) {
        cache.totalCostLimit = memoryLimit
        queue.maxConcurrentOperationCount = 4
        queue.qualityOfService = .userInitiated
    }

    public func cached(_ id: String) -> CGImage? { cache.object(forKey: id as NSString) }

    /// `source` runs in the background, so it may look at the disk. Cancelling the task skips pending work.
    public func load(_ id: String, maxPixels: Int, source: @escaping @Sendable () -> URL?) async -> CGImage? {
        if let image = cached(id) { return image }
        let cancelled = Flag()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.addOperation { [self] in
                    guard !cancelled.isSet, let url = source(),
                          let image = Self.thumbnail(of: url, maxPixels: maxPixels) else {
                        return continuation.resume(returning: nil)
                    }
                    cache.setObject(image, forKey: id as NSString, cost: image.bytesPerRow * image.height)
                    continuation.resume(returning: image)
                }
            }
        } onCancel: { cancelled.set() }
    }

    /// For RAW files ImageIO uses the JPEG embedded by the camera: about 25 ms instead of 200 ms.
    public static func thumbnail(of url: URL, maxPixels: Int) -> CGImage? {
        autoreleasepool {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
            ] as CFDictionary)
        }
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
    func set() { lock.lock(); value = true; lock.unlock() }
}
