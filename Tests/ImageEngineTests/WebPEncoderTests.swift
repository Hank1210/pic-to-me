import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import ImageEngine

final class WebPEncoderTests: XCTestCase {
    private func encodeAndLoad(_ image: CGImage, quality: Double = 0.9,
                               properties: [CFString: Any] = [:]) throws -> LoadedImage {
        try LoadedImage.load(from: WebPEncoder.encode(image, quality: quality, properties: properties))
    }

    private func image(width: Int, height: Int, bits: Int = 8, color: CGColor) -> CGImage {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: bits, bytesPerRow: 0,
                                space: ImageProcessor.sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(color)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    // MARK: Bildinhalt

    func testKeepsSizeAndColors() throws {
        // Ungerade Maße, weil WebP Farben in Blöcken zu 2 × 2 Pixeln speichert.
        let loaded = try encodeAndLoad(TestImages.quadrants(width: 101, height: 61))
        XCTAssertEqual(loaded.type, .webP)
        XCTAssertEqual(loaded.size, PixelSize(width: 101, height: 61))
        for (x, y, color) in [(10, 10, Pixel.red), (90, 10, .green), (10, 50, .blue), (90, 50, .white)] {
            XCTAssertTrue(Pixel(loaded.image, x: x, y: y).isClose(to: color, tolerance: 12), "\(x), \(y)")
        }
    }

    func testKeepsTransparency() throws {
        let clear = try encodeAndLoad(TestImages.transparent(width: 40, height: 40))
        XCTAssertEqual(Pixel(clear.image, x: 20, y: 20).a, 0)

        // Halb durchsichtiges Rot: Würde Alpha doppelt eingerechnet, käme ein dunkleres Rot heraus.
        let half = image(width: 40, height: 40, color: CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 0.5))
        let loaded = try encodeAndLoad(half)
        XCTAssertTrue(Pixel(loaded.image, x: 20, y: 20).isClose(to: Pixel(128, 0, 0, 128), tolerance: 6),
                      "\(Pixel(loaded.image, x: 20, y: 20))")
    }

    func testConvertsOtherPixelFormats() throws {
        let gray = TestImages.gray(width: 40, height: 40)
        XCTAssertTrue(Pixel(try encodeAndLoad(gray).image, x: 20, y: 20).isClose(to: Pixel(gray, x: 20, y: 20)))

        let deep = image(width: 40, height: 40, bits: 16, color: TestImages.red)
        XCTAssertEqual(deep.bitsPerComponent, 16)
        XCTAssertTrue(Pixel(try encodeAndLoad(deep).image, x: 20, y: 20).isClose(to: .red, tolerance: 12))

        // Farbtabelle mit zwei Einträgen, Bild durchgehend mit dem zweiten (Blau).
        let table: [UInt8] = [255, 0, 0, 0, 0, 255]
        let space = try XCTUnwrap(CGColorSpace(indexedBaseSpace: ImageProcessor.sRGB, last: 1, colorTable: table))
        let provider = try XCTUnwrap(CGDataProvider(data: Data(repeating: 1, count: 1600) as CFData))
        let indexed = try XCTUnwrap(CGImage(
            width: 40, height: 40, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 40, space: space,
            bitmapInfo: [], provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        XCTAssertTrue(Pixel(try encodeAndLoad(indexed).image, x: 20, y: 20).isClose(to: .blue, tolerance: 12))
    }

    func testQualityChangesFileSize() throws {
        // Wellenmuster mit vielen Details; bei reinen Farbflächen hängt die Größe kaum von der Qualität ab.
        let (width, height) = (300, 200)
        var bytes = Data(capacity: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let wave = 127 + 60 * sin(Double(x * y) / 40) + 60 * sin(Double(x) / 3)
                bytes.append(contentsOf: [UInt8(wave), UInt8(255 - wave), UInt8(x * 255 / width), 255])
            }
        }
        let image = try XCTUnwrap(CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: ImageProcessor.sRGB, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: XCTUnwrap(CGDataProvider(data: bytes as CFData)), decode: nil, shouldInterpolate: false,
            intent: .defaultIntent))
        let sizes = try [0.1, 0.4, 0.7, 0.85, 1].map { try WebPEncoder.encode(image, quality: $0).count }
        XCTAssertEqual(sizes, sizes.sorted())
        XCTAssertGreaterThan(sizes[4], 2 * sizes[0])
    }

