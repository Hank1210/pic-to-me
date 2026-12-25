import CoreGraphics
import Foundation
import ImageEngine
import Observation
import RenameEngine

enum BatchMode: CaseIterable {
    case resize, rename, both
}

struct BatchItem: Identifiable {
    enum Status: Equatable {
        case waiting, working
        case done(URL)
        case failed(String)
    }

    let id = UUID()
    /// Ändert sich beim Umbenennen.
    var url: URL
    /// Name beim Hinzufügen; `{name}` meint immer diesen, auch nach mehrmaligem Umbenennen.
    let originalName: String
    let originalURL: URL
    let modificationDate: Date?
    var preview: ImagePreview?
    /// Vorschau und Metadaten wurden gelesen oder sind nicht lesbar.
    var isInspected = false
    var status = Status.waiting

    init(url: URL) {
        self.url = url
        originalURL = url
        originalName = url.deletingPathExtension().lastPathComponent
        modificationDate = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    var date: Date? { preview?.captureDate ?? modificationDate }
}

/// Batch-Modus: viele Bilder skalieren, umbenennen oder beides.
@MainActor @Observable
final class BatchModel {
    private(set) var items: [BatchItem] = []
    /// Zahl der übergebenen Dateien, die keine Bilder sind.
    private(set) var skippedCount = 0
    /// Längere Seite; `nil` behält die Originalgröße, etwa um nur das Format zu ändern.
    private(set) var longerSide: Int?
    private(set) var mode = BatchMode.resize
    private(set) var isRunning = false
    /// Zahl der zuletzt umbenannten Dateien, solange sich das hier zurücknehmen lässt.
    private(set) var renamedCount: Int?
    var message: String?
    let settings: ExportSettings
    let rename: RenameSettings
    let history: RenameHistory

    /// Womit die fertigen Kopien entstanden sind. Ändert sich etwas daran, gelten sie nicht mehr als erledigt.
    private struct Recipe: Equatable {
        let mode: BatchMode
        let longerSide: Int?
        let options: ExportOptions
        let naming: FileNaming
        let location: SaveLocation
        let fixedFolder: URL?
        let copyFolder: URL?
    }

    private var finishedRecipe: Recipe?
    /// Vorhandene Dateinamen je Ordner. Zwischengespeichert, damit die Vorschau beim Tippen nicht die Platte liest.
    private var listings: [String: Set<String>] = [:]
    @ObservationIgnored private let saver: FileSaver
    @ObservationIgnored private var run: Task<Void, Never>?
    @ObservationIgnored private var scopes: [URL] = []

    /// Mehr gleichzeitig brächte wenig Tempo, aber viel Speicher: Ein 48-Megapixel-Foto belegt dekodiert rund 200 MB.
    private static let parallelJobs = min(4, max(1, ProcessInfo.processInfo.activeProcessorCount / 2))

    init(saver: FileSaver, rename: RenameSettings, history: RenameHistory) {
        self.saver = saver
        self.rename = rename
        self.history = history
        settings = saver.settings
        longerSide = saver.settings.lastPresetSide ?? 1200
    }

    // MARK: Liste

    /// `roots` sind die übergebenen Dateien und Ordner; ihr Zugriff bleibt offen, bis der Batch-Modus endet.
    func add(_ selection: ImageFiles.Selection, roots: [URL]) {
        scopes += roots.filter { $0.startAccessingSecurityScopedResource() }
        let known = Set(items.map(\.url.standardizedFileURL.path))
        items += selection.images.filter { !known.contains($0.standardizedFileURL.path) }.map { BatchItem(url: $0) }
        skippedCount += selection.skipped.count
        applySort()
        refreshListings()
    }

    func remove(_ ids: Set<BatchItem.ID>) {
        guard !isRunning else { return }
        items.removeAll { ids.contains($0.id) }
    }

    /// Beendet den Modus und gibt die Zugriffe zurück.
    func close() {
        run?.cancel()
        scopes.forEach { $0.stopAccessingSecurityScopedResource() }
        scopes = []
    }

