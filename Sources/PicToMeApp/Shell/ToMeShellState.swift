import Foundation
import Observation

/// Was sich das Fenster-Gerüst merkt: ob das neue Design an ist und welche Bereiche sichtbar sind.
@MainActor @Observable
final class ToMeShellState {
    /// Neues Design, ab Version 1.2.0 Standard. `-toMeNewDesign NO` oder die Einstellungen führen zum alten zurück.
    var usesNewDesign: Bool { didSet { defaults.set(usesNewDesign, forKey: Key.newDesign) } }
    var showsSidebar: Bool { didSet { defaults.set(showsSidebar, forKey: Key.sidebar) } }
    var showsInspector: Bool { didSet { defaults.set(showsInspector, forKey: Key.inspector) } }

    enum Key {
        static let newDesign = "toMeNewDesign"
        static let sidebar = "toMeShowsSidebar"
        static let inspector = "toMeShowsInspector"
    }

    let recents: ToMeRecents
    /// Unter dieser Kennung merkt sich macOS die angepasste Toolbar. Je Prozess darf es nur ein Fenster damit geben,
    /// sonst gleicht macOS die Toolbars ab und stürzt dabei ab. Tests öffnen viele und vergeben je eine eigene.
    var toolbarID = "main"
    /// Gilt nur für das geöffnete Bild und wird nicht gemerkt.
    let zoom = ToMeZoom()
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, recents: ToMeRecents? = nil) {
        self.defaults = defaults
        self.recents = recents ?? ToMeRecents()
        // `bool(forKey:)` versteht auch das „NO“ eines Startparameters.
        usesNewDesign = defaults.object(forKey: Key.newDesign) == nil || defaults.bool(forKey: Key.newDesign)
        showsSidebar = defaults.object(forKey: Key.sidebar) == nil || defaults.bool(forKey: Key.sidebar)
        showsInspector = defaults.object(forKey: Key.inspector) == nil || defaults.bool(forKey: Key.inspector)
    }
}
