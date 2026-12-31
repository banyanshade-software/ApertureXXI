import AppKit
import Catalog
import UniformTypeIdentifiers

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let window = MainWindowController()
    private var libraryType: UTType { UTType(filenameExtension: PhotoLibrary.fileExtension, conformingTo: .package)! }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMenu()
        window.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func application(_ application: NSApplication, open urls: [URL]) {
        if let url = urls.first { load { try PhotoLibrary.open(at: url) } }
    }

    @objc private func newLibrary(_ sender: Any?) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [libraryType]
        panel.nameFieldStringValue = "Ma photothèque"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        load { try PhotoLibrary.create(at: url) }
    }

    @objc private func openLibrary(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [libraryType]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        load { try PhotoLibrary.open(at: url) }
    }

    private func load(_ body: () throws -> PhotoLibrary) {
        do { try window.show(body()) } catch { NSAlert(error: error).runModal() }
    }

    private func makeMenu() -> NSMenu {
        let bar = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let menu = NSMenu(title: title)
            menu.items = items
            let item = NSMenuItem()
            item.submenu = menu
            bar.addItem(item)
        }
        func item(_ title: String, _ action: Selector, _ key: String, target: AnyObject? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = target
            return item
        }
        add("ApertureXXI", [item("Quitter ApertureXXI", #selector(NSApplication.terminate(_:)), "q")])
        add("Fichier", [
            item("Nouvelle photothèque…", #selector(newLibrary(_:)), "n", target: self),
            item("Ouvrir une photothèque…", #selector(openLibrary(_:)), "o", target: self),
            .separator(),
            item("Importer un dossier…", #selector(MainWindowController.importFolder(_:)), "i", target: window),
        ])
        add("Édition", [
            item("Couper", #selector(NSText.cut(_:)), "x"),
            item("Copier", #selector(NSText.copy(_:)), "c"),
            item("Coller", #selector(NSText.paste(_:)), "v"),
            item("Tout sélectionner", #selector(NSText.selectAll(_:)), "a"),
        ])
        return bar
    }
}
