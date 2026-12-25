import AppKit
import ImageEngine
import Observation
import UniformTypeIdentifiers

/// Zustand des Fensters: das geöffnete Bild und alle Wege, eines zu laden.
@MainActor @Observable
final class ImageModel {
    private(set) var loaded: LoadedImage?
    /// Quelldatei; `nil` bei eingefügten Bildern.
    private(set) var sourceURL: URL?
    private(set) var isLoading = false
    var message: String?

    /// Zählt Ladevorgänge. Ein langsames älteres Bild darf ein neueres nicht ersetzen.
    private var generation = 0

    var title: String {
        guard loaded != nil else { return AppIdentity.name }
        return sourceURL?.lastPathComponent ?? loc("Eingefügtes Bild", "Pasted image")
    }

    /// Pixelmaße ohne Tausendertrennung.
    var sizeText: String { loaded.map { "\($0.size.width) × \($0.size.height) px" } ?? "" }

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
        case .success(let image):
            loaded = image
            sourceURL = url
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