    /// Lädt fehlende Vorschaubilder und Metadaten im Hintergrund.
    func loadPreviews() async {
        let missing = items.filter { !$0.isInspected }.map { ($0.id, $0.url) }
        await Self.forEach(missing, work: { url in
            try? autoreleasepool { try ImagePreview.load(from: url, maxPixels: 96) }
        }, finished: { id, preview in
            self.update(id) {
                $0.preview = preview
                $0.isInspected = true
            }
        })
        if rename.sort == .captureDate { applySort() }
    }

    func use(_ mode: BatchMode) {
        guard !isRunning else { return }
        self.mode = mode
        refreshListings()
    }

    // MARK: Größe

    func use(longerSide: Int?) {
        guard !isRunning, mode != .rename else { return }
        self.longerSide = longerSide
        settings.lastPresetSide = longerSide
    }

    func use(_ preset: SizePreset) {
        settings.options.format = preset.format
        settings.options.quality = preset.quality
        use(longerSide: preset.longerSide)
    }

    func outputSize(for size: PixelSize) -> PixelSize {
        mode == .rename ? size : Self.outputSize(for: size, longerSide: longerSide)
    }

    /// Bilder, die schon kleiner sind und deshalb ihre Größe behalten.
    var smallerCount: Int {
        guard let longerSide else { return 0 }
        return items.filter { ($0.preview?.size.longerSide ?? .max) < longerSide }.count
    }

    nonisolated private static func outputSize(for size: PixelSize, longerSide: Int?) -> PixelSize {
        guard let longerSide, longerSide < size.longerSide else { return size }
        return ResizeCalculator.size(of: size, longerSide: longerSide)
    }

    // MARK: Reihenfolge

    func use(_ sort: RenameSort) {
        guard !isRunning else { return }
        rename.sort = sort
        applySort()
    }

    func move(from offsets: IndexSet, to destination: Int) {
        guard !isRunning else { return }
        let moved = offsets.map { items[$0] }
        let index = destination - offsets.count { $0 < destination }
        for offset in offsets.reversed() { items.remove(at: offset) }
        items.insert(contentsOf: moved, at: index)
        rename.sort = .manual
    }

    private func applySort() {
        func byName(_ a: BatchItem, _ b: BatchItem) -> Bool {
            a.url.lastPathComponent.localizedStandardCompare(b.url.lastPathComponent) == .orderedAscending
        }
        func by(_ date: (BatchItem) -> Date?) {
            items.sort { a, b in
                let first = date(a) ?? .distantFuture, second = date(b) ?? .distantFuture
                return first == second ? byName(a, b) : first < second
            }
        }
        switch rename.sort {
        case .name: items.sort(by: byName)
        case .captureDate: by { $0.date }
        case .modificationDate: by { $0.modificationDate }
        case .manual: break
        }
    }

    // MARK: Neue Namen

    /// Benennt die Originale selbst um; sonst entstehen Kopien.
    var movesOriginals: Bool { mode == .rename && !rename.makesCopies }

    /// Aufnahmedatum und Pixelmaße sind erst bekannt, wenn alle Dateien gelesen sind.
    var isInspecting: Bool { items.contains { !$0.isInspected } }

    /// Neue Namen und Konflikte, in der Reihenfolge der Liste. Rechnet jedes Mal neu; je Ansicht nur einmal abfragen.
    var plan: RenamePlan {
        let isCurrent = finishedRecipe == recipe
        let sources = items.map { item in
            let size = item.preview.map { outputSize(for: $0.size) }
            var source = RenameSource(url: item.url, originalName: item.originalName, width: size?.width,
                                      height: size?.height, date: item.date, targetFolder: targetFolder(of: item))
            if mode == .both { source.newExtension = settings.options.format.fileExtension }
            if isCurrent, case .done(let copy) = item.status { source.ownCopy = copy.lastPathComponent }
            return source
        }
        return RenamePlanner.plan(sources, rules: rename.rules, movesSources: movesOriginals) {
            listings[$0.standardizedFileURL.path] ?? []
        }
    }

