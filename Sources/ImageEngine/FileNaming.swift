import Foundation

/// Bildet die Dateinamen der gespeicherten Kopien.
public struct FileNaming: Equatable, Codable, Sendable {
    /// Platzhalter für die längere Seite in Pixeln.
    public static let pixelPlaceholder = "{px}"

    public var resizedSuffix: String
    public var croppedSuffix: String

    public init(resizedSuffix: String = "-{px}px", croppedSuffix: String = "-crop") {
        self.resizedSuffix = resizedSuffix
        self.croppedSuffix = croppedSuffix
    }

    /// Name der Kopie mit Endung, z. B. `strand-1200px.jpg`. Skalieren geht vor Zuschneiden; wurde beides nicht
    /// getan, bleibt der Name gleich und `availableURL` weicht bei Bedarf aus.
    public func fileName(for original: String, size: PixelSize, isResized: Bool, isCropped: Bool,
                         format: ExportFormat) -> String {
        let base = (original as NSString).deletingPathExtension
        let suffix = isResized
            ? resizedSuffix.replacingOccurrences(of: Self.pixelPlaceholder, with: String(size.longerSide))
            : (isCropped ? croppedSuffix : "")
        // `/` und `:` trennen auf dem Mac Ordner; ein eingestelltes Suffix darf nicht in einen anderen Ordner führen.
        let safeSuffix = suffix.replacingOccurrences(of: "[/:]", with: "-", options: .regularExpression)
        return "\(base)\(safeSuffix).\(format.fileExtension)"
    }

    /// Freier Pfad in `directory`; ist der Name vergeben, wird `-2`, `-3` … angehängt.
    public static func availableURL(for fileName: String, in directory: URL,
                                    exists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> URL {
        let base = (fileName as NSString).deletingPathExtension
        let ext = (fileName as NSString).pathExtension
        var candidate = directory.appendingPathComponent(fileName, isDirectory: false)
        var number = 2
        while exists(candidate) {
            let name = ext.isEmpty ? "\(base)-\(number)" : "\(base)-\(number).\(ext)"
            candidate = directory.appendingPathComponent(name, isDirectory: false)
            number += 1
        }
        return candidate
    }
}
