import CoreGraphics
import Foundation
import ImageEngine
import Observation

struct BatchItem: Identifiable {
    enum Status: Equatable {
        case waiting, working
        case done(URL)
        case failed(String)
    }

    let url: URL
    var preview: ImagePreview?
    var status = Status.waiting
    var id: URL { url }
}

/// Batch-Modus: viele Bilder auf eine Größe bringen.
@MainActor @Observable
final class BatchModel {
    private(set) var items: [BatchItem] = []
    /// Zahl der übergebenen Dateien, die keine Bilder sind.
    private(set) var skippedCount = 0
    /// Längere Seite; `nil` behält die Originalgröße, etwa um nur das Format zu ändern.
    private(set) var longerSide: Int?
    private(set) var isRunning = false
    var message: String?
    let settings: ExportSettings

    /// Womit die fertigen Kopien entstanden sind. Ändert sich etwas daran, gelten sie nicht mehr als erledigt.
    private struct Recipe: Equatable {
        let longerSide: Int?
        let options: ExportOptions
        let naming: FileNaming
        let location: SaveLocation
        let fixedFolder: URL?
    }

    private var finishedRecipe: Recipe?
    @ObservationIgnored private let saver: FileSaver
    @ObservationIgnored private var run: Task<Void, Never>?
    @ObservationIgnored private var scopes: [URL] = []

    /// Mehr gleichzeitig brächte wenig Tempo, aber viel Speicher: Ein 48-Megapixel-Foto belegt dekodiert rund 200 MB.
    private static let parallelJobs = min(4, max(1, ProcessInfo.processInfo.activeProcessorCount / 2))

    init(saver: FileSaver) {
        self.saver = saver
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

    /// Lädt fehlende Vorschaubilder im Hintergrund.
    func loadPreviews() async {
        let missing = items.filter { $0.preview == nil }.map(\.url)
        await Self.forEach(missing, work: { url in
            try? autoreleasepool { try ImagePreview.load(from: url, maxPixels: 96) }
        }, finished: { url, preview in
            if let preview { self.update(url) { $0.preview = preview } }
        })
    }

    // MARK: Größe

    func use(longerSide: Int?) {
        guard !isRunning else { return }
        self.longerSide = longerSide
        settings.lastPresetSide = longerSide
    }

    func use(_ preset: SizePreset) {
        settings.options.format = preset.format
        settings.options.quality = preset.quality
        use(longerSide: preset.longerSide)
    }

    func outputSize(for size: PixelSize) -> PixelSize { Self.outputSize(for: size, longerSide: longerSide) }

    /// Bilder, die schon kleiner sind und deshalb ihre Größe behalten.
    var smallerCount: Int {
        guard let longerSide else { return 0 }
        return items.filter { ($0.preview?.size.longerSide ?? .max) < longerSide }.count
    }

    nonisolated private static func outputSize(for size: PixelSize, longerSide: Int?) -> PixelSize {
        guard let longerSide, longerSide < size.longerSide else { return size }
        return ResizeCalculator.size(of: size, longerSide: longerSide)
    }

    // MARK: Ausführen

    private var recipe: Recipe {
        Recipe(longerSide: longerSide, options: settings.options, naming: settings.naming,
               location: settings.location, fixedFolder: settings.fixedFolder)
    }

    /// Bilder, die der nächste Start bearbeitet. Fertige zählen wieder mit, sobald sich eine Einstellung geändert hat.
    var pendingCount: Int {
        finishedRecipe == recipe ? items.filter { !$0.isDone }.count : items.count
    }

    var savedURLs: [URL] {
        items.compactMap { if case .done(let url) = $0.status { url } else { nil } }
    }
    var failedCount: Int { items.filter { if case .failed = $0.status { true } else { false } }.count }

    /// Zähler des laufenden Durchgangs.
    private(set) var completedInRun = 0
    private(set) var totalInRun = 0

    func start() {
        guard run == nil, pendingCount > 0 else { return }
        run = Task {
            await process()
            run = nil
        }
    }

    func cancel() { run?.cancel() }

    /// Wartet auf das Ende des laufenden Durchgangs.
    func finish() async { await run?.value }

    private func process() async {
        // Alle Freigaben vorab klären, damit mittendrin kein Dialog wartet.
        var destinations: [URL: URL] = [:]
        for item in items where destinations[item.folder] == nil {
            guard let folder = saver.destinationFolder(for: item.url) else { return }
            destinations[item.folder] = folder
        }

        // Erst jetzt festhalten: Die Frage nach dem festen Ordner kann ihn gerade erst gesetzt haben.
        let recipe = recipe
        for index in items.indices where recipe != finishedRecipe || !items[index].isDone {
            items[index].status = .waiting
        }
        finishedRecipe = recipe

        let pending = items.filter { !$0.isDone }.map(\.url)
        (completedInRun, totalInRun, isRunning) = (0, pending.count, true)
        defer {
            isRunning = false
            // Abgebrochene Bilder stehen wieder an.
            for index in items.indices where items[index].status == .working { items[index].status = .waiting }
        }

        await Self.forEach(pending, begin: { url in
            self.update(url) { $0.status = .working }
        }, work: { url in
            Result { try autoreleasepool { try Self.encode(url, recipe) } }
        }, finished: { url, result in
            let status: BatchItem.Status
            do {
                let (data, size) = try result.get()
                let name = recipe.naming.fileName(for: url.lastPathComponent, size: size,
                                                  isResized: recipe.longerSide != nil, isCropped: false,
                                                  format: recipe.options.format)
                let folder = destinations[url.deletingLastPathComponent()] ?? url.deletingLastPathComponent()
                status = .done(try self.saver.writeCopy(data, name: name, to: folder))
            } catch {
                status = .failed(ErrorText.saving(error))
            }
            self.update(url) { $0.status = status }
            self.completedInRun += 1
        })
    }

    nonisolated private static func encode(_ url: URL, _ recipe: Recipe) throws -> (Data, PixelSize) {
        let source = try LoadedImage.load(from: url)
        let size = outputSize(for: source.size, longerSide: recipe.longerSide)
        let job = ExportJob(source: source, edit: ImageEdit(), size: size, options: recipe.options)
        return (try job.encode(), size)
    }

    private func update(_ url: URL, _ change: (inout BatchItem) -> Void) {
        guard let index = items.firstIndex(where: { $0.url == url }) else { return }
        change(&items[index])
    }

    /// Erledigt `work` im Hintergrund, höchstens `parallelJobs` zugleich, und meldet jedes Ergebnis im Hauptthread.
    /// Nach einem Abbruch startet nichts Neues, und halbfertige Ergebnisse werden verworfen.
    private static func forEach<Output: Sendable>(
        _ urls: [URL], begin: (URL) -> Void = { _ in },
        work: @escaping @Sendable (URL) -> Output, finished: (URL, Output) -> Void
    ) async {
        await withTaskGroup(of: (URL, Output).self) { group in
            var remaining = urls.makeIterator()
            func startNext() {
                guard !Task.isCancelled, let url = remaining.next() else { return }
                begin(url)
                group.addTask(priority: .userInitiated) { (url, work(url)) }
            }
            for _ in 0..<parallelJobs { startNext() }
            for await (url, output) in group {
                if !Task.isCancelled { finished(url, output) }
                startNext()
            }
        }
    }
}

private extension BatchItem {
    var folder: URL { url.deletingLastPathComponent() }
    var isDone: Bool { if case .done = status { true } else { false } }
}
