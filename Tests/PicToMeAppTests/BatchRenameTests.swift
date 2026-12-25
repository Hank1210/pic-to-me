import ImageEngine
import ImageIO
import RenameEngine
import UniformTypeIdentifiers
import XCTest
@testable import PicToMeApp

@MainActor
final class BatchRenameTests: XCTestCase {
    private let suite = "PicToMeBatchRenameTests"
    private var root: URL!
    private var folder: URL!
    private var defaults: UserDefaults!
    private var answer: URL?
    private var questions = 0

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        folder = root.appendingPathComponent("Urlaub", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() async throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        defaults.removePersistentDomain(forName: suite)
        try FileManager.default.removeItem(at: root)
    }

    /// `day`: Aufnahmetag im Juli 2026; ohne fehlt das EXIF-Datum.
    private func write(_ name: String, day: Int? = nil, width: Int = 400, height: Int = 300) throws {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let url = folder.appendingPathComponent(name) as CFURL
        let destination = CGImageDestinationCreateWithURL(url, UTType.jpeg.identifier as CFString, 1, nil)!
        var properties: [CFString: Any] = [:]
        if let day {
            let text = String(format: "2026:07:%02d 23:30:00", day)
            properties[kCGImagePropertyExifDictionary] = [kCGImagePropertyExifDateTimeOriginal: text]
        }
        CGImageDestinationAddImage(destination, context.makeImage()!, properties as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }

    private func makeModel() -> ImageModel {
        ImageModel(defaults: defaults, historyFile: root.appendingPathComponent("verlauf/last.json")) { [unowned self] _, _ in
            questions += 1
            return answer
        }
    }

    private func openBatch(_ mode: BatchMode = .rename, in model: ImageModel) async throws -> BatchModel {
        await model.openBatch([folder], mode: mode)
        let batch = try XCTUnwrap(model.batch)
        await batch.loadPreviews()
        return batch
    }

    private func run(_ batch: BatchModel) async {
        batch.start()
        await batch.finish()
    }

    private func names(_ url: URL? = nil) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: (url ?? folder).path).sorted()
    }

    func testRenamesByCaptureDateAndUndoes() async throws {
        try write("a.JPG", day: 3)
        try write("b.jpg", day: 1)
        let model = makeModel()
        let batch = try await openBatch(in: model)
        batch.rename.rules.pattern = "{datum}-{nr}"
        batch.use(.captureDate)
        XCTAssertEqual(batch.plan.entries.map(\.newName), ["2026-07-01-001.jpg", "2026-07-03-002.jpg"])
        await run(batch)
        XCTAssertEqual(try names(), ["2026-07-01-001.jpg", "2026-07-03-002.jpg"])
        XCTAssertEqual(batch.renamedCount, 2)
        XCTAssertEqual(batch.pendingCount, 0, "Noch einmal ausführen ändert nichts")
        XCTAssertNil(batch.message)

        await batch.undoRename()
        XCTAssertEqual(try names(), ["a.JPG", "b.jpg"])
        XCTAssertEqual(batch.items.map(\.url.lastPathComponent), ["b.jpg", "a.JPG"])
        XCTAssertFalse(batch.canUndoRename)
        XCTAssertNil(model.renameHistory.last)
    }

    func testUndoAfterRestart() async throws {
        try write("a.jpg")
        let batch = try await openBatch(in: makeModel())
        batch.rename.rules.pattern = "neu"
        await run(batch)
        XCTAssertEqual(try names(), ["neu.jpg"])

        let restarted = makeModel()
        XCTAssertEqual(restarted.renameHistory.last?.moves.count, 1)
        // ⌘Z in einer neuen Liste darf die alte Umbenennung nicht treffen.
        let other = try await openBatch(in: restarted)
        XCTAssertFalse(other.canUndoRename)
        restarted.closeBatch()
        await restarted.undoLastRename()
        XCTAssertEqual(try names(), ["a.jpg"])
    }

    func testUndoRefusesChangedFiles() async throws {
        try write("a.jpg")
        try write("b.jpg")
        let model = makeModel()
        let batch = try await openBatch(in: model)
        batch.rename.rules.pattern = "neu-{nr}"
        await run(batch)
        try Data("anders".utf8).write(to: folder.appendingPathComponent("neu-002.jpg"))
        await batch.undoRename()
        XCTAssertEqual(try names(), ["neu-001.jpg", "neu-002.jpg"])
        XCTAssertNotNil(batch.message)
        XCTAssertNotNil(model.renameHistory.last)
    }

    func testConflictsBlockUntilNumbered() async throws {
        try write("a.jpg")
        try write("b.jpg")
        try Data().write(to: folder.appendingPathComponent("foto.txt"))
        let batch = try await openBatch(in: makeModel())
        batch.rename.rules.pattern = "foto"
        XCTAssertEqual(batch.plan.issueCount, 2)
        await run(batch)
        XCTAssertEqual(try names(), ["a.jpg", "b.jpg", "foto.txt"])
        batch.rename.rules.numbersConflicts = true
        await run(batch)
        XCTAssertEqual(try names(), ["foto-2.jpg", "foto.jpg", "foto.txt"])
    }

    func testForeignFileAppearingLaterIsNotOverwritten() async throws {
        try write("a.jpg")
        let batch = try await openBatch(in: makeModel())
        batch.rename.rules.pattern = "neu"
        XCTAssertTrue(batch.plan.isExecutable)
        let foreign = folder.appendingPathComponent("neu.jpg")
        try Data("fremd".utf8).write(to: foreign)
        await run(batch)
        XCTAssertEqual(try Data(contentsOf: foreign), Data("fremd".utf8))
        XCTAssertEqual(try names(), ["a.jpg", "neu.jpg"])
        XCTAssertFalse(batch.plan.isExecutable)
    }

    func testMissingPermissionAsksOnceAndCancelChangesNothing() async throws {
        try write("a.jpg")
        try write("b.jpg")
        let model = makeModel()
        let batch = try await openBatch(in: model)
        batch.rename.rules.pattern = "neu-{nr}"
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        await run(batch)
        XCTAssertEqual(questions, 1)
        XCTAssertEqual(try names(), ["a.jpg", "b.jpg"])
        XCTAssertNil(model.renameHistory.last)
        XCTAssertNil(batch.message)
    }

    func testCopiesIntoFolderKeepOriginals() async throws {
        try write("a.jpg")
        let target = root.appendingPathComponent("ziel")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let batch = try await openBatch(in: makeModel())
        batch.use(makesCopies: true)
        XCTAssertFalse(batch.rename.makesCopies, "Ohne Ordner bleibt es beim Umbenennen")
        answer = target
        batch.use(makesCopies: true)
        batch.rename.rules.pattern = "{ordner}-{nr}"
        await run(batch)
        XCTAssertEqual(try names(), ["a.jpg"])
        XCTAssertEqual(try names(target), ["Urlaub-001.jpg"])
        XCTAssertEqual(batch.pendingCount, 0)
        XCTAssertTrue(batch.plan.isExecutable, "Die eigene Kopie ist kein Konflikt")
        batch.rename.rules.pattern = "x"
        XCTAssertEqual(batch.pendingCount, 1)
    }

    func testBothUsesOutputSizeAndFormat() async throws {
        try write("a.jpg", width: 400, height: 300)
        let batch = try await openBatch(.both, in: makeModel())
        batch.use(longerSide: 200)
        batch.settings.options.format = .png
        batch.rename.rules.pattern = "{name}-{breite}x{höhe}"
        await run(batch)
        XCTAssertEqual(try names(), ["a-200x150.png", "a.jpg"])
        let size = try LoadedImage.load(from: folder.appendingPathComponent("a-200x150.png")).size
        XCTAssertEqual(size, PixelSize(width: 200, height: 150))
        XCTAssertEqual(batch.pendingCount, 0)
        XCTAssertNil(batch.renamedCount)
    }

    func testManualOrderDecidesNumbers() async throws {
        for name in ["a.jpg", "b.jpg", "c.jpg"] { try write(name) }
        let batch = try await openBatch(in: makeModel())
        batch.rename.rules.pattern = "{name}{nr}"
        batch.rename.rules.digits = 1
        batch.move(from: [2], to: 0)
        XCTAssertEqual(batch.plan.entries.map(\.newName), ["c1.jpg", "a2.jpg", "b3.jpg"])
        batch.move(from: [0], to: 3)
        XCTAssertEqual(batch.plan.entries.map(\.newName), ["a1.jpg", "b2.jpg", "c3.jpg"])
        XCTAssertEqual(batch.rename.sort, .manual)
    }

    func testSingleImageFollowsItsNewName() async throws {
        try write("a.jpg")
        let model = makeModel()
        await model.open([folder.appendingPathComponent("a.jpg")])
        await model.startRenaming()
        let batch = try XCTUnwrap(model.batch)
        XCTAssertEqual(batch.mode, .rename)
        await batch.loadPreviews()
        batch.rename.rules.pattern = "neu"
        await run(batch)
        model.closeBatch()
        XCTAssertEqual(model.title, "neu.jpg")
        await model.undoLastRename()
        XCTAssertEqual(model.title, "a.jpg")
    }

    func testSettingsAndTemplatesPersist() {
        let settings = RenameSettings(defaults: defaults)
        settings.rules.pattern = "{datum}"
        settings.saveTemplate(named: "Datum")
        settings.rules.pattern = "{nr}"
        settings.sort = .captureDate
        let again = RenameSettings(defaults: defaults)
        XCTAssertEqual(again.rules.pattern, "{nr}")
        XCTAssertEqual(again.sort, .captureDate)
        XCTAssertEqual(again.templates.map(\.rules.pattern), ["{datum}"])
    }

    /// Abnahmekriterium: 200 Fotos, Vorschau ohne spürbare Verzögerung, ⌘Z stellt alles wieder her.
    func test200Photos() async throws {
        for index in 0..<200 { try write("IMG_\(index).jpg", day: index % 28 + 1, width: 40, height: 30) }
        let before = try names()
        let batch = try await openBatch(in: makeModel())
        batch.rename.rules.pattern = "{datum}-{nr}"
        let clock = ContinuousClock()
        let time = clock.measure { XCTAssertTrue(batch.plan.isExecutable) }
        print("Vorschau für 200 Fotos:", time)
        XCTAssertLessThan(time, .milliseconds(100))
        await run(batch)
        XCTAssertEqual(try Set(names()).intersection(before), [])
        await batch.undoRename()
        XCTAssertEqual(try names(), before)
    }
}
