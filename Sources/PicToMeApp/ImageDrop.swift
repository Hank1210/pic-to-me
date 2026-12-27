import SwiftUI
import UniformTypeIdentifiers

/// Holt Dateien oder Bilddaten aus einem Drag & Drop.
struct ImageDrop: DropDelegate {
    static let types: [UTType] = [.fileURL, .image]

    let model: ImageModel
    @Binding var isTargeted: Bool

    func dropEntered(info: DropInfo) { isTargeted = true }
    func dropExited(info: DropInfo) { isTargeted = false }

    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        // Dateien einzeln abfragen: Zusammen mit `.image` liefert macOS auch für Dateien nur die Bilddaten, und das
        // Bild hätte weder Namen noch Ordner.
        let files = info.itemProviders(for: [.fileURL])
            .filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        if !files.isEmpty {
            Task {
                var urls: [URL] = []
                for file in files { if let url = await Self.url(from: file) { urls.append(url) } }
                await model.open(urls)
            }
            return true
        }
        // Aus Browsern und anderen Apps kommt das Bild ohne Datei.
        guard let image = info.itemProviders(for: [.image])
            .first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) })
        else { return false }
        Task { if let data = await Self.data(from: image) { await model.open(data) } }
        return true
    }

    private static func url(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in continuation.resume(returning: url) }
        }
    }

    private static func data(from provider: NSItemProvider) async -> Data? {
        await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(for: .image) { data, _ in continuation.resume(returning: data) }
        }
    }
}
