import AppKit
import ApertureReader
import Browse
import Catalog
import Rendering

@MainActor
final class MainWindowController: NSWindowController, NSToolbarDelegate, NSMenuItemValidation, NSToolbarItemValidation {
    private var source: (any PhotoSource)?
    private var openTask: Task<Void, Never>?
    private var listTask: Task<Void, Never>?
    private var node: SourceNode?
    private var needsFocus = false
    /// All the photos of the selected project or album, before filtering.
    private var photos: [Photo] = []
    private let filterBar = FilterBar()
    /// Separate from the undo of text fields, with exactly one step per change.
    private let changes: UndoManager = {
        let manager = UndoManager()
        manager.groupsByEvent = false
        return manager
    }()
    private var keyMonitor: Any?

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
        inspectorItem.holdingPriority = .defaultLow + 10 // keeps its width when the rest changes
        panes.addSplitViewItem(inspectorItem)
        let content = NSViewController()
        content.view = NSStackView(views: [filterBar, browser.view])
        content.addChild(browser)
        filterBar.isHidden = true
        if let stack = content.view as? NSStackView {
            stack.orientation = .vertical
            stack.spacing = 0
            stack.alignment = .leading
            for view in [filterBar, browser.view] { view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        }
        panes.addSplitViewItem(NSSplitViewItem(viewController: content))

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
        inspector.onKeywords = { [weak self] added, removed in
            self?.change("Mots-clés") { photo in
                photo.keywords = photo.keywords.filter { !removed.contains($0) && !added.contains($0) } + added
            }
        }
        browser.onSelect = { [weak self] in self?.inspector.show($0) }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window, handleRatingKey(event) else { return event }
            return nil
        }
        filterBar.onChange = { [weak self] in self?.applyFilter() }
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
        changes.removeAllActions()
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
                self.photos = photos
                filterBar.clear()
                filterBar.offer(FilterChoices(photos))
                browser.show(filterBar.filter.apply(to: photos), from: source, reset: true)
                showCount()
                if needsFocus { browser.focus() } // arrows act on the pictures at once
                needsFocus = false
            } catch { NSAlert(error: error).runModal() }
        }
    }

    /// Shows the photos matching the filter. Keeps the current one, or goes to the nearest.
    private func applyFilter(selecting id: String? = nil) {
        guard let source else { return }
        let visible = filterBar.filter.apply(to: photos)
        if visible.map(\.id) != browser.shownIds {
            browser.show(visible, from: source, selecting: id ?? browser.selection.first?.id, or: browser.selectionStart ?? 0)
        }
        showCount()
    }

    private func showCount() {
        guard let node, !importer.isRunning else { return }
        let shown = browser.shownIds.count
        window?.subtitle = node.kind == .smartAlbum
            ? "Les albums intelligents d'Aperture ne sont pas encore pris en charge."
            : "\(node.title) : " + (filterBar.filter.isActive ? "\(shown) sur \(photos.count) image(s)" : "\(shown) image(s)")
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

    // MARK: Ratings, flags and keywords

    /// Changes the selected photos and saves them, with undo.
    private func change(_ name: String, _ body: (inout Photo) -> Void) {
        let old = browser.selection
        let new = old.map { photo in
            var photo = photo
            body(&photo)
            return photo
        }
        let pairs = zip(old, new).filter { $0 != $1 }
        if !pairs.isEmpty { save(pairs.map(\.1), replacing: pairs.map(\.0), name: name) }
    }

    private func save(_ new: [Photo], replacing old: [Photo], name: String) {
        guard let source else { return }
        do { try source.save(new) } catch {
            browser.update(old) // show what is really saved
            NSAlert(error: error).runModal()
            return
        }
        changes.beginUndoGrouping()
        changes.registerUndo(withTarget: self) { target in
            MainActor.assumeIsolated { target.save(old, replacing: new, name: name) }
        }
        changes.setActionName(name)
        changes.endUndoGrouping()
        let byId = Dictionary(uniqueKeysWithValues: new.map { ($0.id, $0) })
        photos = photos.map { byId[$0.id] ?? $0 }
        filterBar.offer(FilterChoices(photos))
        browser.update(new)
        // Photos that no longer match leave, and an undo brings them back.
        let hidden = Set(new.map(\.id)).subtracting(browser.shownIds)
        applyFilter(selecting: new.first { hidden.contains($0.id) }?.id)
    }

    private var activeUndoManager: UndoManager? {
        window?.firstResponder is NSText ? window?.firstResponder?.undoManager : changes
    }

    @objc func undoChange(_ sender: Any?) { activeUndoManager?.undo() }
    @objc func redoChange(_ sender: Any?) { activeUndoManager?.redo() }

    @objc func setRating(_ sender: NSMenuItem) { rate(sender.tag) }
    private func rate(_ rating: Int) { change("Note") { $0.rating = rating } }

    @objc func changeRating(_ sender: NSMenuItem) { changeRating(by: sender.tag) }
    private func changeRating(by step: Int) { change("Note") { $0.rating = min(5, max(-1, $0.rating + step)) } }

    /// Flags all the selected photos, or removes the flag when they all have it.
    @objc func toggleFlag(_ sender: Any?) {
        let flag = !browser.selection.allSatisfy(\.isFlagged)
        change("Drapeau") { $0.isFlagged = flag }
    }

    @objc func setLabel(_ sender: NSMenuItem) { label(sender.tag) }
    private func label(_ number: Int) { change("Étiquette") { $0.colorLabel = ColorLabel(rawValue: number) } }

    @objc func toggleRejected(_ sender: Any?) {
        filterBar.filter.includesRejected.toggle()
        applyFilter()
    }

    /// Shows the filter bar and goes to its search field. Hiding it clears the criteria.
    @objc func showFilter(_ sender: Any?) {
        filterBar.isHidden = false
        window?.makeFirstResponder(filterBar.search)
    }

    @objc func hideFilter(_ sender: Any?) {
        filterBar.isHidden = true
        filterBar.clear()
        applyFilter()
        browser.focus()
    }

    /// Digits work without Shift on AZERTY keyboards too, by the position of the keys.
    private func handleRatingKey(_ event: NSEvent) -> Bool {
        guard source != nil, !(window?.firstResponder is NSText) else { return false }
        let positions: [UInt16: Int] = [29: 0, 18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 25: 9]
        let typed = event.characters ?? ""
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if modifiers == .command, let digit = Int(typed) ?? positions[event.keyCode], (0...7).contains(digit) {
            label(digit)
            return true
        }
        guard modifiers.isSubset(of: .shift) else { return false }
        switch typed {
        case "/": toggleFlag(nil)
        case "=": changeRating(by: 1)
        case "-": changeRating(by: -1)
        default:
            let digit = Int(typed) ?? (modifiers.contains(.shift) ? nil : positions[event.keyCode])
            switch digit {
            case let digit? where (0...5).contains(digit): rate(digit)
            case 9: rate(-1)
            default: return false
            }
        }
        return true
    }

    // MARK: Display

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

    #if DEBUG
    func showMetadata() { inspector.showTab(1) }

    func debugFilter(text: String, label: ColorLabel) {
        filterBar.filter.text = text
        filterBar.filter.label = .color(label)
        filterBar.refresh()
        applyFilter()
    }
    #endif

    @objc func toggleInspector(_ sender: Any?) { inspectorItem.animator().isCollapsed.toggle() }
    @objc func toggleStripPosition(_ sender: Any?) { browser.toggleStripPosition() }
    @objc private func changeThumbnailSize(_ sender: NSSlider) { browser.thumbnailSize = CGFloat(sender.doubleValue) }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleRejected(_:)) { item.state = filterBar.filter.includesRejected ? .on : .off }
        if item.action == #selector(undoChange(_:)) { item.title = activeUndoManager?.undoMenuItemTitle ?? item.title }
        if item.action == #selector(redoChange(_:)) { item.title = activeUndoManager?.redoMenuItemTitle ?? item.title }
        return isEnabled(item.action)
    }
    func validateToolbarItem(_ item: NSToolbarItem) -> Bool { isEnabled(item.action) }

    private func isEnabled(_ action: Selector?) -> Bool {
        switch action {
        case #selector(importFolder(_:)): source is CatalogSource && !importer.isRunning
        case #selector(cancelImport(_:)): importer.isRunning
        case #selector(showFilter(_:)): source != nil
        case #selector(hideFilter(_:)): !filterBar.isHidden
        case #selector(addSearchFolder(_:)): source is ApertureSource
        case #selector(undoChange(_:)): activeUndoManager?.canUndo == true
        case #selector(redoChange(_:)): activeUndoManager?.canRedo == true
        case #selector(setRating(_:)), #selector(changeRating(_:)), #selector(toggleFlag(_:)), #selector(setLabel(_:)): !browser.selection.isEmpty
        default: true
        }
    }

    // MARK: Toolbar

    private enum Tool: String, CaseIterable {
        case inspector, importFolder, cancel, filter, modes, strip, zoom, size
        var id: NSToolbarItem.Identifier { .init(rawValue) }
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Tool.inspector.id, Tool.importFolder.id, Tool.cancel.id, .flexibleSpace, Tool.filter.id, Tool.modes.id, Tool.strip.id, Tool.zoom.id, Tool.size.id]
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
        case .filter: button("Rechercher et filtrer (⌘F)", "magnifyingglass", #selector(showFilter(_:)))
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
