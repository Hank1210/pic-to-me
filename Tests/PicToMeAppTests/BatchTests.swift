import ImageEngine
import XCTest
@testable import PicToMeApp

@MainActor
final class BatchTests: XCTestCase {
    private let suite = "PicToMeBatchTests"
    private var folder: URL!
    private var defaults: UserDefaults!
    private var answer: URL?
    private var questions = 0

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() async throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        defaults.removePersistentDomain(forName: suite)
        try FileManager.default.removeItem(at: folder)
    }

    private func write(_ name: String, width: Int = 400, height: Int = 300, _ format: ExportFormat = .jpeg) throws {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        try ImageExporter.encode(context.makeImage()!, options: ExportOptions(format: format))
            .write(to: folder.appendingPathComponent(name))
    }

    private func openBatch() async throws -> BatchModel {
        let model = ImageModel(defaults: defaults) { [unowned self] _, _ in
            questions += 1
            return answer
        }
        await model.open([folder])
        return try XCTUnwrap(model.batch)
    }

    private var files: Set<String> { get throws { Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)) } }

    func testResizesAllAndNeverUpscales() async throws {
        try write("gross.jpg")
        try write("hoch.png", width: 300, height: 600, .png)
        try write("klein.jpg", width: 100, height: 50)
        let batch = try await openBatch()
        await batch.loadPreviews()
        batch.use(longerSide: 200)
        XCTAssertEqual(batch.smallerCount, 1)
        batch.start()
        await batch.finish()

        XCTAssertEqual(try files, ["gross.jpg", "hoch.png", "klein.jpg",
                                   "gross-200px.jpg", "hoch-200px.jpg", "klein-100px.jpg"])
        let tall = try LoadedImage.load(from: folder.appendingPathComponent("hoch-200px.jpg"))
        XCTAssertEqual(tall.size, PixelSize(width: 100, height: 200))
        XCTAssertEqual(batch.savedURLs.count, 3)
        XCTAssertEqual(batch.completedInRun, 3)
        XCTAssertFalse(batch.isRunning)
        XCTAssertEqual(questions, 0)
    }

    func testWebPReportsImagesThatAreTooLarge() async throws {
        try write("breit.png", width: 16384, height: 4, .png)
        try write("normal.jpg")
        let batch = try await openBatch()
        batch.use(longerSide: nil)
        batch.settings.options.format = .webp
        batch.start()
        await batch.finish()
        XCTAssertEqual(try files, ["breit.png", "normal.jpg", "normal.webp"])
        let reasons = batch.items.compactMap { item -> String? in
            if case .failed(let reason) = item.status { reason } else { nil }
        }
        XCTAssertEqual(reasons.count, 1)
        XCTAssertTrue(reasons[0].contains("16383") && reasons[0].contains("WebP"), reasons[0])
    }

    func testBrokenImageDoesNotStopTheOthers() async throws {
        try write("a.jpg")
        try Data("kein Bild".utf8).write(to: folder.appendingPathComponent("b.jpg"))
        try write("c.jpg")
        let batch = try await openBatch()
        batch.start()
        await batch.finish()
        XCTAssertEqual(batch.savedURLs.count, 2)
        XCTAssertEqual(batch.failedCount, 1)
        // Ein neuer Start versucht nur das fehlgeschlagene Bild noch einmal.
        XCTAssertEqual(batch.pendingCount, 1)
        batch.start()
        await batch.finish()
        XCTAssertEqual(try files.count, 5)
    }

    func testChangedSettingsMakeFinishedImagesPendingAgain() async throws {
        try write("a.jpg")
        try write("b.jpg")
        let batch = try await openBatch()
        batch.use(longerSide: 200)
        batch.start()
        await batch.finish()
        XCTAssertEqual(batch.pendingCount, 0)
        batch.settings.options.format = .png
        XCTAssertEqual(batch.pendingCount, 2)
        batch.start()
        await batch.finish()
        XCTAssertTrue(try files.isSuperset(of: ["a-200px.jpg", "a-200px.png", "b-200px.png"]))
    }

    func testSameNameWithDifferentExtensionGetsANumber() async throws {
        try write("a.jpg")
        try write("a.png", .png)
        let batch = try await openBatch()
        batch.use(longerSide: 200)
        batch.start()
        await batch.finish()
        XCTAssertTrue(try files.isSuperset(of: ["a-200px.jpg", "a-200px-2.jpg"]))
    }

    func testAsksOncePerFolderAndCancelStartsNothing() async throws {
        for name in ["a.jpg", "b.jpg", "c.jpg"] { try write(name) }
        let batch = try await openBatch()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        batch.start()
        await batch.finish()
        XCTAssertEqual(questions, 1)
        XCTAssertEqual(batch.pendingCount, 3)
        XCTAssertEqual(batch.failedCount, 0)

        // Ein anderer Ordner als Antwort gilt für alle Bilder.
        let other = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: other) }
        answer = other
        batch.start()
        await batch.finish()
        XCTAssertEqual(questions, 2)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: other.path).count, 3)
    }

    func testCancelKeepsTheRestPending() async throws {
        for index in 0..<30 { try write("bild\(index).jpg", width: 1200, height: 900) }
        let batch = try await openBatch()
        batch.use(longerSide: 1000)
        batch.start()
        while batch.completedInRun < 2 { try await Task.sleep(for: .milliseconds(1)) }
        batch.cancel()
        await batch.finish()
        XCTAssertFalse(batch.isRunning)
        XCTAssertGreaterThan(batch.pendingCount, 0)
        XCTAssertEqual(batch.pendingCount + batch.savedURLs.count, 30)
        XCTAssertEqual(try files.count, 30 + batch.savedURLs.count)
        XCTAssertFalse(batch.items.contains { $0.status == .working })

        batch.start()
        await batch.finish()
        XCTAssertEqual(try files.count, 60)
    }

    func testAddAndRemove() async throws {
        try write("a.jpg")
        try write("b.jpg")
        let batch = try await openBatch()
        batch.add(ImageFiles.collect([folder]), roots: [])
        XCTAssertEqual(batch.items.count, 2, "Doppelte kommen nicht noch einmal dazu")
        batch.remove([batch.items[0].id])
        XCTAssertEqual(batch.items.map(\.url.lastPathComponent), ["b.jpg"])
    }
}
