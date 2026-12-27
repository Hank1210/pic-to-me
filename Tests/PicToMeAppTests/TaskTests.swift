import ImageEngine
import XCTest
@testable import PicToMeApp

/// Aufgabenleiste: Aufgabe wählen, wechseln und neu beginnen.
@MainActor
final class TaskTests: XCTestCase {
    private let suite = "PicToMeTaskTests"
    private var folder: URL!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        try FileManager.default.removeItem(at: folder)
    }

    private func makeModel() -> ImageModel {
        ImageModel(defaults: defaults, historyFile: folder.appendingPathComponent("verlauf.json"))
    }

    private func png() throws -> Data {
        let context = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        return try ImageExporter.encode(context.makeImage()!, options: ExportOptions(format: .png))
    }

    private func file(_ name: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try png().write(to: url)
        return url
    }

    func testChosenTaskDecidesWhatHappensToASingleImage() async throws {
        let url = try file("a.png")
        for task in ImageTask.allCases {
            let model = makeModel()
            XCTAssertEqual(model.task, .crop)
            await model.use(task)
            XCTAssertEqual(model.task, task)
            await model.open([url])
            XCTAssertEqual(model.task, task)
            XCTAssertEqual(model.batch?.mode, task.batchMode)
            XCTAssertEqual(model.loaded != nil, task == .crop)
        }
    }

    func testSeveralImagesFollowTheChosenTask() async throws {
        let urls = [try file("a.png"), try file("b.png")]
        let model = makeModel()
        await model.open(urls)
        // Zuschneiden geht nicht mit mehreren; ohne andere Wahl wird skaliert.
        XCTAssertEqual(model.task, .resize)
        XCTAssertFalse(model.canUse(.crop))
        XCTAssertNotNil(model.reasonAgainst(.crop))
        await model.use(.crop)
        XCTAssertEqual(model.batch?.items.count, 2)

        await model.use(.both)
        model.startOver()
        await model.open(urls)
        XCTAssertEqual(model.batch?.mode, .both)
    }

    func testSwitchingTakesTheImageAlongAndKeepsItsCrop() async throws {
        let model = makeModel()
        let url = try file("a.png")
        await model.open([url])
        model.select(.square)
        model.applyCrop()
        await model.use(.rename)
        XCTAssertEqual(model.batch?.items.map(\.url), [url])
        await model.use(.both)
        XCTAssertEqual(model.batch?.mode, .both)
        await model.use(.crop)
        XCTAssertNil(model.batch)
        XCTAssertEqual(model.size, PixelSize(width: 30, height: 30))
        XCTAssertTrue(model.canUndo)
    }

    func testOnlyImageOfAListCanBeCropped() async throws {
        let model = makeModel()
        let first = try file("a.png"), second = try file("b.png")
        await model.open([first, second])
        let batch = try XCTUnwrap(model.batch)
        batch.remove([batch.items[0].id])
        await model.use(.crop)
        XCTAssertNil(model.batch)
        XCTAssertEqual(model.sourceURL?.lastPathComponent, "b.png")
        XCTAssertNotNil(model.image)
    }

    func testUnreadableImageKeepsTheList() async throws {
        let url = folder.appendingPathComponent("kaputt.png")
        try Data("kein Bild".utf8).write(to: url)
        let model = makeModel()
        await model.use(.rename)
        await model.open([url])
        await model.use(.crop)
        XCTAssertNotNil(model.message)
        XCTAssertEqual(model.batch?.items.count, 1)
        XCTAssertEqual(model.task, .rename)
    }

    func testPastedImageCanOnlyBeCropped() async throws {
        let model = makeModel()
        await model.open(try png())
        for task in ImageTask.allCases where task != .crop {
            XCTAssertFalse(model.canUse(task))
            await model.use(task)
            XCTAssertNil(model.batch)
        }
        XCTAssertEqual(model.task, .crop)
    }

    func testStartOverClearsImageAndListButNoFiles() async throws {
        let model = makeModel()
        XCTAssertFalse(model.canStartOver)
        let url = try file("a.png")
        await model.open([url])
        model.select(.square)
        model.applyCrop()
        model.startOver()
        XCTAssertNil(model.image)
        XCTAssertNil(model.sourceURL)
        XCTAssertNil(model.outputSize)
        XCTAssertFalse(model.canUndo)
        XCTAssertFalse(model.canStartOver)
        XCTAssertEqual(model.edit, ImageEdit())
        XCTAssertEqual(model.title, AppIdentity.name)

        // Ein Bild und danach eine Liste: Beides ist weg, das nächste Bild beginnt frisch.
        await model.open([url])
        await model.open([folder])
        model.startOver()
        XCTAssertNil(model.batch)
        XCTAssertNil(model.loaded)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        await model.use(.crop)
        await model.open([url])
        XCTAssertEqual(model.size, PixelSize(width: 40, height: 30))
    }
}
