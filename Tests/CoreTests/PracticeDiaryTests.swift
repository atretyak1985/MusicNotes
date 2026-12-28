import XCTest
@testable import Core

final class PracticeDiaryTests: XCTestCase {
    private let kyiv = TimeZone(identifier: "Europe/Kyiv")!
    private func at(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    private func page(_ title: String, tempo: Int = 100) -> Page {
        Page(title: title, hasClean: true, piece: Piece(title: title, tempo: tempo, systems: [System(measures: [Measure([Event([Note(1, "0")], .whole)])])]))
    }

    func testDayIsLocalAndSurvivesClockChanges() {
        XCTAssertEqual(PracticeDay.key(at("2026-12-28T22:30:00Z"), zone: kyiv), "2026-12-29")
        XCTAssertEqual(PracticeDay.daysAgo("2026-03-28", now: at("2026-03-29T21:30:00Z"), zone: kyiv), 2) // уже 30-те, між ними перехід на літній час
        XCTAssertEqual(PracticeDay.last(3, now: at("2026-03-01T10:00:00Z"), zone: kyiv), ["2026-02-27", "2026-02-28", "2026-03-01"])
        for bad in ["", "2026-02-30", "2026-1-1", "abcd-ef-gh"] { XCTAssertNil(PracticeDay.date(bad), bad) }
    }

    func testTimeAddsUpAndBestTempoOnlyGrows() {
        let a = page("A", tempo: 120), b = page("B")
        var book = Notebook(pages: [a, b])
        book.practiced(a.id, seconds: 30, tempo: 90, day: "2026-12-27")
        book.practiced(a.id, seconds: 45, day: "2026-12-28")
        book.practiced(a.id, seconds: 15, tempo: 72, day: "2026-12-28")
        book.practiced(b.id, seconds: 10, day: "2026-12-28")
        book.practiced(b.id, seconds: 0, day: "2026-12-29")
        XCTAssertEqual(book.practice.count, 3)
        XCTAssertEqual(book.practicedSeconds(on: "2026-12-28"), 70)
        let rows = book.practiceSummaries()
        XCTAssertEqual(rows.map(\.page.title), ["A", "B"])
        XCTAssertEqual(rows[0].seconds, 90)
        XCTAssertEqual(rows[0].bestTempo, 90)
        XCTAssertEqual(rows[0].bestPercent, 75)
        XCTAssertNil(rows[1].bestPercent)
        // Видалена сторінка лишає денну суму.
        book.removePage(a.id)
        XCTAssertEqual(book.practicedSeconds(on: "2026-12-28"), 70)
        XCTAssertEqual(book.practiceSummaries().map(\.page.title), ["B"])
    }

    func testStalePiecesPutLearningFirst() {
        let now = at("2026-12-28T10:00:00Z")
        var old = page("Давня"), older = page("Найдавніша"), learning = page("Вчу"), edge = page("Рівно 14"), forgotten = page("Не починали")
        learning.learningSince = at("2026-01-01T10:00:00Z")
        forgotten.learningSince = at("2026-11-01T10:00:00Z")
        old.note = ""; older.note = ""; edge.note = ""
        var book = Notebook(pages: [old, older, learning, edge, forgotten, page("Без записів")])
        book.practiced(old.id, seconds: 60, day: "2026-12-10")
        book.practiced(older.id, seconds: 60, day: "2026-11-10")
        book.practiced(learning.id, seconds: 60, day: "2026-12-13")
        book.practiced(edge.id, seconds: 60, day: "2026-12-14")
        XCTAssertEqual(book.stalePieces(now: now, zone: kyiv).map(\.page.title), ["Не починали", "Вчу", "Найдавніша", "Давня"])
    }

    /// Блокнот з 1.0 чи 1.1 щоденника не має; він відкривається, а після запису нічого не втрачає.
    func testNotebookFromEarlierVersionOpens() throws {
        var book = Notebook(pages: [page("A")], seeded: true)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: book.encoded()) as? [String: Any])
        XCTAssertNotNil(json.removeValue(forKey: "practice"))
        let old = try JSONSerialization.data(withJSONObject: json)
        XCTAssertEqual(try NotebookMigration.format(of: old), .v2)
        var opened = try JSONDecoder().decode(Notebook.self, from: old)
        XCTAssertEqual(opened, book)
        opened.practiced(opened.pages[0].id, seconds: 61, tempo: 80, day: "2026-12-28")
        book.practice = opened.practice
        XCTAssertEqual(try JSONDecoder().decode(Notebook.self, from: opened.encoded()), book)
    }

    func testMergingPagesMovesTheirPractice() {
        let a = page("A"), b = page("B")
        var book = Notebook(pages: [a, b])
        book.practiced(a.id, seconds: 10, tempo: 60, day: "2026-12-28")
        book.practiced(b.id, seconds: 20, tempo: 70, day: "2026-12-28")
        book.practiced(b.id, seconds: 5, day: "2026-12-27")
        XCTAssertNotNil(book.merge(a.id))
        XCTAssertEqual(book.practice, [PracticeEntry(page: a.id, day: "2026-12-28", seconds: 30, bestTempo: 70),
                                       PracticeEntry(page: a.id, day: "2026-12-27", seconds: 5)])
    }

    func testImportTwiceDoesNotDoubleTheDiary() {
        let mine = page("A"), extra = page("C")
        var same = mine
        same.id = UUID()
        var book = Notebook(pages: [mine]), other = Notebook(pages: [same, extra])
        book.practiced(mine.id, seconds: 100, tempo: 60, day: "2026-12-28")
        other.practiced(same.id, seconds: 40, tempo: 80, day: "2026-12-28")
        other.practiced(extra.id, seconds: 7, day: "2026-12-20")
        for _ in 0..<2 {
            _ = book.merge(other)
            XCTAssertEqual(book.practice, [PracticeEntry(page: mine.id, day: "2026-12-28", seconds: 100, bestTempo: 80),
                                           PracticeEntry(page: extra.id, day: "2026-12-20", seconds: 7)])
        }
    }

    func testExportCarriesTheDiaryAndImportDropsNonsense() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("diary-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let a = page("A")
        var book = Notebook(pages: [a])
        book.practiced(a.id, seconds: 100, tempo: 60, day: "2026-12-28")
        let good = book.practice
        book.practice += [PracticeEntry(page: a.id, day: "../../x", seconds: 5), PracticeEntry(page: a.id, day: "2026-12-27", seconds: -5),
                          PracticeEntry(page: a.id, day: "2026-12-28", seconds: 50, bestTempo: 9_999_999)]
        let file = root.appendingPathComponent("b.tabnotebook")
        try NotebookTransfer.export(book, from: NotebookFiles(folder: root), to: file)
        let imported = try NotebookTransfer.open(file)
        defer { try? FileManager.default.removeItem(at: imported.files.folder) }
        XCTAssertEqual(imported.notebook.practice, good)
    }
}
