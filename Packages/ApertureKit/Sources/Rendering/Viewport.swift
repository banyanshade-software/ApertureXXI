import CoreGraphics

/// Zoom and position of a picture in a view. Pure geometry, in device pixels, origin at the bottom left.
public struct Viewport: Equatable, Sendable {
    public enum Zoom: Equatable, Sendable {
        case fit
        /// Device pixels per picture pixel: 1 is 100 %.
        case scale(CGFloat)
    }

    public static let range: ClosedRange<CGFloat> = 0.05...16

    public private(set) var zoom: Zoom = .fit
    /// Point of the picture shown at the center of the view, from 0 to 1 on each axis.
    public private(set) var center = CGPoint(x: 0.5, y: 0.5)

    /// Small pictures keep their size unless this is set.
    public var enlargesToFit = false

    public init() {}

    public func scale(image: CGSize, view: CGSize) -> CGFloat {
        switch zoom {
        case .scale(let scale): return scale
        case .fit:
            guard image.width > 0, image.height > 0 else { return 1 }
            let scale = min(view.width / image.width, view.height / image.height)
            return enlargesToFit ? scale : min(1, scale)
        }
    }

    /// Where the whole picture goes, in view coordinates.
    public func frame(image: CGSize, view: CGSize) -> CGRect {
        let scale = scale(image: image, view: view)
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        func origin(_ center: CGFloat, _ size: CGFloat, _ view: CGFloat) -> CGFloat {
            size <= view ? (view - size) / 2 : min(0, max(view - size, view / 2 - center * size))
        }
        return CGRect(origin: CGPoint(x: origin(center.x, size.width, view.width),
                                      y: origin(center.y, size.height, view.height)), size: size)
    }

    public mutating func fit() {
        zoom = .fit
        center = CGPoint(x: 0.5, y: 0.5)
    }

    /// Changes the zoom while keeping the picture still under `anchor`.
    public mutating func setScale(_ scale: CGFloat, anchor: CGPoint, image: CGSize, view: CGSize) {
        let old = frame(image: image, view: view)
        guard old.width > 0, old.height > 0 else { return }
        let point = CGPoint(x: min(1, max(0, (anchor.x - old.minX) / old.width)),
                            y: min(1, max(0, (anchor.y - old.minY) / old.height)))
        let scale = min(Self.range.upperBound, max(Self.range.lowerBound, scale))
        zoom = .scale(scale)
        center = CGPoint(x: point.x + (view.width / 2 - anchor.x) / (image.width * scale),
                         y: point.y + (view.height / 2 - anchor.y) / (image.height * scale))
        clamp(image: image, view: view)
    }

    public mutating func pan(by delta: CGSize, image: CGSize, view: CGSize) {
        let scale = scale(image: image, view: view)
        guard image.width > 0, image.height > 0, scale > 0 else { return }
        center.x -= delta.width / (image.width * scale)
        center.y -= delta.height / (image.height * scale)
        clamp(image: image, view: view)
    }

    /// Keeps the center where it makes a difference, so that panning back responds at once.
    private mutating func clamp(image: CGSize, view: CGSize) {
        let frame = frame(image: image, view: view)
        center = CGPoint(x: (view.width / 2 - frame.minX) / frame.width, y: (view.height / 2 - frame.minY) / frame.height)
    }
}
