import Foundation
import ImageEngine

/// Kodiert im Hintergrund, immer nur ein Bild zugleich, und merkt sich das letzte Ergebnis. So liefert die
/// Größenanzeige zugleich die fertige Datei für das Speichern.
actor ExportWorker {
    /// Unterscheidet Aufträge, ohne Bilder zu vergleichen.
    struct Key: Equatable, Sendable {
        let image: Int
        let edit: ImageEdit
        let size: PixelSize
        let options: ExportOptions
    }

    private var last: (key: Key, data: Data)?

    func encode(_ job: ExportJob, key: Key) throws -> Data {
        if let last, last.key == key { return last.data }
        // Beim Ziehen am Qualitätsregler überholte Aufträge gar nicht erst beginnen.
        try Task.checkCancellation()
        last = nil
        let data = try job.encode()
        last = (key, data)
        return data
    }
}
