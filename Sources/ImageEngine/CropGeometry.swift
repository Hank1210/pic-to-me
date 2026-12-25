import CoreGraphics

/// Rechnet mit Zuschnitt-Rahmen. Alle Rahmen sind in Bildpixeln angegeben, Ursprung oben links.
public enum CropGeometry {
    /// Größter mittiger Rahmen mit dem Verhältnis `ratio` (Breite / Höhe); ohne Verhältnis das ganze Bild.
    public static func largestCenteredRect(in size: PixelSize, ratio: CGFloat?) -> CGRect {
        guard let ratio, ratio > 0, ratio.isFinite else { return size.bounds }
        var width = CGFloat(size.width)
        var height = width / ratio
        if height > CGFloat(size.height) {
            height = CGFloat(size.height)
            width = height * ratio
        }
        let rect = CGRect(x: (CGFloat(size.width) - width) / 2, y: (CGFloat(size.height) - height) / 2,
                          width: width, height: height)
        return pixelAligned(rect, in: size)
    }

    /// Rundet auf ganze Pixel und hält den Rahmen im Bild; das Ergebnis ist mindestens 1 × 1 Pixel groß.
    /// Gerundet wird die Größe selbst, nicht die Kanten: Sonst änderte sie sich beim Verschieben um ein Pixel.
    public static func pixelAligned(_ rect: CGRect, in size: PixelSize) -> CGRect {
        let rect = rect.standardized
        guard [rect.minX, rect.minY, rect.width, rect.height].allSatisfy(\.isFinite) else { return size.bounds }
        // Erst auf das Bild beschneiden: Was übersteht, soll wegfallen und nicht den Rahmen verschieben.
        let minX = min(max(rect.minX, 0), CGFloat(size.width))
        let minY = min(max(rect.minY, 0), CGFloat(size.height))
        let maxX = min(max(rect.maxX, minX), CGFloat(size.width))
        let maxY = min(max(rect.maxY, minY), CGFloat(size.height))
        let width = max(1, (maxX - minX).rounded())
        let height = max(1, (maxY - minY).rounded())
        return CGRect(x: min(minX.rounded(), CGFloat(size.width) - width),
                      y: min(minY.rounded(), CGFloat(size.height) - height),
                      width: width, height: height)
    }

    /// Verschiebt den Rahmen, ohne seine Größe zu ändern; am Bildrand bleibt er stehen.
    public static func moved(_ rect: CGRect, by offset: CGSize, in size: PixelSize) -> CGRect {
        var result = rect
        result.origin.x = min(max(0, rect.minX + offset.width), max(0, CGFloat(size.width) - rect.width))
        result.origin.y = min(max(0, rect.minY + offset.height), max(0, CGFloat(size.height) - rect.height))
        return result
    }
}