    func testSizeLimit() throws {
        let largest = try encodeAndLoad(TestImages.gray(width: 16383, height: 2))
        XCTAssertEqual(largest.size, PixelSize(width: 16383, height: 2))
        for (width, height) in [(16384, 2), (2, 16384)] {
            XCTAssertThrowsError(try WebPEncoder.encode(TestImages.gray(width: width, height: height), quality: 0.8)) {
                XCTAssertEqual($0 as? ImageEngineError, .imageTooLarge(maxSide: 16383))
            }
        }
    }

    // MARK: Farbprofil und Metadaten

    func testContainsOnlyImageDataByDefault() throws {
        let data = try WebPEncoder.encode(TestImages.quadrants(width: 100, height: 60), quality: 0.8)
        for name in ["VP8X", "ICCP", "EXIF", "XMP "] { XCTAssertNil(data.range(of: Data(name.utf8)), name) }
        let properties = TestImages.properties(of: data)
        XCTAssertNil(properties[kCGImagePropertyGPSDictionary])
        XCTAssertNil(properties[kCGImagePropertyExifDictionary])
    }

    func testEmbedsOtherColorProfiles() throws {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let original = TestImages.quadrants(width: 40, height: 40, space: space)
        let loaded = try encodeAndLoad(original)
        XCTAssertEqual(loaded.properties[kCGImagePropertyProfileName] as? String, "Display P3")
        XCTAssertTrue(Pixel(loaded.image, x: 5, y: 5).isClose(to: Pixel(original, x: 5, y: 5), tolerance: 12))
    }

    func testEmbedsMetadataOnRequest() throws {
        var properties = TestImages.cameraProperties()
        properties[kCGImagePropertyOrientation] = nil
        // Mit und ohne Transparenz, denn libwebp schreibt dann einen anderen Dateikopf.
        for image in [TestImages.quadrants(width: 101, height: 61), TestImages.transparent(width: 101, height: 61)] {
            let loaded = try encodeAndLoad(image, properties: properties)
            XCTAssertEqual(loaded.size, PixelSize(width: 101, height: 61))
            XCTAssertEqual(ImageProcessor.hasAlpha(loaded.image), ImageProcessor.hasAlpha(image))
            let gps = loaded.properties[kCGImagePropertyGPSDictionary] as? [CFString: Any]
            XCTAssertEqual(try XCTUnwrap(gps?[kCGImagePropertyGPSLatitude] as? Double), 19.88, accuracy: 0.001)
            let tiff = loaded.properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
            XCTAssertEqual(tiff?[kCGImagePropertyTIFFModel] as? String, "Testkamera")
            let exif = loaded.properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
            XCTAssertEqual(exif?[kCGImagePropertyExifDateTimeOriginal] as? String, "2026:11:28 10:00:00")
            // Maße des Bildes, nicht die des Hilfsbilds.
            XCTAssertEqual(exif?[kCGImagePropertyExifPixelXDimension] as? Int, 101)
            XCTAssertEqual(exif?[kCGImagePropertyExifPixelYDimension] as? Int, 61)
        }
    }

    // MARK: Container

    func testChunksArePadded() {
        XCTAssertEqual(WebPContainer.chunk("EXIF", Data([1, 2, 3])), Data("EXIF".utf8) + [3, 0, 0, 0, 1, 2, 3, 0])
        XCTAssertEqual(WebPContainer.chunk("EXIF", Data([1, 2])), Data("EXIF".utf8) + [2, 0, 0, 0, 1, 2])
    }

    func testFileLengthMatchesHeader() throws {
        let data = try WebPEncoder.encode(TestImages.quadrants(width: 101, height: 61), quality: 0.8,
                                          properties: TestImages.cameraProperties())
        let stated = data[4..<8].reversed().reduce(0) { $0 << 8 | Int($1) }
        XCTAssertEqual(stated, data.count - 8)
    }

    func testRejectsOtherFiles() {
        XCTAssertNil(WebPContainer.adding(profile: nil, exif: Data([1]), to: Data("keine WebP-Datei, nur Text".utf8),
                                          size: PixelSize(width: 1, height: 1), hasAlpha: false))
    }
}
