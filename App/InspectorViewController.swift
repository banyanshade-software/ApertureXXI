import AppKit

/// Left panel: library tree or metadata, as in Aperture. Adjustments will come as a third tab.
final class InspectorViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    var onSelect: (SourceNode) -> Void = { _ in }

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
        metadata.translatesAutoresizingMaskIntoConstraints = false
        metadataPane.addSubview(metadata)
        metadataPane.isHidden = true
        NSLayoutConstraint.activate([
            metadata.topAnchor.constraint(equalTo: metadataPane.topAnchor, constant: 8),
            metadata.leadingAnchor.constraint(equalTo: metadataPane.leadingAnchor, constant: 12),
            metadata.trailingAnchor.constraint(equalTo: metadataPane.trailingAnchor, constant: -12),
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

    func show(_ photo: Photo?) {
        guard let photo else {
            metadata.stringValue = "Aucune image sélectionnée."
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
        add("Fichier", (photo.fileName as NSString).lastPathComponent + (photo.isReferenced ? " (référencé)" : ""))
        add("Prise de vue", photo.captureDate)
        add("Appareil", photo.camera)
        add("Note", photo.rating < 0 ? "Rejetée" : photo.rating == 0 ? "Aucune" : String(repeating: "★", count: photo.rating))
        add("Drapeau", photo.isFlagged ? "Oui" : nil)
        add("Mots-clés", photo.keywords.joined(separator: ", "))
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
