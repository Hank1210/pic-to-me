import Accelerate
import CoreGraphics
import CWebP
import Foundation

/// Schreibt WebP über libwebp, denn macOS kann das Format nur lesen.
enum WebPEncoder {
    /// Längste Seite, die das Format zulässt.
    static let maxSide = Int(WEBP_MAX_DIMENSION)

    /// Kodiert verlustbehaftet; Transparenz bleibt erhalten. `quality` von 0 bis 1.
    /// `properties` sind Metadaten, die in die Datei sollen. Ein anderes Farbprofil als sRGB wird eingebettet.
    static func encode(_ image: CGImage, quality: Double, properties: [CFString: Any] = [:]) throws -> Data {
        let size = PixelSize(image)
        guard size.longerSide <= maxSide else { throw ImageEngineError.imageTooLarge(maxSide: maxSide) }

        let space = colorSpace(for: image)
        let hasAlpha = ImageProcessor.hasAlpha(image)
        let data = try compress(image, quality: quality, colorSpace: space, hasAlpha: hasAlpha)

        // Ohne Profil gilt WebP als sRGB.
        let profile = space.name == CGColorSpace.sRGB ? nil : space.copyICCData() as Data?
        let exif = properties.isEmpty ? nil : ExifBlock.make(from: properties, size: size)
        guard profile != nil || exif != nil else { return data }
        guard let result = WebPContainer.adding(profile: profile, exif: exif, to: data, size: size, hasAlpha: hasAlpha)
        else { throw ImageEngineError.encodingFailed(.webp) }
        return result
    }

    /// WebP kennt nur RGB; Graustufen, CMYK und Bilder mit Farbtabelle werden zu sRGB.
    private static func colorSpace(for image: CGImage) -> CGColorSpace {
        image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? ImageProcessor.sRGB
    }

    private static func compress(_ image: CGImage, quality: Double, colorSpace: CGColorSpace,
                                 hasAlpha: Bool) throws -> Data {
        // libwebp erwartet 8 Bit je Kanal und Farben, die nicht mit dem Alphawert multipliziert sind.
        let alpha: CGImageAlphaInfo = hasAlpha ? .last : .noneSkipLast
        guard let format = vImage_CGImageFormat(bitsPerComponent: 8, bitsPerPixel: 32, colorSpace: colorSpace,
                                                bitmapInfo: CGBitmapInfo(rawValue: alpha.rawValue)),
              let pixels = try? vImage_Buffer(cgImage: image, format: format)
        else { throw ImageEngineError.encodingFailed(.webp) }
        defer { pixels.free() }

        var config = WebPConfig()
        var picture = WebPPicture()
        // Methode 4 ist der Standard von libwebp; 6 dauert ein Mehrfaches und spart nur wenig.
        guard WebPConfigInitInternal(&config, WEBP_PRESET_DEFAULT, Float(min(max(quality, 0), 1) * 100),
                                     WEBP_ENCODER_ABI_VERSION) != 0,
              WebPPictureInitInternal(&picture, WEBP_ENCODER_ABI_VERSION) != 0
        else { throw ImageEngineError.encodingFailed(.webp) }
        config.thread_level = 1
        picture.width = Int32(image.width)
        picture.height = Int32(image.height)
        defer { WebPPictureFree(&picture) }

        let bytes = pixels.data.assumingMemoryBound(to: UInt8.self)
        let stride = Int32(pixels.rowBytes)
        let imported = hasAlpha ? WebPPictureImportRGBA(&picture, bytes, stride)
                                : WebPPictureImportRGBX(&picture, bytes, stride)
        guard imported != 0 else { throw ImageEngineError.encodingFailed(.webp) }

        var writer = WebPMemoryWriter()
        WebPMemoryWriterInit(&writer)
        defer { WebPMemoryWriterClear(&writer) }
        let succeeded = withUnsafeMutablePointer(to: &writer) { pointer in
            picture.writer = WebPMemoryWrite
            picture.custom_ptr = UnsafeMutableRawPointer(pointer)
            return WebPEncode(&config, &picture) != 0
        }
        guard succeeded, let memory = writer.mem else { throw ImageEngineError.encodingFailed(.webp) }
        return Data(bytes: memory, count: writer.size)
    }
}
