import XCTest
@testable import ImageEngine

final class FileNamingTests: XCTestCase {
    private let size = PixelSize(width: 1200, height: 800)

    func testSuffixes() {
        let naming = FileNaming()
        func name(_ original: String, resized: Bool, cropped: Bool, _ format: ExportFormat = .jpeg) -> String {
            naming.fileName(for: original, size: size, isResized: resized, isCropped: cropped, format: format)
        }
        XCTAssertEqual(name("strand.HEIC", resized: true, cropped: false), "strand-1200px.jpg")
        XCTAssertEqual(name("strand.HEIC", resized: true, cropped: true), "strand-1200px.jpg")
        XCTAssertEqual(name("strand.jpg", resized: false, cropped: true, .png), "strand-crop.png")
        XCTAssertEqual(name("strand.png", resized: false, cropped: false, .heic), "strand.heic")
        XCTAssertEqual(name("urlaub.2026.jpg", resized: true, cropped: false), "urlaub.2026-1200px.jpg")
    }

    func testCustomSuffixCannotLeaveTheFolder() {
        let naming = FileNaming(resizedSuffix: "/../{px}")
        XCTAssertEqual(naming.fileName(for: "a.jpg", size: size, isResized: true, isCropped: false, format: .jpeg),
                       "a-..-1200.jpg")
    }

    func testAvailableURLCountsUp() {
        let folder = URL(fileURLWithPath: "/bilder", isDirectory: true)
        let taken: Set = ["a-crop.jpg", "a-crop-2.jpg"]
        let exists: (URL) -> Bool = { taken.contains($0.lastPathComponent) }
        XCTAssertEqual(FileNaming.availableURL(for: "a-crop.jpg", in: folder, exists: exists).lastPathComponent,
                       "a-crop-3.jpg")
        XCTAssertEqual(FileNaming.availableURL(for: "b.jpg", in: folder, exists: exists).lastPathComponent, "b.jpg")
    }

    func testSuffixesCanBeTurnedOffSeparately() {
        func name(resized: Bool, cropped: Bool, _ naming: FileNaming) -> String {
            naming.fileName(for: "a.png", size: PixelSize(width: 800, height: 600), isResized: resized,
                            isCropped: cropped, format: .png)
        }
        let onlyCrop = FileNaming(usesResizedSuffix: false)
        XCTAssertEqual(name(resized: true, cropped: false, onlyCrop), "a.png")
        XCTAssertEqual(name(resized: true, cropped: true, onlyCrop), "a-crop.png")
        let onlyResize = FileNaming(usesCroppedSuffix: false)
        XCTAssertEqual(name(resized: false, cropped: true, onlyResize), "a.png")
        XCTAssertEqual(name(resized: true, cropped: true, onlyResize), "a-800px.png")
    }
}
