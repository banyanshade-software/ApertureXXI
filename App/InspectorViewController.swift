import AppKit
import Browse

/// Left panel: library tree or metadata, as in Aperture. Adjustments will come as a third tab.
final class InspectorViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    var onSelect: (SourceNode) -> Void = { _ in }
    /// Keywords to add to, and to remove from, the selected photos.
    var onKeywords: (_ adding: [String], _ removing: [String]) -> Void = { _, _ in }

    /// NSOutlineView needs objects with a stable identity.
    private final class Item {
        let node: SourceNode
        let children: [Item]
        init(_ node: SourceNode) {
            self.node = node
            children = node.children.map(Item.init)
        }
    }

    private var items: [Item] = []
    private let tabs = NSSegmentedControl(labels: ["Bibliothèque", "Métadonnées"], trackingMode: .selectOne, target: nil, action: nil)
    private let outline = NSOutlineView()
    private let outlineScroll = NSScrollView()
    private let metadata = NSTextField(wrappingLabelWithString: "")
    private let metadataPane = NSView()
    private let keywordsTitle = NSTextField(labelWithString: "Mots-clés")
    private let keywords = NSTokenField()
    private var selection: [Photo] = []

    override func loadView() {
        view = NSView()
        tabs.selectedSegment = 0
        tabs.target = self
        tabs.action = #selector(changeTab(_:))
        tabs.segmentDistribution = .fillEqually

        let column = NSTableColumn(identifier: .init("title"))
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.headerView = nil
        outline.rowHeight = 24
        outline.dataSource = self
        outline.delegate = self
        outlineScroll.documentView = outline
        outlineScroll.hasVerticalScroller = true

        metadata.isSelectable = true
        keywordsTitle.font = .systemFont(ofSize: 10)
        keywordsTitle.textColor = .secondaryLabelColor
        keywords.target = self
        keywords.action = #selector(commitKeywords(_:))
        keywords.cell?.sendsActionOnEndEditing = true
        for subview in [keywordsTitle, keywords, metadata] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            metadataPane.addSubview(subview)
            subview.leadingAnchor.constraint(equalTo: metadataPane.leadingAnchor, constant: 12).isActive = true
            subview.trailingAnchor.constraint(equalTo: metadataPane.trailingAnchor, constant: -12).isActive = true
        }
        metadataPane.isHidden = true
        NSLayoutConstraint.activate([
            keywordsTitle.topAnchor.constraint(equalTo: metadataPane.topAnchor, constant: 8),
            keywords.topAnchor.constraint(equalTo: keywordsTitle.bottomAnchor, constant: 4),
            keywords.heightAnchor.constraint(equalToConstant: 72),
            metadata.topAnchor.constraint(equalTo: keywords.bottomAnchor, constant: 16),
        ])

        tabs.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tabs)
        NSLayoutConstraint.activate([
            tabs.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            tabs.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            tabs.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),
        ])
        for pane in [outlineScroll, metadataPane] {
            pane.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(pane)
            NSLayoutConstraint.activate([
                pane.topAnchor.constraint(equalTo: tabs.bottomAnchor, constant: 8),
                pane.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                pane.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                pane.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            ])
        }
    }

    private var commonKeywords: [String] {
        guard let first = selection.first else { return [] }
        return first.keywords.filter { keyword in selection.allSatisfy { $0.keywords.contains(keyword) } }
    }

    @objc private func commitKeywords(_ sender: Any?) {
        let old = commonKeywords
        var new: [String] = []
        for word in keywords.objectValue as? [String] ?? [] {
            let word = word.trimmingCharacters(in: .whitespacesAndNewlines)
            if !word.isEmpty, !new.contains(word) { new.append(word) }
        }
        let added = new.filter { !old.contains($0) }, removed = old.filter { !new.contains($0) }
        if !added.isEmpty || !removed.isEmpty { onKeywords(added, removed) }
    }

    func showTab(_ index: Int) {
        tabs.selectedSegment = index
        changeTab(nil)
    }

    @objc private func changeTab(_ sender: Any?) {
        outlineScroll.isHidden = tabs.selectedSegment != 0
        metadataPane.isHidden = tabs.selectedSegment != 1
    }

    /// Shows the tree and selects `id`, or the first node.
    func show(_ nodes: [SourceNode], selecting id: String? = nil) {
        items = nodes.map(Item.init)
        outline.reloadData()
        outline.expandItem(nil, expandChildren: true)
        let row = (0..<outline.numberOfRows).first { (outline.item(atRow: $0) as? Item)?.node.id == id } ?? 0
        outline.deselectAll(nil)
        if outline.numberOfRows > 0 { outline.selectRowIndexes([row], byExtendingSelection: false) }
    }

    func show(_ photos: [Photo]) {
        selection = photos
        keywords.isEnabled = !photos.isEmpty
        keywords.placeholderString = photos.count > 1 ? "Mots-clés communs" : "Ajouter…"
        keywords.objectValue = commonKeywords
        guard photos.count < 2, let photo = photos.first else {
            metadata.stringValue = photos.isEmpty ? "Aucune image sélectionnée." : "\(photos.count) images sélectionnées."
            return
        }
        let text = NSMutableAttributedString()
        func add(_ label: String, _ value: String?) {
            guard let value, !value.isEmpty else { return }
            text.append(NSAttributedString(string: label + "\n", attributes: [
                .font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.secondaryLabelColor]))
            text.append(NSAttributedString(string: value + "\n\n", attributes: [
                .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.labelColor]))
        }
        add("Version", photo.name)
        add("Fichier", photo.fileName + (photo.isReferenced ? " (référencé)" : ""))
        add("Prise de vue", photo.captureDate)
        add("Appareil", photo.camera)
        add("Objectif", photo.lens)
        add("Note", photo.rating < 0 ? "Rejetée" : photo.rating == 0 ? "Aucune" : String(repeating: "★", count: photo.rating))
        add("Drapeau", photo.isFlagged ? "Oui" : nil)
        add("Étiquette", photo.colorLabel?.name)
        add("Retouches", photo.isAdjusted ? "Faites dans Aperture" : nil)
        metadata.attributedStringValue = text
    }

    // MARK: Tree

    private func children(_ item: Any?) -> [Item] { (item as? Item)?.children ?? (item == nil ? items : []) }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { children(item).count }
    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any { children(item)[index] }
    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool { !children(item).isEmpty }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = (item as? Item)?.node else { return nil }
        let symbol = switch node.kind {
        case .all: "photo.on.rectangle"
        case .folder: "folder"
        case .project: "tray.full"
        case .album: "rectangle.stack"
        case .smartAlbum: "gearshape"
        }
        let cell = NSTableCellView()
        let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil) ?? NSImage())
        let label = NSTextField(labelWithString: node.title)
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let stack = NSStackView(views: [icon, label])
        stack.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(stack)
        cell.textField = label
        cell.imageView = icon
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -2),
            stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        if let item = outline.item(atRow: outline.selectedRow) as? Item { onSelect(item.node) }
    }
}
