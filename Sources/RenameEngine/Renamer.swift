import Darwin
import Foundation

public enum RenameError: Error, Equatable {
    /// Unter diesem Namen liegt schon eine andere Datei.
    case exists(String)
    /// Die Datei fehlt oder wurde seit dem Umbenennen verändert.
    case changed(String)
    case system(String, code: Int32)
    /// Nach einem Fehler ließ sich nicht alles zurücknehmen. Diese Dateien haben noch einen anderen Namen.
    case rollbackIncomplete([String])
}

public struct RenameMove: Codable, Equatable, Sendable {
    public let from: URL
    public let to: URL

    public init(from: URL, to: URL) {
        self.from = from
        self.to = to
    }
}

/// Zuordnung alt → neu eines Durchgangs, genug, um ihn zurückzunehmen.
public struct RenameRecord: Codable, Equatable, Sendable {
    struct Fingerprint: Codable, Equatable, Sendable {
        let size: Int64
        let seconds: Int
        let nanoseconds: Int
    }

    struct Entry: Codable, Equatable, Sendable {
        let move: RenameMove
        let fingerprint: Fingerprint
    }

    let entries: [Entry]

    public var moves: [RenameMove] { entries.map(\.move) }
    /// Ordner, auf die das Zurücknehmen zugreift.
    public var folders: [URL] {
        var seen = Set<String>()
        return entries.map { $0.move.from.deletingLastPathComponent() }.filter { seen.insert($0.path).inserted }
    }

    /// Vor dem Umbenennen anlegen: hält Größe und Änderungszeit jeder Datei fest.
    public init(_ moves: [RenameMove]) throws {
        entries = try moves.map { move in
            guard let fingerprint = Renamer.fingerprint(move.from) else {
                throw RenameError.changed(move.from.lastPathComponent)
            }
            return Entry(move: move, fingerprint: fingerprint)
        }
    }
}

/// Benennt Dateien um. Überschreibt nie; geht etwas schief, werden alle Schritte zurückgenommen.
public enum Renamer {
    public static func perform(_ moves: [RenameMove]) throws {
        let moves = moves.filter { $0.from.path != $0.to.path }
        var done: [RenameMove] = []
        do {
            try run(moves) { move in
                try rename(move)
                done.append(move)
            }
        } catch {
            var stuck: [String] = []
            for move in done.reversed() {
                do { try rename(RenameMove(from: move.to, to: move.from)) } catch { stuck.append(move.to.lastPathComponent) }
            }
            throw stuck.isEmpty ? error : RenameError.rollbackIncomplete(stuck)
        }
    }

    /// Stellt die alten Namen wieder her. Prüft erst alle Dateien und ändert nichts, wenn eine nicht mehr passt.
    public static func undo(_ record: RenameRecord) throws {
        var moves: [RenameMove] = []
        for entry in record.entries where entry.move.from.path != entry.move.to.path {
            if fingerprint(entry.move.to) == entry.fingerprint {
                moves.append(RenameMove(from: entry.move.to, to: entry.move.from))
            } else if fingerprint(entry.move.from) == entry.fingerprint {
                // Der Durchgang wurde mittendrin beendet, etwa durch einen Absturz: Diese Datei war noch nicht dran.
                continue
            } else {
                throw RenameError.changed(entry.move.to.lastPathComponent)
            }
        }
        try perform(moves)
    }

    /// Ordnet die Schritte so, dass jedes Ziel frei ist, wenn es drankommt (1 → 2, 2 → 3). Ringe (a → b, b → a)
    /// löst ein Zwischenname auf.
    private static func run(_ moves: [RenameMove], _ step: (RenameMove) throws -> Void) throws {
        var waiting: [String: RenameMove] = [:]
        // Wer auf das Freiwerden eines Namens wartet.
        var blockedBy: [String: RenameMove] = [:]
        for move in moves { waiting[key(move.from)] = move }
        var ready: [RenameMove] = []
        for move in moves {
            let target = key(move.to)
            if target == key(move.from) || waiting[target] == nil { ready.append(move) } else { blockedBy[target] = move }
        }
        func drain() throws {
            while let move = ready.popLast() {
                try step(move)
                let freed = key(move.from)
                waiting[freed] = nil
                if freed != key(move.to), let next = blockedBy.removeValue(forKey: freed) { ready.append(next) }
            }
        }
        try drain()
        while let move = waiting.first?.value {
            let parked = move.from.deletingLastPathComponent().appendingPathComponent(
                "pic-to-me-\(UUID().uuidString)", isDirectory: false)
            try step(RenameMove(from: move.from, to: parked))
            waiting[key(move.from)] = nil
            blockedBy[key(move.to)] = nil
            if let next = blockedBy.removeValue(forKey: key(move.from)) { ready.append(next) }
            try drain()
            try step(RenameMove(from: parked, to: move.to))
        }
    }

    private static func rename(_ move: RenameMove) throws {
        let from = move.from.path, to = move.to.path
        let name = move.to.lastPathComponent
        if key(move.from) == key(move.to) {
            // Nur Groß-/Kleinschreibung: Das Ziel „existiert“ dann als dieselbe Datei. Eine andere darf es nicht sein.
            if let a = status(from), let b = status(to), a.st_ino != b.st_ino || a.st_dev != b.st_dev {
                throw RenameError.exists(name)
            }
            guard Darwin.rename(from, to) == 0 else { throw failure(name) }
            return
        }
        if renamex_np(from, to, UInt32(RENAME_EXCL)) == 0 { return }
        // Manche Netz- und Fremdformate kennen RENAME_EXCL nicht; dort bleibt nur die Prüfung vorab.
        guard errno == ENOTSUP || errno == EINVAL else { throw failure(name) }
        guard status(to) == nil else { throw RenameError.exists(name) }
        guard Darwin.rename(from, to) == 0 else { throw failure(name) }
    }

    private static func failure(_ name: String) -> RenameError {
        errno == EEXIST ? .exists(name) : .system(name, code: errno)
    }

    /// Reiner Textvergleich. `standardizedFileURL` schaut auf die Platte und kürzt `/private/…` nur, solange die
    /// Datei existiert; derselbe Pfad ergäbe nach dem Umbenennen einen anderen Schlüssel.
    private static func key(_ url: URL) -> String { nameKey(url.standardized.path) }

    private static func status(_ path: String) -> stat? {
        var info = stat()
        return lstat(path, &info) == 0 ? info : nil
    }

    static func fingerprint(_ url: URL) -> RenameRecord.Fingerprint? {
        status(url.path).map {
            .init(size: $0.st_size, seconds: $0.st_mtimespec.tv_sec, nanoseconds: $0.st_mtimespec.tv_nsec)
        }
    }
}
