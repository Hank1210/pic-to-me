import CoreGraphics

public enum Orientation: String, Codable, Sendable {
    case landscape, portrait
}

/// Seitenverhältnisse für den Zuschnitt.
public enum AspectRatio: String, CaseIterable, Codable, Sendable {
    case free = "free"
    case square = "1:1"
    case fourFive = "4:5"
    case threeTwo = "3:2"
    case sixteenNine = "16:9"
    case social = "1.91:1"

    /// Ausrichtung, in der das Verhältnis benannt ist: 4:5 ist hochkant, die übrigen sind quer.
    public var naturalOrientation: Orientation { self == .fourFive ? .portrait : .landscape }

    /// Breite geteilt durch Höhe in der gewünschten Ausrichtung; `nil` bei freiem Zuschnitt.
    public func value(in orientation: Orientation) -> CGFloat? {
        let long: CGFloat
        switch self {
        case .free: return nil
        case .square: return 1
        case .fourFive: long = 5.0 / 4.0
        case .threeTwo: long = 3.0 / 2.0
        case .sixteenNine: long = 16.0 / 9.0
        case .social: long = 1.91
        }
        return orientation == .landscape ? long : 1 / long
    }
}
