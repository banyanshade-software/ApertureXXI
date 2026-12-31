import AppKit
import Browse

/// Search field and criteria, above the pictures.
final class FilterBar: NSVisualEffectView, NSSearchFieldDelegate {
    var filter = PhotoFilter()
    var onChange: () -> Void = {}
    let search = NSSearchField()

    /// A pop-up menu whose items each set a criterion.
    private final class Menu: NSPopUpButton {
        var changes: [(title: String, isOn: (PhotoFilter) -> Bool, set: (inout PhotoFilter) -> Void)] = []
    }

    private let rating = Menu(), flag = Menu(), label = Menu(), keyword = Menu(), period = Menu(), camera = Menu(), lens = Menu()
    private var menus: [Menu] { [rating, flag, label, keyword, period, camera, lens] }
    private var choices = FilterChoices([])

    init() {
        super.init(frame: .zero)
        material = .headerView
        search.placeholderString = "Nom, mot-clé, appareil…"
        search.delegate = self
        search.widthAnchor.constraint(greaterThanOrEqualToConstant: 130).isActive = true
        let clear = NSButton(title: "Effacer", target: self, action: #selector(clearAll(_:)))
        clear.controlSize = .small
        let stack = NSStackView(views: [search] + menus + [clear])
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor), stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor), stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
        for menu in menus {
            menu.controlSize = .small
            menu.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            menu.target = self
            menu.action = #selector(choose(_:))
            menu.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            menu.widthAnchor.constraint(lessThanOrEqualToConstant: 170).isActive = true
        }
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func offer(_ choices: FilterChoices) {
        guard choices != self.choices else { return }
        self.choices = choices
        refresh()
    }

    /// Removes the criteria. Showing rejected photos is a separate setting.
    func clear() {
        let includesRejected = filter.includesRejected
        filter = PhotoFilter()
        filter.includesRejected = includesRejected
        refresh()
    }

    /// Rebuilds the menus from the filter and the available values.
    func refresh() {
        if search.stringValue != filter.text { search.stringValue = filter.text }
        var ratings: [Choice] = [
            ("Sans note", { $0.rating == .unrated }, { $0.rating = .unrated }),
            ("Rejetées", { $0.rating == .rejected }, { $0.rating = .rejected }),
        ]
        for stars in 1...5 {
            let title = String(repeating: "★", count: stars) + (stars < 5 ? " et plus" : "")
            ratings.append((title, { $0.rating == .atLeast(stars) }, { $0.rating = .atLeast(stars) }))
        }
        fill(rating, "Note", ratings) { $0.rating = nil }

        let flags: [Choice] = [
            ("Avec drapeau", { $0.isFlagged == true }, { $0.isFlagged = true }),
            ("Sans drapeau", { $0.isFlagged == false }, { $0.isFlagged = false }),
        ]
        fill(flag, "Drapeau", flags) { $0.isFlagged = nil }

        var labels: [Choice] = [("Sans étiquette", { $0.label == .unlabeled }, { $0.label = .unlabeled })]
        for color in ColorLabel.allCases {
            labels.append((color.name, { $0.label == .color(color) }, { $0.label = .color(color) }))
        }
        fill(label, "Étiquette", labels) { $0.label = nil }

        fill(keyword, "Mot-clé", values(choices.keywords, \.keyword)) { $0.keyword = nil }
        fill(period, "Date", values(choices.periods, \.period, title: Self.title(ofPeriod:))) { $0.period = nil }
        fill(camera, "Appareil", values(choices.cameras, \.camera)) { $0.camera = nil }
        fill(lens, "Objectif", values(choices.lenses, \.lens)) { $0.lens = nil }
    }

    private typealias Choice = (title: String, isOn: (PhotoFilter) -> Bool, set: (inout PhotoFilter) -> Void)

    private func values(_ values: [String], _ path: WritableKeyPath<PhotoFilter, String?>,
                        title: (String) -> String = { $0 }) -> [Choice] {
        // Keep a chosen value that no photo has any more, or the menu would lie.
        let missing = filter[keyPath: path].flatMap { values.contains($0) ? nil : $0 }
        return (values + (missing.map { [$0] } ?? [])).map { value in
            (title(value), { $0[keyPath: path] == value }, { $0[keyPath: path] = value })
        }
    }

    private func fill(_ menu: Menu, _ name: String, _ choices: [Choice], none: @escaping (inout PhotoFilter) -> Void) {
        menu.changes = [(name, { _ in false }, none)] + choices
        menu.removeAllItems()
        // Not addItems(withTitles:), which drops duplicate titles.
        for choice in menu.changes {
            menu.menu?.addItem(NSMenuItem(title: choice.title, action: nil, keyEquivalent: ""))
        }
        menu.selectItem(at: choices.firstIndex { $0.isOn(filter) }.map { $0 + 1 } ?? 0)
        menu.isEnabled = !choices.isEmpty
        menu.toolTip = name
    }

    private static func title(ofPeriod period: String) -> String {
        let parts = period.split(separator: "-")
        guard parts.count == 2, let month = Int(parts[1]), (1...12).contains(month) else { return period }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        return "    \(formatter.standaloneMonthSymbols[month - 1]) \(parts[0])"
    }

    @objc private func choose(_ sender: NSPopUpButton) {
        guard let menu = sender as? Menu, menu.changes.indices.contains(menu.indexOfSelectedItem) else { return }
        menu.changes[menu.indexOfSelectedItem].set(&filter)
        onChange()
    }

    @objc private func clearAll(_ sender: Any?) {
        clear()
        onChange()
    }

    func controlTextDidChange(_ notification: Notification) {
        filter.text = search.stringValue
        onChange()
    }
}
