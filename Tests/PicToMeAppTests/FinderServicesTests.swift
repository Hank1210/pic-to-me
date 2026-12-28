import AppKit
import ImageEngine
import XCTest
@testable import PicToMeApp

@MainActor
final class FinderServicesTests: XCTestCase {
    private let suite = "PicToMeServicesTests"
    private var folder: URL!
    private var model: ImageModel!
    private var services: FinderServices!
    private var windowShown = 0
    private var idle = 0

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        model = ImageModel(defaults: defaults, historyFile: folder.appendingPathComponent("last.json")) { _, _ in nil }
        services = FinderServices(model: model, showWindow: { [unowned self] in windowShown += 1 },
                                  becameIdle: { [unowned self] in idle += 1 })
    }

    override func tearDown() async throws {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        try FileManager.default.removeItem(at: folder)
    }

    private func write(_ names: String...) throws -> [URL] {
        let context = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let data = try ImageExporter.encode(context.makeImage()!, options: ExportOptions(format: .jpeg))
        return try names.map {
            let url = folder.appendingPathComponent($0)
            try data.write(to: url)
            return url
        }
    }

    private func pasteboard(_ urls: [URL]) -> NSPasteboard {
        let pasteboard = NSPasteboard.withUniqueName()
        pasteboard.clearContents()
        pasteboard.writeObjects(urls as [NSURL])
        return pasteboard
    }

    private var files: Set<String> { get throws { Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)) } }

    /// Ein Tippfehler in der Info.plist fiele sonst erst beim Rechtsklick auf.
    func testInfoPlistNamesExistingMethodsAndTranslations() throws {
        let support = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Support")
        let info = try XCTUnwrap(NSDictionary(contentsOf: support.appendingPathComponent("PicToMe-Info.plist")))
        let english = try XCTUnwrap(NSDictionary(contentsOf: support.appendingPathComponent("en.lproj/ServicesMenu.strings")))
        let entries = try XCTUnwrap(info["NSServices"] as? [[String: Any]])
        XCTAssertEqual(entries.count, 2)
        for entry in entries {
            let message = try XCTUnwrap(entry["NSMessage"] as? String)
            XCTAssertTrue(services.responds(to: Selector(message + ":userData:error:")), message)
            let title = try XCTUnwrap((entry["NSMenuItem"] as? [String: String])?["default"])
            XCTAssertNotNil(english[title], title)
        }
    }

    func testResizeUsesLastSizeWithoutTouchingTheWindow() async throws {
        model.settings.lastPresetSide = 200
        var error: NSString = ""
        services.resizeImages(pasteboard(try write("a.jpg", "b.jpg")), userData: "", error: &error)
        XCTAssertTrue(services.isBusy)
        while services.isBusy { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(try files, ["a.jpg", "b.jpg", "a-200px.jpg", "b-200px.jpg"])
        XCTAssertNil(model.batch)
        XCTAssertEqual(windowShown, 0)
        XCTAssertEqual(idle, 1)
        XCTAssertEqual(error, "")
    }

    func testResizeReportsFailures() async throws {
        let good = try write("a.jpg")
        let broken = folder.appendingPathComponent("b.jpg")
        try Data("kein Bild".utf8).write(to: broken)
        let message = await services.resize(good + [broken])
        XCTAssertTrue(try XCTUnwrap(message).contains("b.jpg"))
        XCTAssertEqual(try files.count, 3)
        let text = folder.appendingPathComponent("c.txt")
        try Data().write(to: text)
        let nothing = await services.resize([text])
        XCTAssertEqual(nothing, ImageModel.noImagesMessage)
    }

    func testRenameStartsANewListWithTheSelection() async throws {
        let urls = try write("a.jpg", "b.jpg", "c.jpg")
        await model.openBatch([urls[0], urls[1]])
        var error: NSString = ""
        services.renameImages(pasteboard([urls[2]]), userData: "", error: &error)
        while model.batch?.mode != .rename { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(model.batch?.items.map(\.url.lastPathComponent), ["c.jpg"])
        XCTAssertEqual(windowShown, 1)
    }

    func testEmptyPasteboardIsReported() {
        var error: NSString = ""
        services.resizeImages(pasteboard([]), userData: "", error: &error)
        XCTAssertNotEqual(error, "")
        XCTAssertFalse(services.isBusy)
    }

    /// Nur ein Start für einen Dienst verbirgt das Fenster, nicht der Start nach einem Absturz.
    func testRecognizesServiceLaunch() {
        func launch(_ reason: Int?) -> NSAppleEventDescriptor {
            let event = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEOpenApplication),
                                               targetDescriptor: nil, returnID: AEReturnID(kAutoGenerateReturnID),
                                               transactionID: AETransactionID(kAnyTransactionID))
            if let reason {
                event.setParam(.init(enumCode: OSType(reason)), forKeyword: AEKeyword(keyAEPropData))
            }
            return event
        }
        XCTAssertTrue(AppDelegate.isServiceLaunch(launch(Int(keyAELaunchedAsServiceItem))))
        XCTAssertFalse(AppDelegate.isServiceLaunch(launch(Int(keyAELaunchedAsLogInItem))))
        XCTAssertFalse(AppDelegate.isServiceLaunch(launch(nil)))
        XCTAssertFalse(AppDelegate.isServiceLaunch(nil))
    }
}
