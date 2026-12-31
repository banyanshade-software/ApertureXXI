import AppKit
import Catalog
import Ingest

/// Temporary window listing the projects, until the grid and viewer exist.
@MainActor
final class MainWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSMenuItemValidation {
    private var library: PhotoLibrary?
    private var rows: [(project: Project, versionCount: Int)] = []
    private var importTask: Task<Void, Never>?

    private let table = NSTableView()
    private let status = NSTextField(labelWithString: "Créez ou ouvrez une photothèque depuis le menu Fichier.")
    private let cancelButton = NSButton(title: "Annuler", target: nil, action: nil)

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "ApertureXXI"
        window.center()
        super.init(window: window)
        buildContent()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private func buildContent() {
        for (id, title, width) in [("name", "Projet", 420.0), ("count", "Images", 80.0)] {
            let column = NSTableColumn(identifier: .init(id))
            column.title = title
            column.width = width
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true

        cancelButton.target = self
        cancelButton.action = #selector(cancelImport(_:))
        cancelButton.isHidden = true
        status.lineBreakMode = .byTruncatingMiddle
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let content = window!.contentView!
        for view in [scroll, status, cancelButton] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: content.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -40),
            status.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            status.centerYAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            status.trailingAnchor.constraint(lessThanOrEqualTo: cancelButton.leadingAnchor, constant: -12),
            cancelButton.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            cancelButton.centerYAnchor.constraint(equalTo: status.centerYAnchor),
        ])
    }

    func show(_ library: PhotoLibrary) {
        importTask?.cancel()
        self.library = library
        window?.title = library.url.deletingPathExtension().lastPathComponent
        reload()
        status.stringValue = rows.isEmpty ? "Photothèque vide. Importez un dossier avec ⌘I." : "\(rows.count) projet(s)"
    }

    private func reload() {
        do { rows = try library?.projects() ?? [] } catch { NSAlert(error: error).runModal() }
        table.reloadData()
    }

    // MARK: Import

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        item.action != #selector(importFolder(_:)) || (library != nil && importTask == nil)
    }

    @objc func importFolder(_ sender: Any?) {
        guard let library, importTask == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Analyser"
        guard panel.runModal() == .OK, let folder = panel.url else { return }

        cancelButton.isHidden = false
        status.stringValue = "Analyse de « \(folder.lastPathComponent) »…"
        importTask = Task {
            await runImport(of: folder, into: library)
            importTask = nil
            cancelButton.isHidden = true
        }
    }

    @objc private func cancelImport(_ sender: Any?) { importTask?.cancel() }

    private func runImport(of folder: URL, into library: PhotoLibrary) async {
        do {
            let scan = try await inBackground { try ImportScanner(library: library).scan(folder) }
            let selected = scan.candidates.filter { !$0.isDuplicate }
            let duplicates = scan.candidates.count - selected.count
            guard !selected.isEmpty else {
                status.stringValue = "Rien à importer : \(duplicates) doublon(s), \(scan.failures.count) fichier(s) illisible(s)."
                return
            }
            guard let name = askProjectName(folder.lastPathComponent, count: selected.count, duplicates: duplicates,
                                            unreadable: scan.failures.count) else {
                status.stringValue = "Import annulé."
                return
            }
            let project = try library.addProject(named: name)
            let result = try await inBackground { [weak self] in
                Importer(library: library).run(selected, into: project) { done, total in
                    Task { @MainActor in
                        if self?.importTask != nil { self?.status.stringValue = "Import : \(done) sur \(total)" }
                    }
                }
            }
            if self.library === library { reload() }
            status.stringValue = "\(result.importedCount) image(s) importée(s), \(result.failures.count) échec(s)"
                + (result.wasCancelled ? ", import interrompu." : ".")
        } catch is CancellationError {
            status.stringValue = "Import annulé."
        } catch {
            status.stringValue = "L'import a échoué."
            NSAlert(error: error).runModal()
        }
    }

    /// Runs blocking work off the main thread, passing cancellation on.
    private func inBackground<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        let task = Task.detached(priority: .userInitiated) { try work() }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private func askProjectName(_ suggestion: String, count: Int, duplicates: Int, unreadable: Int) -> String? {
        let alert = NSAlert()
        alert.messageText = "Importer \(count) image(s) dans un nouveau projet"
        alert.informativeText = "\(duplicates) doublon(s) ignoré(s), \(unreadable) fichier(s) illisible(s). "
            + "Les images seront copiées dans la photothèque."
        let field = NSTextField(string: suggestion)
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "Importer")
        alert.addButton(withTitle: "Annuler")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? suggestion : name
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? {
        let entry = rows[row]
        return NSTextField(labelWithString: column?.identifier.rawValue == "count"
            ? String(entry.versionCount) : entry.project.name)
    }
}
