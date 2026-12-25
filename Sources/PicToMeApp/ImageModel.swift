import AppKit
import ImageEngine
import Observation
import UniformTypeIdentifiers

/// Zustand des Fensters: das geöffnete Bild und alle Wege, eines zu laden.
@MainActor @Observable
final class ImageModel {
    private(set) var loaded: LoadedImage?
    /// Das Bild mit allen übernommenen Bearbeitungen.
    private(set) var image: CGImage?
    /// Quelldatei; `nil` bei eingefügten Bildern.
    private(set) var sourceURL: URL?
    private(set) var isLoading = false
    var message: String?

    /// Zuschnitt-Rahmen in Pixeln von `image`, noch nicht übernommen.
    private(set) var cropFrame = CGRect.zero
    private(set) var ratio = AspectRatio.free
    private(set) var orientation = Orientation.landscape

    /// Alles, was Rückgängig wiederherstellt.
    private struct Snapshot {
        var edit = ImageEdit()
        var cropFrame: CGRect
        var ratio: AspectRatio
        var orientation: Orientation
    }

    private(set) var edit = ImageEdit()
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []

    /// Zählt Ladevorgänge. Ein langsames älteres Bild darf ein neueres nicht ersetzen.
    private var generation = 0

    var title: String {
        guard loaded != nil else { return AppIdentity.name }
        return sourceURL?.lastPathComponent ?? loc("Eingefügtes Bild", "Pasted image")
    }

    /// Pixelmaße ohne Tausendertrennung.
    var sizeText: String { size.map { "\($0.width) × \($0.height) px" } ?? "" }

    var size: PixelSize? { image.map { PixelSize($0) } }

    // MARK: Zuschneiden und Drehen

    /// `true`, wenn der Rahmen kleiner als das Bild ist, Übernehmen also etwas bewirkt.
    var canCrop: Bool { size.map { cropFrame != $0.bounds } ?? false }
    var canResetCrop: Bool { canCrop || ratio != .free }
    /// Frei und 1:1 haben kein Hoch- oder Querformat.
    var canToggleOrientation: Bool { image != nil && ratio != .free && ratio != .square }

    func select(_ ratio: AspectRatio) {
        self.ratio = ratio
        orientation = ratio.naturalOrientation
        // Beim Wechsel auf „Frei“ bleibt der Rahmen stehen und lässt sich weiter anpassen.
        if ratio != .free { fitFrameToRatio() }
    }

    func toggleOrientation() {
        guard canToggleOrientation else { return }
        orientation = orientation == .landscape ? .portrait : .landscape
        fitFrameToRatio()
    }

    /// Zieht den Rahmen, ausgehend von `start` beim Beginn der Bewegung. `locksRatio` (⇧) hält bei freiem Zuschnitt
    /// das Verhältnis, das der Rahmen gerade hat.
    func dragFrame(from start: CGRect, handle: CropHandle, by offset: CGSize, locksRatio: Bool) {
        guard let size else { return }
        let fixed = ratio.value(in: orientation) ?? (locksRatio ? start.width / start.height : nil)
        cropFrame = CropGeometry.dragged(start, handle: handle, by: offset, in: size, ratio: fixed)
    }

    func applyCrop() {
        guard canCrop, let source = loaded?.size else { return }
        var next = edit
        next.crop(to: cropFrame, source: source)
        change(to: next) { model in
            model.resetFrame()
        }
    }

    func resetCrop() {
        guard image != nil else { return }
        resetFrame()
    }

    func rotate(_ rotation: Rotation) {
        guard let source = loaded?.size, let size else { return }
        var next = edit
        next.rotate(rotation, source: source)
        change(to: next) { model in
            // Der Rahmen dreht sich mit und zeigt weiter denselben Ausschnitt.
            model.cropFrame = CropGeometry.rotated(model.cropFrame, in: size, rotation)
            model.orientation = model.orientation == .landscape ? .portrait : .landscape
        }
    }

    private func fitFrameToRatio() {
        guard let size else { return }
        cropFrame = CropGeometry.largestCenteredRect(in: size, ratio: ratio.value(in: orientation))
    }

    private func resetFrame() {
        ratio = .free
        orientation = .landscape
        cropFrame = size?.bounds ?? .zero
    }

