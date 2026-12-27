import AppKit
import ImageEngine
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import PicToMeApp

@MainActor
final class SavingTests: XCTestCase {
    private let suite = "PicToMeSavingTests"
    private var folder: URL!
    private var defaults: UserDefaults!
    /// Antwort auf die Frage nach einem Ordner und Zahl der Fragen.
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

    private func makeModel() -> ImageModel {
        ImageModel(defaults: defaults) { [unowned self] _, _ in
            questions += 1
            return answer
        }
    }

    /// Foto mit Standort, wie von einem Telefon.
    private func photo(width: Int = 400, height: Int = 300) -> Data {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: 0.8, green: 0.4, blue: 0.2, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
        let gps: [CFString: Any] = [kCGImagePropertyGPSLatitude: 19.88, kCGImagePropertyGPSLatitudeRef: "N"]
        CGImageDestinationAddImage(destination, context.makeImage()!,
                                   [kCGImagePropertyGPSDictionary: gps] as CFDictionary)
        CGImageDestinationFinalize(destination)
        return data as Data
    }

    private func open(_ name: String = "strand.jpg", in model: ImageModel) async throws -> URL {
        let url = folder.appendingPathComponent(name)
        try photo().write(to: url)
        await model.open([url])
        return url
    }

    private var files: [String] {
        get throws { try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() }
    }

    func testSavesWebP() async throws {
        let model = makeModel()
        _ = try await open(in: model)
        model.settings.options.format = .webp
        model.usePreset(longerSide: 200)
        await model.updateEstimate(delay: .zero)
        await model.saveCopy()

        XCTAssertNil(model.message)
        XCTAssertEqual(try files, ["strand-200px.webp", "strand.jpg"])
        let data = try Data(contentsOf: XCTUnwrap(model.savedFile?.url))
        XCTAssertEqual(model.estimatedBytes, data.count)
        let saved = try LoadedImage.load(from: data)
        XCTAssertEqual(saved.type, .webP)
        XCTAssertEqual(saved.size, PixelSize(width: 200, height: 150))
        XCTAssertNil(saved.properties[kCGImagePropertyGPSDictionary])

        // Auf Wunsch bleibt der Standort erhalten; die Wahl des Formats gilt auch nach einem Neustart.
        model.settings.options.removesMetadata = false
        await model.saveCopy()
        let kept = try LoadedImage.load(from: XCTUnwrap(model.savedFile?.url))
        XCTAssertNotNil(kept.properties[kCGImagePropertyGPSDictionary])
        XCTAssertEqual(makeModel().settings.options.format, .webp)
    }

    func testSavesWithoutSuffixButNeverOverTheOriginal() async throws {
        let model = makeModel()
        let url = try await open(in: model)
        let original = try Data(contentsOf: url)
        model.settings.naming.usesResizedSuffix = false
        model.settings.naming.usesCroppedSuffix = false
        model.select(.square)
        model.usePreset(longerSide: 200)
        await model.saveCopy()
        model.settings.options.format = .webp
        await model.saveCopy()
        XCTAssertEqual(try files, ["strand-2.jpg", "strand.jpg", "strand.webp"])
        XCTAssertEqual(try Data(contentsOf: url), original)
        // Die Schalter gelten auch nach einem Neustart.
        XCTAssertEqual(makeModel().settings.naming, FileNaming(usesResizedSuffix: false, usesCroppedSuffix: false))
    }

    /// Einstellungen, wie Version 1.0.0 sie gespeichert hat.
    func testKeepsSettingsFromVersion1() {
        let stored = """
        {"options":{"format":"heic","quality":0.6,"removesMetadata":false,"convertsToSRGB":true},
         "naming":{"resizedSuffix":"_{px}","croppedSuffix":"_c"},"location":"besideOriginal","lastPresetSide":800}
        """
        defaults.set(Data(stored.utf8), forKey: "exportSettings")
        let settings = makeModel().settings
        XCTAssertEqual(settings.options, ExportOptions(format: .heic, quality: 0.6, removesMetadata: false))
        XCTAssertEqual(settings.naming, FileNaming(resizedSuffix: "_{px}", croppedSuffix: "_c"))
        XCTAssertEqual(settings.lastPresetSide, 800)
    }

    func testSavesCopyBesideOriginalWithoutTouchingIt() async throws {
        let model = makeModel()
        let url = try await open(in: model)
        let original = try Data(contentsOf: url)
        XCTAssertNotNil(model.loaded?.properties[kCGImagePropertyGPSDictionary])
        // Der Rahmen ist nicht mit Enter übernommen und gilt trotzdem.
        model.select(.sixteenNine)
        model.usePreset(longerSide: 200)
        await model.saveCopy()

        XCTAssertNil(model.message)
        XCTAssertEqual(try files, ["strand-200px.jpg", "strand.jpg"])
        XCTAssertEqual(try Data(contentsOf: url), original)
        let saved = try LoadedImage.load(from: XCTUnwrap(model.savedFile?.url))
        XCTAssertEqual(saved.size, model.outputSize)
        XCTAssertEqual(saved.size.width, 200)
        XCTAssertNil(saved.properties[kCGImagePropertyGPSDictionary])
        XCTAssertEqual(questions, 0)

        await model.saveCopy()
        XCTAssertEqual(try files, ["strand-200px-2.jpg", "strand-200px.jpg", "strand.jpg"])
    }

