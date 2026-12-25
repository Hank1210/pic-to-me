import Foundation
import Observation
import RenameEngine

/// Reihenfolge der Liste und damit der Nummern.
enum RenameSort: String, Codable, CaseIterable {
    case name, captureDate, modificationDate
    /// Von Hand per Drag & Drop.
    case manual
}

struct RenameTemplate: Codable, Equatable, Identifiable {
    var id: String { name }
    let name: String
    let rules: RenameRules
}

/// Einstellungen fürs Umbenennen; bleiben nach dem Neustart erhalten.
@MainActor @Observable
final class RenameSettings {
    var rules = RenameRules() { didSet { store() } }
    var sort = RenameSort.name { didSet { store() } }
    /// `true`: umbenannte Kopien in einen Ordner legen, statt die Dateien selbst umzubenennen.
    var makesCopies = false { didSet { store() } }
    var copyFolder: URL? { didSet { store() } }
    private(set) var templates: [RenameTemplate] = [] { didSet { store() } }

    private struct Stored: Codable {
        var rules: RenameRules
        var sort: RenameSort
        var makesCopies: Bool
        var copyFolder: URL?
        var templates: [RenameTemplate]
    }

    private static let key = "renameSettings"
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        guard let data = defaults.data(forKey: Self.key),
              let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return }
        rules = stored.rules
        sort = stored.sort
        makesCopies = stored.makesCopies
        copyFolder = stored.copyFolder
        templates = stored.templates
    }

    /// Merkt sich die aktuellen Regeln; eine Vorlage mit gleichem Namen wird ersetzt.
    func saveTemplate(named name: String) {
        let template = RenameTemplate(name: name, rules: rules)
        if let index = templates.firstIndex(where: { $0.name == name }) {
            templates[index] = template
        } else {
            templates.append(template)
        }
    }

    func delete(_ template: RenameTemplate) { templates.removeAll { $0.id == template.id } }

    private func store() {
        let stored = Stored(rules: rules, sort: sort, makesCopies: makesCopies, copyFolder: copyFolder,
                            templates: templates)
        defaults.set(try? JSONEncoder().encode(stored), forKey: Self.key)
    }
}

/// Die letzte Umbenennung, auf der Platte gesichert: So lässt sie sich auch nach einem Neustart zurücknehmen.
@MainActor @Observable
final class RenameHistory {
    private(set) var last: RenameRecord?
    private let file: URL

    nonisolated static var defaultFile: URL {
        URL.applicationSupportDirectory.appending(path: "Pic to me/last-rename.json", directoryHint: .notDirectory)
    }

    init(file: URL = RenameHistory.defaultFile) {
        self.file = file
        last = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(RenameRecord.self, from: $0) }
    }

    /// Schreibt erst auf die Platte; schlägt das fehl, darf nicht umbenannt werden.
    func set(_ record: RenameRecord?) throws {
        if let record {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(record).write(to: file, options: .atomic)
        } else if FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
        last = record
    }
}