    private func targetFolder(of item: BatchItem) -> URL {
        switch mode {
        case .rename where rename.makesCopies: rename.copyFolder ?? item.folder
        case .both where settings.location == .fixedFolder: settings.fixedFolder ?? item.folder
        default: item.folder
        }
    }

    /// Liest die Zielordner neu ein. Fehlt die Freigabe noch, bleibt ein Ordner leer; vor dem Ausführen wird sie
    /// eingeholt und noch einmal geprüft.
    func refreshListings() {
        listings = [:]
        guard mode != .resize else { return }
        for item in items {
            let folder = targetFolder(of: item)
            let key = folder.standardizedFileURL.path
            guard listings[key] == nil else { continue }
            let end = saver.folders.begin(folder)
            defer { end?() }
            listings[key] = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        }
    }

    // MARK: Ausführen

    private var recipe: Recipe {
        Recipe(mode: mode, longerSide: longerSide, options: settings.options, naming: settings.naming,
               location: settings.location, fixedFolder: settings.fixedFolder,
               copyFolder: rename.makesCopies ? rename.copyFolder : nil)
    }

    /// Bilder, die der nächste Start bearbeitet. Fertige zählen wieder mit, sobald sich eine Einstellung geändert hat.
    var pendingCount: Int { pendingCount(mode == .resize ? nil : plan) }

    func pendingCount(_ plan: RenamePlan?) -> Int {
        guard let plan, mode != .resize else {
            return finishedRecipe == recipe ? items.filter { !$0.isDone }.count : items.count
        }
        if movesOriginals { return plan.entries.filter(\.isChanged).count }
        return pending(plan).count
    }

    /// Einträge ohne passende fertige Kopie.
    private func pending(_ plan: RenamePlan) -> [(item: BatchItem, name: String)] {
        let isCurrent = finishedRecipe == recipe
        return zip(items, plan.entries).compactMap { item, entry in
            if isCurrent, case .done(let copy) = item.status, copy.lastPathComponent == entry.newName { return nil }
            return (item, entry.newName)
        }
    }

    var savedURLs: [URL] {
        items.compactMap { if case .done(let url) = $0.status { url } else { nil } }
    }
    var failedCount: Int { items.filter { if case .failed = $0.status { true } else { false } }.count }

    /// Zähler des laufenden Durchgangs.
    private(set) var completedInRun = 0
    private(set) var totalInRun = 0

    func start() {
        guard run == nil, !isRunning, !items.isEmpty else { return }
        run = Task {
            switch mode {
            case .resize: await saveResized()
            case .both: await saveRenamedAndResized()
            case .rename: if movesOriginals { await renameOriginals() } else { await copyRenamed() }
            }
            refreshListings()
            run = nil
        }
    }

    func cancel() { run?.cancel() }

    /// Wartet auf das Ende des laufenden Durchgangs.
    func finish() async { await run?.value }

    private func saveResized() async {
        guard pendingCount > 0, let destinations = askForDestinations() else { return }
        // Erst jetzt festhalten: Die Frage nach dem festen Ordner kann ihn gerade erst gesetzt haben.
        let recipe = recipe
        if recipe != finishedRecipe { resetStatus() }
        finishedRecipe = recipe
        await export(items.filter { !$0.isDone }, recipe, destinations) { item, size in
            recipe.naming.fileName(for: item.url.lastPathComponent, size: size, isResized: recipe.longerSide != nil,
                                   isCropped: false, format: recipe.options.format)
        }
    }

    private func saveRenamedAndResized() async {
        guard let destinations = askForDestinations(), let pending = checkedPending() else { return }
        let recipe = recipe
        let names = Dictionary(uniqueKeysWithValues: pending.map { ($0.item.id, $0.name) })
        finishedRecipe = recipe
        await export(pending.map(\.item), recipe, destinations) { item, _ in names[item.id] ?? "" }
    }

