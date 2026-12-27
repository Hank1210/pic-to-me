import Foundation
import Observation

/// Was sich das Fenster-Gerüst merkt: ob das neue Design an ist und welche Bereiche sichtbar sind.
@MainActor @Observable
final class ToMeShellState {
    /// Neues Design. Aus, solange es nicht freigegeben ist; `-toMeNewDesign YES` schaltet es beim Start ein.
    var usesNewDesign: Bool { didSet { defaults.set(usesNewDesign, forKey: Key.newDesign) } }
    var showsSidebar: Bool { didSet { defaults.set(showsSidebar, forKey: Key.sidebar) } }
    var showsInspector: Bool { didSet { defaults.set(showsInspector, forKey: Key.inspector) } }

    enum Key {
        static let newDesign = "toMeNewDesign"
        static let sidebar = "toMeShowsSidebar"
        static let inspector = "toMeShowsInspector"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // `bool(forKey:)` versteht auch das „YES“ eines Startparameters.
        usesNewDesign = defaults.bool(forKey: Key.newDesign)
        // Zu, solange die Seitenleiste leer ist.
        showsSidebar = defaults.bool(forKey: Key.sidebar)
        showsInspector = defaults.object(forKey: Key.inspector) == nil || defaults.bool(forKey: Key.inspector)
    }
}
