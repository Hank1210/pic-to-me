import CoreGraphics

/// Beschreibt, was mit einem Bild gemacht wurde, ohne Pixel zu speichern. Das Ergebnis entsteht immer neu aus dem
/// Original; Rückgängig braucht deshalb keine Bildkopien.
public struct ImageEdit: Equatable, Sendable {
    /// Drehung im Uhrzeigersinn in Vierteln, 0 … 3.
    public private(set) var quarterTurns = 0
    /// Ausschnitt im gedrehten Original; `nil` = nicht zugeschnitten.
    public private(set) var crop: CGRect?

    public init() {}

    public var isCropped: Bool { crop != nil }

    /// Größe des Ergebnisses für ein Original der Größe `source`.
    public func size(from source: PixelSize) -> PixelSize {
        crop.map { PixelSize(width: Int($0.width), height: Int($0.height)) } ?? turnedSize(source)
    }

    /// Schneidet das aktuelle Ergebnis zu; `rect` bezieht sich auf dieses, nicht auf das Original.
    public mutating func crop(to rect: CGRect, source: PixelSize) {
        let current = size(from: source)
        let aligned = CropGeometry.pixelAligned(rect, in: current)
        guard aligned != current.bounds else { return }
        let origin = crop?.origin ?? .zero
        crop = aligned.offsetBy(dx: origin.x, dy: origin.y)
    }

    /// Hebt den Zuschnitt auf; die Drehung bleibt.
    public mutating func removeCrop() { crop = nil }

    public mutating func rotate(_ rotation: Rotation, source: PixelSize) {
        crop = crop.map { CropGeometry.rotated($0, in: turnedSize(source), rotation) }
        quarterTurns = (quarterTurns + (rotation == .right ? 1 : 3)) % 4
    }

    public func apply(to image: CGImage) throws -> CGImage {
        let turned = try ImageProcessor.rotate(image, quarterTurns: quarterTurns)
        return try crop.map { try ImageProcessor.crop(turned, to: $0) } ?? turned
    }

    private func turnedSize(_ source: PixelSize) -> PixelSize {
        quarterTurns.isMultiple(of: 2) ? source : PixelSize(width: source.height, height: source.width)
    }
}