    /// Prüft mit frisch gelesenen Ordnern und gibt zurück, was zu tun ist; `nil` bei Konflikten.
    private func checkedPending() -> [(item: BatchItem, name: String)]? {
        refreshListings()
        let plan = plan
        guard !isInspecting, plan.isExecutable else { return nil }
        let pending = pending(plan)
        if finishedRecipe != recipe { resetStatus() } else { pending.forEach { update($0.item.id) { $0.status = .waiting } } }
        return pending.isEmpty ? nil : pending
    }

    private func resetStatus() { for index in items.indices { items[index].status = .waiting } }

    /// Klärt alle Freigaben vorab, damit mittendrin kein Dialog wartet; `nil` bei Abbruch.
    private func askForDestinations() -> [URL: URL]? {
        var destinations: [URL: URL] = [:]
        for item in items where destinations[item.folder] == nil {
            guard let folder = saver.destinationFolder(for: item.url) else { return nil }
            destinations[item.folder] = folder
        }
        return destinations
    }

    private func export(_ pending: [BatchItem], _ recipe: Recipe, _ destinations: [URL: URL],
                        name: (BatchItem, PixelSize) -> String) async {
        begin(pending.count)
        defer { end() }
        let byID = Dictionary(uniqueKeysWithValues: pending.map { ($0.id, $0) })
        await Self.forEach(pending.map { ($0.id, $0.url) }, begin: { id in
            self.update(id) { $0.status = .working }
        }, work: { url in
            Result { try autoreleasepool { try Self.encode(url, recipe) } }
        }, finished: { id, result in
            guard let item = byID[id] else { return }
            let status: BatchItem.Status
            do {
                let (data, size) = try result.get()
                let folder = destinations[item.folder] ?? item.folder
                status = .done(try self.saver.writeCopy(data, name: name(item, size), to: folder))
            } catch {
                status = .failed(ErrorText.saving(error))
            }
            self.update(id) { $0.status = status }
            self.completedInRun += 1
        })
    }

    private func begin(_ total: Int) {
        (completedInRun, totalInRun, isRunning) = (0, total, true)
        renamedCount = nil
    }

    private func end() {
        isRunning = false
        // Abgebrochene Bilder stehen wieder an.
        for index in items.indices where items[index].status == .working { items[index].status = .waiting }
    }

    nonisolated private static func encode(_ url: URL, _ recipe: Recipe) throws -> (Data, PixelSize) {
        let source = try LoadedImage.load(from: url)
        let size = outputSize(for: source.size, longerSide: recipe.longerSide)
        let job = ExportJob(source: source, edit: ImageEdit(), size: size, options: recipe.options)
        return (try job.encode(), size)
    }

    // MARK: Umbenennen

    /// Kopieren braucht einen Ordner; ohne bleibt es beim Umbenennen am Ort.
    func use(makesCopies: Bool) {
        guard !isRunning, !makesCopies || rename.copyFolder != nil || chooseCopyFolder() != nil else { return }
        rename.makesCopies = makesCopies
        refreshListings()
    }

    @discardableResult
    func chooseCopyFolder() -> URL? {
        let folder = saver.folders.choose(suggestion: rename.copyFolder, message: loc(
            "Wähle den Ordner für die umbenannten Kopien.", "Choose the folder for the renamed copies."))
        if let folder {
            rename.copyFolder = folder
            refreshListings()
        }
        return folder
    }

    private func copyRenamed() async {
        let known = rename.copyFolder.flatMap { saver.folders.perform(in: $0, {}) ? $0 : nil }
        guard let folder = known ?? chooseCopyFolder(), let pending = checkedPending() else { return }
        guard let close = saver.folders.begin(folder) else {
            message = ErrorText.saving(SaveError.noAccess(folder))
            return
        }
        defer { close() }
        finishedRecipe = recipe
        begin(pending.count)
        defer { end() }
        for (item, name) in pending where !Task.isCancelled {
            update(item.id) { $0.status = .working }
            let target = folder.appendingPathComponent(name, isDirectory: false)
            // `copyItem` schlägt fehl, wenn es das Ziel schon gibt, und überschreibt nicht.
            let result = await Task.detached { Result { try FileManager.default.copyItem(at: item.url, to: target) } }.value
            update(item.id) {
                switch result {
                case .success: $0.status = .done(target)
                case .failure(let error): $0.status = .failed(ErrorText.saving(error))
                }
            }
            completedInRun += 1
        }
    }

