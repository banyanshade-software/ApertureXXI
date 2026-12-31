import AppKit
import ApertureReader
import Catalog
import Rendering

@MainActor
final class MainWindowController: NSWindowController, NSToolbarDelegate, NSMenuItemValidation, NSToolbarItemValidation {
    private var source: (any PhotoSource)?
    private var openTask: Task<Void, Never>?
    private var listTask: Task<Void, Never>?
    private var node: SourceNode?
    private var needsFocus = false

    private let inspector = InspectorViewController()
    private let browser: BrowserViewController
    private let panes = NSSplitViewController()
    private let inspectorItem: NSSplitViewItem
    private let importer = ImportController()
    private let modes = NSSegmentedControl(
        images: ["square.grid.2x2", "rectangle.split.1x2", "photo"].map {
            NSImage(systemSymbolName: $0, accessibilityDescription: nil) ?? NSImage()
        }, trackingMode: .selectOne, target: nil, action: nil)

    init() {
        do { browser = BrowserViewController(renderer: try ImageRenderer()) } catch {
            NSAlert(error: error).runModal()
            exit(1)
        }
        inspectorItem = NSSplitViewItem(viewController: inspector)
        inspectorItem.minimumThickness = 220
        inspectorItem.maximumThickness = 420
        inspectorItem.canCollapse = true
        panes.addSplitViewItem(inspectorItem)
        panes.addSplitViewItem(NSSplitViewItem(viewController: browser))

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.contentViewController = panes
        window.setContentSize(NSSize(width: 1280, height: 800))
        window.minSize = NSSize(width: 760, height: 480)
        window.appearance = NSAppearance(named: .darkAqua)
        window.title = "ApertureXXI"
        window.subtitle = "Créez ou ouvrez une photothèque depuis le menu Fichier."
        window.collectionBehavior = .fullScreenPrimary
        window.center()
        super.init(window: window)
        window.setFrameAutosaveName("main")

        modes.target = self
        modes.action = #selector(changeMode(_:))
        modes.selectedSegment = browser.mode.rawValue
        let toolbar = NSToolbar(identifier: "main")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar

        inspector.onSelect = { [weak self] in self?.list($0) }
        browser.onSelect = { [weak self] in self?.inspector.show($0) }
        importer.onStatus = { [weak self] in self?.window?.subtitle = $0 }
        importer.onFinish = { [weak self] in self?.reload(selecting: $0?.id) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: Opening

    func open(_ url: URL) {
        openTask?.cancel()
        window?.subtitle = "Ouverture de « \(url.lastPathComponent) »…"
        let folders = searchFolders(for: url)
        openTask = Task {
            do {
                let isAperture = FileManager.default.fileExists(
                    atPath: url.appendingPathComponent("Database/DataModelVersion.plist").path)
                if isAperture, !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Aperture").isEmpty {
                    throw OpenError.apertureRunning
                }
                let source = try await Task.detached { () -> any PhotoSource in
                    guard isAperture else { return CatalogSource(library: try PhotoLibrary.open(at: url)) }
                    var source = ApertureSource(library: try ApertureLibrary(contentsOf: url))
                    source.searchFolders = folders
                    return source
                }.value
                if !Task.isCancelled { show(source) }
            } catch {
                window?.subtitle = "Échec de l'ouverture."
                NSAlert(error: error).runModal()
            }
        }
    }

    private enum OpenError: LocalizedError {
        case apertureRunning
        var errorDescription: String? { "Aperture est ouvert. Quittez-le avant d'ouvrir une de ses bibliothèques." }
    }

    func show(_ source: any PhotoSource) {
        importer.cancel()
        self.source = source
        node = nil
        needsFocus = true
        window?.title = source.url.deletingPathExtension().lastPathComponent
        reload(selecting: nil)
    }

    private func reload(selecting id: String?) {
        guard let source else { return }
        do { inspector.show(try source.tree(), selecting: id ?? node?.id) } catch { NSAlert(error: error).runModal() }
    }

    private func list(_ node: SourceNode) {
        guard let source else { return }
        self.node = node
        listTask?.cancel()
        listTask = Task {
            do {
                let photos = try await Task.detached { try source.photos(in: node) }.value
                guard !Task.isCancelled else { return }
                browser.show(photos, from: source)
                if needsFocus { browser.focus() } // arrows act on the pictures at once
                needsFocus = false
                if !importer.isRunning {
                    window?.subtitle = node.kind == .smartAlbum
                        ? "Les albums intelligents d'Aperture ne sont pas encore pris en charge."
                        : "\(node.title) : \(photos.count) image(s)"
                }
            } catch { NSAlert(error: error).runModal() }
        }
    }

    // MARK: Commands

    @objc func importFolder(_ sender: Any?) {
        guard let library = (source as? CatalogSource)?.library, let folder = chooseFolder("Analyser") else { return }
        importer.start(folder, into: library)
    }

    @objc func cancelImport(_ sender: Any?) { importer.cancel() }

    @objc func addSearchFolder(_ sender: Any?) {
        guard var aperture = source as? ApertureSource, let folder = chooseFolder("Rechercher ici") else { return }
        aperture.searchFolders.append(folder)
        UserDefaults.standard.set(aperture.searchFolders.map(\.path), forKey: "search:" + aperture.url.path)
        show(aperture)
    }

    private func searchFolders(for url: URL) -> [URL] {
        (UserDefaults.standard.stringArray(forKey: "search:" + url.path) ?? []).map { URL(fileURLWithPath: $0) }
    }

    private func chooseFolder(_ prompt: String) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = prompt
        return panel.runModal() == .OK ? panel.url : nil
    }

