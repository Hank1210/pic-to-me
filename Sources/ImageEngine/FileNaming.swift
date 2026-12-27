import Foundation

/// Bildet die Dateinamen der gespeicherten Kopien.
public struct FileNaming: Equatable, Codable, Sendable {
    /// Platzhalter für die längere Seite in Pixeln.
    public static let pixelPlaceholder = "{px}"

    public var resizedSuffix: String
    public var croppedSuffix: String
    /// Ausgeschaltet bleibt der Text erhalten, damit er beim Einschalten wieder da ist.
    public var usesResizedSuffix: Bool
    public var usesCroppedSuffix: Bool

    public init(resizedSuffix: String = "-{px}px", croppedSuffix: String = "-crop",
                usesResizedSuffix: Bool = true, usesCroppedSuffix: Bool = true) {
        self.resizedSuffix = resizedSuffix
        self.croppedSuffix = croppedSuffix
        self.usesResizedSuffix = usesResizedSuffix
        self.usesCroppedSuffix = usesCroppedSuffix
    }

    /// Version 1.0.0 kannte die Schalter nicht; dort waren beide Zusätze immer an.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(resizedSuffix: try values.decode(String.self, forKey: .resizedSuffix),
                  croppedSuffix: try values.decode(String.self, forKey: .croppedSuffix),
                  usesResizedSuffix: try values.decodeIfPresent(Bool.self, forKey: .usesResizedSuffix) ?? true,
                  usesCroppedSuffix: try values.decodeIfPresent(Bool.self, forKey: .usesCroppedSuffix) ?? true)
    }

    /// Name der Kopie mit Endung, z. B. `strand-1200px.jpg`. Skalieren geht vor Zuschneiden. Trifft kein
    /// eingeschalteter Zusatz zu, bleibt der Name gleich und `availableURL` weicht bei Bedarf aus.
    public func fileName(for original: String, size: PixelSize, isResized: Bool, isCropped: Bool,
                         format: ExportFormat) -> String {
        let base = (original as NSString).deletingPathExtension
        let suffix = isResized && usesResizedSuffix
            ? resizedSuffix.replacingOccurrences(of: Self.pixelPlaceholder, with: String(size.longerSide))
            : (isCropped && usesCroppedSuffix ? croppedSuffix : "")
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
