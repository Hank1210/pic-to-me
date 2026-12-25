import Foundation

/// Eine Datei, für die ein neuer Name gesucht wird.
public struct RenameSource: Sendable {
    public var url: URL
    /// Name ohne Endung für `{name}`. Bleibt der ursprüngliche, auch wenn die Datei inzwischen umbenannt wurde.
    public var originalName: String
    public var width: Int?
    public var height: Int?
    public var date: Date?
    /// Ordner, in dem der neue Name gelten soll.
    public var targetFolder: URL
    /// Endung der neuen Datei, wenn sie in einem anderen Format entsteht; sonst bleibt die vorhandene.
    public var newExtension: String?
    /// Name einer Kopie, die für genau diese Quelle schon angelegt wurde; sie zählt nicht als Konflikt.
    public var ownCopy: String?

    public init(url: URL, originalName: String? = nil, width: Int? = nil, height: Int? = nil, date: Date? = nil,
                targetFolder: URL? = nil, newExtension: String? = nil, ownCopy: String? = nil) {
        self.url = url
        self.originalName = originalName ?? url.deletingPathExtension().lastPathComponent
        self.width = width
        self.height = height
        self.date = date
        self.targetFolder = targetFolder ?? url.deletingLastPathComponent()
        self.newExtension = newExtension
        self.ownCopy = ownCopy
    }
}

public enum RenameIssue: Equatable, Sendable {
    case empty
    /// Beginnt mit einem Punkt und wäre im Finder unsichtbar.
    case hidden
    case tooLong
    /// Zwei Dateien der Liste bekämen denselben Namen.
    case duplicate
    /// Am Ziel liegt schon eine andere Datei mit diesem Namen.
    case exists
}

public struct RenameEntry: Equatable, Sendable {
    public let source: URL
    public let target: URL
    public let issue: RenameIssue?
    public var newName: String { target.lastPathComponent }
    public var isChanged: Bool { source.lastPathComponent != newName }
}

public struct RenamePlan: Sendable {
    /// In derselben Reihenfolge wie die Quellen.
    public let entries: [RenameEntry]
    /// Der reguläre Ausdruck ist ungültig; Suchen & Ersetzen wurde nicht angewendet.
    public let hasInvalidRegex: Bool
    public var issueCount: Int { entries.count { $0.issue != nil } }
    public var isExecutable: Bool { !hasInvalidRegex && issueCount == 0 }
}

public enum RenamePlanner {
    /// Berechnet alle neuen Namen und prüft sie. Fasst keine Dateien an.
    ///
    /// - Parameters:
    ///   - movesSources: `true` beim Umbenennen am Ort: Die alten Namen der Liste werden frei. Bei Kopien bleiben sie.
    ///   - existing: Namen, die es in einem Ordner schon gibt.
    public static func plan(_ sources: [RenameSource], rules: RenameRules, movesSources: Bool,
                            existing: (URL) -> Set<String>) -> RenamePlan {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = rules.dateFormat
        let regex = rules.usesRegex && !rules.search.isEmpty ? try? NSRegularExpression(pattern: rules.search) : nil
        let hasInvalidRegex = rules.usesRegex && !rules.search.isEmpty && regex == nil

        var names: [(base: String, ext: String)] = sources.enumerated().map { index, source in
            let resolved = resolve(rules.pattern, source: source, index: index, rules: rules, formatter: formatter)
            var ext = source.newExtension ?? source.url.pathExtension
            if rules.lowercasesExtension { ext = ext.lowercased() }
            return (transform(resolved, rules: rules, regex: regex), ext)
        }

        // Belegte Namen je Ordner. Groß-/Kleinschreibung zählt nicht, wie auf Mac-Volumes üblich.
        let folders = sources.map { folderKey($0.targetFolder) }
        var occupied: [String: Set<String>] = [:]
        for (source, folder) in zip(sources, folders) where occupied[folder] == nil {
            occupied[folder] = Set(existing(source.targetFolder).map(nameKey))
        }
        if movesSources {
            for source in sources {
                occupied[folderKey(source.url.deletingLastPathComponent())]?.remove(nameKey(source.url.lastPathComponent))
            }
        }
        func exists(_ name: String, _ index: Int) -> Bool {
            if let own = sources[index].ownCopy, nameKey(own) == nameKey(name) { return false }
            return occupied[folders[index]]?.contains(nameKey(name)) ?? false
        }

        if rules.numbersConflicts {
            var taken = Set<String>()
            func key(_ name: String, _ index: Int) -> String { folders[index] + "/" + nameKey(name) }
            // Wer seinen Namen behält, hat Vorrang; sonst bekäme eine unbeteiligte Datei eine Nummer.
            let keeps = sources.indices.map { index in
                let name = join(names[index])
                return movesSources ? name == sources[index].url.lastPathComponent : name == sources[index].ownCopy
            }
            for index in sources.indices where keeps[index] { taken.insert(key(join(names[index]), index)) }
            for index in sources.indices where !keeps[index] && !names[index].base.isEmpty {
                let base = names[index].base
                var number = 2
                while taken.contains(key(join(names[index]), index)) || exists(join(names[index]), index) {
                    names[index].base = "\(base)-\(number)"
                    number += 1
                }
                taken.insert(key(join(names[index]), index))
            }
        }

        var uses: [String: Int] = [:]
        for index in sources.indices { uses[folders[index] + "/" + nameKey(join(names[index])), default: 0] += 1 }

        let entries = sources.indices.map { index in
            let name = join(names[index])
            let issue: RenameIssue? = if names[index].base.trimmingCharacters(in: .whitespaces).isEmpty {
                .empty
            } else if name.hasPrefix(".") {
                .hidden
            } else if name.utf8.count > 255 {
                .tooLong
            } else if uses[folders[index] + "/" + nameKey(name), default: 0] > 1 {
                .duplicate
            } else if exists(name, index) {
                .exists
            } else {
                nil
            }
            return RenameEntry(source: sources[index].url,
                               target: sources[index].targetFolder.appendingPathComponent(name, isDirectory: false),
                               issue: issue)
        }
        return RenamePlan(entries: entries, hasInvalidRegex: hasInvalidRegex)
    }

