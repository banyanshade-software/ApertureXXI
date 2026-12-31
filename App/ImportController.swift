import AppKit
import Catalog
import Ingest

/// Scans a folder, asks for a project name and imports, off the main thread.
@MainActor
final class ImportController {
    var onStatus: (String) -> Void = { _ in }
    /// Called with the new project, or nil when nothing was imported.
    var onFinish: (Project?) -> Void = { _ in }
    private var task: Task<Void, Never>?
    var isRunning: Bool { task != nil }

    func cancel() { task?.cancel() }

    func start(_ folder: URL, into library: PhotoLibrary) {
        guard task == nil else { return }
        onStatus("Analyse de « \(folder.lastPathComponent) »…")
        task = Task {
            let project = await run(folder, into: library)
            task = nil
            onFinish(project)
        }
    }

    private func run(_ folder: URL, into library: PhotoLibrary) async -> Project? {
        do {
            let scan = try await inBackground { try ImportScanner(library: library).scan(folder) }
            let selected = scan.candidates.filter { !$0.isDuplicate }
            let duplicates = scan.candidates.count - selected.count
            guard !selected.isEmpty else {
                onStatus("Rien à importer : \(duplicates) doublon(s), \(scan.failures.count) fichier(s) illisible(s).")
                return nil
            }
            guard let name = askProjectName(folder.lastPathComponent, count: selected.count, duplicates: duplicates,
                                            unreadable: scan.failures.count) else {
                onStatus("Import annulé.")
                return nil
            }
            let project = try library.addProject(named: name)
            let result = try await inBackground { [weak self] in
                Importer(library: library).run(selected, into: project) { done, total in
                    Task { @MainActor in if self?.isRunning == true { self?.onStatus("Import : \(done) sur \(total)") } }
                }
            }
            onStatus("\(result.importedCount) image(s) importée(s), \(result.failures.count) échec(s)"
                + (result.wasCancelled ? ", import interrompu." : "."))
            return project
        } catch is CancellationError {
            onStatus("Import annulé.")
        } catch {
            onStatus("L'import a échoué.")
            NSAlert(error: error).runModal()
        }
        return nil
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
}
