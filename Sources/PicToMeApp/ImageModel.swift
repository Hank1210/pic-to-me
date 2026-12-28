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
    /// Zuletzt gespeicherte Kopie eines eingefügten Bildes; mit ihr geht auch das Umbenennen.
    private(set) var savedCopyURL: URL?
    /// Hält den Zugriff auf den Ordner der Kopie offen, solange das Bild geöffnet ist.
    @ObservationIgnored private var endCopyAccess: (() -> Void)?
    /// Die Datei zum geöffneten Bild, falls es eine gibt.
    var fileURL: URL? { sourceURL ?? savedCopyURL }
    /// Eingefügtes Bild mit der Aufgabe „Skalieren“: Es bleibt geöffnet, aber ohne Zuschnitt-Rahmen.
    private(set) var isResizingOnly = false
    /// Kennung des geöffneten Bildes, damit die Größenanzeige Bilder unterscheiden kann.
    private(set) var imageID = 0
    private(set) var isLoading = false
    var message: String?

    /// Voraussichtliche Dateigröße; `nil`, solange sie berechnet wird.
    var estimatedBytes: Int?
    var isSaving = false
    var savedFile: SavedFile?
    let settings: ExportSettings
    /// Gewählte Sprache; `nil` folgt dem System. Fenster wechseln sofort, die Menüleiste beim nächsten Start.
    var language: AppLanguage? { didSet { LanguageStore(defaults: defaults).choose(language) } }
    @ObservationIgnored let saver: FileSaver
    @ObservationIgnored let worker = ExportWorker()
    let renameSettings: RenameSettings
    let renameHistory: RenameHistory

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
        var resize: ResizeSpec
    }

    private(set) var resize = ResizeSpec.original
    private(set) var locksProportions = true
    private(set) var customPresets: [SizePreset] = []
    /// `true`, solange ein Zahlenfeld den Fokus hat. Enter und Esc gelten dann dem Feld, nicht dem Zuschnitt.
    private(set) var isEditingField = false
    /// Alle Eingaben während eines Feldbesuchs zählen als ein Schritt für Rückgängig.
    private var fieldEditIsRecorded = false

    private(set) var edit = ImageEdit()
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []

    /// Zählt Ladevorgänge. Ein langsames älteres Bild darf ein neueres nicht ersetzen.
    private var generation = 0

    private let defaults: UserDefaults
    private enum Key {
        static let presets = "customPresets"
    }

    init(defaults: UserDefaults = .standard, historyFile: URL = RenameHistory.defaultFile,
         askForFolder: @escaping FolderAccess.Ask = FolderAccess.askWithPanel) {
        self.defaults = defaults
        let languages = LanguageStore(defaults: defaults)
        languages.apply()
        language = languages.choice
        settings = ExportSettings(defaults: defaults)
        renameSettings = RenameSettings(defaults: defaults)
        renameHistory = RenameHistory(file: historyFile)
        saver = FileSaver(settings: settings, folders: FolderAccess(defaults: defaults, ask: askForFolder))
        if let data = defaults.data(forKey: Key.presets) {
            customPresets = (try? JSONDecoder().decode([SizePreset].self, from: data)) ?? []
        }
    }

    /// Batch-Modus; `nil` beim Einzelbild. Ein zuvor geöffnetes Bild bleibt im Hintergrund erhalten.
    private(set) var batch: BatchModel?
    /// Gewählte Aufgabe, solange nichts geöffnet ist.
    var chosenTask = ImageTask.crop

    var title: String {
        if let batch { return imageCount(batch.items.count) }
        guard loaded != nil else { return AppIdentity.name }
        return sourceURL?.lastPathComponent ?? loc("Eingefügtes Bild", "Pasted image")
    }

    /// Pixelmaße ohne Tausendertrennung.
    var sizeText: String { batch != nil ? "" : size.map { "\($0.width) × \($0.height) px" } ?? "" }

    var size: PixelSize? { image.map { PixelSize($0) } }

    // MARK: Zuschneiden und Drehen

    /// `true`, wenn der Rahmen kleiner als das Bild ist, Übernehmen also etwas bewirkt.
    var canCrop: Bool { size.map { cropFrame != $0.bounds } ?? false }
    /// Rahmen oder Seitenverhältnis sind verändert, aber noch nicht übernommen.
    private var hasPendingFrame: Bool { canCrop || ratio != .free }
    var canResetCrop: Bool { hasPendingFrame || edit.isCropped }
    /// `true`, wenn Zurücksetzen das ganze Bild zurückholt und nicht nur den Rahmen.
    var resetRestoresImage: Bool { !hasPendingFrame && edit.isCropped }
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

    /// Setzt zuerst den Rahmen zurück. Ist er unverändert, hebt es den übernommenen Zuschnitt auf; Drehung und
    /// Zielgröße bleiben, und ⌘Z holt den Zuschnitt wieder.
    func resetCrop() {
        guard image != nil else { return }
        guard resetRestoresImage else { return resetFrame() }
        var next = edit
        next.removeCrop()
        change(to: next) { $0.resetFrame() }
    }

    /// Wechselt bei einem eingefügten Bild zwischen Zuschneiden und Skalieren. Ein offener Rahmen wird dabei
    /// übernommen: Gespeichert würde er ohnehin, und ohne Rahmen wäre das nicht zu sehen.
    func setResizingOnly(_ isOn: Bool) {
        if isOn {
            guard loaded != nil, sourceURL == nil else { return }
            applyCrop()
            guard !canCrop else { return }
        }
        isResizingOnly = isOn
    }

    func rotate(_ rotation: Rotation) {
        guard let source = loaded?.size, let size else { return }
        var next = edit
        next.rotate(rotation, source: source)
        change(to: next) { model in
            // Der Rahmen dreht sich mit und zeigt weiter denselben Ausschnitt.
            model.cropFrame = CropGeometry.rotated(model.cropFrame, in: size, rotation)
            model.orientation = model.orientation == .landscape ? .portrait : .landscape
            model.resize = model.resize.rotated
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

    // MARK: Skalieren

    /// Größe des Zuschnitt-Rahmens. Speichern wendet den Rahmen an, deshalb ist er die Grundlage der Zielgröße.
    private var frameSize: PixelSize? {
        image == nil ? nil : PixelSize(width: Int(cropFrame.width), height: Int(cropFrame.height))
    }

    /// Pixelgröße, mit der das Bild gespeichert wird.
    var outputSize: PixelSize? { frameSize.map { resize.size(for: $0) } }
    var isResized: Bool { outputSize != frameSize }

    var isUpscaling: Bool {
        guard let frameSize, let outputSize else { return false }
        return ResizeCalculator.isUpscaling(from: frameSize, to: outputSize)
    }

    /// Zielgröße in Prozent; `nil` bei verzerrten Bildern, dort gibt es keinen gemeinsamen Wert.
    var outputPercent: Double? {
        guard let frameSize, let outputSize else { return nil }
        if case .percent(let percent) = resize { return percent }
        if case .exact = resize, ResizeCalculator.size(of: frameSize, width: outputSize.width) != outputSize {
            return nil
        }
        return Double(outputSize.longerSide) / Double(frameSize.longerSide) * 100
    }

    func setWidth(_ width: Int) {
        guard let outputSize else { return }
        setResize(locksProportions ? .width(width) : .exact(PixelSize(width: width, height: outputSize.height)))
    }

    func setHeight(_ height: Int) {
        guard let outputSize else { return }
        setResize(locksProportions ? .height(height) : .exact(PixelSize(width: outputSize.width, height: height)))
    }

    func setPercent(_ percent: Double) { setResize(.percent(percent)) }

    func toggleProportions() {
        locksProportions.toggle()
        // Beim Koppeln folgt die Höhe wieder der Breite.
        if locksProportions, case .exact(let size) = resize { setResize(.width(size.width)) }
    }

    func useOriginalSize() {
        // Ein Klick auf eine Größe ist ein eigener Schritt, auch wenn gerade ein Zahlenfeld aktiv ist.
        fieldEditIsRecorded = false
        setResize(.original)
        fieldEditIsRecorded = false
        settings.lastPresetSide = nil
    }

    func usePreset(longerSide: Int) {
        guard image != nil else { return }
        fieldEditIsRecorded = false
        setResize(.longerSide(longerSide))
        fieldEditIsRecorded = false
        settings.lastPresetSide = longerSide
    }

    func use(_ preset: SizePreset) {
        guard image != nil else { return }
        settings.options.format = preset.format
        settings.options.quality = preset.quality
        usePreset(longerSide: preset.longerSide)
    }

    /// Speichert ein eigenes Preset; ein vorhandenes mit gleichem Namen wird ersetzt.
    func save(_ preset: SizePreset) {
        if let index = customPresets.firstIndex(where: { $0.name == preset.name }) {
            customPresets[index] = preset
        } else {
            customPresets.append(preset)
        }
        storePresets()
    }

    func delete(_ preset: SizePreset) {
        customPresets.removeAll { $0.id == preset.id }
        storePresets()
    }

    private func storePresets() {
        defaults.set(try? JSONEncoder().encode(customPresets), forKey: Key.presets)
    }

    func beginFieldEdit() {
        isEditingField = true
        fieldEditIsRecorded = false
    }

    func endFieldEdit() {
        isEditingField = false
        fieldEditIsRecorded = false
    }

    /// Esc im Feld: verwirft, was seit dem Hineinklicken eingegeben wurde.
    func cancelFieldEdit() {
        if fieldEditIsRecorded { undo() }
        endFieldEdit()
    }

    private func setResize(_ next: ResizeSpec) {
        guard let frameSize, next != resize, next.size(for: frameSize).longerSide <= ResizeSpec.maximumSide
        else { return }
        if !fieldEditIsRecorded {
            undoStack.append(snapshot)
            redoStack = []
            fieldEditIsRecorded = isEditingField
        }
        resize = next
    }

    /// Ein neues Bild übernimmt das zuletzt gewählte Preset, aber nur, wenn es dafür groß genug ist.
    private func applyRememberedPreset() {
        if let side = settings.lastPresetSide, side <= (size?.longerSide ?? 0) {
            resize = .longerSide(side)
        } else {
            resize = .original
        }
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
        Snapshot(edit: edit, cropFrame: cropFrame, ratio: ratio, orientation: orientation,
                 resize: resize)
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
        resize = snapshot.resize
        fieldEditIsRecorded = false
        // Kommt ein offener Rahmen zurück, muss er auch zu sehen sein.
        if canCrop { isResizingOnly = false }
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
        let panel = openPanel()
        if panel.runModal() == .OK { Task { await open(panel.urls) } }
    }

    private func openPanel() -> NSOpenPanel {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = LoadedImage.readableTypes
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        return panel
    }

    /// Dateien und Ordner aus Finder, Dock, Ablage oder Drag & Drop. Ein Bild wird geöffnet, mehrere kommen in den
    /// Batch-Modus; ist er schon offen, kommen sie dazu.
    func open(_ urls: [URL]) async {
        guard let first = urls.first else { return }
        // Ist noch nichts geöffnet, entscheidet die gewählte Aufgabe auch bei einem einzelnen Bild.
        if batch == nil, urls.count == 1, !ImageFiles.isFolder(first), task == .crop { return await open(first) }
        await openBatch(urls)
    }

    static var noImagesMessage: String {
        loc("Darin ist kein Bild, das Pic to me öffnen kann.", "This does not contain an image Pic to me can open.")
    }

    /// Sucht die Bilder im Hintergrund; ein Ordner im Netz oder mit tausenden Dateien braucht einen Moment.
    static func collect(_ urls: [URL]) async -> ImageFiles.Selection {
        await Task.detached(priority: .userInitiated) {
            let scopes = urls.filter { $0.startAccessingSecurityScopedResource() }
            defer { scopes.forEach { $0.stopAccessingSecurityScopedResource() } }
            return ImageFiles.collect(urls)
        }.value
    }

    /// Nimmt die Dateien in den Batch-Modus auf, auch eine einzelne. `replacesList` beginnt eine neue Liste, statt
    /// eine offene zu ergänzen.
    func openBatch(_ urls: [URL], mode: BatchMode? = nil, replacesList: Bool = false) async {
        guard batch?.isRunning != true else {
            message = loc("Bitte warte, bis die laufenden Bilder fertig sind.",
                          "Please wait until the current images are finished.")
            return
        }
        let selection = await Self.collect(urls)
        if !selection.images.isEmpty, replacesList, batch?.isRunning != true { closeBatch() }
        if selection.images.isEmpty {
            message = Self.noImagesMessage
        } else if let batch {
            batch.add(selection, roots: urls)
            if let mode { batch.use(mode) }
        } else {
            let new = BatchModel(saver: saver, rename: renameSettings, history: renameHistory)
            new.add(selection, roots: urls)
            if let mode = mode ?? task.batchMode { new.use(mode) }
            batch = new
        }
    }

    /// Vom Batch-Modus zum Zuschneiden, mit dem einzigen Bild der Liste. Lässt es sich nicht lesen, bleibt die Liste.
    func cropOnlyItem(of batch: BatchModel) async {
        if let item = batch.items.first, loaded == nil || fileURL != item.originalURL {
            let before = imageID
            // Laden, solange die Liste noch Zugriff auf die Datei hält.
            await open(item.url)
            guard imageID != before else { return }
        }
        closeBatch()
        isResizingOnly = false
    }

    /// Schließt Bild und Liste. Die gewählte Aufgabe bleibt für das nächste Bild; Dateien ändern sich nicht.
    func startOver() {
        guard canStartOver else { return }
        chosenTask = task
        closeBatch()
        generation += 1
        loaded = nil
        image = nil
        sourceURL = nil
        forgetCopy()
        isResizingOnly = false
        savedFile = nil
        estimatedBytes = nil
        clearEdits()
        resize = .original
    }

    /// Nimmt die letzte Umbenennung zurück, auch wenn ihre Liste nicht mehr offen ist.
    func undoLastRename() async {
        if let batch { return await batch.undoRename() }
        guard let record = renameHistory.last else { return }
        let error = await saver.undo(record, history: renameHistory)
        // Das geöffnete Bild kann eine der Dateien sein.
        if error == nil {
            if let move = record.moves.first(where: { $0.to.path == sourceURL?.path }) { sourceURL = move.from }
            if let move = record.moves.first(where: { $0.to.path == savedCopyURL?.path }) { savedCopyURL = move.from }
        }
        message = error ?? loc("Die Dateien haben wieder ihre alten Namen.", "The files have their old names again.")
    }

    func closeBatch() {
        // Das Einzelbild im Hintergrund kann inzwischen anders heißen.
        if let sourceURL, let item = batch?.items.first(where: { $0.originalURL == sourceURL }) { self.sourceURL = item.url }
        if let savedCopyURL, let item = batch?.items.first(where: { $0.originalURL == savedCopyURL }) {
            self.savedCopyURL = item.url
        }
        batch?.close()
        batch = nil
    }

    /// Merkt sich die gespeicherte Kopie eines eingefügten Bildes.
    func rememberCopy(_ url: URL) {
        guard loaded != nil, sourceURL == nil else { return }
        forgetCopy()
        savedCopyURL = url
        endCopyAccess = saver.folders.begin(url.deletingLastPathComponent())
    }

    private func forgetCopy() {
        endCopyAccess?()
        endCopyAccess = nil
        savedCopyURL = nil
    }

    private func open(_ url: URL) async {
        await load(from: url) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return try LoadedImage.load(from: url)
        }
    }

    func open(_ data: Data) async {
        guard batch == nil else {
            message = loc("Eingefügte Bilder lassen sich nur einzeln bearbeiten. Beginne dafür zuerst neu (⌘N).",
                          "Pasted images can only be edited one at a time. Please start over first (⌘N).")
            return
        }
        // Ohne Datei bleibt das Bild auch beim Skalieren hier geöffnet.
        await load(from: nil, resizingOnly: task == .resize) { try LoadedImage.load(from: data) }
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

    private func clearEdits() {
        edit = ImageEdit()
        undoStack = []
        redoStack = []
        fieldEditIsRecorded = false
        resetFrame()
    }

    private func load(from url: URL?, resizingOnly: Bool = false,
                      _ read: @escaping @Sendable () throws -> LoadedImage) async {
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
            imageID = current
            savedFile = nil
            image = result.image
            sourceURL = url
            forgetCopy()
            isResizingOnly = resizingOnly
            clearEdits()
            applyRememberedPreset()
        case .failure(let error):
            // Das bisherige Bild bleibt geöffnet.
            message = ErrorText.loading(error, file: url?.lastPathComponent)
        }
    }
}
