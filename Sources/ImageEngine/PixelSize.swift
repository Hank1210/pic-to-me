import CoreGraphics

/// Bildgröße in ganzen Pixeln, nie kleiner als 1 × 1.
public struct PixelSize: Hashable, Codable, Sendable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = max(1, width)
        self.height = max(1, height)
    }

    public init(_ image: CGImage) {
        self.init(width: image.width, height: image.height)
    }

    public var longerSide: Int { max(width, height) }
    public var bounds: CGRect { CGRect(x: 0, y: 0, width: width, height: height) }
}
