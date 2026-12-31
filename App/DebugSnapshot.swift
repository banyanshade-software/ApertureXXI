#if DEBUG
import AppKit
import Browse

/// With AXXI_SNAPSHOT=<folder>, the app runs a short scenario, draws its window to PNG files and quits.
/// It allows checking the interface without permission to record the screen.
@MainActor
enum DebugSnapshot {
    static func runIfRequested(_ controller: MainWindowController) {
        guard let path = ProcessInfo.processInfo.environment["AXXI_SNAPSHOT"] else { return }
        let folder = URL(fileURLWithPath: path)
        Task {
            func pause(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
            @MainActor func press(_ key: String, code: UInt16 = 0, command: Bool = false) {
                guard let window = controller.window, let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: command ? .command : [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key,
                    isARepeat: false, keyCode: code) else { return }
                NSApp.sendEvent(event)
            }
            let right = String(UnicodeScalar(NSRightArrowFunctionKey)!)
            if CommandLine.arguments.count > 1 { controller.open(URL(fileURLWithPath: CommandLine.arguments[1])) }
            let left = String(UnicodeScalar(NSLeftArrowFunctionKey)!)
            await pause(4)
            save(controller, folder, "1-split")
            press(right, code: 124)
            await pause(2)
            save(controller, folder, "2-next")
            press("v")
            press(left, code: 123)
            await pause(1)
            press("z")
            await pause(3)
            save(controller, folder, "3-viewer-zoom")
            press("z")
            press(right, code: 124)
            await pause(2)
            save(controller, folder, "4-viewer-next")
            press("v")
            await pause(2)
            save(controller, folder, "5-grid")
            press("v")
            await pause(0.5)
            controller.toggleStripPosition(nil)
            press("i")
            await pause(2)
            save(controller, folder, "6-left-no-inspector")
            controller.toggleStripPosition(nil)
            press("i")
            // Rating with the unshifted keys of an AZERTY keyboard, flag, then reject and undo.
            press("\"", code: 20)
            press("/")
            press("é", code: 19, command: true) // orange label
            controller.showMetadata()
            await pause(1)
            save(controller, folder, "7-rated")
            press("ç", code: 25)
            await pause(1.5)
            save(controller, folder, "8-rejected")
            controller.undoChange(nil)
            await pause(1.5)
            save(controller, folder, "9-undone")
            controller.showFilter(nil)
            controller.debugFilter(text: "pentax 55mm", label: .green)
            await pause(1)
            save(controller, folder, "10-filtered")
            NSApp.terminate(nil)
        }
    }

    private static func save(_ controller: MainWindowController, _ folder: URL, _ name: String) {
        guard let root = controller.window?.contentView?.superview,
              let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { return }
        root.cacheDisplay(in: root.bounds, to: bitmap)
        // Metal content is not part of the drawing: add it.
        func viewers(_ view: NSView) -> [ViewerView] {
            view.isHidden ? [] : (view as? ViewerView).map { [$0] } ?? view.subviews.flatMap(viewers)
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        for viewer in viewers(root) {
            guard let image = viewer.snapshot() else { continue }
            var frame = viewer.convert(viewer.bounds, to: root)
            if root.isFlipped { frame.origin.y = root.bounds.height - frame.maxY }
            NSGraphicsContext.current?.cgContext.draw(image, in: frame)
            // What lies over the viewer was just covered: draw it again.
            for view in viewer.superview?.subviews ?? [] where view !== viewer && view.bounds.width > 0 {
                guard let overlay = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: overlay)
                var frame = view.convert(view.bounds, to: root)
                if root.isFlipped { frame.origin.y = root.bounds.height - frame.maxY }
                overlay.draw(in: frame)
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
    }
}
#endif
