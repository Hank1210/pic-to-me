// Zeichnet das App-Symbol von Pic to me als PNG mit 1024 × 1024 Pixeln.
// Aufruf: swift Scripts/make-icon.swift <Ziel.png>. build-app.sh macht daraus mit iconutil die AppIcon.icns.
// Das Symbol entsteht beim Bauen, damit keine Binärdatei im Repo liegt. Stil wie Paper to me und PDF to me: Verlauf,
// weißes Papier, oranges Abzeichen; hier violett mit Foto und Zuschneide-Zeichen. Keine SF Symbols, Apple erlaubt
// sie nicht in App-Symbolen.
import AppKit

func rgb(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}

func path(_ points: [(Double, Double)]) -> NSBezierPath {
    let path = NSBezierPath()
    path.move(to: NSPoint(x: points[0].0, y: points[0].1))
    for point in points.dropFirst() { path.line(to: NSPoint(x: point.0, y: point.1)) }
    return path
}

func circle(_ center: NSPoint, _ radius: Double) -> NSBezierPath {
    NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
}

func withShadow(_ draw: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = rgb(0x000000, alpha: 0.3)
    shadow.shadowOffset = NSSize(width: 0, height: -8)
    shadow.shadowBlurRadius = 20
    shadow.set()
    draw()
    NSGraphicsContext.restoreGraphicsState()
}

let size = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// Hintergrund: abgerundetes Quadrat im Raster der macOS-Symbole (824 von 1024), oben hell, unten dunkel.
let background = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
NSGradient(starting: rgb(0x9A63DB), ending: rgb(0x4A2787))!.draw(in: background, angle: -90)

// Foto mit weißem Rand.
let photo = NSRect(x: 212, y: 310, width: 560, height: 440)
withShadow {
    NSColor.white.setFill()
    photo.fill()
}

// Motiv: Himmel, Sonne, zwei Berge.
let scene = photo.insetBy(dx: 40, dy: 40)
NSGraphicsContext.saveGraphicsState()
scene.clip()
rgb(0xE6DBF7).setFill()
scene.fill()
rgb(0xFFC94D).setFill()
circle(NSPoint(x: 372, y: 609), 43).fill()
rgb(0xAE8FDD).setFill()
path([(396, 350), (578, 609), (780, 386), (780, 350)]).fill()
rgb(0x7447B5).setFill()
path([(204, 350), (204, 408), (396, 530), (598, 350)]).fill()
NSGraphicsContext.restoreGraphicsState()

// Abzeichen unten rechts: weißer Ring, orange Fläche, zwei verschränkte Winkel (zuschneiden).
let center = NSPoint(x: 700, y: 318)
withShadow {
    NSColor.white.setFill()
    circle(center, 159).fill()
}
rgb(0xF08C1E).setFill()
circle(center, 145).fill()
NSColor.white.setStroke()
for corner in [[(-42.0, 92.0), (-42, -42), (92, -42)], [(-92, 42), (42, 42), (42, -92)]] {
    let angle = path(corner.map { (center.x + $0.0, center.y + $0.1) })
    angle.lineWidth = 24
    angle.stroke()
}

NSGraphicsContext.restoreGraphicsState()
let url = URL(fileURLWithPath: CommandLine.arguments[1])
try rep.representation(using: .png, properties: [:])!.write(to: url)
