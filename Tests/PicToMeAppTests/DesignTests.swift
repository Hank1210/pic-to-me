import AppKit
import ImageEngine
import SwiftUI
import ToMeKit
import XCTest
@testable import PicToMeApp

/// Das neue Fenster-Gerüst: Schalter, gemerkte Bereiche und Vorschaubilder.
@MainActor
final class DesignTests: XCTestCase {
    private let suite = "PicToMeDesignTests"
    private var defaults: UserDefaults!
    private var before = AppLanguage.en

    override func setUp() async throws {
        before = Localization.current
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
        Localization.current = before
    }

    func testNewDesignIsOnByDefault() {
        let shell = ToMeShellState(defaults: defaults)
        XCTAssertTrue(shell.usesNewDesign)
        XCTAssertTrue(shell.showsSidebar)
        XCTAssertTrue(shell.showsInspector)
    }

    func testLaunchArgumentSwitchesDesign() {
        // Startparameter kommen als Text an.
        defaults.set("YES", forKey: "toMeNewDesign")
        XCTAssertTrue(ToMeShellState(defaults: defaults).usesNewDesign)
        defaults.set("NO", forKey: "toMeNewDesign")
        XCTAssertFalse(ToMeShellState(defaults: defaults).usesNewDesign)
    }

    func testRemembersChoices() {
        let shell = ToMeShellState(defaults: defaults)
        shell.usesNewDesign = false
        shell.showsSidebar = false
        shell.showsInspector = false
        let next = ToMeShellState(defaults: defaults)
        XCTAssertFalse(next.usesNewDesign)
        XCTAssertFalse(next.showsSidebar)
        XCTAssertFalse(next.showsInspector)
    }

