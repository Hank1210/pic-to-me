import Foundation
import Observation

/// Zoomstufe der Arbeitsfläche. 1 bedeutet: ein Bildpixel je Bildschirmpixel.
@MainActor @Observable
final class ToMeZoom {
    static let steps: [Double] = [0.05, 0.1, 0.25, 0.5, 0.75, 1, 1.5, 2, 3, 4, 6, 8]

    /// Gewählte Stufe; `nil` passt den Inhalt in das Fenster ein.
    private(set) var level: Double?
    /// Stufe, bei der alles zu sehen ist; die Arbeitsfläche meldet sie. Kleiner wird es nicht.
    var fitLevel = 1.0

    private var maximum: Double { max(fitLevel, Self.steps.last ?? 1) }
    var current: Double { max(level ?? 0, fitLevel) }
    var isFitting: Bool { current == fitLevel }
    var canZoomIn: Bool { current < maximum }

    func fit() { level = nil }

    func use(_ level: Double) { self.level = level <= fitLevel ? nil : min(level, maximum) }

    func zoomIn() {
        // Der kleine Abstand überspringt eine Stufe, die von der jetzigen kaum zu unterscheiden ist.
        if let next = Self.steps.first(where: { $0 > current * 1.01 }) { use(next) }
    }

    func zoomOut() {
        if let next = Self.steps.last(where: { $0 < current * 0.99 }) { use(next) } else { fit() }
    }
}
