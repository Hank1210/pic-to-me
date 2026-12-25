import Foundation
import ImageEngine
import Observation

enum SaveLocation: String, Codable, CaseIterable {
    case besideOriginal, fixedFolder
}

/// Einstellungen fürs Speichern. Jede Änderung wird sofort gemerkt und gilt auch nach dem Neustart.
@MainActor @Observable
final class ExportSettings {
    var options = ExportOptions() { didSet { store() } }
    var naming = FileNaming() { didSet { store() } }
    var location = SaveLocation.besideOriginal { didSet { store() } }
    /// Fester Ordner; auch für eingefügte Bilder, die keinen eigenen Ordner haben.
    var fixedFolder: URL? { didSet { store() } }
    /// Zuletzt gewähltes Preset (längere Seite); `nil` = Originalgröße.
    var lastPresetSide: Int? { didSet { store() } }

    private struct Stored: Codable {
        var options: ExportOptions
        var naming: FileNaming
        var location: SaveLocation
        var fixedFolder: URL?
        var lastPresetSide: Int?
    }

    private static let key = "exportSettings"
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        guard let data = defaults.data(forKey: Self.key),
              let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return }
        options = stored.options
        naming = stored.naming
        location = stored.location
        fixedFolder = stored.fixedFolder
        lastPresetSide = stored.lastPresetSide
    }

    private func store() {
        let stored = Stored(options: options, naming: naming, location: location, fixedFolder: fixedFolder,
                            lastPresetSide: lastPresetSide)
        defaults.set(try? JSONEncoder().encode(stored), forKey: Self.key)
    }
}
