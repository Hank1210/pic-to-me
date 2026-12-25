import CoreGraphics

/// Stelle, an der ein Zuschnitt-Rahmen angefasst wird.
public enum CropHandle: CaseIterable, Sendable {
    case topLeft, top, topRight, left, right, bottomLeft, bottom, bottomRight
    /// Die Mitte: verschiebt den Rahmen.
    case inside

    /// −1 linke Kante, 1 rechte Kante, 0 keine.
    var horizontal: CGFloat {
        switch self {
        case .topLeft, .left, .bottomLeft: -1
        case .topRight, .right, .bottomRight: 1
        case .top, .bottom, .inside: 0
        }
    }

    /// −1 obere Kante, 1 untere Kante, 0 keine.
    var vertical: CGFloat {
        switch self {
        case .topLeft, .top, .topRight: -1
        case .bottomLeft, .bottom, .bottomRight: 1
        case .left, .right, .inside: 0
        }
    }

    /// Griff unter `point`. Kanten reagieren auf ganzer Länge; bei kleinen Rahmen bleibt das mittlere Drittel zum
    /// Verschieben frei. `nil` außerhalb des Rahmens.
    public static func at(_ point: CGPoint, in rect: CGRect, tolerance: CGFloat) -> CropHandle? {
        guard rect.insetBy(dx: -tolerance, dy: -tolerance).contains(point) else { return nil }
        let insideX = min(tolerance, rect.width / 3), insideY = min(tolerance, rect.height / 3)
        let horizontal: CGFloat = point.x < rect.minX + insideX ? -1 : (point.x > rect.maxX - insideX ? 1 : 0)
        let vertical: CGFloat = point.y < rect.minY + insideY ? -1 : (point.y > rect.maxY - insideY ? 1 : 0)
        return allCases.first { $0.horizontal == horizontal && $0.vertical == vertical }
    }
}

extension CropGeometry {
    /// Kleinste Seitenlänge, auf die sich ein Rahmen ziehen lässt; in kleineren Bildern entsprechend weniger.
    public static let minimumSide: CGFloat = 16

    /// Rahmen, nachdem `start` am Griff um `offset` gezogen wurde. Ergebnis in ganzen Pixeln und immer im Bild.
    /// Die gegenüberliegende Ecke oder Kante bleibt stehen. Mit `ratio` behält der Rahmen das Verhältnis.
    public static func dragged(_ start: CGRect, handle: CropHandle, by offset: CGSize, in size: PixelSize,
                               ratio: CGFloat?) -> CGRect {
        if handle == .inside { return pixelAligned(moved(start, by: offset, in: size), in: size) }

        let bounds = size.bounds
        let h = handle.horizontal, v = handle.vertical
        // Platz von der festen Kante bis zum Bildrand; quer zu einer Kante darf der Rahmen das ganze Bild nutzen.
        let roomX = h < 0 ? start.maxX : (h > 0 ? bounds.width - start.minX : bounds.width)
        let roomY = v < 0 ? start.maxY : (v > 0 ? bounds.height - start.minY : bounds.height)
        var width = start.width + h * offset.width
        var height = start.height + v * offset.height

        if let ratio, ratio > 0, ratio.isFinite {
            let wanted: CGFloat
            if h == 0 { wanted = height * ratio } else if v == 0 { wanted = width } else {
                wanted = max(width, height * ratio)
            }
            let largest = min(roomX, roomY * ratio)
            let smallest = min(max(minimumSide, minimumSide * ratio), largest)
            width = min(max(wanted, smallest), largest)
            height = width / ratio
        } else {
            width = min(max(width, min(minimumSide, roomX)), roomX)
            height = min(max(height, min(minimumSide, roomY)), roomY)
        }

        // Erst die Größe runden, dann von der festen Kante aus anlegen: So wackelt die feste Kante nicht.
        width = max(1, width.rounded())
        height = max(1, height.rounded())
        let x = h < 0 ? start.maxX - width : (h > 0 ? start.minX : (start.midX - width / 2).rounded())
        let y = v < 0 ? start.maxY - height : (v > 0 ? start.minY : (start.midY - height / 2).rounded())
        return CGRect(x: min(max(x, 0), bounds.width - width), y: min(max(y, 0), bounds.height - height),
                      width: width, height: height)
    }

    /// Derselbe Bildausschnitt, nachdem das Bild der Größe `size` um 90° gedreht wurde.
    public static func rotated(_ rect: CGRect, in size: PixelSize, _ rotation: Rotation) -> CGRect {
        switch rotation {
        case .right:
            CGRect(x: CGFloat(size.height) - rect.maxY, y: rect.minX, width: rect.height, height: rect.width)
        case .left:
            CGRect(x: rect.minY, y: CGFloat(size.width) - rect.maxX, width: rect.height, height: rect.width)
        }
    }
}
