import AppKit
import ImageEngine
import SwiftUI
import ToMeKit
import XCTest
@testable import PicToMeApp

/// Hineinziehen ins echte Fenster: Dateien müssen als Dateien ankommen, nicht nur als Bilddaten.
@MainActor
final class DropTests: XCTestCase {
    private let suite = "PicToMeDropTests"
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

    func testDroppedFileFollowsTheChosenTask() async throws {
        let url = try file("a.png")
        for newDesign in [false, true] {
            for task in ImageTask.allCases {
                let model = try await drop([url as NSURL], choosing: task, newDesign: newDesign)
                XCTAssertEqual(model.task, task)
                XCTAssertEqual(model.batch?.items.map(\.url.lastPathComponent), task == .crop ? nil : ["a.png"])
                if task == .crop { XCTAssertEqual(model.sourceURL?.lastPathComponent, "a.png") }
                XCTAssertTrue(ImageTask.allCases.allSatisfy(model.canUse))
            }
        }
    }

    func testDropsSeveralFilesAndFolders() async throws {
        let urls = [try file("a.png"), try file("b.png")]
        let several = try await drop(urls.map { $0 as NSURL }, choosing: .rename)
        XCTAssertEqual(several.batch?.items.count, 2)
        XCTAssertEqual(several.task, .rename)
        let whole = try await drop([folder as NSURL], choosing: .both)
        XCTAssertEqual(whole.batch?.items.count, 2)
        XCTAssertEqual(whole.task, .both)
    }

    func testDroppedDataOpensWithoutAFile() async throws {
        let item = NSPasteboardItem()
        item.setData(try png(), forType: .png)
        let model = try await drop([item], choosing: .resize)
        XCTAssertNotNil(model.image)
        XCTAssertNil(model.fileURL)
        XCTAssertEqual(model.task, .resize)
    }

    /// Zieht Inhalte in ein Fenster, das nie erscheint, und wartet, bis etwas geöffnet ist.
    private func drop(_ content: [NSPasteboardWriting], choosing task: ImageTask,
                      newDesign: Bool = false) async throws -> ImageModel {
        let model = ImageModel(defaults: defaults, historyFile: folder.appendingPathComponent("verlauf.json"))
        let shell = ToMeShellState(defaults: defaults)
        shell.usesNewDesign = newDesign
        shell.toolbarID = UUID().uuidString
        await model.use(task)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: ToMeTokens.defaultWindow),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentViewController = NSHostingController(rootView: MainView(model: model, shell: shell))
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(300))

        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.writeObjects(content)
        let drag = FakeDrag(pasteboard, over: window)
        let accepted = Self.targets(in: try XCTUnwrap(window.contentView?.superview)).contains { view in
            guard view.draggingEntered(drag) != [], view.prepareForDragOperation(drag),
                  view.performDragOperation(drag) else { return false }
            view.concludeDragOperation(drag)
            return true
        }
        XCTAssertTrue(accepted)
        for _ in 0..<100 where model.loaded == nil && model.batch == nil { try await Task.sleep(for: .milliseconds(30)) }
        return model
    }

    /// Alle Ansichten, die etwas annehmen, außer Textfeldern.
    private static func targets(in view: NSView) -> [NSView] {
        (view.registeredDraggedTypes.isEmpty || view is NSTextField ? [] : [view]) + view.subviews.flatMap(targets)
    }

    private func file(_ name: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try png().write(to: url)
        return url
    }

    private func png() throws -> Data {
        let context = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        return try ImageExporter.encode(context.makeImage()!, options: ExportOptions(format: .png))
    }
}

/// Ein Ziehen mit eigener Ablage, ohne Maus.
private final class FakeDrag: NSObject, NSDraggingInfo {
    private let pasteboard: NSPasteboard
    private let window: NSWindow

    init(_ pasteboard: NSPasteboard, over window: NSWindow) {
        self.pasteboard = pasteboard
        self.window = window
    }

    var draggingDestinationWindow: NSWindow? { window }
    var draggingSourceOperationMask: NSDragOperation { [.copy, .generic, .link] }
    var draggingLocation: NSPoint { NSPoint(x: 700, y: 400) }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { pasteboard }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation: NSDraggingFormation = .none
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
                                using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
}
