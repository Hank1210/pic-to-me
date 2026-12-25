import CoreGraphics
import Foundation

/// Alles, was für eine gespeicherte Kopie nötig ist: Original, Bearbeitung, Zielgröße und Format.
public struct ExportJob: Sendable {
    public let source: LoadedImage
    public let edit: ImageEdit
    public let size: PixelSize
    public let options: ExportOptions

    public init(source: LoadedImage, edit: ImageEdit, size: PixelSize, options: ExportOptions) {
        self.source = source
        self.edit = edit
        self.size = size
        self.options = options
    }

    /// Rechnet das Ergebnis aus dem Original und kodiert es. Dauert bei großen Bildern; nicht im Hauptthread rufen.
    public func encode() throws -> Data {
        let image = try ImageProcessor.resize(try edit.apply(to: source.image), to: size)
        return try ImageExporter.encode(image, options: options, properties: source.properties)
    }
}
