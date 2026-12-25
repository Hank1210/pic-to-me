import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Ein geladenes Bild, bereits aufrecht gedreht.
public struct LoadedImage: @unchecked Sendable {
    public let image: CGImage
    /// Dateiformat der Quelle, falls bekannt.
    public let type: UTType?
    /// Metadaten der Quelle (EXIF, GPS, TIFF, IPTC …), wie ImageIO sie liefert.
    public let properties: [CFString: Any]

    public var size: PixelSize { PixelSize(image) }

    /// Formate, die die App öffnet.
    public static let readableTypes: [UTType] = [.jpeg, .png, .heic, .webP, .tiff, .gif]

    public static func load(from url: URL) throws -> LoadedImage {
        try load(from: try Data(contentsOf: url))
    }

    /// Liest das erste Bild; bei GIF ist das der erste Frame.
    public static func load(from data: Data) throws -> LoadedImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let raw = CGImageSourceCreateImageAtIndex(
                source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary),
              // Abgeschnittene Dateien liefern trotzdem ein teilweise graues Bild.
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete
        else { throw ImageEngineError.unreadableImage }

        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        let orientation = (properties[kCGImagePropertyOrientation] as? UInt32)
            .flatMap(CGImagePropertyOrientation.init(rawValue:)) ?? .up
        return LoadedImage(image: try ImageProcessor.oriented(raw, orientation),
                           type: (CGImageSourceGetType(source) as String?).flatMap { UTType($0) },
                           properties: properties)
    }
}