    func testNames() async throws {
        let model = makeModel()
        _ = try await open(in: model)
        XCTAssertEqual(model.suggestedFileName(.png), "strand.png")
        model.select(.square)
        XCTAssertEqual(model.suggestedFileName(.jpeg), "strand-crop.jpg")
        model.applyCrop()
        XCTAssertEqual(model.suggestedFileName(.jpeg), "strand-crop.jpg")
        model.settings.naming.croppedSuffix = "_klein"
        XCTAssertEqual(model.suggestedFileName(.heic), "strand_klein.heic")
    }

    func testUnchangedImageIsStillACopy() async throws {
        let model = makeModel()
        _ = try await open(in: model)
        await model.saveCopy()
        XCTAssertEqual(try files, ["strand-2.jpg", "strand.jpg"])
    }

    func testPastedImageAsksOnceForAFolder() async throws {
        let model = makeModel()
        await model.open(photo())
        await model.saveCopy()
        XCTAssertEqual(questions, 1)
        XCTAssertNil(model.savedFile, "Abbruch speichert nichts")
        XCTAssertNil(model.message, "Abbruch ist kein Fehler")

        answer = folder
        await model.saveCopy()
        await model.saveCopy()
        XCTAssertEqual(questions, 2)
        XCTAssertEqual(try files.count, 2)

        // Auch nach dem Neustart keine weitere Frage.
        let restarted = makeModel()
        await restarted.open(photo())
        await restarted.saveCopy()
        XCTAssertEqual(questions, 2)
        XCTAssertEqual(try files.count, 3)
    }

    func testFixedFolder() async throws {
        let target = folder.appendingPathComponent("Ziel", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let model = makeModel()
        _ = try await open(in: model)
        model.settings.location = .fixedFolder
        answer = target
        await model.saveCopy()
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: target.path), ["strand.jpg"])
    }

    func testMissingPermissionAsksAndReportsWhenItDoesNotHelp() async throws {
        let model = makeModel()
        _ = try await open(in: model)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        answer = folder
        await model.saveCopy()
        XCTAssertEqual(questions, 1)
        XCTAssertNil(model.savedFile)
        XCTAssertNotNil(model.message)
        XCTAssertFalse(model.isSaving)
    }

    func testSaveAsNeverReplacesTheOriginal() async throws {
        let model = makeModel()
        let url = try await open(in: model)
        let original = try Data(contentsOf: url)
        await model.save(to: url)
        XCTAssertNotNil(model.message)
        XCTAssertEqual(try Data(contentsOf: url), original)

        // Auch nicht über einen anderen Namen derselben Datei.
        let link = folder.appendingPathComponent("link.jpg")
        try FileManager.default.linkItem(at: url, to: link)
        model.message = nil
        await model.save(to: link)
        XCTAssertNotNil(model.message)

        model.message = nil
        let other = folder.appendingPathComponent("neu.jpg")
        await model.save(to: other)
        XCTAssertNil(model.message)
        XCTAssertEqual(model.savedFile?.url, other)
    }

    func testEstimateMatchesTheSavedFile() async throws {
        let model = makeModel()
        _ = try await open(in: model)
        model.usePreset(longerSide: 200)
        await model.updateEstimate(delay: .zero)
        await model.saveCopy()
        let size = try XCTUnwrap(model.savedFile?.url.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        XCTAssertEqual(model.estimatedBytes, size)
    }

    func testSettingsSurviveRestart() {
        let settings = ExportSettings(defaults: defaults)
        XCTAssertTrue(settings.options.removesMetadata)
        settings.options = ExportOptions(format: .heic, quality: 0.6, removesMetadata: false, convertsToSRGB: false)
        settings.naming.resizedSuffix = "_{px}"
        settings.location = .fixedFolder
        settings.fixedFolder = folder
        let restarted = ExportSettings(defaults: defaults)
        XCTAssertEqual(restarted.options, settings.options)
        XCTAssertEqual(restarted.naming, settings.naming)
        XCTAssertEqual(restarted.location, .fixedFolder)
        XCTAssertEqual(restarted.fixedFolder?.path, folder.path)
    }

    func testFolderCoverage() {
        let root = URL(fileURLWithPath: "/a/b", isDirectory: true)
        XCTAssertTrue(FolderAccess.covers(root, root))
        XCTAssertTrue(FolderAccess.covers(root, URL(fileURLWithPath: "/a/b/c")))
        XCTAssertFalse(FolderAccess.covers(root, URL(fileURLWithPath: "/a/bc")))
        XCTAssertFalse(FolderAccess.covers(root, URL(fileURLWithPath: "/a")))
    }
}
