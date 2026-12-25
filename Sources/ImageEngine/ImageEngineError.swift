import Foundation

public enum ImageEngineError: Error, Equatable {
    /// Die Datei ist kein lesbares Bild oder beschädigt.
    case unreadableImage
    /// Core Image oder Core Graphics konnte das Ergebnis nicht berechnen, z. B. weil es zu groß ist.
    case renderingFailed
    /// Dieses System kann das Format nicht schreiben.
    case encodingFailed(ExportFormat)
}
