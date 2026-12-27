import Foundation
import ImageEngine
import RenameEngine

enum SaveError: Error {
    case noAccess(URL)
    case isOriginal
}

/// Findet den Zielordner und schreibt Kopien; gemeinsam für Einzelbild und Batch.
@MainActor
struct FileSaver {
    let settings: ExportSettings
    let folders: FolderAccess

    /// Zielordner für eine Kopie von `source`. Fehlt die Freigabe, fragt die App einmal danach; `nil` bei Abbruch.
    func destinationFolder(for source: URL?) -> URL? {
        if settings.location == .besideOriginal, let source {
            let folder = source.deletingLastPathComponent()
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

    /// Öffnet den Zugriff auf alle Ordner, deren Dateien umbenannt werden sollen, und fragt nach fehlenden Freigaben.
    /// Gibt eine Funktion zum Schließen zurück; `nil` bei Abbruch oder falschem Ordner.
    func openForRenaming(_ list: [URL], message: inout String?) -> (() -> Void)? {
        var ends: [() -> Void] = []
        for folder in list {
            var end = folders.begin(folder)
            if end == nil {
                let chosen = folders.choose(suggestion: folder, message: loc(
                    "Damit Pic to me Dateien umbenennen kann, gib bitte den Ordner „\(folder.lastPathComponent)“ frei. Das ist nur einmal nötig.",
                    "To rename files, please allow access to the folder “\(folder.lastPathComponent)”. This is needed only once."))
                end = folders.begin(folder)
                if end == nil {
                    ends.forEach { $0() }
                    if chosen != nil { message = ErrorText.saving(SaveError.noAccess(folder)) }
                    return nil
                }
            }
            // Für das Zurücknehmen nach einem Neustart.
            folders.keepAccess(to: folder)
            if let end { ends.append(end) }
        }
        return { ends.forEach { $0() } }
    }

    /// Nimmt eine Umbenennung zurück. Gibt einen Fehlertext zurück oder `nil`, wenn alles geklappt hat oder der
    /// Nutzer die Freigabe abgebrochen hat.
    func undo(_ record: RenameRecord, history: RenameHistory) async -> String? {
        var message: String?
        guard let close = openForRenaming(record.folders, message: &message) else {
            return message ?? loc("Ohne Freigabe des Ordners lässt sich nichts zurücknehmen.",
                                  "Without access to the folder, nothing can be undone.")
        }
        defer { close() }
        switch await Task.detached(operation: { Result { try Renamer.undo(record) } }).value {
        case .success:
            try? history.set(nil)
            return nil
        case .failure(let error):
            return ErrorText.undoing(error)
        }
    }

    /// Schreibt unter einem freien Namen. Taucht die Datei genau dazwischen auf, geht es mit dem nächsten weiter.
    func writeCopy(_ data: Data, name: String, to folder: URL) throws -> URL {
        var saved: URL?
        _ = try folders.perform(in: folder) {
            while saved == nil {
                let url = FileNaming.availableURL(for: name, in: folder)
                do {
                    try ImageExporter.write(data, toNewFile: url)
                    saved = url
                } catch CocoaError.fileWriteFileExists {
                    continue
                }
            }
        }
        guard let saved else { throw SaveError.noAccess(folder) }
        return saved
    }
}

/// Fehlertexte für die Oberfläche.
enum ErrorText {
    static func loading(_ error: Error, file: String?) -> String {
        let name = file.map { "„\($0)“" } ?? loc("Das Bild", "The image")
        if error is ImageEngineError {
            return loc("\(name) ist kein unterstütztes Bild oder beschädigt.",
                       "\(name) is damaged or not a supported image.")
        }
        return loc("\(name) lässt sich nicht lesen: \(error.localizedDescription)",
                   "\(name) cannot be read: \(error.localizedDescription)")
    }

    static func renaming(_ error: Error) -> String {
        if case RenameError.rollbackIncomplete(let names) = error { return incomplete(names) }
        return loc("Es wurde nichts umbenannt. \(reason(error))", "Nothing was renamed. \(reason(error))")
    }

    static func undoing(_ error: Error) -> String {
        if case RenameError.rollbackIncomplete(let names) = error { return incomplete(names) }
        return loc("Die Umbenennung wurde nicht zurückgenommen. \(reason(error))",
                   "The renaming was not undone. \(reason(error))")
    }

    private static func incomplete(_ names: [String]) -> String {
        let list = names.prefix(5).joined(separator: ", ")
        return loc("Nach einem Fehler ließen sich \(names.count) Dateien nicht zurückbenennen: \(list)",
                   "After an error, \(names.count) files could not be renamed back: \(list)")
    }

    private static func reason(_ error: Error) -> String {
        switch error {
        case RenameError.exists(let name):
            loc("„\(name)“ gibt es schon.", "“\(name)” already exists.")
        case RenameError.changed(let name):
            loc("„\(name)“ fehlt oder wurde inzwischen verändert.", "“\(name)” is missing or has been changed since.")
        case RenameError.system(let name, let code):
            loc("„\(name)“: \(String(cString: strerror(code)))", "“\(name)”: \(String(cString: strerror(code)))")
        default: error.localizedDescription
        }
    }

    static func saving(_ error: Error) -> String {
        switch error {
        case SaveError.isOriginal:
            loc("Das Original wird nie überschrieben. Bitte wähle einen anderen Namen.",
                "The original is never overwritten. Please choose another name.")
        case SaveError.noAccess(let folder):
            loc("Pic to me darf nicht in „\(folder.lastPathComponent)“ speichern. In den Einstellungen (⌘,) kannst du einen festen Ordner wählen.",
                "Pic to me may not save in “\(folder.lastPathComponent)”. You can choose a fixed folder in the settings (⌘,).")
        case ImageEngineError.encodingFailed(let format):
            loc("Das Bild lässt sich in dieser Größe nicht als \(format.label) speichern.",
                "The image cannot be saved as \(format.label) at this size.")
        case ImageEngineError.imageTooLarge(let maxSide):
            loc("WebP erlaubt höchstens \(maxSide) Pixel je Seite. Bitte wähle eine kleinere Größe oder ein anderes Format.",
                "WebP allows at most \(maxSide) pixels per side. Please choose a smaller size or another format.")
        case ImageEngineError.unreadableImage:
            loc("Die Datei ist kein unterstütztes Bild oder beschädigt.", "The file is damaged or not a supported image.")
        case is ImageEngineError:
            loc("Das Bild konnte nicht berechnet werden. Vielleicht ist die Zielgröße zu groß.",
                "The image could not be rendered. The target size may be too large.")
        default:
            loc("Speichern fehlgeschlagen: \(error.localizedDescription)", "Saving failed: \(error.localizedDescription)")
        }
    }
}
