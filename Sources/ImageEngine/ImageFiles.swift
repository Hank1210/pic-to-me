import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Sucht Bilder in Dateien und Ordnern, ohne sie zu dekodieren.
public enum ImageFiles {
    public struct Selection: Equatable, Sendable {
        public var images: [URL] = []
        /// Ausdrücklich übergebene Dateien, die keine lesbaren Bilder sind. Beifang in Ordnern zählt nicht.
        public var skipped: [URL] = []
    }

    /// Bilder aus `urls`, nach Name sortiert wie im Finder und ohne Doppelte. Aus Ordnern kommt nur die oberste Ebene.
    public static func collect(_ urls: [URL]) -> Selection {
        var result = Selection()
        var seen = Set<String>()
        func add(_ url: URL) { if seen.insert(url.standardizedFileURL.path).inserted { result.images.append(url) } }
        for url in urls {
            if isFolder(url) {
                let content = (try? FileManager.default.contentsOfDirectory(
                    at: url, includingPropertiesForKeys: [.contentTypeKey], options: .skipsHiddenFiles)) ?? []
                content.filter(isReadableImage).forEach(add)
            } else if isReadableImage(url) {
                add(url)
            } else {
                result.skipped.append(url)
            }
        }
        result.images.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        return result
    }

    public static func isFolder(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
    }

    private static func isReadableImage(_ url: URL) -> Bool {
        guard let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType else { return false }
        return LoadedImage.readableTypes.contains { type.conforms(to: $0) }
    }
}

/// Kleines Vorschaubild und Pixelgröße, ohne das ganze Bild zu laden.
public struct ImagePreview: @unchecked Sendable {
    public let thumbnail: CGImage
    /// Größe des aufrechten Originals.
    public let size: PixelSize
    /// Aufnahmezeit aus EXIF, wie sie die Kamera anzeigte.
    public let captureDate: Date?

    public static func load(from url: URL, maxPixels: Int) throws -> ImagePreview {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels,
              ] as CFDictionary)
        else { throw ImageEngineError.unreadableImage }
        // Ausrichtungen ab 5 stehen quer; aufrecht sind Breite und Höhe vertauscht.
        let isTurned = (properties[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        return ImagePreview(thumbnail: thumbnail, size: isTurned ? PixelSize(width: height, height: width)
                                                                 : PixelSize(width: width, height: height),
                            captureDate: captureDate(properties))
    }

    private static func captureDate(_ properties: [CFString: Any]) -> Date? {
        guard let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let text = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        // EXIF kennt hier keine Zeitzone. Als Ortszeit gelesen und wieder ausgegeben bleibt die Uhrzeit der Kamera.
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: text)
    }
}