    // MARK: Rückgängig

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    func undo() {
        guard let snapshot = undoStack.last else { return }
        let current = self.snapshot
        guard restore(snapshot) else { return }
        undoStack.removeLast()
        redoStack.append(current)
    }

    func redo() {
        guard let snapshot = redoStack.last else { return }
        let current = self.snapshot
        guard restore(snapshot) else { return }
        redoStack.removeLast()
        undoStack.append(current)
    }

    private var snapshot: Snapshot {
        Snapshot(edit: edit, cropFrame: cropFrame, ratio: ratio, orientation: orientation)
    }

    private func change(to next: ImageEdit, then update: (ImageModel) -> Void) {
        let before = snapshot
        guard render(next) else { return }
        undoStack.append(before)
        redoStack = []
        update(self)
    }

    private func restore(_ snapshot: Snapshot) -> Bool {
        guard render(snapshot.edit) else { return false }
        (cropFrame, ratio, orientation) = (snapshot.cropFrame, snapshot.ratio, snapshot.orientation)
        return true
    }

    /// Berechnet das Bild neu aus dem Original. Schlägt das fehl, bleibt alles, wie es war.
    private func render(_ next: ImageEdit) -> Bool {
        guard let loaded else { return false }
        do {
            image = try next.apply(to: loaded.image)
            edit = next
            return true
        } catch {
            message = loc("Das Bild konnte nicht bearbeitet werden.", "The image could not be edited.")
            return false
        }
    }

    // MARK: Laden

    func showOpenPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = LoadedImage.readableTypes
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK { Task { await open(panel.urls) } }
    }

    /// Dateien aus Finder, Dock, Ablage oder Drag & Drop.
    func open(_ urls: [URL]) async {
        guard let url = urls.first else { return }
        let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
        guard urls.count == 1, !isFolder else {
            // Der Batch-Modus ist noch nicht gebaut.
            message = loc("Mehrere Bilder und Ordner werden noch nicht unterstützt. Bitte öffne ein einzelnes Bild.",
                          "Multiple images and folders are not supported yet. Please open a single image.")
            return
        }
        await load(from: url) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return try LoadedImage.load(from: url)
        }
    }

    func open(_ data: Data) async {
        await load(from: nil) { try LoadedImage.load(from: data) }
    }

    func paste(from pasteboard: NSPasteboard = .general) async {
        // Dateien zuerst: Beim Kopieren im Finder liegt zusätzlich nur das Dateisymbol als Bild in der Ablage.
        let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                          options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        if !urls.isEmpty { return await open(urls) }
        let types = [UTType.png, .heic, .jpeg, .tiff].map { NSPasteboard.PasteboardType($0.identifier) }
        if let type = pasteboard.availableType(from: types), let data = pasteboard.data(forType: type) {
            return await open(data)
        }
        message = loc("Die Zwischenablage enthält kein Bild.", "The clipboard does not contain an image.")
    }

    private func load(from url: URL?, _ read: @escaping @Sendable () throws -> LoadedImage) async {
        generation += 1
        let current = generation
        isLoading = true
        // Dekodieren dauert bei großen Fotos spürbar, daher nicht im Hauptthread.
        let result = await Task.detached(priority: .userInitiated) { Result(catching: read) }.value
        guard current == generation else { return }
        isLoading = false
        switch result {
        case .success(let result):
            loaded = result
            image = result.image
            sourceURL = url
            edit = ImageEdit()
            undoStack = []
            redoStack = []
            resetFrame()
        case .failure(let error):
            // Das bisherige Bild bleibt geöffnet.
            message = Self.describe(error, file: url?.lastPathComponent)
        }
    }

    private static func describe(_ error: Error, file: String?) -> String {
        let name = file.map { "„\($0)“" } ?? loc("Das Bild", "The image")
        if error is ImageEngineError {
            return loc("\(name) ist kein unterstütztes Bild oder beschädigt.",
                       "\(name) is damaged or not a supported image.")
        }
        return loc("\(name) lässt sich nicht lesen: \(error.localizedDescription)",
                   "\(name) cannot be read: \(error.localizedDescription)")
    }
}
