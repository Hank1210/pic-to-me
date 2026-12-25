import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import ImageEngine

final class ImageFilesTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Unterordner"),
                                                withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private func write(_ name: String, _ data: Data = Data("x".utf8)) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    func testCollectsSortedImagesFromTheTopLevelOnly() throws {
        for name in ["bild10.jpg", "bild2.JPG", "a.heic", "notiz.txt", ".versteckt.jpg", "Unterordner/tief.jpg"] {
            _ = try write(name)
        }
        let result = ImageFiles.collect([folder])
        XCTAssertEqual(result.images.map(\.lastPathComponent), ["a.heic", "bild2.JPG", "bild10.jpg"])
        XCTAssertEqual(result.skipped, [])
    }

    func testExplicitFilesReportSkippedAndDropDuplicates() throws {
        let image = try write("a.png"), text = try write("b.txt")
        let result = ImageFiles.collect([image, text, image, folder])
        XCTAssertEqual(result.images.count, 1)
        XCTAssertEqual(result.skipped, [text])
    }

    func testPreviewIsSmallAndUpright() throws {
        let data = TestImages.data([TestImages.quadrants(width: 800, height: 400)], type: .jpeg,
                                   properties: [kCGImagePropertyOrientation: 6])
        let preview = try ImagePreview.load(from: write("a.jpg", data), maxPixels: 96)
        XCTAssertEqual(preview.size, PixelSize(width: 400, height: 800))
        XCTAssertEqual(PixelSize(preview.thumbnail), PixelSize(width: 48, height: 96))
        XCTAssertThrowsError(try ImagePreview.load(from: write("b.jpg"), maxPixels: 96))
    }
}
