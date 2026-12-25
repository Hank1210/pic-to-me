import Foundation
import UniformTypeIdentifiers

/// Holt Dateien oder Bilddaten aus einem Drag & Drop.
enum ImageDrop {
    static let types: [UTType] = [.fileURL, .image]

    @MainActor
    static func handle(_ providers: [NSItemProvider], model: ImageModel) -> Bool {
        let files = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        if !files.isEmpty {
            Task {
                var urls: [URL] = []
                for file in files { if let url = await url(from: file) { urls.append(url) } }
                await model.open(urls)
            }
            return true
        }
        // Aus Browsern und anderen Apps kommt das Bild ohne Datei.
        guard let image = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) })
        else { return false }
        Task { if let data = await data(from: image) { await model.open(data) } }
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
