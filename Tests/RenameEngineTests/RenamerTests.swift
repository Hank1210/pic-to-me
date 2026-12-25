import XCTest
@testable import RenameEngine

final class RenamerTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private func url(_ name: String) -> URL { folder.appendingPathComponent(name) }

    /// Legt Dateien an, deren Inhalt ihr ursprünglicher Name ist.
    private func create(_ names: String...) throws { for name in names { try Data(name.utf8).write(to: url(name)) } }

    private func moves(_ pairs: KeyValuePairs<String, String>) -> [RenameMove] {
        pairs.map { RenameMove(from: url($0.key), to: url($0.value)) }
    }

    /// Name → Inhalt aller Dateien.
    private var state: [String: String] {
        get throws {
            Dictionary(uniqueKeysWithValues: try FileManager.default.contentsOfDirectory(atPath: folder.path).map {
                ($0, try String(contentsOf: url($0), encoding: .utf8))
            })
        }
    }

    func testChainsSwapsAndRings() throws {
        try create("1", "2", "3", "a", "b", "x", "y", "z")
        try Renamer.perform(moves(["1": "2", "2": "3", "3": "4", "a": "b", "b": "a", "x": "y", "y": "z", "z": "x"]))
        XCTAssertEqual(try state, ["2": "1", "3": "2", "4": "3", "b": "a", "a": "b", "y": "x", "z": "y", "x": "z"])
    }

    /// Ordner auflisten liefert unter `/tmp` und `/var` Pfade mit `/private` davor.
    func testPathsBelowPrivate() throws {
        folder = URL(fileURLWithPath: "/private" + folder.path, isDirectory: true)
        try create("1", "2", "a", "b")
        try Renamer.perform(moves(["1": "2", "2": "3", "a": "b", "b": "a"]))
        XCTAssertEqual(try state, ["2": "1", "3": "2", "b": "a", "a": "b"])
    }

    func testCaseOnlyChange() throws {
        try create("A.JPG")
        try Renamer.perform(moves(["A.JPG": "a.jpg"]))
        XCTAssertEqual(try state, ["a.jpg": "A.JPG"])
    }

    func testCaseChangeInsideAChain() throws {
        try create("A", "b")
        try Renamer.perform(moves(["A": "B", "b": "c"]))
        XCTAssertEqual(try state, ["B": "A", "c": "b"])
    }

    func testNeverOverwritesAndRollsBack() throws {
        try create("1", "2", "3", "fremd")
        let before = try state
        XCTAssertThrowsError(try Renamer.perform(moves(["1": "2", "2": "neu", "3": "fremd"]))) {
            XCTAssertEqual($0 as? RenameError, .exists("fremd"))
        }
        XCTAssertEqual(try state, before)
    }

    func testMissingFileInARingRollsBack() throws {
        try create("a", "b", "c")
        let before = try state
        XCTAssertThrowsError(try Renamer.perform(moves(["a": "b", "b": "a", "c": "d", "fehlt": "e"])))
        XCTAssertEqual(try state, before)
    }

    func testUndoRestoresEverythingEvenAfterStoringTheRecord() throws {
        try create("1", "2", "a", "b", "GROSS")
        let before = try state
        let all = moves(["1": "2", "2": "3", "a": "b", "b": "a", "GROSS": "gross"])
        let stored = try JSONEncoder().encode(RenameRecord(all))
        try Renamer.perform(all)
        XCTAssertNotEqual(try state, before)
        try Renamer.undo(JSONDecoder().decode(RenameRecord.self, from: stored))
        XCTAssertEqual(try state, before)
    }

    func testUndoRefusesWhenAFileWasChangedOrIsMissing() throws {
        try create("a", "b")
        let all = moves(["a": "x", "b": "y"])
        let record = try RenameRecord(all)
        try Renamer.perform(all)
        try Data("bearbeitet".utf8).write(to: url("y"))
        let after = try state
        XCTAssertThrowsError(try Renamer.undo(record)) { XCTAssertEqual($0 as? RenameError, .changed("y")) }
        XCTAssertEqual(try state, after, "Auch die unveränderte Datei bleibt, wie sie ist")
    }

    func testUndoRefusesWhenTheOldNameIsTaken() throws {
        try create("a", "b")
        let all = moves(["a": "x", "b": "y"])
        let record = try RenameRecord(all)
        try Renamer.perform(all)
        try create("a")
        let after = try state
        XCTAssertThrowsError(try Renamer.undo(record)) { XCTAssertEqual($0 as? RenameError, .exists("a")) }
        XCTAssertEqual(try state, after)
    }

    func testUndoAfterAnInterruptedRun() throws {
        try create("a", "b")
        let before = try state
        let record = try RenameRecord(moves(["a": "x", "b": "y"]))
        // Nur der erste Schritt lief noch.
        try Renamer.perform(moves(["a": "x"]))
        try Renamer.undo(record)
        XCTAssertEqual(try state, before)
    }

    func testManyFiles() throws {
        for index in 0..<200 { try create("IMG_\(index)") }
        let before = try state
        // Jede bekommt den Namen der nächsten, die letzte den der ersten.
        let all = (0..<200).map { RenameMove(from: url("IMG_\($0)"), to: url("IMG_\(($0 + 1) % 200)")) }
        let record = try RenameRecord(all)
        try Renamer.perform(all)
        XCTAssertEqual(try state["IMG_0"], "IMG_199")
        try Renamer.undo(record)
        XCTAssertEqual(try state, before)
    }
}
