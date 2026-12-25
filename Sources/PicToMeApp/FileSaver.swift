import Foundation
import ImageEngine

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
