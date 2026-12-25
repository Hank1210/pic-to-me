import XCTest
@testable import RenameEngine

final class RenamePlannerTests: XCTestCase {
    private let folder = URL(fileURLWithPath: "/Bilder/Laos", isDirectory: true)

    private func source(_ name: String, width: Int? = 4000, height: Int? = 3000, date: Date? = nil) -> RenameSource {
        RenameSource(url: folder.appendingPathComponent(name), width: width, height: height, date: date)
    }

    private func date(_ text: String) -> Date {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: text)!
    }

    private func names(_ sources: [RenameSource], _ existing: Set<String> = [], moves: Bool = true,
                       _ change: (inout RenameRules) -> Void) -> [String] {
        plan(sources, existing, moves: moves, change).entries.map(\.newName)
    }

    private func plan(_ sources: [RenameSource], _ existing: Set<String> = [], moves: Bool = true,
                      _ change: (inout RenameRules) -> Void) -> RenamePlan {
        var rules = RenameRules()
        change(&rules)
        return RenamePlanner.plan(sources, rules: rules, movesSources: moves) { _ in existing }
    }

    // MARK: Muster

    func testExampleFromTheSpecification() {
        let day = date("2026-11-28 10:00:00")
        XCTAssertEqual(names([source("IMG_1.JPG", date: day), source("IMG_2.JPG", date: day)]) {
            $0.pattern = "laos-{datum}-{nr}"
        }, ["laos-2026-11-28-001.jpg", "laos-2026-11-28-002.jpg"])
    }

    func testAllPlaceholdersInBothLanguages() {
        let item = source("a b.png", date: date("2026-11-28 10:00:00"))
        let expected = ["a b_7_28.11.2026_4000_3000_Laos.png"]
        for pattern in ["{name}_{nr}_{datum}_{breite}_{höhe}_{ordner}", "{name}_{number}_{date}_{width}_{height}_{folder}",
                        "{NAME}_{Nr}_{Datum}_{breite}_{ho\u{308}he}_{ordner}"] {
            XCTAssertEqual(names([item]) {
                $0.pattern = pattern
                $0.firstNumber = 7
                $0.digits = 1
                $0.dateFormat = "dd.MM.yyyy"
            }, expected, pattern)
        }
    }

    func testNumbersGrowBeyondTheirDigits() {
        XCTAssertEqual(names([source("a.jpg"), source("b.jpg")]) {
            $0.pattern = "{nr}"
            $0.firstNumber = 99
            $0.digits = 2
        }, ["99.jpg", "100.jpg"])
    }

    func testUnknownAndUnclosedPlaceholdersStayVisible() {
        XCTAssertEqual(names([source("a.jpg")]) { $0.pattern = "{namen}-{name" }, ["{namen}-{name.jpg"])
    }

    func testPlaceholdersInsideFileNamesAreNotResolved() {
        XCTAssertEqual(names([source("{nr}.jpg")]) { $0.pattern = "x-{name}" }, ["x-{nr}.jpg"])
    }

    func testMissingValuesAreEmpty() {
        XCTAssertEqual(names([source("a.jpg", width: nil, height: nil)]) { $0.pattern = "a{breite}{datum}" }, ["a.jpg"])
    }

    // MARK: Schnell-Optionen

    func testSearchAndReplace() {
        XCTAssertEqual(names([source("IMG_12.jpg")]) { $0.search = "IMG_"; $0.replacement = "foto-" }, ["foto-12.jpg"])
        XCTAssertEqual(names([source("a.b.jpg")]) { $0.search = "."; $0.replacement = "-" }, ["a-b.jpg"])
        XCTAssertEqual(names([source("IMG_12.jpg")]) {
            $0.usesRegex = true
            $0.search = #"^[A-Z]+_(\d+)$"#
            $0.replacement = "$1-foto"
        }, ["12-foto.jpg"])
    }

    func testInvalidRegexIsReportedAndBlocks() {
        let result = plan([source("a.jpg")]) { $0.usesRegex = true; $0.search = "(" }
        XCTAssertTrue(result.hasInvalidRegex)
        XCTAssertFalse(result.isExecutable)
        XCTAssertEqual(result.entries.map(\.newName), ["a.jpg"])
    }

    func testWebNames() {
        XCTAssertEqual(names([source("Größe Café Übung.JPG")]) {
            $0.transliterates = true
            $0.spaces = .hyphen
            $0.letterCase = .lower
        }, ["groesse-cafe-uebung.jpg"])
        // Der Finder liefert Umlaute oft zerlegt (a + Punkte).
        XCTAssertEqual(names([source("a\u{308}.jpg")]) { $0.transliterates = true }, ["ae.jpg"])
        XCTAssertEqual(names([source("a b.jpg")]) { $0.spaces = .underscore; $0.letterCase = .upper }, ["A_B.jpg"])
    }

    func testExtension() {
        XCTAssertEqual(names([source("a.JPG")]) { $0.lowercasesExtension = false }, ["a.JPG"])
        XCTAssertEqual(names([source("ohne")]) { _ in }, ["ohne"])
        var item = source("a.HEIC")
        item.newExtension = "jpg"
        XCTAssertEqual(names([item]) { _ in }, ["a.jpg"])
    }

    func testNameCannotLeaveTheFolder() {
        let result = plan([source("a.jpg")]) { $0.pattern = "x/../:{name}" }
        XCTAssertEqual(result.entries[0].newName, "x-..--a.jpg")
        XCTAssertEqual(result.entries[0].target.deletingLastPathComponent().path, folder.path)
    }

    // MARK: Konflikte

    func testIssues() {
        func issue(_ pattern: String) -> RenameIssue? { plan([source("a.jpg")]) { $0.pattern = pattern }.entries[0].issue }
        XCTAssertEqual(issue(""), .empty)
        XCTAssertEqual(issue("  "), .empty)
        XCTAssertEqual(issue(".x"), .hidden)
        XCTAssertEqual(issue(String(repeating: "ä", count: 130)), .tooLong)
        XCTAssertNil(issue("x"))
    }

    func testDuplicatesIgnoreCaseAndMarkAll() {
        let result = plan([source("a.jpg"), source("B.jpg"), source("b.JPG"), source("c.jpg")]) { _ in }
        XCTAssertEqual(result.entries.map(\.issue), [nil, .duplicate, .duplicate, nil])
        XCTAssertEqual(result.issueCount, 2)
    }

    func testExistingFilesConflictButOwnOldNamesDoNot() {
        let sources = [source("a.jpg"), source("b.jpg")]
        // a → b, b → c: „b“ wird frei.
        let swapped = plan(sources, ["a.jpg", "b.jpg"]) { $0.usesRegex = true; $0.search = "^(a|b)$"; $0.replacement = "$1x" }
        XCTAssertTrue(swapped.isExecutable)
        let blocked = plan(sources, ["a.jpg", "b.jpg", "X-A.JPG"]) { $0.pattern = "x-{name}" }
        XCTAssertEqual(blocked.entries.map(\.issue), [.exists, nil])
    }

    func testCopiesConflictWithTheOriginals() {
        XCTAssertEqual(plan([source("a.jpg")], ["a.jpg"], moves: false) { _ in }.entries[0].issue, .exists)
        var item = source("a.jpg")
        item.ownCopy = "x.jpg"
        XCTAssertNil(plan([item], ["a.jpg", "x.jpg"], moves: false) { $0.pattern = "x" }.entries[0].issue)
    }

    func testAutomaticNumbers() {
        let sources = [source("a.jpg"), source("b.jpg"), source("c.jpg")]
        let result = plan(sources, ["a.jpg", "b.jpg", "c.jpg", "x-2.jpg"]) {
            $0.pattern = "x"
            $0.numbersConflicts = true
        }
        XCTAssertEqual(result.entries.map(\.newName), ["x.jpg", "x-3.jpg", "x-4.jpg"])
        XCTAssertTrue(result.isExecutable)
    }

    func testAutomaticNumbersLeaveUnchangedFilesAlone() {
        XCTAssertEqual(names([source("a b.jpg"), source("a-b.jpg")], ["a b.jpg", "a-b.jpg"]) {
            $0.spaces = .hyphen
            $0.numbersConflicts = true
        }, ["a-b-2.jpg", "a-b.jpg"])
    }

    func testPlanningManyFilesIsFast() {
        let day = Date()
        let sources = (0..<2000).map { source("IMG_\($0).jpg", date: day) }
        let start = Date()
        _ = plan(sources, Set(sources.map(\.url.lastPathComponent))) {
            $0.pattern = "{datum}-{nr}"
            $0.transliterates = true
            $0.numbersConflicts = true
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
    }
}
