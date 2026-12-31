import CoreImage
import Foundation
import Metal
import UniformTypeIdentifiers

public enum RenderError: LocalizedError {
    case noGraphics, unreadable(String), outOfMemory

    public var errorDescription: String? {
        switch self {
        case .noGraphics: "Aucune carte graphique compatible Metal."
        case .unreadable(let name): "« \(name) » est illisible ou d'un format non pris en charge."
        case .outOfMemory: "Mémoire graphique insuffisante."
        }
    }
}

/// A decoded picture, held in graphics memory as linear 32-bit float.
public final class RenderedImage: @unchecked Sendable { // the texture is never written again once rendered
    let texture: MTLTexture
    /// Size of the whole picture, whatever the definition of this rendering.
    public let fullSize: CGSize
    public var size: CGSize { CGSize(width: texture.width, height: texture.height) }
    public var isFullSize: Bool { size.width >= fullSize.width }
    public let image: CIImage

    init(texture: MTLTexture, fullSize: CGSize) {
        self.texture = texture
        self.fullSize = fullSize
        image = CIImage(mtlTexture: texture, options: [.colorSpace: ImageRenderer.linear])!
    }
}

/// Decodes one picture at a time. Requests cancelled while waiting are skipped.
public actor ImageRenderer {
    public static let linear = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!

    public nonisolated let device: MTLDevice
    private let context: CIContext

    public init() throws {
        guard let device = MTLCreateSystemDefaultDevice() else { throw RenderError.noGraphics }
        self.device = device
        context = Self.makeContext(device)
    }

    /// 32-bit float per channel (TRA-12).
    public static func makeContext(_ device: MTLDevice) -> CIContext {
        CIContext(mtlDevice: device, options: [
            .workingFormat: NSNumber(value: CIFormat.RGBAf.rawValue), .workingColorSpace: linear,
            .cacheIntermediates: false,
        ])
    }

    /// `maxPixels` limits the longest side; nil renders at full definition.
    public func render(_ url: URL, maxPixels: CGFloat? = nil) throws -> RenderedImage {
        try Task.checkCancellation()
        return try autoreleasepool {
            let (image, fullSize) = try decode(url, maxPixels: maxPixels)
            let extent = image.extent.integral
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .rgba32Float, width: Int(extent.width), height: Int(extent.height), mipmapped: false)
            descriptor.usage = [.shaderRead, .shaderWrite, .renderTarget]
            descriptor.storageMode = .private
            guard let texture = device.makeTexture(descriptor: descriptor) else { throw RenderError.outOfMemory }
            let destination = CIRenderDestination(mtlTexture: texture, commandBuffer: nil)
            destination.colorSpace = Self.linear
            _ = try context.startTask(toRender: image, from: extent, to: destination, at: .zero).waitUntilCompleted()
            return RenderedImage(texture: texture, fullSize: fullSize)
        }
    }

    private func decode(_ url: URL, maxPixels: CGFloat?) throws -> (CIImage, fullSize: CGSize) {
        func factor(_ size: CGSize) -> CGFloat { min(1, (maxPixels ?? .infinity) / max(size.width, size.height, 1)) }

        if UTType(filenameExtension: url.pathExtension)?.conforms(to: .rawImage) == true {
            guard let raw = CIRAWFilter(imageURL: url), let full = raw.outputImage?.extent.size else {
                throw RenderError.unreadable(url.lastPathComponent)
            }
            raw.scaleFactor = Float(factor(full))
            guard let image = raw.outputImage, !image.extent.isEmpty else {
                throw RenderError.unreadable(url.lastPathComponent)
            }
            return (image, full)
        }
        guard let image = CIImage(contentsOf: url, options: [.applyOrientationProperty: true]) else {
            throw RenderError.unreadable(url.lastPathComponent)
        }
        let scale = factor(image.extent.size)
        guard scale < 1 else { return (image, image.extent.size) }
        let scaled = image.clampedToExtent()
            .applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: scale])
        let size = CGSize(width: (image.extent.width * scale).rounded(), height: (image.extent.height * scale).rounded())
        return (scaled.cropped(to: CGRect(origin: .zero, size: size)), image.extent.size)
    }
}
