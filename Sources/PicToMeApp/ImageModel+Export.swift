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
            guard let folder = self.saver.destinationFolder(for: self.sourceURL), let data = try await self.encode(self.settings.options)
            else { return nil }
            return try self.saver.writeCopy(data, name: self.suggestedFileName(self.settings.options.format), to: folder)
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

    private func saving(_ body: @MainActor () async throws -> URL?) async {
        guard image != nil, !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        let current = imageID
        do {
            if let url = try await body() {
                savedFile = SavedFile(url: url)
                // Inzwischen kann ein anderes Bild geöffnet sein.
                if imageID == current { rememberCopy(url) }
            }
        } catch {
            message = ErrorText.saving(error)
        }
    }

    func suggestedFileName(_ format: ExportFormat) -> String {
        guard let outputSize else { return "" }
        return settings.naming.fileName(
            for: sourceURL?.lastPathComponent ?? loc("Bild", "Image"), size: outputSize, isResized: isResized,
            isCropped: editForExport?.isCropped ?? false, format: format)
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