    // MARK: Namen bilden

    /// Ersetzt die Platzhalter in einem Durchgang; steht in einem Dateinamen selbst `{nr}`, bleibt das stehen.
    /// Unbekannte Platzhalter bleiben sichtbar, damit ein Tippfehler in der Vorschau auffällt.
    private static func resolve(_ pattern: String, source: RenameSource, index: Int, rules: RenameRules,
                                formatter: DateFormatter) -> String {
        var result = ""
        var rest = Substring(pattern)
        while let open = rest.firstIndex(of: "{") {
            result += rest[..<open]
            guard let close = rest[open...].firstIndex(of: "}") else {
                rest = rest[open...]
                break
            }
            let token = String(rest[open...close])
            switch RenamePlaceholder(token: token) {
            case .name: result += source.originalName
            case .number:
                let digits = String(rules.firstNumber + index)
                result += String(repeating: "0", count: max(0, rules.digits - digits.count)) + digits
            case .date: result += source.date.map(formatter.string) ?? ""
            case .width: result += source.width.map(String.init) ?? ""
            case .height: result += source.height.map(String.init) ?? ""
            case .folder: result += source.url.deletingLastPathComponent().lastPathComponent
            case nil: result += token
            }
            rest = rest[rest.index(after: close)...]
        }
        return result + rest
    }

    private static func transform(_ name: String, rules: RenameRules, regex: NSRegularExpression?) -> String {
        var name = name.precomposedStringWithCanonicalMapping
        if let regex {
            name = regex.stringByReplacingMatches(in: name, range: NSRange(name.startIndex..., in: name),
                                                  withTemplate: rules.replacement)
        } else if !rules.usesRegex, !rules.search.isEmpty {
            name = name.replacingOccurrences(of: rules.search.precomposedStringWithCanonicalMapping,
                                             with: rules.replacement)
        }
        if rules.transliterates {
            for (letter, replacement) in [("ä", "ae"), ("ö", "oe"), ("ü", "ue"), ("ß", "ss"),
                                          ("Ä", "Ae"), ("Ö", "Oe"), ("Ü", "Ue"), ("ẞ", "SS")] {
                name = name.replacingOccurrences(of: letter, with: replacement)
            }
            name = name.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        }
        switch rules.spaces {
        case .keep: break
        case .hyphen: name = name.replacingOccurrences(of: " ", with: "-")
        case .underscore: name = name.replacingOccurrences(of: " ", with: "_")
        }
        switch rules.letterCase {
        case .original: break
        case .lower: name = name.lowercased()
        case .upper: name = name.uppercased()
        }
        // `/` und `:` trennen auf dem Mac Ordner; Zeilenumbrüche und Nullzeichen haben in Namen nichts zu suchen.
        return name.components(separatedBy: CharacterSet(charactersIn: "/:").union(.controlCharacters)
            .union(.newlines)).joined(separator: "-")
    }

    private static func join(_ name: (base: String, ext: String)) -> String {
        name.ext.isEmpty ? name.base : "\(name.base).\(name.ext)"
    }
}

/// Vergleichsform eines Dateinamens: ohne Unterschied bei Groß-/Kleinschreibung und Unicode-Schreibweise.
func nameKey(_ name: String) -> String { name.precomposedStringWithCanonicalMapping.lowercased() }

func folderKey(_ folder: URL) -> String { nameKey(folder.standardizedFileURL.path) }
