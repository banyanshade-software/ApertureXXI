import AppKit
import Browse
import Rendering

/// Thumbnails and viewer, together or alone.
final class BrowserViewController: NSViewController, NSCollectionViewDataSource, NSCollectionViewDelegateFlowLayout {
    enum Mode: Int { case grid, split, viewer }

    var onSelect: ([Photo]) -> Void = { _ in }
    private(set) var mode = Mode.split
    private(set) var stripAtLeft = UserDefaults.standard.bool(forKey: "stripAtLeft")
    var thumbnailSize: CGFloat = 170 { didSet { updateLayout() } }

    private var source: (any PhotoSource)?
    private var photos: [Photo] = []
    private var current: Int?
    private var needsDividerPosition = false
    /// Photo in the viewer, not to load it again when only the list around it changes.
    private var displayedId: String?

    private let renderer: ImageRenderer
    private let thumbnails = ThumbnailLoader()
    private var displayTask: Task<Void, Never>?
    private var fullSizeTask: Task<Void, Never>?
    /// Renderings at screen definition of the last pictures and the next ones.
    private var recent: [(id: String, image: RenderedImage)] = []

    private let split = NSSplitView()
    private let viewerPane = NSView()
    private let viewer: ViewerView
    private let notice = NSTextField(labelWithString: "")
    private let scroll = NSScrollView()
    private let grid = GridView()
    private let layout = NSCollectionViewFlowLayout()

    init(renderer: ImageRenderer) {
        self.renderer = renderer
        viewer = ViewerView(device: renderer.device)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func loadView() {
        grid.collectionViewLayout = layout
        grid.register(ThumbnailItem.self, forItemWithIdentifier: ThumbnailItem.identifier)
        grid.dataSource = self
        grid.delegate = self
        grid.isSelectable = true
        grid.allowsMultipleSelection = true
        grid.backgroundColors = [NSColor(white: 0.13, alpha: 1)]
        scroll.documentView = grid
        NSLayoutConstraint.activate([
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 110),
            scroll.widthAnchor.constraint(greaterThanOrEqualToConstant: 110),
            viewerPane.heightAnchor.constraint(greaterThanOrEqualToConstant: 150),
            viewerPane.widthAnchor.constraint(greaterThanOrEqualToConstant: 150),
        ])

        notice.font = .systemFont(ofSize: 11)
        notice.textColor = .white
        notice.drawsBackground = true
        notice.backgroundColor = NSColor(white: 0, alpha: 0.6)
        for subview in [viewer, notice] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            viewerPane.addSubview(subview)
        }
        NSLayoutConstraint.activate([
            viewer.topAnchor.constraint(equalTo: viewerPane.topAnchor),
            viewer.bottomAnchor.constraint(equalTo: viewerPane.bottomAnchor),
            viewer.leadingAnchor.constraint(equalTo: viewerPane.leadingAnchor),
            viewer.trailingAnchor.constraint(equalTo: viewerPane.trailingAnchor),
            notice.leadingAnchor.constraint(equalTo: viewerPane.leadingAnchor, constant: 10),
            notice.bottomAnchor.constraint(equalTo: viewerPane.bottomAnchor, constant: -10),
        ])
        grid.onArrow = { [weak self] offset in
            guard let self, isStrip else { return false }
            step(offset)
            return true
        }
        viewer.onStep = { [weak self] in self?.step($0) }
        viewer.onNeedsFullSize = { [weak self] in self?.loadFullSize() }

