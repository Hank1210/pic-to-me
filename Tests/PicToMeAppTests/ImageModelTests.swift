import AppKit
import ImageEngine
import UniformTypeIdentifiers
import XCTest
@testable import PicToMeApp

@MainActor
final class ImageModelTests: XCTestCase {
    private var folder: URL!
    private var pasteboard: NSPasteboard!
    private var defaults: UserDefaults!
    private let suite = "PicToMeAppTests"

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Eigene Ablage, damit die Tests die des Nutzers nicht anfassen.
        pasteboard = NSPasteboard.withUniqueName()
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() async throws {
        pasteboard.releaseGlobally()
        defaults.removePersistentDomain(forName: suite)
        try FileManager.default.removeItem(at: folder)
    }

    private func makeModel() -> ImageModel { ImageModel(defaults: defaults) }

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
        let model = makeModel()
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
        let model = makeModel()
        let url = try file("a.png", png(width: 30, height: 20))
        await model.open([url])
        await model.open([try file("b.png", Data("kein Bild".utf8))])
        XCTAssertNotNil(model.message)
        XCTAssertEqual(model.sourceURL, url)
        XCTAssertEqual(model.loaded?.size, PixelSize(width: 30, height: 20))
        XCTAssertFalse(model.isLoading)
    }

    func testMissingFileShowsMessage() async {
        let model = makeModel()
        await model.open([folder.appendingPathComponent("fehlt.png")])
        XCTAssertNotNil(model.message)
        XCTAssertNil(model.loaded)
    }

    func testSeveralFilesOrAFolderStartTheBatchMode() async throws {
        let a = try file("a.png", png(width: 3, height: 2))
        let b = try file("b.png", png(width: 3, height: 2))
        for urls in [[a, b], [folder!]] {
            let model = makeModel()
            await model.open(urls)
            XCTAssertEqual(model.batch?.items.map(\.url.lastPathComponent), ["a.png", "b.png"])
            XCTAssertNil(model.loaded)
            model.closeBatch()
            XCTAssertNil(model.batch)
        }
    }

    func testFolderWithoutImagesShowsMessage() async throws {
        _ = try file("text.txt", Data("Text".utf8))
        let model = makeModel()
        await model.open([folder])
        XCTAssertNotNil(model.message)
        XCTAssertNil(model.batch)
    }

    func testPastesImageData() async throws {
        let model = makeModel()
        pasteboard.declareTypes([.png], owner: nil)
        pasteboard.setData(try png(width: 50, height: 40), forType: .png)
        await model.paste(from: pasteboard)
        XCTAssertEqual(model.loaded?.size, PixelSize(width: 50, height: 40))
        XCTAssertNil(model.sourceURL)
    }

    func testPastePrefersFileOverItsIcon() async throws {
        let model = makeModel()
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
        let model = makeModel()
        pasteboard.clearContents()
        pasteboard.setString("Text", forType: .string)
        await model.paste(from: pasteboard)
        XCTAssertNotNil(model.message)
    }

    // MARK: Zuschneiden

    private func model(width: Int, height: Int) async throws -> ImageModel {
        let model = makeModel()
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

    func testResetRemovesTheAppliedCropInASecondStep() async throws {
        let model = try await model(width: 400, height: 300)
        XCTAssertFalse(model.canResetCrop)
        // Zweimal zugeschnitten und dazwischen gedreht: Zurücksetzen geht bis zum ganzen Bild.
        model.select(.square)
        model.applyCrop()
        model.rotate(.right)
        model.select(.sixteenNine)
        model.applyCrop()
        model.usePreset(longerSide: 100)
        let cropped = model.size

        // Erste Stufe: nur der neue Rahmen, der übernommene Zuschnitt bleibt.
        model.select(.square)
        XCTAssertFalse(model.resetRestoresImage)
        model.resetCrop()
        XCTAssertEqual(model.size, cropped)
        XCTAssertFalse(model.canCrop)

        // Zweite Stufe: das ganze Bild, weiterhin gedreht und mit der gewählten Größe.
        XCTAssertTrue(model.resetRestoresImage)
        model.resetCrop()
        XCTAssertEqual(model.size, PixelSize(width: 300, height: 400))
        XCTAssertEqual(model.cropFrame, CGRect(x: 0, y: 0, width: 300, height: 400))
        XCTAssertEqual(model.outputSize, PixelSize(width: 75, height: 100))
        XCTAssertFalse(model.canResetCrop)

        model.undo()
        XCTAssertEqual(model.size, cropped)
        XCTAssertTrue(model.canResetCrop)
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

    // MARK: Skalieren

    func testWidthAndHeightAreCoupledUntilUnlocked() async throws {
        let model = try await model(width: 400, height: 300)
        XCTAssertFalse(model.isResized)
        model.setWidth(200)
        XCTAssertEqual(model.outputSize, PixelSize(width: 200, height: 150))
        model.setHeight(75)
        XCTAssertEqual(model.outputSize, PixelSize(width: 100, height: 75))
        XCTAssertEqual(model.outputPercent, 25)

        model.toggleProportions()
        model.setWidth(300)
        XCTAssertEqual(model.outputSize, PixelSize(width: 300, height: 75))
        XCTAssertNil(model.outputPercent)
        model.toggleProportions()
        XCTAssertEqual(model.outputSize, PixelSize(width: 300, height: 225))
    }

    func testOutputFollowsTheCropFrame() async throws {
        let model = try await model(width: 4000, height: 3000)
        model.usePreset(longerSide: 1200)
        XCTAssertEqual(model.outputSize, PixelSize(width: 1200, height: 900))
        model.select(.sixteenNine)
        XCTAssertEqual(model.outputSize, PixelSize(width: 1200, height: 675))
        model.applyCrop()
        XCTAssertEqual(model.outputSize, PixelSize(width: 1200, height: 675))
        model.rotate(.right)
        XCTAssertEqual(model.outputSize, PixelSize(width: 675, height: 1200))
    }

    func testRotationSwapsTypedWidth() async throws {
        let model = try await model(width: 400, height: 300)
        model.setWidth(200)
        model.rotate(.left)
        XCTAssertEqual(model.outputSize, PixelSize(width: 150, height: 200))
    }

    func testUpscalingWarns() async throws {
        let model = try await model(width: 400, height: 300)
        model.usePreset(longerSide: 400)
        XCTAssertFalse(model.isUpscaling)
        model.setPercent(101)
        XCTAssertTrue(model.isUpscaling)
        // Unsinnig große Werte werden nicht übernommen.
        let before = model.outputSize
        model.setWidth(ResizeSpec.maximumSide + 1)
        XCTAssertEqual(model.outputSize, before)
    }

    func testTypingIsOneUndoStepAndEscapeDiscardsIt() async throws {
        let model = try await model(width: 400, height: 300)
        model.beginFieldEdit()
        for width in [1, 12, 120] { model.setWidth(width) }
        model.endFieldEdit()
        model.undo()
        XCTAssertEqual(model.resize, .original)
        XCTAssertFalse(model.canUndo)

        model.usePreset(longerSide: 200)
        model.beginFieldEdit()
        model.setWidth(5)
        model.setWidth(50)
        model.cancelFieldEdit()
        XCTAssertEqual(model.resize, .longerSide(200))
        XCTAssertFalse(model.isEditingField)
        // Ohne Eingabe darf Esc nichts zurücknehmen.
        model.beginFieldEdit()
        model.cancelFieldEdit()
        XCTAssertEqual(model.resize, .longerSide(200))
    }

    func testPresetDuringTypingIsItsOwnStep() async throws {
        let model = try await model(width: 400, height: 300)
        model.beginFieldEdit()
        model.setWidth(120)
        model.usePreset(longerSide: 200)
        model.undo()
        XCTAssertEqual(model.resize, .width(120))
        model.undo()
        XCTAssertEqual(model.resize, .original)
    }

    func testLastPresetIsRememberedButNeverUpscales() async throws {
        let first = try await model(width: 400, height: 300)
        first.usePreset(longerSide: 200)
        let second = try await model(width: 1000, height: 500)
        XCTAssertEqual(second.outputSize, PixelSize(width: 200, height: 100))
        let small = try await model(width: 100, height: 50)
        XCTAssertEqual(small.resize, .original)
        second.useOriginalSize()
        let third = try await model(width: 1000, height: 500)
        XCTAssertEqual(third.resize, .original)
    }

    func testCustomPresetsSurviveRestart() async throws {
        let model = try await model(width: 400, height: 300)
        model.save(SizePreset(name: "Blog", longerSide: 300, format: .jpeg, quality: 0.5))
        model.save(SizePreset(name: "Blog", longerSide: 200, format: .heic, quality: 0.7))
        model.save(SizePreset(name: "Shop", longerSide: 100, format: .png, quality: 1))
        model.use(model.customPresets[0])
        XCTAssertEqual(model.outputSize?.longerSide, 200)
        XCTAssertEqual(model.settings.options.format, .heic)
        XCTAssertEqual(model.settings.options.quality, 0.7)

        let restarted = makeModel()
        XCTAssertEqual(restarted.customPresets.map(\.name), ["Blog", "Shop"])
        restarted.delete(restarted.customPresets[0])
        XCTAssertEqual(makeModel().customPresets.map(\.name), ["Shop"])
    }

    func testInfoPlistDeclaresAllReadableTypes() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("Support/PicToMe-Info.plist"))
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        let documents = try XCTUnwrap(plist["CFBundleDocumentTypes"] as? [[String: Any]])
        let declared = documents.flatMap { $0["LSItemContentTypes"] as? [String] ?? [] }
        XCTAssertEqual(Set(declared), Set(LoadedImage.readableTypes.map(\.identifier) + ["public.folder"]))
    }
}
