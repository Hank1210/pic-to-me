import CoreGraphics
import CoreImage
import Foundation

public enum Rotation: Sendable {
    case left, right
}

/// Bildoperationen. Jede liefert ein neues Bild, das übergebene bleibt unverändert.
public enum ImageProcessor {
    // `CIContext` ist teuer in der Erstellung und darf aus mehreren Threads benutzt werden.
    // Ohne Zwischenspeicher, sonst wächst der Speicher im Batch.
    private static let context = CIContext(options: [.cacheIntermediates: false])

    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    /// Schneidet zu. `rect` in Pixeln, Ursprung oben links; der Rahmen wird auf das Bild begrenzt.
    public static func crop(_ image: CGImage, to rect: CGRect) throws -> CGImage {
        let aligned = CropGeometry.pixelAligned(rect, in: PixelSize(image))
        guard let result = image.cropping(to: aligned) else { throw ImageEngineError.renderingFailed }
        return result
    }

    /// Dreht um 90°.
    public static func rotate(_ image: CGImage, _ rotation: Rotation) throws -> CGImage {
        try rotate(image, quarterTurns: rotation == .right ? 1 : 3)
    }

    /// Dreht im Uhrzeigersinn um `quarterTurns` × 90°.
    static func rotate(_ image: CGImage, quarterTurns: Int) throws -> CGImage {
        try oriented(image, [.up, .right, .down, .left][quarterTurns % 4])
    }

    /// Skaliert mit Lanczos auf genau `target`; weicht das Verhältnis ab, wird verzerrt.
    public static func resize(_ image: CGImage, to target: PixelSize) throws -> CGImage {
        let source = PixelSize(image)
        guard source != target else { return image }
        let scaleX = Double(target.width) / Double(source.width)
        let scaleY = Double(target.height) / Double(source.height)
        // Ohne `clampedToExtent` mischt Lanczos am Rand Transparenz ein und die Kanten werden durchscheinend.
        let scaled = CIImage(cgImage: image)
            .clampedToExtent()
            .applyingFilter("CILanczosScaleTransform",
                            parameters: [kCIInputScaleKey: scaleY, kCIInputAspectRatioKey: scaleX / scaleY])
        return try render(scaled, bounds: target.bounds, like: image)
    }

    /// Rechnet die Farben nach sRGB um.
    public static func convertedToSRGB(_ image: CGImage) throws -> CGImage {
        if image.colorSpace?.name == CGColorSpace.sRGB { return image }
        return try render(CIImage(cgImage: image), bounds: PixelSize(image).bounds, like: image, colorSpace: sRGB)
    }

    static func oriented(_ image: CGImage, _ orientation: CGImagePropertyOrientation) throws -> CGImage {
        guard orientation != .up else { return image }
        let result = CIImage(cgImage: image).oriented(orientation)
        return try render(result, bounds: result.extent, like: image)
    }

    /// Legt das Bild auf Weiß, für Formate ohne Transparenz.
    static func flattened(_ image: CGImage) throws -> CGImage {
        guard hasAlpha(image) else { return image }
        let space = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? sRGB
        guard let canvas = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: space,
                                     bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw ImageEngineError.renderingFailed }
        let bounds = PixelSize(image).bounds
        canvas.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        canvas.fill(bounds)
        canvas.draw(image, in: bounds)
        guard let result = canvas.makeImage() else { throw ImageEngineError.renderingFailed }
        return result
    }

    static func hasAlpha(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: false
        default: true
        }
    }

    /// Farbprofil und Farbtiefe richten sich nach `original`. Core Image schreibt nur RGB; Graustufen, CMYK und
    /// Bilder mit Farbtabelle werden deshalb zu sRGB.
    private static func render(_ image: CIImage, bounds: CGRect, like original: CGImage,
                               colorSpace: CGColorSpace? = nil) throws -> CGImage {
        let own = original.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
        let format: CIFormat = original.bitsPerComponent > 8 ? .RGBA16 : .RGBA8
        guard let result = context.createCGImage(image, from: bounds, format: format,
                                                 colorSpace: colorSpace ?? own ?? sRGB)
        else { throw ImageEngineError.renderingFailed }
        // Core Image liefert immer einen Alphakanal. Hatte das Original keinen, ihn als unbenutzt kennzeichnen.
        guard !hasAlpha(original), let provider = result.dataProvider, let space = result.colorSpace else {
            return result
        }
        let info = result.bitmapInfo.subtracting(.alphaInfoMask)
            .union(CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue))
        return CGImage(width: result.width, height: result.height, bitsPerComponent: result.bitsPerComponent,
                       bitsPerPixel: result.bitsPerPixel, bytesPerRow: result.bytesPerRow, space: space,
                       bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: true,
                       intent: result.renderingIntent) ?? result
    }
}