    private func renameOriginals() async {
        let folders = Array(Set(items.map(\.folder)))
        guard let close = saver.openForRenaming(folders, message: &message) else { return }
        defer { close() }
        refreshListings()
        let plan = plan
        guard !isInspecting, plan.isExecutable else { return }
        let moves = plan.entries.filter(\.isChanged).map { RenameMove(from: $0.source, to: $0.target) }
        guard !moves.isEmpty else { return }

        let previous = history.last
        do {
            // Erst sichern, dann umbenennen: So geht die Zuordnung auch bei einem Absturz nicht verloren.
            try history.set(try RenameRecord(moves))
        } catch {
            message = ErrorText.renaming(error)
            return
        }
        begin(moves.count)
        let result = await Task.detached { Result { try Renamer.perform(moves) } }.value
        end()
        switch result {
        case .success:
            follow(moves)
            renamedCount = moves.count
        case .failure(let error):
            // Bei unvollständiger Rücknahme bleibt die Zuordnung erhalten, sie wird noch gebraucht.
            if case RenameError.rollbackIncomplete = error {} else { try? history.set(previous) }
            message = ErrorText.renaming(error)
        }
    }

    /// Nur was in dieser Liste umbenannt wurde. Ältere Umbenennungen nimmt der eigene Menüpunkt zurück; ein ⌘Z,
    /// das etwas anderem galt, darf sie nicht treffen.
    var canUndoRename: Bool { renamedCount != nil && !isRunning }

    /// Nimmt die letzte Umbenennung zurück und zeigt in der Liste wieder die alten Namen.
    func undoRename() async {
        guard !isRunning, let record = history.last else { return }
        isRunning = true
        defer { isRunning = false }
        if let error = await saver.undo(record, history: history) {
            message = error
            return
        }
        follow(record.moves.map { RenameMove(from: $0.to, to: $0.from) })
        renamedCount = nil
        refreshListings()
    }

    /// Passt die Liste an die neuen Dateinamen an.
    private func follow(_ moves: [RenameMove]) {
        let targets = Dictionary(uniqueKeysWithValues: moves.map { ($0.from.path, $0.to) })
        for index in items.indices {
            guard let target = targets[items[index].url.path] else { continue }
            items[index].url = target
            items[index].status = .waiting
        }
    }

    // MARK: Hilfen

    private func update(_ id: BatchItem.ID, _ change: (inout BatchItem) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[index])
    }

    /// Erledigt `work` im Hintergrund, höchstens `parallelJobs` zugleich, und meldet jedes Ergebnis im Hauptthread.
    /// Nach einem Abbruch startet nichts Neues, und halbfertige Ergebnisse werden verworfen.
    private static func forEach<Output: Sendable>(
        _ files: [(BatchItem.ID, URL)], begin: (BatchItem.ID) -> Void = { _ in },
        work: @escaping @Sendable (URL) -> Output, finished: (BatchItem.ID, Output) -> Void
    ) async {
        await withTaskGroup(of: (BatchItem.ID, Output).self) { group in
            var remaining = files.makeIterator()
            func startNext() {
                guard !Task.isCancelled, let (id, url) = remaining.next() else { return }
                begin(id)
                group.addTask(priority: .userInitiated) { (id, work(url)) }
            }
            for _ in 0..<parallelJobs { startNext() }
            for await (id, output) in group {
                if !Task.isCancelled { finished(id, output) }
                startNext()
            }
        }
    }
}

private extension BatchItem {
    var folder: URL { url.deletingLastPathComponent() }
    var isDone: Bool { if case .done = status { true } else { false } }
}
