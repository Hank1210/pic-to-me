import Foundation

/// Gewünschte Zielgröße, unabhängig vom Bild. Ändert sich der Zuschnitt, ergibt sich daraus die neue Pixelgröße:
/// „längere Seite 1200“ bleibt 1200.
public enum ResizeSpec: Equatable, Sendable {
    case original
    case longerSide(Int)
    case width(Int)
    case height(Int)
    case percent(Double)
    /// Entkoppelte Proportionen; das Bild wird dabei verzerrt.
    case exact(PixelSize)

    /// Obergrenze je Seite. Darüber reicht der Speicher schnell nicht mehr.
    public static let maximumSide = 30_000

    public func size(for source: PixelSize) -> PixelSize {
        switch self {
        case .original: source
        case .longerSide(let side): ResizeCalculator.size(of: source, longerSide: side)
        case .width(let width): ResizeCalculator.size(of: source, width: width)
        case .height(let height): ResizeCalculator.size(of: source, height: height)
        case .percent(let percent): ResizeCalculator.size(of: source, percent: percent)
        case .exact(let size): size
        }
    }

    /// Dieselbe Vorgabe für das um 90° gedrehte Bild.
    public var rotated: ResizeSpec {
        switch self {
        case .width(let side): .height(side)
        case .height(let side): .width(side)
        case .exact(let size): .exact(PixelSize(width: size.height, height: size.width))
        case .original, .longerSide, .percent: self
        }
    }
}

/// Gespeicherte Zielgröße mit Exportformat.
public struct SizePreset: Codable, Equatable, Identifiable, Sendable {
    public var id: String { name }
    public let name: String
    public let longerSide: Int
    public let format: ExportFormat
    /// 0 … 1, wirkt nur bei JPG und HEIC.
    public let quality: Double

    /// Feste Größen der Leiste, längere Seite in Pixeln.
    public static let standardSides = [2400, 1920, 1200, 1080, 800, 400]

    public init(name: String, longerSide: Int, format: ExportFormat, quality: Double) {
        self.name = name
        self.longerSide = longerSide
        self.format = format
        self.quality = quality
    }
}
