import AppKit
import Browse

/// Every action of the app, with Aperture's shortcut by default (TRA-4). Set from memory for now:
/// to be checked against Aperture itself.
/// Menus, and later the configurable shortcuts, are built from this list.
struct Command {
    let title: String
    let action: Selector
    let key: String
    var modifiers: NSEvent.ModifierFlags = []
    var tag = 0

    @MainActor static let file = [
        Command(title: "Nouvelle photothèque…", action: #selector(AppDelegate.newLibrary(_:)), key: "n", modifiers: .command),
        Command(title: "Ouvrir une photothèque…", action: #selector(AppDelegate.openLibrary(_:)), key: "o", modifiers: .command),
        Command(title: "Importer un dossier…", action: #selector(MainWindowController.importFolder(_:)), key: "i", modifiers: .command),
        Command(title: "Rechercher les originaux dans un dossier…", action: #selector(MainWindowController.addSearchFolder(_:)), key: ""),
    ]
    @MainActor static let photo =
        (1...5).map { Command(title: String(repeating: "★", count: $0), action: #selector(MainWindowController.setRating(_:)), key: "\($0)", tag: $0) } + [
            Command(title: "Sans note", action: #selector(MainWindowController.setRating(_:)), key: "0", tag: 0),
            Command(title: "Rejeter", action: #selector(MainWindowController.setRating(_:)), key: "9", tag: -1),
            Command(title: "Augmenter la note", action: #selector(MainWindowController.changeRating(_:)), key: "=", tag: 1),
            Command(title: "Diminuer la note", action: #selector(MainWindowController.changeRating(_:)), key: "-", tag: -1),
            Command(title: "Drapeau", action: #selector(MainWindowController.toggleFlag(_:)), key: "/"),
        ]
    @MainActor static let label = [Command(title: "Sans étiquette", action: #selector(MainWindowController.setLabel(_:)), key: "0", modifiers: .command)]
        + ColorLabel.allCases.map {
            Command(title: $0.name, action: #selector(MainWindowController.setLabel(_:)), key: "\($0.rawValue)", modifiers: .command, tag: $0.rawValue)
        }
    @MainActor static let view = [
        Command(title: "Parcourir les affichages", action: #selector(MainWindowController.cycleMode(_:)), key: "v"),
        Command(title: "Zoom à 100 %", action: #selector(MainWindowController.toggleZoom(_:)), key: "z"),
        Command(title: "Inspecteur", action: #selector(MainWindowController.toggleInspector(_:)), key: "i"),
        Command(title: "Vignettes à gauche ou en bas", action: #selector(MainWindowController.toggleStripPosition(_:)), key: "w", modifiers: .shift),
        Command(title: "Rechercher et filtrer", action: #selector(MainWindowController.showFilter(_:)), key: "f", modifiers: .command),
        Command(title: "Fermer la recherche", action: #selector(MainWindowController.hideFilter(_:)), key: "f", modifiers: [.command, .shift]),
        Command(title: "Afficher les images rejetées", action: #selector(MainWindowController.toggleRejected(_:)), key: ""),
        Command(title: "Plein écran", action: #selector(NSWindow.toggleFullScreen(_:)), key: "f"),
    ]
}