        split.dividerStyle = .thin
        view = split
        arrange()
    }

    // MARK: Layout

    func setMode(_ mode: Mode) {
        self.mode = mode
        arrange()
    }

    func toggleStripPosition() {
        stripAtLeft.toggle()
        UserDefaults.standard.set(stripAtLeft, forKey: "stripAtLeft")
        arrange()
    }

    private func arrange() {
        for pane in [viewerPane, scroll] { pane.removeFromSuperview() }
        split.isVertical = stripAtLeft
        let panes: [NSView] = switch mode {
        case .grid: [scroll]
        case .viewer: [viewerPane]
        case .split: stripAtLeft ? [scroll, viewerPane] : [viewerPane, scroll]
        }
        panes.forEach(split.addArrangedSubview)
        if mode == .split {
            // The viewer takes the space when the window grows.
            split.setHoldingPriority(.defaultLow + 1, forSubviewAt: stripAtLeft ? 0 : 1)
            split.setHoldingPriority(.defaultLow, forSubviewAt: stripAtLeft ? 1 : 0)
            needsDividerPosition = true
            placeDivider()
        }
        updateLayout()
        focus()
        if mode != .grid { display() }
        view.layoutSubtreeIfNeeded()
        scrollToCurrent()
    }

    /// The view has no size yet when the window is being built: tried again after layout.
    private func placeDivider() {
        guard needsDividerPosition, split.bounds.height > 300, split.bounds.width > 300 else { return }
        needsDividerPosition = false
        split.setPosition(stripAtLeft ? 190 : split.bounds.height - 180, ofDividerAt: 0)
    }

    private var isStrip: Bool { mode == .split }

    private func updateLayout() {
        let horizontal = isStrip && !stripAtLeft
        layout.scrollDirection = horizontal ? .horizontal : .vertical
        layout.minimumInteritemSpacing = 6
        layout.minimumLineSpacing = 6
        layout.sectionInset = NSEdgeInsets(top: 6, left: 6, bottom: 6, right: 6)
        scroll.hasVerticalScroller = !horizontal
        scroll.hasHorizontalScroller = horizontal
        layout.invalidateLayout()
    }

    func collectionView(_ collectionView: NSCollectionView, layout: NSCollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> NSSize {
        guard isStrip else { return NSSize(width: thumbnailSize, height: thumbnailSize * 0.8 + 30) }
        if stripAtLeft {
            let width = max(60, min(scroll.contentSize.width, grid.bounds.width) - 14)
            return NSSize(width: width, height: width * 0.7 + 30)
        }
        let height = max(60, scroll.contentSize.height - 14)
        return NSSize(width: max(60, (height - 30) * 1.45), height: height)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        placeDivider()
        if isStrip { layout.invalidateLayout() }
    }

    func focus() { view.window?.makeFirstResponder(mode == .viewer ? viewer : grid) }

    // MARK: Content

    var selection: [Photo] {
        let indexes = grid.selectionIndexPaths.map(\.item).sorted().filter(photos.indices.contains)
        return indexes.isEmpty ? current.map { [photos[$0]] } ?? [] : indexes.map { photos[$0] }
    }

    /// Position of the first selected photo, to select its neighbor once it is gone.
    var selectionStart: Int? { grid.selectionIndexPaths.map(\.item).min() ?? current }

    /// Shows new ratings, flags and keywords without reloading the pictures.
    func update(_ changed: [Photo]) {
        let byId = Dictionary(uniqueKeysWithValues: changed.map { ($0.id, $0) })
        for index in photos.indices {
            guard let photo = byId[photos[index].id] else { continue }
            photos[index] = photo
            (grid.item(at: index) as? ThumbnailItem)?.updateBadges(photo)
        }
        onSelect(selection)
    }

    /// Selects the photo `id` when it is there, otherwise the one at `index` or the nearest.
    /// `reset` forgets the pictures in memory, for instance when files may have moved.
    func show(_ photos: [Photo], from source: any PhotoSource, selecting id: String? = nil, or index: Int = 0,
              reset: Bool = false) {
        self.source = source
        self.photos = photos
        if reset {
            recent.removeAll()
            displayedId = nil
        }
        grid.reloadData()
        let found = id.flatMap { id in photos.firstIndex { $0.id == id } }
        select(photos.isEmpty ? nil : found ?? min(max(0, index), photos.count - 1))
    }

    var shownIds: [String] { photos.map(\.id) }

    func numberOfSections(in collectionView: NSCollectionView) -> Int { 1 }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int { photos.count }

    func collectionView(_ collectionView: NSCollectionView,
                        itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: ThumbnailItem.identifier, for: indexPath)
        if let item = item as? ThumbnailItem, let source {
            item.show(photos[indexPath.item], from: source, loader: thumbnails)
        }
        return item
    }

    // MARK: Selection

    func collectionView(_ collectionView: NSCollectionView, didSelectItemsAt indexPaths: Set<IndexPath>) {
        if let index = indexPaths.map(\.item).max() { makeCurrent(index) }
    }

    func collectionView(_ collectionView: NSCollectionView, didDeselectItemsAt indexPaths: Set<IndexPath>) {
        let left = grid.selectionIndexPaths.map(\.item)
        if let current, !left.contains(current) { makeCurrent(left.min()) }
    }

    private func select(_ index: Int?) {
        grid.selectionIndexPaths = index.map { [IndexPath(item: $0, section: 0)] } ?? []
        makeCurrent(index)
        scrollToCurrent()
    }

    private func scrollToCurrent() {
        guard let current, mode != .viewer else { return }
        grid.scrollToItems(at: [IndexPath(item: current, section: 0)],
                           scrollPosition: isStrip && !stripAtLeft ? .centeredHorizontally : .centeredVertically)
    }

    func step(_ offset: Int) {
        guard let current, photos.indices.contains(current + offset) else { return }
        select(current + offset)
    }

    private func makeCurrent(_ index: Int?) {
        current = index
        onSelect(selection)
        display()
    }

    // MARK: Viewer

    func toggleZoom() {
        if mode == .grid { setMode(.split) }
        viewer.toggleZoom()
    }

    private func setNotice(_ text: String) {
        notice.stringValue = text
        notice.isHidden = text.isEmpty
    }

    private var screenPixels: CGFloat {
        guard let screen = view.window?.screen else { return 2560 }
        return max(screen.frame.width, screen.frame.height) * screen.backingScaleFactor
    }

    private func display() {
        let id = current.map { photos[$0].id }
        if mode != .grid, id != nil, id == displayedId { return }
        displayedId = mode == .grid ? nil : id
        displayTask?.cancel()
        fullSizeTask?.cancel()
        fullSizeTask = nil
        guard mode != .grid else { return }
        guard let current, let source else {
            viewer.show(placeholder: nil)
            setNotice("")
            return
        }
        let photo = photos[current]
        viewer.show(placeholder: thumbnails.cached(photo.id))
        displayTask = Task {
            let choice = await Task.detached { source.display(photo) }.value
            guard !Task.isCancelled else { return }
            setNotice(choice.notice)
            do {
                if let image = try await rendering(of: photo, from: source) {
                    viewer.show(image, enlarge: choice.isSmall)
                }
                // Prepare the neighbors, the next one first.
                for index in [current + 1, current - 1] where photos.indices.contains(index) {
                    try Task.checkCancellation()
                    _ = try? await rendering(of: photos[index], from: source)
                }
            } catch is CancellationError {
            } catch { setNotice(" \(error.localizedDescription) ") }
        }
    }

    private func rendering(of photo: Photo, from source: any PhotoSource) async throws -> RenderedImage? {
        if let found = recent.first(where: { $0.id == photo.id }) { return found.image }
        guard let url = await Task.detached(operation: { source.display(photo).url }).value else { return nil }
        let image = try await renderer.render(url, maxPixels: screenPixels)
        try Task.checkCancellation()
        recent.append((photo.id, image))
        if recent.count > 4 { recent.removeFirst() }
        return image
    }

    private func loadFullSize() {
        guard fullSizeTask == nil, let current, let source else { return }
        let photo = photos[current]
        fullSizeTask = Task {
            guard let url = await Task.detached(operation: { source.display(photo).url }).value,
                  let image = try? await renderer.render(url), !Task.isCancelled else { return }
            viewer.show(image, enlarge: false)
        }
    }
}

/// Lets single-letter shortcuts through: NSCollectionView would swallow them.
private final class GridView: NSCollectionView {
    /// In a strip, any arrow goes to the previous or next photo. Returns false to keep the usual behavior.
    var onArrow: (Int) -> Bool = { _ in false }

    override func keyDown(with event: NSEvent) {
        if event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty {
            switch event.specialKey {
            case .leftArrow, .upArrow: if onArrow(-1) { return }
            case .rightArrow, .downArrow: if onArrow(1) { return }
            default: break
            }
        }
        if NSApp.mainMenu?.performKeyEquivalent(with: event) == true { return }
        super.keyDown(with: event)
    }
}

private extension DisplayImage {
    var isSmall: Bool {
        switch self {
        case .apertureRendering(_, let isSmall): isSmall
        case .original, .missingOriginal: false
        }
    }

    var notice: String {
        switch self {
        case .original: ""
        case .apertureRendering(_, isSmall: false): " Rendu Aperture "
        case .apertureRendering(_, isSmall: true): " Rendu Aperture, vignette seulement (1024 px) "
        case .missingOriginal(preview: .some): " Original introuvable, aperçu Aperture "
        case .missingOriginal(preview: nil): " Original introuvable "
        }
    }
}
