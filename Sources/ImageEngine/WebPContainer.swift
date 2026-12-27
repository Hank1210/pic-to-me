import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Ergänzt eine WebP-Datei um Farbprofil und EXIF.
/// Aufbau nach RFC 9649: RIFF-Kopf, dann `VP8X`, `ICCP`, Bilddaten, `EXIF`.
enum WebPContainer {
    private static let headerLength = 12

    /// `nil`, wenn `webp` keine WebP-Datei ist.
    static func adding(profile: Data?, exif: Data?, to webp: Data, size: PixelSize, hasAlpha: Bool) -> Data? {
        let webp = Data(webp)
        guard webp.count > headerLength + 8, webp.prefix(4) == Data("RIFF".utf8), webp[8..<12] == Data("WEBP".utf8)
        else { return nil }
        var imageChunks = webp.dropFirst(headerLength)
        // Bei Transparenz schreibt libwebp selbst schon einen `VP8X`-Block (8 + 10 Byte); er wird ersetzt.
        if imageChunks.prefix(4) == Data("VP8X".utf8) { imageChunks = imageChunks.dropFirst(18) }

        var flags: UInt8 = 0
        if profile != nil { flags |= 0x20 }
        if hasAlpha { flags |= 0x10 }
        if exif != nil { flags |= 0x08 }
        let extended = Data([flags, 0, 0, 0]) + littleEndian(size.width - 1, bytes: 3)
            + littleEndian(size.height - 1, bytes: 3)

        var body = Data("WEBP".utf8) + chunk("VP8X", extended)
        if let profile { body += chunk("ICCP", profile) }
        body += imageChunks
        if let exif { body += chunk("EXIF", exif) }
        return Data("RIFF".utf8) + littleEndian(body.count, bytes: 4) + body
    }

    /// Blöcke beginnen an geraden Stellen; ungerade Längen werden mit einer Null aufgefüllt, die nicht mitzählt.
    static func chunk(_ name: String, _ content: Data) -> Data {
        Data(name.utf8) + littleEndian(content.count, bytes: 4) + content + Data(count: content.count % 2)
    }

    private static func littleEndian(_ value: Int, bytes: Int) -> Data {
        Data((0..<bytes).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) })
    }
}

/// Macht aus Metadaten von ImageIO den rohen EXIF-Block. ImageIO gibt ihn nicht direkt heraus, schreibt ihn aber in
/// jedes JPEG; deshalb der Umweg über ein winziges Bild im Speicher.
enum ExifBlock {
    static func make(from properties: [CFString: Any], size: PixelSize) -> Data? {
        guard let canvas = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 0,
                                     // Ohne Profil, sonst vermerkt ImageIO im Block fälschlich sRGB.
                                     space: CGColorSpaceCreateDeviceRGB(),
                                     bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let image = canvas.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return extract(from: data as Data).map { setSize(size, in: $0) }
    }

    /// Sucht im JPEG das Segment APP1 mit der Kennung `Exif`. Danach folgt der Block, wie ihn WebP erwartet.
    private static func extract(from jpeg: Data) -> Data? {
        let bytes = [UInt8](jpeg)
        let marker = Array("Exif\0\0".utf8)
        var index = 2
        while index + 4 <= bytes.count, bytes[index] == 0xFF, bytes[index + 1] != 0xDA {
            let end = index + 2 + Int(bytes[index + 2]) << 8 + Int(bytes[index + 3])
            guard end <= bytes.count else { return nil }
            if bytes[index + 1] == 0xE1, bytes[(index + 4)..<end].starts(with: marker) {
                return Data(bytes[(index + 4 + marker.count)..<end])
            }
            index = end
        }
        return nil
    }

    /// ImageIO trägt immer die Maße des Hilfsbilds ein. Die Einträge haben feste Plätze und lassen sich ersetzen.
    /// Aufbau: Byte-Reihenfolge (`II` oder `MM`), Verzeichnis, darin der Verweis auf das EXIF-Verzeichnis.
    private static func setSize(_ size: PixelSize, in block: Data) -> Data {
        var bytes = [UInt8](block)
        guard bytes.count >= 8 else { return block }
        let isLittle = bytes[0] == UInt8(ascii: "I")

        func read(_ offset: Int, _ length: Int) -> Int? {
            guard offset >= 0, offset + length <= bytes.count else { return nil }
            let part = bytes[offset..<(offset + length)]
            return (isLittle ? Array(part.reversed()) : Array(part)).reduce(0) { $0 << 8 | Int($1) }
        }
        /// Stelle des Eintrags mit der Nummer `tag`; jeder Eintrag ist 12 Byte lang, der Wert beginnt bei Byte 8.
        func entry(_ tag: Int, directory: Int) -> Int? {
            guard let count = read(directory, 2) else { return nil }
            return (0..<count).map { directory + 2 + $0 * 12 }.first { read($0, 2) == tag && $0 + 12 <= bytes.count }
        }

        guard let root = read(4, 4), let link = entry(0x8769, directory: root), let exif = read(link + 8, 4)
        else { return block }
        for (tag, value) in [(0xA002, size.width), (0xA003, size.height)] {
            guard let position = entry(tag, directory: exif) else { continue }
            // Typ 3 ist eine Zahl mit 2 Byte, Typ 4 eine mit 4 Byte.
            let length = read(position + 2, 2) == 3 ? 2 : 4
            for index in 0..<length {
                let shift = 8 * (isLittle ? index : length - 1 - index)
                bytes[position + 8 + index] = UInt8(truncatingIfNeeded: value >> shift)
            }
        }
        return Data(bytes)
    }
}
