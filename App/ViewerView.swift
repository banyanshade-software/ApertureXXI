import CoreImage
import MetalKit
import Rendering

/// Shows one picture with zoom and pan. Draws only when something changes.
final class ViewerView: MTKView {
    var onStep: (Int) -> Void = { _ in }
    /// Called when more definition than available is needed.
    var onNeedsFullSize: () -> Void = {}

    private(set) var viewport = Viewport()
    private var image: CIImage?
    private var fullSize = CGSize.zero
    private var definition: CGFloat = 0 // width of the rendering in memory
    private let context: CIContext
    private let commands: MTLCommandQueue

    init(device: MTLDevice) {
        context = ImageRenderer.makeContext(device)
        commands = device.makeCommandQueue()!
        super.init(frame: .zero, device: device)
        framebufferOnly = false
        colorPixelFormat = .rgba16Float
        isPaused = true
        enableSetNeedsDisplay = true
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// A quick, small stand-in, stretched to the place of the real picture.
    func show(placeholder: CGImage?) {
        viewport.fit()
        image = placeholder.map { CIImage(cgImage: $0) }
        // The real size is unknown: large enough to fill the view.
        let size = image?.extent.size ?? .zero, factor = size.width > 0 ? max(1, 6000 / size.width) : 1
        fullSize = CGSize(width: size.width * factor, height: size.height * factor)
        definition = .infinity
        needsDisplay = true
    }

    func show(_ rendered: RenderedImage, enlarge: Bool) {
        viewport.enlargesToFit = enlarge
        image = rendered.image
        fullSize = rendered.fullSize
        definition = rendered.size.width
        needsDisplay = true
        requestDefinition()
    }

    // MARK: Zoom and pan

    func toggleZoom() {
        if viewport.zoom == .fit {
            let mouse = window.map { convertToBacking(convert($0.mouseLocationOutsideOfEventStream, from: nil)) }
            let middle = CGPoint(x: drawableSize.width / 2, y: drawableSize.height / 2)
            setScale(1, at: mouse.flatMap { CGRect(origin: .zero, size: drawableSize).contains($0) ? $0 : nil } ?? middle)
        } else {
            viewport.fit()
            needsDisplay = true
        }
    }

    private func setScale(_ scale: CGFloat, at point: CGPoint) {
        guard image != nil, definition.isFinite else { return } // wait for the real picture
        viewport.setScale(scale, anchor: point, image: fullSize, view: drawableSize)
        needsDisplay = true
        requestDefinition()
    }

    private func requestDefinition() {
        let needed = viewport.scale(image: fullSize, view: drawableSize) * fullSize.width
        if definition < fullSize.width, needed > definition * 1.05 { onNeedsFullSize() }
    }

    private func pan(_ x: CGFloat, _ y: CGFloat) {
        guard image != nil else { return }
        let factor = window?.backingScaleFactor ?? 1
        viewport.pan(by: CGSize(width: x * factor, height: y * factor), image: fullSize, view: drawableSize)
        needsDisplay = true
    }

    override func magnify(with event: NSEvent) {
        let scale = viewport.scale(image: fullSize, view: drawableSize) * (1 + event.magnification)
        setScale(scale, at: convertToBacking(convert(event.locationInWindow, from: nil)))
    }

    override func scrollWheel(with event: NSEvent) { pan(event.scrollingDeltaX, -event.scrollingDeltaY) }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if event.clickCount == 2 { toggleZoom() }
    }

    override func mouseDragged(with event: NSEvent) { pan(event.deltaX, -event.deltaY) }

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .leftArrow, .upArrow: onStep(-1)
        case .rightArrow, .downArrow: onStep(1)
        default: if NSApp.mainMenu?.performKeyEquivalent(with: event) != true { super.keyDown(with: event) }
        }
    }

    // MARK: Drawing

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
        if image != nil { requestDefinition() }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard drawableSize.width > 0, let drawable = currentDrawable, let buffer = commands.makeCommandBuffer() else { return }
        let space = CGColorSpace(name: CGColorSpace.displayP3)!
        (layer as? CAMetalLayer)?.colorspace = space // macOS converts to the profile of the screen
        let destination = CIRenderDestination(
            width: Int(drawableSize.width), height: Int(drawableSize.height), pixelFormat: colorPixelFormat,
            commandBuffer: buffer) { drawable.texture }
        destination.colorSpace = space
        do { try context.startTask(toRender: composed(), to: destination) } catch { NSLog("Affichage : \(error)") }
        buffer.present(drawable)
        buffer.commit()
    }

    /// The picture placed over the background, in device pixels.
    private func composed() -> CIImage {
        let bounds = CGRect(origin: .zero, size: drawableSize)
        var output = CIImage(color: CIColor(red: 0.03, green: 0.03, blue: 0.03)).cropped(to: bounds)
        if let image {
            let frame = viewport.frame(image: fullSize, view: drawableSize)
            let scale = frame.width / image.extent.width
            // Show real pixels when looking closely.
            let sampled = scale >= 2 && definition == fullSize.width ? image.samplingNearest() : image
            output = sampled
                .transformed(by: CGAffineTransform(translationX: frame.minX, y: frame.minY)
                    .scaledBy(x: scale, y: frame.height / image.extent.height))
                .cropped(to: bounds).composited(over: output)
        }
        return output
    }

    #if DEBUG
    func snapshot() -> CGImage? {
        context.createCGImage(composed(), from: CGRect(origin: .zero, size: drawableSize))
    }
    #endif
}
