import CoreImage
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Rendering

final class RenderingTests {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("axxi-r-\(UUID().uuidString).png")
    deinit { try? FileManager.default.removeItem(at: file) }

    /// 80 x 40: top half red, bottom left green, bottom right blue.
    private func writeImage(orientation: Int = 1) throws {
        let context = CGContext(data: nil, width: 80, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        for (color, rect) in [((1.0, 0.0, 0.0), CGRect(x: 0, y: 20, width: 80, height: 20)),
                              ((0.0, 1.0, 0.0), CGRect(x: 0, y: 0, width: 40, height: 20)),
                              ((0.0, 0.0, 1.0), CGRect(x: 40, y: 0, width: 40, height: 20))] {
            context.setFillColor(CGColor(srgbRed: color.0, green: color.1, blue: color.2, alpha: 1))
            context.fill(rect)
        }
        let out = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(out, context.makeImage()!, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        #expect(CGImageDestinationFinalize(out))
    }

    private func color(_ image: CIImage, _ x: CGFloat, _ y: CGFloat) -> [Int] {
        var pixel = [Float](repeating: 0, count: 4)
        let context = CIContext(options: [.workingColorSpace: ImageRenderer.linear])
        context.render(image, toBitmap: &pixel, rowBytes: 16, bounds: CGRect(x: x, y: y, width: 1, height: 1),
                       format: .RGBAf, colorSpace: ImageRenderer.linear)
        return pixel.prefix(3).map { Int($0.rounded()) }
    }

    @Test func rendersUprightAndInTheRightColors() async throws {
        try writeImage()
        let result = try await ImageRenderer().render(file)
        #expect(result.fullSize == CGSize(width: 80, height: 40) && result.isFullSize)
        #expect(color(result.image, 10, 30) == [1, 0, 0])
        #expect(color(result.image, 10, 10) == [0, 1, 0])
        #expect(color(result.image, 70, 10) == [0, 0, 1])
    }

    @Test func rendersReducedAndRotated() async throws {
        try writeImage(orientation: 6) // to be turned 90° clockwise
        let result = try await ImageRenderer().render(file, maxPixels: 40)
        #expect(result.fullSize == CGSize(width: 40, height: 80))
        #expect(result.size == CGSize(width: 20, height: 40) && !result.isFullSize)
        #expect(color(result.image, 15, 20) == [1, 0, 0])
        #expect(color(result.image, 4, 34) == [0, 1, 0])
        #expect(color(result.image, 4, 4) == [0, 0, 1])
    }

    @Test func thumbnailIsCached() async throws {
        try writeImage()
        let loader = ThumbnailLoader(), url = file
        let image = await loader.load("a", maxPixels: 40) { url }
        #expect(image?.width == 40 && loader.cached("a") != nil)
        let missing = await loader.load("b", maxPixels: 40) { nil }
        #expect(missing == nil)
    }

    @Test func unreadableFile() async throws {
        try Data("x".utf8).write(to: file)
        let renderer = try ImageRenderer()
        await #expect(throws: RenderError.self) { try await renderer.render(self.file) }
    }

    @Test func viewportFitsAndZooms() {
        let image = CGSize(width: 4000, height: 2000), view = CGSize(width: 1000, height: 1000)
        var port = Viewport()
        #expect(port.frame(image: image, view: view) == CGRect(x: 0, y: 250, width: 1000, height: 500))
        #expect(port.scale(image: CGSize(width: 100, height: 100), view: view) == 1)

        // The picture point under the pointer stays there.
        let anchor = CGPoint(x: 750, y: 500)
        port.setScale(1, anchor: anchor, image: image, view: view)
        let frame = port.frame(image: image, view: view)
        #expect(frame.size == image)
        #expect(abs((anchor.x - frame.minX) / frame.width - 0.75) < 1e-9)

        // Panning stops at the edges and comes back at once.
        port.pan(by: CGSize(width: 99999, height: 0), image: image, view: view)
        #expect(abs(port.frame(image: image, view: view).minX) < 1e-6)
        port.pan(by: CGSize(width: -100, height: 0), image: image, view: view)
        #expect(abs(port.frame(image: image, view: view).minX + 100) < 1e-6)
        port.fit()
        #expect(port.zoom == .fit)
        port.enlargesToFit = true
        #expect(port.scale(image: CGSize(width: 100, height: 50), view: view) == 10)
    }
}
