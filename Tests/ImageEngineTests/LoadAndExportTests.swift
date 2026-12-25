import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import ImageEngine

final class LoadAndExportTests: XCTestCase {
    private func requireHEIC() throws {
        let types = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
        try XCTSkipUnless(types.contains(UTType.heic.identifier), "Dieses System schreibt kein HEIC")
    }

    // MARK: Laden

    func testLoadsWritableFormats() throws {
        try requireHEIC()
        let image = TestImages.quadrants(width: 80, height: 40)
        for type in [UTType.jpeg, .png, .heic, .tiff, .gif] {
            let loaded = try LoadedImage.load(from: TestImages.data([image], type: type))
            XCTAssertEqual(loaded.size, PixelSize(width: 80, height: 40), type.identifier)
            XCTAssertEqual(loaded.type, type)
            XCTAssertTrue(Pixel(loaded.image, x: 10, y: 10).isClose(to: .red, tolerance: 12), type.identifier)
        }
    }

    func testLoadsWebP() throws {
        // macOS schreibt kein WebP; daher ein verlustfreies Bild mit 1 × 1 Pixel als Bytes.
        let data = try XCTUnwrap(Data(base64Encoded: "UklGRhoAAABXRUJQVlA4TA0AAAAvAAAAEAcQERGIiP4HAA=="))
        let loaded = try LoadedImage.load(from: data)
        XCTAssertEqual(loaded.size, PixelSize(width: 1, height: 1))
        XCTAssertEqual(loaded.type, .webP)
    }

    func testLoadsFirstGIFFrame() throws {
        let first = TestImages.quadrants(width: 20, height: 20)
        let second = TestImages.gray(width: 20, height: 20)
        let loaded = try LoadedImage.load(from: TestImages.data([first, second], type: .gif))
        XCTAssertTrue(Pixel(loaded.image, x: 2, y: 2).isClose(to: .red))
    }

    func testAppliesOrientation() throws {
        let image = TestImages.quadrants(width: 100, height: 60)
        // Erwartete Farbe oben links nach dem Aufrichten.
        let expected: [Int: Pixel] = [1: .red, 2: .green, 3: .white, 4: .blue, 5: .red, 6: .blue, 7: .white, 8: .green]
        for (orientation, color) in expected {
            let data = TestImages.data([image], type: .png, properties: [kCGImagePropertyOrientation: orientation])
            let loaded = try LoadedImage.load(from: data)
            XCTAssertEqual(loaded.size, orientation < 5 ? PixelSize(width: 100, height: 60)
                                                        : PixelSize(width: 60, height: 100), "\(orientation)")
            XCTAssertTrue(Pixel(loaded.image, x: 3, y: 3).isClose(to: color), "\(orientation)")
        }
    }

    func testRejectsBrokenFiles() {
        let valid = TestImages.data([TestImages.quadrants(width: 400, height: 400)], type: .jpeg)
        for data in [Data(), Data("kein Bild".utf8), valid.prefix(valid.count / 2)] {
            XCTAssertThrowsError(try LoadedImage.load(from: Data(data))) {
                XCTAssertEqual($0 as? ImageEngineError, .unreadableImage)
            }
        }
    }

    // MARK: Metadaten

    func testRemovesMetadataByDefault() throws {
        try requireHEIC()
        let source = try LoadedImage.load(from: TestImages.data(
            [TestImages.quadrants(width: 100, height: 60)], type: .jpeg, properties: TestImages.cameraProperties()))
        XCTAssertNotNil(source.properties[kCGImagePropertyGPSDictionary], "Testbild braucht einen Standort")
        for format in ExportFormat.allCases {
            let data = try ImageExporter.encode(source.image, options: ExportOptions(format: format),
                                                properties: source.properties)
            let result = TestImages.properties(of: data)
            XCTAssertNil(result[kCGImagePropertyGPSDictionary], "\(format)")
            XCTAssertNil(result[kCGImagePropertyIPTCDictionary], "\(format)")
            let exif = result[kCGImagePropertyExifDictionary] as? [CFString: Any]
            XCTAssertNil(exif?[kCGImagePropertyExifDateTimeOriginal], "\(format)")
            let tiff = result[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
            XCTAssertNil(tiff?[kCGImagePropertyTIFFModel], "\(format)")
        }
    }

    func testKeepsMetadataOnRequestWithoutRotatingTwice() throws {
        let source = try LoadedImage.load(from: TestImages.data(
            [TestImages.quadrants(width: 100, height: 60)], type: .jpeg,
            properties: TestImages.cameraProperties(orientation: 6)))
        XCTAssertEqual(source.size, PixelSize(width: 60, height: 100))
        let data = try ImageExporter.encode(source.image, options: ExportOptions(removesMetadata: false),
                                            properties: source.properties)
        let result = TestImages.properties(of: data)
        XCTAssertNotNil(result[kCGImagePropertyGPSDictionary])
        let exif = result[kCGImagePropertyExifDictionary] as? [CFString: Any]
        XCTAssertEqual(exif?[kCGImagePropertyExifDateTimeOriginal] as? String, "2026:11:28 10:00:00")
        let reloaded = try LoadedImage.load(from: data)
        XCTAssertEqual(reloaded.size, source.size)
        XCTAssertTrue(Pixel(reloaded.image, x: 5, y: 5).isClose(to: .blue, tolerance: 12))
    }

    // MARK: Export

    func testQualityChangesFileSize() throws {
        let image = TestImages.quadrants(width: 600, height: 400)
        let low = try ImageExporter.encode(image, options: ExportOptions(quality: 0.1))
        let high = try ImageExporter.encode(image, options: ExportOptions(quality: 1))
        XCTAssertLessThan(low.count, high.count)
    }

    func testJPEGPutsTransparencyOnWhite() throws {
        let data = try ImageExporter.encode(TestImages.transparent(width: 40, height: 40), options: ExportOptions())
        XCTAssertTrue(Pixel(try LoadedImage.load(from: data).image, x: 20, y: 20).isClose(to: .white))
    }

    func testPNGKeepsTransparency() throws {
        let data = try ImageExporter.encode(TestImages.transparent(width: 40, height: 40),
                                            options: ExportOptions(format: .png))
        XCTAssertEqual(Pixel(try LoadedImage.load(from: data).image, x: 20, y: 20).a, 0)
    }

    func testColorProfileOption() throws {
        let image = TestImages.quadrants(width: 40, height: 40, space: CGColorSpace(name: CGColorSpace.displayP3)!)
        let converted = try LoadedImage.load(from: ImageExporter.encode(image, options: ExportOptions()))
        XCTAssertEqual(converted.properties[kCGImagePropertyProfileName] as? String, "sRGB IEC61966-2.1")
        let kept = try LoadedImage.load(from: ImageExporter.encode(image, options: ExportOptions(convertsToSRGB: false)))
        XCTAssertEqual(kept.properties[kCGImagePropertyProfileName] as? String, "Display P3")
    }

    func testNeverOverwrites() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jpg")
        defer { try? FileManager.default.removeItem(at: url) }
        let original = Data("Original".utf8)
        try ImageExporter.write(original, toNewFile: url)
        XCTAssertThrowsError(try ImageExporter.write(Data("neu".utf8), toNewFile: url))
        XCTAssertEqual(try Data(contentsOf: url), original)
    }
}
