import Foundation

/// Berechnet Zielgrößen beim Skalieren.
public enum ResizeCalculator {
    public static func size(of source: PixelSize, longerSide: Int) -> PixelSize {
        source.width >= source.height
            ? size(of: source, width: longerSide)
            : size(of: source, height: longerSide)
    }

    /// Breite vorgegeben, Höhe folgt den Proportionen.
    public static func size(of source: PixelSize, width: Int) -> PixelSize {
        PixelSize(width: width, height: scaled(source.height, by: width, over: source.width))
    }

    /// Höhe vorgegeben, Breite folgt den Proportionen.
    public static func size(of source: PixelSize, height: Int) -> PixelSize {
        PixelSize(width: scaled(source.width, by: height, over: source.height), height: height)
    }

    public static func size(of source: PixelSize, percent: Double) -> PixelSize {
        PixelSize(width: rounded(Double(source.width) * percent / 100),
                  height: rounded(Double(source.height) * percent / 100))
    }

    /// `true`, wenn eine Seite größer würde als im Original. Die Oberfläche warnt dann.
    public static func isUpscaling(from source: PixelSize, to target: PixelSize) -> Bool {
        target.width > source.width || target.height > source.height
    }

    private static func scaled(_ side: Int, by numerator: Int, over denominator: Int) -> Int {
        rounded(Double(side) * Double(numerator) / Double(denominator))
    }

    /// `Int(_:)` bricht bei zu großen oder ungültigen Werten ab; Eingaben kommen aber direkt aus Textfeldern.
    private static func rounded(_ value: Double) -> Int {
        guard value.isFinite else { return 1 }
        return Int(min(max(value.rounded(), 1), Double(Int32.max)))
    }
}
