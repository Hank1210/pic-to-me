import AppKit
import ImageEngine
import UniformTypeIdentifiers

/// Meldung nach dem Speichern. Die Kennung unterscheidet zwei Speichervorgänge derselben Datei.
struct SavedFile: Equatable {
    let id = UUID()
    let url: URL
}

extension ImageModel {
    // MARK: Dateigröße

    /// Bearbeitung einschließlich des noch nicht übernommenen Rahmens: Gespeichert wird, was im Rahmen steht.
    private var editForExport: ImageEdit? {
        guard let source = loaded?.size else { return nil }
        var result = edit
        result.crop(to: cropFrame, source: source)
        return result
    }

    var exportKey: ExportWorker.Key? { exportKey(options: settings.options) }

    private func exportKey(options: ExportOptions) -> ExportWorker.Key? {
        guard let editForExport, let outputSize else { return nil }
        return ExportWorker.Key(image: imageID, edit: editForExport, size: outputSize, options: options)
    }

    private func encode(_ options: ExportOptions) async throws -> Data? {
        guard let loaded, let key = exportKey(options: options) else { return nil }
        return try await worker.encode(
            ExportJob(source: loaded, edit: key.edit, size: key.size, options: options), key: key)
    }

    /// Aktualisiert die Größenanzeige. Wird abgebrochen und neu gestartet, sobald sich etwas ändert.
    func updateEstimate(delay: Duration = .milliseconds(250)) async {
        estimatedBytes = nil
        guard exportKey != nil else { return }
        try? await Task.sleep(for: delay)
        guard !Task.isCancelled else { return }
        // Fehler meldet erst das Speichern; die Anzeige bleibt dann leer.
        let data = try? await encode(settings.options)
        if !Task.isCancelled { estimatedBytes = data?.count }
    }

    // MARK: Speichern

    /// ⌘S: Kopie neben dem Original oder im festen Ordner.
    func saveCopy() async {
        await saving {
            guard let folder = self.destinationFolder(), let data = try await self.encode(self.settings.options)
            else { return nil }
            let name = self.suggestedFileName(self.settings.options.format)
            var saved: URL?
            let allowed = try self.folders.perform(in: folder) { saved = try Self.writeCopy(data, name: name, to: folder) }
            if !allowed { throw SaveError.noAccess(folder) }
            return saved
        }
    }

    /// ⇧⌘S: Ordner, Name und Format wählen.
    func saveAs() async {
        guard image != nil else { return }
        let panel = NSSavePanel()
        let accessory = FormatAccessory(panel: panel, format: settings.options.format)
        panel.accessoryView = accessory.view
        panel.nameFieldStringValue = suggestedFileName(settings.options.format)
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        settings.options.format = accessory.format
        await save(to: url)
    }

    /// Schreibt an einen ausdrücklich gewählten Ort. Eine andere Datei darf dabei ersetzt werden, das hat der Dialog
    /// schon erfragt; das Original nie.
    func save(to url: URL) async {
        await saving {
            if let source = self.sourceURL, Self.isSameFile(source, url) { throw SaveError.isOriginal }
            guard let data = try await self.encode(self.settings.options) else { return nil }
            try data.write(to: url, options: .atomic)
            return url
        }
    }

    private enum SaveError: Error {
        case noAccess(URL)
        case isOriginal
    }