    @objc private func changeMode(_ sender: Any?) { setMode(.init(rawValue: modes.selectedSegment) ?? .split) }
    @objc func cycleMode(_ sender: Any?) { setMode(.init(rawValue: (browser.mode.rawValue + 1) % 3) ?? .grid) }

    private func setMode(_ mode: BrowserViewController.Mode) {
        browser.setMode(mode)
        modes.selectedSegment = mode.rawValue
    }

    @objc func toggleZoom(_ sender: Any?) {
        browser.toggleZoom()
        modes.selectedSegment = browser.mode.rawValue
    }

    @objc func toggleInspector(_ sender: Any?) { inspectorItem.animator().isCollapsed.toggle() }
    @objc func toggleStripPosition(_ sender: Any?) { browser.toggleStripPosition() }
    @objc private func changeThumbnailSize(_ sender: NSSlider) { browser.thumbnailSize = CGFloat(sender.doubleValue) }

    func validateMenuItem(_ item: NSMenuItem) -> Bool { isEnabled(item.action) }
    func validateToolbarItem(_ item: NSToolbarItem) -> Bool { isEnabled(item.action) }

    private func isEnabled(_ action: Selector?) -> Bool {
        switch action {
        case #selector(importFolder(_:)): source is CatalogSource && !importer.isRunning
        case #selector(cancelImport(_:)): importer.isRunning
        case #selector(addSearchFolder(_:)): source is ApertureSource
        default: true
        }
    }

    // MARK: Toolbar

    private enum Tool: String, CaseIterable {
        case inspector, importFolder, cancel, modes, strip, zoom, size
        var id: NSToolbarItem.Identifier { .init(rawValue) }
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Tool.inspector.id, Tool.importFolder.id, Tool.cancel.id, .flexibleSpace, Tool.modes.id, Tool.strip.id, Tool.zoom.id, Tool.size.id]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let tool = Tool(rawValue: identifier.rawValue) else { return nil }
        let item = NSToolbarItem(itemIdentifier: identifier)
        func button(_ label: String, _ symbol: String, _ action: Selector) {
            item.label = label
            item.toolTip = label
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
            item.isBordered = true
            item.target = self
            item.action = action
        }
        switch tool {
        case .inspector: button("Inspecteur (I)", "sidebar.left", #selector(toggleInspector(_:)))
        case .importFolder: button("Importer un dossier (⌘I)", "square.and.arrow.down", #selector(importFolder(_:)))
        case .cancel: button("Interrompre l'import", "xmark.circle", #selector(cancelImport(_:)))
        case .strip: button("Vignettes à gauche ou en bas (⇧W)", "rectangle.leadinghalf.inset.filled", #selector(toggleStripPosition(_:)))
        case .zoom: button("Zoom à 100 % (Z)", "plus.magnifyingglass", #selector(toggleZoom(_:)))
        case .modes:
            item.label = "Affichage"
            item.toolTip = "Grille, image et vignettes, ou image seule (V)"
            item.view = modes
        case .size:
            let slider = NSSlider(value: 170, minValue: 90, maxValue: 400, target: self, action: #selector(changeThumbnailSize(_:)))
            slider.widthAnchor.constraint(equalToConstant: 110).isActive = true
            item.label = "Taille des vignettes"
            item.toolTip = "Taille des vignettes de la grille"
            item.view = slider
        }
        return item
    }
}
