import AppKit
import Catalog
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private lazy var window = MainWindowController()

    func applicationWillFinishLaunching(_ notification: Notification) { NSApp.mainMenu = makeMenu() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        window.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        #if DEBUG
        DebugSnapshot.runIfRequested(window)
        #endif
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let url = urls.first { window.open(url) }
    }

    @objc func newLibrary(_ sender: Any?) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: PhotoLibrary.fileExtension, conformingTo: .package)!]
        panel.nameFieldStringValue = "Ma photothèque"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try window.show(CatalogSource(library: .create(at: url))) } catch { NSAlert(error: error).runModal() }
    }

    @objc func openLibrary(_ sender: Any?) {
        // Without Aperture installed, macOS sees its libraries as plain folders: accept those too.
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.message = "Choisissez une photothèque ApertureXXI ou une bibliothèque Aperture 3."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        window.open(url)
    }

    private func makeMenu() -> NSMenu {
        let bar = NSMenu()
        func add(_ title: String, _ commands: [Command]) {
            let menu = NSMenu(title: title)
            for command in commands {
                let item = NSMenuItem(title: command.title, action: command.action, keyEquivalent: command.key)
                item.keyEquivalentModifierMask = command.modifiers
                item.tag = command.tag
                if window.responds(to: command.action) { item.target = window }
                menu.addItem(item)
            }
            let item = NSMenuItem()
            item.submenu = menu
            bar.addItem(item)
        }
        add("ApertureXXI", [Command(title: "Quitter ApertureXXI", action: #selector(NSApplication.terminate(_:)), key: "q", modifiers: .command)])
        add("Fichier", Command.file)
        add("Édition", [
            Command(title: "Annuler", action: #selector(MainWindowController.undoChange(_:)), key: "z", modifiers: .command),
            Command(title: "Rétablir", action: #selector(MainWindowController.redoChange(_:)), key: "z", modifiers: [.command, .shift]),
            Command(title: "Couper", action: #selector(NSText.cut(_:)), key: "x", modifiers: .command),
            Command(title: "Copier", action: #selector(NSText.copy(_:)), key: "c", modifiers: .command),
            Command(title: "Coller", action: #selector(NSText.paste(_:)), key: "v", modifiers: .command),
            Command(title: "Tout sélectionner", action: #selector(NSText.selectAll(_:)), key: "a", modifiers: .command),
        ])
        add("Photo", Command.photo)
        add("Étiquette", Command.label)
        add("Présentation", Command.view)
        return bar
    }
}
