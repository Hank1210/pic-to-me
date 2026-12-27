import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Formate, die die App schreibt.
public enum ExportFormat: String, CaseIterable, Codable, Sendable {
    case jpeg, png, heic, webp

    public var type: UTType {
        switch self {
        case .jpeg: .jpeg
        case .png: .png
        case .heic: .heic
        case .webp: .webP
        }
    }

    public var fileExtension: String { self == .jpeg ? "jpg" : rawValue }
    public var supportsQuality: Bool { self != .png }
}

public struct ExportOptions: Equatable, Codable, Sendable {
    public var format: ExportFormat
    /// 0 … 1, wirkt nicht bei PNG.
    public var quality: Double
    public var removesMetadata: Bool
    public var convertsToSRGB: Bool

    public init(format: ExportFormat = .jpeg, quality: Double = 0.85,
                removesMetadata: Bool = true, convertsToSRGB: Bool = true) {
        self.format = format
        self.quality = quality
        self.removesMetadata = removesMetadata
        self.convertsToSRGB = convertsToSRGB
    }
}

public enum ImageExporter {
    /// Kodiert das Bild. Die Länge der Daten ist zugleich die genaue Dateigröße für die Anzeige.
    /// `properties` sind die Metadaten der Quelle; sie werden nur übernommen, wenn die Optionen es erlauben.
    public static func encode(_ image: CGImage, options: ExportOptions,
                              properties: [CFString: Any] = [:]) throws -> Data {
        var image = image
        if options.convertsToSRGB { image = try ImageProcessor.convertedToSRGB(image) }
        if options.format == .jpeg { image = try ImageProcessor.flattened(image) }

        var output = options.removesMetadata ? [:] : preserved(properties)
        // macOS liest WebP nur; geschrieben wird es mit libwebp.
        if options.format == .webp {
            return try WebPEncoder.encode(image, quality: options.quality, properties: output)
        }
        if options.format.supportsQuality {
            output[kCGImageDestinationLossyCompressionQuality] = min(max(options.quality, 0), 1)
        }

        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, options.format.type.identifier as CFString, 1, nil)
        else { throw ImageEngineError.encodingFailed(options.format) }
        CGImageDestinationAddImage(destination, image, output as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw ImageEngineError.encodingFailed(options.format)
        }
        return data as Data
    }

    /// Schreibt eine neue Datei. Gibt es am Ziel schon eine, schlägt das Schreiben fehl; überschrieben wird nie.
    public static func write(_ data: Data, toNewFile url: URL) throws {
        try data.write(to: url, options: .withoutOverwriting)
    }

    /// Nur beschreibende Metadaten. Maße, Farbprofil und Ausrichtung der Quelle stimmen nach der Bearbeitung nicht
    /// mehr: Die Pixel sind schon aufrecht, ein Betrachter würde sie sonst ein zweites Mal drehen.
    private static func preserved(_ properties: [CFString: Any]) -> [CFString: Any] {
        var result: [CFString: Any] = [:]
        for key in [kCGImagePropertyGPSDictionary, kCGImagePropertyIPTCDictionary,
                    kCGImagePropertyDPIWidth, kCGImagePropertyDPIHeight] {
            result[key] = properties[key]
        }
        if var exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif[kCGImagePropertyExifPixelXDimension] = nil
            exif[kCGImagePropertyExifPixelYDimension] = nil
            exif[kCGImagePropertyExifColorSpace] = nil
            result[kCGImagePropertyExifDictionary] = exif
        }
        if var tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = nil
            result[kCGImagePropertyTIFFDictionary] = tiff
        }
        return result
    }
}
