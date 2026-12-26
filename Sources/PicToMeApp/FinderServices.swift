import AppKit
import ImageEngine

/// Die beiden Einträge im Rechtsklick-Menü des Finders. Angemeldet sind sie unter `NSServices` in der Info.plist;
/// die Methodennamen müssen zu `NSMessage` dort passen.
@MainActor
final class FinderServices: NSObject {
    private let model: ImageModel
    /// Holt das Fenster nach vorn; ohne Aufruf bleibt es beim Skalieren unsichtbar.
    private let showWindow: () -> Void
    /// Wird gerufen, wenn kein Dienst mehr arbeitet.
    private let becameIdle: () -> Void
    private var jobs = 0
    var isBusy: Bool { jobs > 0 }

    init(model: ImageModel, showWindow: @escaping () -> Void, becameIdle: @escaping () -> Void) {
        self.model = model
        self.showWindow = showWindow
        self.becameIdle = becameIdle
    }

    /// „Mit Pic to me skalieren“
    @objc func resizeImages(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        // Die Ablage gilt nur während dieses Aufrufs; gearbeitet wird danach, damit der Finder nicht wartet.
        guard let urls = files(on: pasteboard, error) else { return becameIdleIfDone() }
        jobs += 1
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Resizing images")
        Task {
            if let message = await resize(urls) { showAlert(message) }
            ProcessInfo.processInfo.endActivity(activity)
            jobs -= 1
            becameIdleIfDone()
        }
    }

    /// „Mit Pic to me umbenennen“
    @objc func renameImages(_ pasteboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard let urls = files(on: pasteboard, error) else { return becameIdleIfDone() }
        showWindow()
        Task { await model.openBatch(urls, mode: .rename, replacesList: true) }
    }

    /// Skaliert mit der zuletzt gewählten Größe und den Einstellungen fürs Speichern, unabhängig vom Fenster.
    /// Gibt eine Meldung zurück, wenn etwas nicht geklappt hat.
    func resize(_ urls: [URL]) async -> String? {
        let selection = await ImageModel.collect(urls)
        guard !selection.images.isEmpty else { return ImageModel.noImagesMessage }
        let batch = BatchModel(saver: model.saver, rename: model.renameSettings, history: model.renameHistory)
        batch.add(selection, roots: urls)
        defer { batch.close() }
        batch.start()
        await batch.finish()
        let failures = batch.items.compactMap { item -> String? in
            guard case .failed(let reason) = item.status else { return nil }
            return "\(item.url.lastPathComponent): \(reason)"
        }
        guard !failures.isEmpty else { return nil }
        let list = failures.prefix(5).joined(separator: "\n")
        return loc("\(failures.count) von \(imageCount(batch.items.count)) nicht gespeichert.\n\n\(list)",
                   "\(failures.count) of \(imageCount(batch.items.count)) not saved.\n\n\(list)")
    }

    private func files(on pasteboard: NSPasteboard, _ error: AutoreleasingUnsafeMutablePointer<NSString>) -> [URL]? {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        if let urls, !urls.isEmpty { return urls }
        error.pointee = loc("Es wurden keine Dateien übergeben.", "No files were provided.") as NSString
        return nil
    }

    private func becameIdleIfDone() { if !isBusy { becameIdle() } }

    private func showAlert(_ message: String) {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = AppIdentity.name
        alert.informativeText = message
        alert.runModal()
    }
}
