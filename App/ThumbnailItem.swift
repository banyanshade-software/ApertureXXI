import AppKit
import Browse
import Rendering

final class ThumbnailItem: NSCollectionViewItem {
    static let identifier = NSUserInterfaceItemIdentifier("thumbnail")
    static let pixels = 512

    private let picture = NSView()
    private let caption = NSTextField(labelWithString: "")
    private let badges = NSTextField(labelWithString: "")
    private var task: Task<Void, Never>?

    override func loadView() {
        view = NSView()
        view.wantsLayer = true
        view.layer?.cornerRadius = 4
        picture.wantsLayer = true
        picture.layer?.contentsGravity = .resizeAspect
        for label in [caption, badges] {
            label.font = .systemFont(ofSize: 10)
            label.alignment = .center
            label.lineBreakMode = .byTruncatingMiddle
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        caption.textColor = .secondaryLabelColor
        badges.textColor = .systemYellow
        for subview in [picture, caption, badges] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(subview)
            subview.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 6).isActive = true
            subview.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -6).isActive = true
        }
        NSLayoutConstraint.activate([
            picture.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            picture.bottomAnchor.constraint(equalTo: badges.topAnchor, constant: -2),
            badges.heightAnchor.constraint(equalToConstant: 13),
            badges.bottomAnchor.constraint(equalTo: caption.topAnchor),
            caption.heightAnchor.constraint(equalToConstant: 14),
            caption.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -4),
        ])
    }

    func show(_ photo: Photo, from source: any PhotoSource, loader: ThumbnailLoader) {
        caption.stringValue = photo.name
        updateBadges(photo)
        view.toolTip = photo.name
        set(loader.cached(photo.id))
        guard picture.layer?.contents == nil else { return }
        task = Task { [weak self] in
            let image = await loader.load(photo.id, maxPixels: Self.pixels) { source.thumbnail(photo) }
            if !Task.isCancelled { self?.set(image) }
        }
    }

    func updateBadges(_ photo: Photo) { badges.attributedStringValue = photo.badges }

    private func set(_ image: CGImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        picture.layer?.contents = image
        CATransaction.commit()
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        task?.cancel()
        set(nil)
    }

    override var isSelected: Bool { didSet { updateHighlight() } }
    override var highlightState: NSCollectionViewItem.HighlightState { didSet { updateHighlight() } }

    private func updateHighlight() {
        let active = isSelected || highlightState == .forSelection
        view.layer?.backgroundColor = active ? NSColor.selectedContentBackgroundColor.withAlphaComponent(0.6).cgColor : nil
    }
}

extension Photo {
    var badges: NSAttributedString {
        var parts: [String] = []
        if rating > 0 { parts.append(String(repeating: "★", count: rating)) }
        if rating < 0 { parts.append("✕") }
        if isFlagged { parts.append("⚑") }
        if isAdjusted { parts.append("◐") }
        if isReferenced { parts.append("↗") }
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        let text = NSMutableAttributedString(string: parts.joined(separator: " "), attributes: [.foregroundColor: NSColor.systemYellow])
        if let colorLabel {
            text.insert(NSAttributedString(string: "● ", attributes: [.foregroundColor: colorLabel.color]), at: 0)
        }
        text.addAttributes([.font: NSFont.systemFont(ofSize: 10), .paragraphStyle: center],
                           range: NSRange(location: 0, length: text.length))
        return text
    }
}

extension ColorLabel {
    var color: NSColor {
        switch self {
        case .red: .systemRed
        case .orange: .systemOrange
        case .yellow: .systemYellow
        case .green: .systemGreen
        case .blue: .systemBlue
        case .purple: .systemPurple
        case .gray: .systemGray
        }
    }
}
