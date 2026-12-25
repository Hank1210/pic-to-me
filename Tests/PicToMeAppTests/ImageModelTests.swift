import AppKit
import ImageEngine
import UniformTypeIdentifiers
import XCTest
@testable import PicToMeApp

@MainActor
final class ImageModelTests: XCTestCase {
    private var folder: URL!
    private var pasteboard: NSPasteboard!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Eigene Ablage, damit die Tests die des Nutzers nicht anfassen.
        pasteboard = NSPasteboard.withUniqueName()
    }

    override func tearDown() async throws {
        pasteboard.releaseGlobally()
        try FileManager.default.removeItem(at: folder)
    }

    private func png(width: Int, height: Int) throws -> Data {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        return try ImageExporter.encode(context.makeImage()!, options: ExportOptions(format: .png))
    }

    private func file(_ name: String, _ data: Data) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    func testOpensFile() async throws {
        let model = ImageModel()
        let url = try file("a.png", png(width: 30, height: 20))
        await model.open([url])
        XCTAssertEqual(model.loaded?.size, PixelSize(width: 30, height: 20))
        XCTAssertEqual(model.sourceURL, url)
        XCTAssertEqual(model.title, "a.png")
        XCTAssertEqual(model.sizeText, "30 × 20 px")
        XCTAssertFalse(model.isLoading)
        XCTAssertNil(model.message)
    }

    func testBrokenFileKeepsCurrentImage() async throws {
        let model = ImageModel()
        let url = try file("a.png", png(width: 30, height: 20))
        await model.open([url])
        await model.open([try file("b.png", Data("kein Bild".utf8))])
        XCTAssertNotNil(model.message)
        XCTAssertEqual(model.sourceURL, url)
        XCTAssertEqual(model.loaded?.size, PixelSize(width: 30, height: 20))
        XCTAssertFalse(model.isLoading)
    }

    func testMissingFileShowsMessage() async {
        let model = ImageModel()
        await model.open([folder.appendingPathComponent("fehlt.png")])
        XCTAssertNotNil(model.message)
        XCTAssertNil(model.loaded)
    }

    func testFolderAndMultipleFilesShowMessage() async throws {
        let url = try file("a.png", png(width: 3, height: 2))
        for urls in [[folder!], [url, url]] {
            let model = ImageModel()
            await model.open(urls)
            XCTAssertNotNil(model.message)
            XCTAssertNil(model.loaded)
        }
    }

    func testPastesImageData() async throws {
        let model = ImageModel()
        pasteboard.declareTypes([.png], owner: nil)
        pasteboard.setData(try png(width: 50, height: 40), forType: .png)
        await model.paste(from: pasteboard)
        XCTAssertEqual(model.loaded?.size, PixelSize(width: 50, height: 40))
        XCTAssertNil(model.sourceURL)
    }

    func testPastePrefersFileOverItsIcon() async throws {
        let model = ImageModel()
        let url = try file("a.png", png(width: 30, height: 20))
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        item.setData(try png(width: 16, height: 16), forType: .png)
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
        await model.paste(from: pasteboard)
        XCTAssertEqual(model.loaded?.size, PixelSize(width: 30, height: 20))
        XCTAssertEqual(model.sourceURL?.lastPathComponent, "a.png")
    }

    func testPasteWithoutImageShowsMessage() async {
        let model = ImageModel()
        pasteboard.clearContents()
        pasteboard.setString("Text", forType: .string)
        await model.paste(from: pasteboard)
        XCTAssertNotNil(model.message)
    }

    // MARK: Zuschneiden

    private func model(width: Int, height: Int) async throws -> ImageModel {
        let model = ImageModel()
        await model.open(try png(width: width, height: height))
        return model
    }

    func testFrameIsActiveAfterLoading() async throws {
        let model = try await model(width: 400, height: 300)
        XCTAssertEqual(model.cropFrame, CGRect(x: 0, y: 0, width: 400, height: 300))
        XCTAssertFalse(model.canCrop)
        XCTAssertFalse(model.canToggleOrientation)
    }

    func testRatioAndOrientation() async throws {
        let model = try await model(width: 400, height: 300)
        model.select(.sixteenNine)
        XCTAssertEqual(model.cropFrame.size, CGSize(width: 400, height: 225))
        model.toggleOrientation()
        XCTAssertEqual(model.cropFrame.size, CGSize(width: 169, height: 300))
        model.select(.fourFive)
        XCTAssertEqual(model.cropFrame.size, CGSize(width: 240, height: 300))
        model.select(.free)
        XCTAssertEqual(model.cropFrame.size, CGSize(width: 240, height: 300))
        model.resetCrop()
        XCTAssertFalse(model.canResetCrop)
    }

    func testShiftLocksTheCurrentRatio() async throws {
        let model = try await model(width: 400, height: 300)
        let start = CGRect(x: 0, y: 0, width: 200, height: 100)
        let offset = CGSize(width: 100, height: 0)
        model.dragFrame(from: start, handle: .bottomRight, by: offset, locksRatio: false)
        XCTAssertEqual(model.cropFrame.size, CGSize(width: 300, height: 100))
        model.dragFrame(from: start, handle: .bottomRight, by: offset, locksRatio: true)
        XCTAssertEqual(model.cropFrame.size, CGSize(width: 300, height: 150))
    }

    func testCropUndoRedo() async throws {
        let model = try await model(width: 400, height: 300)
        model.select(.square)
        let frame = model.cropFrame
        model.applyCrop()
        XCTAssertEqual(model.size, PixelSize(width: 300, height: 300))
        XCTAssertEqual(model.ratio, .free)
        XCTAssertFalse(model.canCrop)

        model.undo()
        XCTAssertEqual(model.size, PixelSize(width: 400, height: 300))
        XCTAssertEqual(model.cropFrame, frame)
        XCTAssertEqual(model.ratio, .square)
        XCTAssertFalse(model.canUndo)

        model.redo()
        XCTAssertEqual(model.size, PixelSize(width: 300, height: 300))
        XCTAssertFalse(model.canRedo)
    }

    func testNewChangeClearsRedoAndNewImageClearsHistory() async throws {
        let model = try await model(width: 400, height: 300)
        model.rotate(.right)
        model.undo()
        XCTAssertTrue(model.canRedo)
        model.rotate(.left)
        XCTAssertFalse(model.canRedo)
        await model.open(try png(width: 10, height: 10))
        XCTAssertFalse(model.canUndo)
        XCTAssertEqual(model.edit, ImageEdit())
        XCTAssertEqual(model.cropFrame, CGRect(x: 0, y: 0, width: 10, height: 10))
    }

    func testRotationTurnsTheFrameAlong() async throws {
        let model = try await model(width: 400, height: 300)
        model.select(.sixteenNine)
        model.rotate(.right)
        XCTAssertEqual(model.size, PixelSize(width: 300, height: 400))
        XCTAssertEqual(model.cropFrame.size, CGSize(width: 225, height: 400))
        XCTAssertEqual(model.orientation, .portrait)
        XCTAssertEqual(model.ratio, .sixteenNine)
    }

    func testInfoPlistDeclaresAllReadableTypes() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Support/PicToMe-Info.plist"))
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        let documents = try XCTUnwrap(plist["CFBundleDocumentTypes"] as? [[String: Any]])
        let declared = documents.flatMap { $0["LSItemContentTypes"] as? [String] ?? [] }
        XCTAssertEqual(Set(declared), Set(LoadedImage.readableTypes.map(\.identifier)))
    }
}