    private func saving(_ body: @MainActor () async throws -> URL?) async {
        guard image != nil, !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            if let url = try await body() { savedFile = SavedFile(url: url) }
        } catch SaveError.isOriginal {
            message = loc("Das Original wird nie überschrieben. Bitte wähle einen anderen Namen.",
                          "The original is never overwritten. Please choose another name.")
        } catch SaveError.noAccess(let folder) {
            message = loc("Pic to me darf nicht in „\(folder.lastPathComponent)“ speichern. Mit ⇧⌘S kannst du einen anderen Ort wählen.",
                          "Pic to me may not save in “\(folder.lastPathComponent)”. Press ⇧⌘S to choose another place.")
        } catch let error as ImageEngineError {
            message = error == .encodingFailed(settings.options.format)
                ? loc("Das Bild lässt sich in dieser Größe nicht als \(settings.options.format.label) speichern.",
                      "The image cannot be saved as \(settings.options.format.label) at this size.")
                : loc("Das Bild konnte nicht berechnet werden. Vielleicht ist die Zielgröße zu groß.",
                      "The image could not be rendered. The target size may be too large.")
        } catch {
            message = loc("Speichern fehlgeschlagen: \(error.localizedDescription)",
                          "Saving failed: \(error.localizedDescription)")
        }
    }

    func suggestedFileName(_ format: ExportFormat) -> String {
        guard let outputSize else { return "" }
        return settings.naming.fileName(
            for: sourceURL?.lastPathComponent ?? loc("Bild", "Image"), size: outputSize, isResized: isResized,
            isCropped: editForExport?.isCropped ?? false, format: format)
    }

    /// Zielordner für ⌘S. Fehlt die Freigabe, fragt die App einmal danach; `nil` bei Abbruch.
    private func destinationFolder() -> URL? {
        if settings.location == .besideOriginal, let sourceURL {
            let folder = sourceURL.deletingLastPathComponent()
            if folders.perform(in: folder, {}) { return folder }
            let chosen = folders.choose(suggestion: folder, message: loc(
                "Damit Pic to me Kopien neben dem Original speichern kann, gib bitte den Ordner „\(folder.lastPathComponent)“ frei. Das ist nur einmal nötig.",
                "To save copies next to the original, please allow access to the folder “\(folder.lastPathComponent)”. This is needed only once."))
            // Wer hier einen anderen Ordner wählt, will offenbar dorthin speichern.
            return chosen.map { FolderAccess.covers($0, folder) ? folder : $0 }
        }
        if let fixed = settings.fixedFolder, folders.perform(in: fixed, {}) { return fixed }
        return chooseFixedFolder()
    }

    @discardableResult
    func chooseFixedFolder() -> URL? {
        let folder = folders.choose(suggestion: settings.fixedFolder, message: loc(
            "Wähle den Ordner, in dem Pic to me Bilder speichert.", "Choose the folder where Pic to me saves images."))
        if let folder { settings.fixedFolder = folder }
        return folder
    }

    /// Wählt einen freien Namen und schreibt. Taucht die Datei genau dazwischen auf, geht es mit dem nächsten weiter.
    private static func writeCopy(_ data: Data, name: String, to folder: URL) throws -> URL {
        while true {
            let url = FileNaming.availableURL(for: name, in: folder)
            do {
                try ImageExporter.write(data, toNewFile: url)
                return url
            } catch CocoaError.fileWriteFileExists {
                continue
            }
        }
    }

    private static func isSameFile(_ a: URL, _ b: URL) -> Bool {
        let id = { (url: URL) in
            try? url.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
        }
        if let first = id(a), let second = id(b) { return first.isEqual(second) }
        return a.resolvingSymlinksInPath().path.lowercased() == b.resolvingSymlinksInPath().path.lowercased()
    }
}

/// Formatauswahl im Dialog „Speichern unter“.
@MainActor
private final class FormatAccessory: NSObject {
    let view: NSView
    private(set) var format: ExportFormat
    private let panel: NSSavePanel

    init(panel: NSSavePanel, format: ExportFormat) {
        self.panel = panel
        self.format = format
        let popUp = NSPopUpButton()
        popUp.addItems(withTitles: ExportFormat.allCases.map(\.label))
        popUp.selectItem(withTitle: format.label)
        let stack = NSStackView(views: [NSTextField(labelWithString: loc("Format:", "Format:")), popUp])
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 20, bottom: 12, right: 20)
        view = stack
        super.init()
        popUp.target = self
        popUp.action = #selector(changed(_:))
        panel.allowedContentTypes = [format.type]
    }

    @objc private func changed(_ sender: NSPopUpButton) {
        format = ExportFormat.allCases[sender.indexOfSelectedItem]
        // Der Dialog passt die Endung im Namensfeld selbst an.
        panel.allowedContentTypes = [format.type]
    }
}
