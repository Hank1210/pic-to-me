import Foundation

/// Platzhalter im Namensmuster. Jeder hat eine deutsche und eine englische Schreibweise; beide gelten immer.
public enum RenamePlaceholder: CaseIterable, Sendable {
    case name, number, date, width, height, folder

    public var german: String {
        switch self {
        case .name: "{name}"
        case .number: "{nr}"
        case .date: "{datum}"
        case .width: "{breite}"
        case .height: "{höhe}"
        case .folder: "{ordner}"
        }
    }

    public var english: String {
        switch self {
        case .name: "{name}"
        case .number: "{number}"
        case .date: "{date}"
        case .width: "{width}"
        case .height: "{height}"
        case .folder: "{folder}"
        }
    }

    init?(token: String) {
        let token = token.precomposedStringWithCanonicalMapping.lowercased()
        guard let match = Self.allCases.first(where: { $0.german == token || $0.english == token }) else { return nil }
        self = match
    }
}

/// Alles, was den neuen Namen bestimmt.
public struct RenameRules: Codable, Equatable, Sendable {
    public enum LetterCase: String, Codable, CaseIterable, Sendable { case original, lower, upper }
    public enum Spaces: String, Codable, CaseIterable, Sendable { case keep, hyphen, underscore }

    public var pattern = "{name}"
    public var firstNumber = 1
    /// Mindestzahl der Stellen; kürzere Nummern bekommen führende Nullen.
    public var digits = 3
    /// Muster für `DateFormatter`.
    public var dateFormat = "yyyy-MM-dd"
    public var search = ""
    public var replacement = ""
    public var usesRegex = false
    public var letterCase = LetterCase.original
    public var spaces = Spaces.keep
    /// ä → ae, ß → ss, é → e.
    public var transliterates = false
    public var lowercasesExtension = true
    /// Hängt bei Konflikten `-2`, `-3` … an, statt sie zu melden.
    public var numbersConflicts = false

    public init() {}
}