    /// Schreibt das Fenster nach build/design-preview: hell und dunkel, Deutsch und Englisch, leer und mit Bild.
    func testRendersPreviews() async throws {
        for language in AppLanguage.allCases {
            for hasImage in [false, true] {
                let model = ImageModel(defaults: defaults)
                model.language = language
                if hasImage { await model.open(try example()) }
                for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                    let picture = try render(DesignView(model: model, shell: makeShell()), appearance)
                    let file = "\(language.rawValue)-\(name)-\(hasImage ? "image" : "empty")"
                    try save(picture, file)
                    XCTAssertEqual(picture.size, ToMeTokens.defaultWindow, file)
                }
            }
        }
    }

    /// Im kleinsten Fenster darf nichts aus der Toolbar ins Überlaufmenü rutschen, auch bei langem Dateinamen.
    func testToolbarFitsSmallestWindow() async throws {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("Ein sehr langer Dateiname aus dem Urlaub \(UUID().uuidString).png")
        try example().write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        for language in AppLanguage.allCases {
            let model = ImageModel(defaults: defaults)
            model.language = language
            await model.open([file])
            for showsInspector in [false, true] {
                let shell = makeShell()
                shell.showsInspector = showsInspector
                shell.showsSidebar = true
                let name = "\(language.rawValue)-smallest-\(showsInspector ? "inspector" : "plain")"
                let picture = try render(DesignView(model: model, shell: shell), .aqua, ToMeTokens.minimumWindow) { window in
                    let toolbar = try XCTUnwrap(window.toolbar)
                    // Trennlinie und Abstände haben keine eigene Ansicht.
                    let hidden = toolbar.items.filter { item in item.view != nil && toolbar.visibleItems?.contains(item) != true }
                    XCTAssertEqual(hidden.map(\.label), [], name)
                    let control = try XCTUnwrap(Self.segments(in: window.contentView?.superview), name)
                    XCTAssertEqual(control.segmentCount, 4)
                    XCTAssertGreaterThanOrEqual(control.frame.width, control.fittingSize.width, name)
                }
                try save(picture, name)
            }
        }
    }

    /// Der Segment-Schalter folgt dem Modell, auch bei Bildern ohne Datei.
    func testTaskSwitchFollowsTheModel() async throws {
        let model = ImageModel(defaults: defaults)
        await model.open(try example())
        for (task, index) in [(ImageTask.crop, 0), (.resize, 1)] {
            await model.use(task)
            let picture = try render(DesignView(model: model, shell: makeShell()), .aqua) { window in
                let control = try XCTUnwrap(Self.segments(in: window.contentView?.superview))
                XCTAssertEqual(control.selectedSegment, index)
                XCTAssertEqual((0..<4).map { control.isEnabled(forSegment: $0) }, [true, true, false, false])
            }
            if task == .resize { try save(picture, "pasted-resize") }
        }
    }

    /// Liste mit vielen Bildern in allen drei Aufgaben, im kleinsten und im üblichen Fenster.
    func testRendersLists() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let data = try example()
        for number in 1...12 { try data.write(to: folder.appendingPathComponent("Urlaub am Meer \(number).png")) }
        for language in AppLanguage.allCases {
            for task in [ImageTask.resize, .rename, .both] {
                let model = ImageModel(defaults: defaults, historyFile: folder.appendingPathComponent("verlauf.json"))
                model.language = language
                await model.use(task)
                await model.open([folder])
                await model.batch?.loadPreviews()
                model.batch?.rename.rules.pattern = loc("strand-{datum}-{nr}", "beach-{date}-{nr}")
                for (name, size) in [("list", ToMeTokens.defaultWindow), ("smallest", ToMeTokens.minimumWindow)] {
                    let shell = makeShell()
                    shell.showsSidebar = name == "smallest"
                    let file = "\(language.rawValue)-\(name)-\(task)"
                    let picture = try render(DesignView(model: model, shell: shell), .aqua, size) { window in
                        let toolbar = try XCTUnwrap(window.toolbar)
                        let hidden = toolbar.items.filter { $0.view != nil && toolbar.visibleItems?.contains($0) != true }
                        XCTAssertEqual(hidden.count, 0, file)
                    }
                    try save(picture, file)
                }
            }
        }
    }

    /// Ein einzelnes Bild kommt oben in „Zuletzt verwendet“, eine Liste mit mehreren nicht.
    func testRecentsFollowTheOpenedFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = ["a.png", "b.png", "c.png"].map { folder.appendingPathComponent($0) }
        for file in files { try example().write(to: file) }
        var noted: [String] = []
        var cleared = 0
        let recents = ToMeRecents(store: .init(load: { [files[1], files[0]] }, note: { noted.append($0.lastPathComponent) },
                                               clear: { cleared += 1 }))
        let shell = makeShell(recents: recents)
        let model = ImageModel(defaults: defaults, historyFile: folder.appendingPathComponent("verlauf.json"))

        await model.open([files[0]])
        _ = try render(DesignView(model: model, shell: shell), .aqua)
        XCTAssertEqual(noted, ["a.png"])
        XCTAssertEqual(recents.urls.map(\.lastPathComponent), ["a.png", "b.png"])

        await model.openBatch(files)
        shell.toolbarID = UUID().uuidString
        _ = try render(DesignView(model: model, shell: shell), .aqua)
        XCTAssertEqual(noted, ["a.png"])

        recents.clear()
        XCTAssertEqual(cleared, 1)
        XCTAssertTrue(recents.urls.isEmpty)
    }

    /// Jedes Testfenster braucht eine eigene Toolbar-Kennung, siehe `toolbarID`.
    private func makeShell(recents: ToMeRecents? = nil) -> ToMeShellState {
        let shell = ToMeShellState(defaults: defaults, recents: recents)
        shell.toolbarID = UUID().uuidString
        return shell
    }

    /// Sprache, Aufgabe und Design wechseln im offenen Fenster; die Toolbar wird dabei neu aufgebaut.
    func testSwitchingWhileTheWindowIsOpen() async throws {
        let model = ImageModel(defaults: defaults)
        await model.open(try example())
        let shell = makeShell()
        shell.usesNewDesign = true
        _ = try render(MainView(model: model, shell: shell), .aqua) { window in
            for step in 0..<3 {
                for language in AppLanguage.allCases {
                    model.language = language
                    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
                }
                shell.usesNewDesign = false
                RunLoop.main.run(until: Date().addingTimeInterval(0.2))
                shell.usesNewDesign = true
                RunLoop.main.run(until: Date().addingTimeInterval(0.3))
                XCTAssertEqual(Self.segments(in: window.contentView?.superview)?.segmentCount, 4, "Runde \(step)")
            }
        }
    }

    /// Sehr großes Fenster, mit und ohne Seitenleiste und Inspektor.
    func testRendersHugeWindow() async throws {
        let model = ImageModel(defaults: defaults)
        await model.open(try example())
        for showsSides in [false, true] {
            let shell = makeShell()
            shell.showsSidebar = showsSides
            shell.showsInspector = showsSides
            let size = CGSize(width: 2560, height: 1400)
            let picture = try render(DesignView(model: model, shell: shell), .aqua, size)
            XCTAssertEqual(picture.size, size)
            try save(picture, "huge-\(showsSides ? "sides" : "plain")")
        }
    }

    /// Fest bleiben die Teile, an denen Kürzel hängen; alles andere lässt sich entfernen.
    func testToolbarIsCustomizable() async throws {
        let model = ImageModel(defaults: defaults)
        await model.open(try example())
        _ = try render(DesignView(model: model, shell: makeShell()), .aqua) { window in
            let toolbar = try XCTUnwrap(window.toolbar)
            XCTAssertTrue(toolbar.allowsUserCustomization)
            XCTAssertTrue(toolbar.autosavesConfiguration)
            let ids = toolbar.items.map(\.itemIdentifier.rawValue)
            for id in ["startOver", "tasks", "rotateLeft", "rotateRight", "settings", "inspector", "main"] {
                XCTAssertTrue(ids.contains { $0.hasSuffix(id) }, "\(id) fehlt in \(ids)")
            }
        }
    }

    /// Die festen Höhen der Reiter reichen auch, wenn alle Optionen zu sehen sind.
    func testSettingsTabsFitTheirHeight() throws {
        for language in AppLanguage.allCases {
            for usesSuffixes in [false, true] {
                let model = ImageModel(defaults: defaults)
                model.language = language
                model.settings.options.format = .jpeg
                model.settings.fixedFolder = URL(fileURLWithPath: "/tmp/Bearbeitete Bilder aus dem Urlaub am Meer im letzten Sommer")
                model.settings.naming.usesResizedSuffix = usesSuffixes
                model.settings.naming.usesCroppedSuffix = usesSuffixes
                for tab in SettingsView.Tab.allCases {
                    let name = "\(language.rawValue)-settings-\(tab)-\(usesSuffixes ? "suffixes" : "plain")"
                    let view = SettingsView(model: model, settings: model.settings, shell: makeShell(), tab: tab)
                    let picture = try render(view, .aqua, CGSize(width: 480, height: 720)) { window in
                        let scroll = try XCTUnwrap(Self.scrollView(in: window.contentView), name)
                        XCTAssertEqual(scroll.frame.height, tab.height, name)
                        let content = try XCTUnwrap(scroll.documentView).frame.height
                        XCTAssertGreaterThan(content, 100, name)
                        XCTAssertLessThanOrEqual(content, tab.height, name)
                    }
                    try save(picture, name)
                }
            }
        }
    }

    /// Einstellungen: ein Formular in der bisherigen Oberfläche, Reiter im neuen Design.
    func testRendersSettings() throws {
        for language in AppLanguage.allCases {
            for newDesign in [false, true] {
                let model = ImageModel(defaults: defaults)
                model.language = language
                let shell = makeShell()
                shell.usesNewDesign = newDesign
                let view = SettingsView(model: model, settings: model.settings, shell: shell)
                let picture = try render(view, .aqua, CGSize(width: 520, height: newDesign ? 640 : 860))
                try save(picture, "\(language.rawValue)-settings-\(newDesign ? "new" : "old")")
            }
        }
    }

    func testZoomSteps() {
        let zoom = ToMeZoom()
        zoom.fitLevel = 0.6
        XCTAssertTrue(zoom.isFitting)
        zoom.zoomIn()
        XCTAssertEqual(zoom.current, 0.75)
        zoom.zoomOut()
        XCTAssertNil(zoom.level, "Kleiner als eingepasst gibt es nicht")
        zoom.use(100)
        XCTAssertEqual(zoom.current, 8)
        XCTAssertFalse(zoom.canZoomIn)
        zoom.zoomIn()
        XCTAssertEqual(zoom.current, 8)
        // Wird das Fenster größer als die gewählte Stufe, füllt das Bild es trotzdem.
        zoom.use(0.75)
        zoom.fitLevel = 0.9
        XCTAssertEqual(zoom.current, 0.9)
        XCTAssertTrue(zoom.isFitting)
    }

    /// Vergrößern hält die Mitte, ein übernommener Zuschnitt zeigt wieder alles.
    func testZoomKeepsTheCenter() async throws {
        let model = ImageModel(defaults: defaults)
        await model.open(try example())
        let shell = makeShell()
        var corner = CGPoint.zero
        let picture = try render(DesignView(model: model, shell: shell), .aqua) { window in
            func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.3)) }
            let canvas = try XCTUnwrap(Self.canvas(in: window.contentView))
            @MainActor func center() -> CGPoint {
                let visible = canvas.contentView.bounds, image = canvas.imageRect
                return CGPoint(x: (visible.midX - image.minX) / image.width, y: (visible.midY - image.minY) / image.height)
            }
            settle()
            XCTAssertTrue(shell.zoom.isFitting)
            XCTAssertEqual(canvas.documentView?.frame.size, canvas.bounds.size)
            shell.zoom.use(4)
            settle()
            XCTAssertEqual(canvas.imageRect.width, 1800 * 4 / window.backingScaleFactor, accuracy: 0.01)
            XCTAssertEqual(center().x, 0.5, accuracy: 0.001)
            XCTAssertEqual(center().y, 0.5, accuracy: 0.001)

            canvas.contentView.scroll(to: CGPoint(x: canvas.contentView.bounds.minX + 300, y: canvas.contentView.bounds.minY - 200))
            let moved = center()
            shell.zoom.use(8)
            settle()
            XCTAssertEqual(center().x, moved.x, accuracy: 0.001)
            XCTAssertEqual(center().y, moved.y, accuracy: 0.001)

            model.select(.square)
            model.applyCrop()
            settle()
            XCTAssertTrue(shell.zoom.isFitting)
            XCTAssertEqual(canvas.documentView?.frame.size, canvas.bounds.size)

            XCTAssertEqual(canvas.contentView.bounds.origin, .zero)

            shell.zoom.use(2)
            settle()
            XCTAssertEqual(center().x, 0.5, accuracy: 0.001)
            XCTAssertEqual(center().y, 0.5, accuracy: 0.001)

            canvas.contentView.scroll(to: .zero)
            settle()
            let place = canvas.convert(canvas.bounds, to: nil)
            corner = CGPoint(x: place.minX, y: window.frame.height - place.maxY)
        }
        try save(picture, "zoomed")
        // Auch gezeichnet muss das Bild dort liegen: oben links erst der graue Rand, dann das Bild.
        func green(_ x: CGFloat, _ y: CGFloat) throws -> CGFloat {
            let density = CGFloat(picture.pixelsWide) / picture.size.width
            return try XCTUnwrap(picture.colorAt(x: Int(x * density), y: Int(y * density))?.usingColorSpace(.sRGB)).greenComponent
        }
        XCTAssertGreaterThan(try green(corner.x + 12, corner.y + 12), 0.9)
        XCTAssertLessThan(try green(corner.x + 60, corner.y + 60), 0.8)
    }

    private static func canvas(in view: NSView?) -> ToMeZoomScrollView? {
        guard let view else { return nil }
        if let canvas = view as? ToMeZoomScrollView { return canvas }
        return view.subviews.lazy.compactMap { canvas(in: $0) }.first
    }

    /// Die Seitenleiste einzeln, aus demselben Grund wie der Inspektor.
    func testRendersSidebar() throws {
        let recents = ToMeRecents()
        for name in ["Hafen.jpg", "Ein ziemlich langer Dateiname aus dem Urlaub.png", "Logo.webp"] {
            recents.note(URL(fileURLWithPath: "/Bilder/\(name)"))
        }
        for (name, list) in [("filled", recents), ("empty", ToMeRecents())] {
            let view = ToMeRecentList(recents: list, title: "Zuletzt verwendet", emptyText: "Noch keine Bilder",
                                      clearTitle: "Liste leeren", symbol: "photo") { _ in }
            try save(try render(view, .aqua, CGSize(width: ToMeTokens.sidebarWidth.lowerBound, height: 400)), "sidebar-\(name)")
        }
    }

    /// Der Inspektor einzeln: Im ganzen Fenster zeichnet macOS die rechte Spalte nicht in das Vorschaubild.
    func testRendersInspector() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let data = try example()
        for number in 1...2 { try data.write(to: folder.appendingPathComponent("Urlaub am Meer \(number).png")) }
        for language in AppLanguage.allCases {
            for task in [nil, ImageTask.resize, .rename] {
                let model = ImageModel(defaults: defaults, historyFile: folder.appendingPathComponent("verlauf.json"))
                model.language = language
                if let task {
                    await model.use(task)
                    await model.open([folder])
                } else {
                    await model.open(data)
                }
                for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                    let view = DesignInspector(model: model, plan: task == .rename ? model.batch?.plan : nil)
                    let width = ToMeTokens.inspectorWidth.lowerBound
                    let picture = try render(view, appearance, CGSize(width: width, height: 1000))
                    let file = "\(language.rawValue)-inspector-\(task.map { "\($0)" } ?? "image")-\(name)"
                    try save(picture, file)
                    XCTAssertEqual(picture.size.width, width, file)
                }
            }
        }
    }

    private static func segments(in view: NSView?) -> NSSegmentedControl? {
        guard let view else { return nil }
        // Das Seitenverhältnis ist ebenfalls ein Segment-Schalter, hat aber sechs Segmente.
        if let control = view as? NSSegmentedControl, control.segmentCount == 4 { return control }
        return view.subviews.lazy.compactMap { segments(in: $0) }.first
    }

    private static func scrollView(in view: NSView?) -> NSScrollView? {
        guard let view else { return nil }
        return view as? NSScrollView ?? view.subviews.lazy.compactMap { scrollView(in: $0) }.first
    }

    private func save(_ picture: NSBitmapImageRep, _ name: String) throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../build.noindex/design-preview", isDirectory: true).standardizedFileURL
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try XCTUnwrap(picture.representation(using: .png, properties: [:]))
            .write(to: folder.appendingPathComponent("\(name).png"))
    }

    /// Zeichnet in ein Fenster, das nie erscheint: `ImageRenderer` kann Seitenleiste, Inspektor und Toolbar nicht abbilden.
    private func render(_ view: some View, _ appearance: NSAppearance.Name,
                        _ size: CGSize = ToMeTokens.defaultWindow,
                        check: (NSWindow) throws -> Void = { _ in }) throws -> NSBitmapImageRep {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size),
                              styleMask: [.titled, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentViewController = NSHostingController(rootView: view)
        window.setFrame(CGRect(origin: .zero, size: size), display: false)
        defer { window.close() }
        // SwiftUI baut Toolbar und Spalten erst in den nächsten Durchläufen auf.
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        let frame = try XCTUnwrap(window.contentView?.superview)
        frame.layoutSubtreeIfNeeded()
        try check(window)
        let picture = try XCTUnwrap(frame.bitmapImageRepForCachingDisplay(in: frame.bounds))
        frame.cacheDisplay(in: frame.bounds, to: picture)
        return picture
    }

    /// Erzeugter Farbverlauf als Beispielbild.
    private func example() throws -> Data {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: 1800, height: 1200, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let colors = [CGColor(srgbRed: 0.2, green: 0.4, blue: 0.7, alpha: 1), CGColor(srgbRed: 0.9, green: 0.7, blue: 0.5, alpha: 1)]
        context.drawLinearGradient(CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)!,
                                   start: .zero, end: CGPoint(x: 1800, y: 1200), options: [])
        return try ImageExporter.encode(context.makeImage()!, options: ExportOptions(format: .png))
    }
}
