import XCTest
@testable import Core

final class StarterSheetsTests: XCTestCase {
    private func piece(_ title: String, tempo: Int) -> Piece {
        Piece(title: title, tempo: tempo, systems: [System(measures: [Measure([Event([Note(1, "0")], .whole)])])])
    }
    private var sheets: [Sheet] {
        [Sheet(pieces: [piece("Одна", tempo: 60)]), Sheet(pieces: [piece("А", tempo: 70), piece("Б", tempo: 90)])]
    }

    func testStarterPagesGetNotesAndOnePagePerPiece() {
        let single = Page(title: "Одна", hasClean: true, knownTempos: [60])
        let both = Page(title: "А, Б", createdAt: Date(timeIntervalSince1970: 1), tags: ["тег"], note: "н", hasClean: true, knownTempos: [70, 90])
        var book = Notebook(pages: [single, both, Page(title: "Моя")], seeded: true)
        let changed = book.applyStarterNotes(sheets)

        XCTAssertEqual(book.pages.map(\.title), ["Одна", "А", "Б", "Моя"])
        XCTAssertEqual(book.pages.prefix(3).map(\.tempos), [[60], [70], [90]])
        XCTAssertEqual(changed, Array(book.pages.prefix(3)))
        XCTAssertEqual(book.pages[0].id, single.id)
        XCTAssertEqual(book.pages[1].id, both.id)
        XCTAssertEqual(Set(book.pages.map(\.id)).count, 4)
        for part in book.pages[1...2] {
            XCTAssertEqual(part.tags, ["тег"])
            XCTAssertEqual(part.note, "н")
            XCTAssertEqual(part.createdAt, both.createdAt)
        }
        let once = book
        XCTAssertEqual(book.applyStarterNotes(sheets), [])
        XCTAssertEqual(book, once)
    }

    func testDeletedStarterPageDoesNotReturn() throws {
        var book = Notebook(pages: [piece("Одна", tempo: 60), piece("А", tempo: 70)].map { Page(title: $0.title, hasClean: true, piece: $0) }, seeded: true)
        let tracks = [StarterTrack(title: "Одна", file: "a.mp3", bpm: 60, offsetSeconds: 0)]
        _ = book.applyStarterTracks(tracks)
        let kept = book.pages[1]
        book.removePage(book.pages[0].id)

        var reopened = try JSONDecoder().decode(Notebook.self, from: book.encoded())
        XCTAssertTrue(reopened.seeded)
        XCTAssertEqual(reopened.applyStarterNotes(sheets), [])
        XCTAssertTrue(reopened.applyStarterTracks(tracks).isEmpty)
        XCTAssertEqual(reopened.pages, [kept])
        reopened.removePage(kept.id)
        XCTAssertTrue(try JSONDecoder().decode(Notebook.self, from: reopened.encoded()).seeded, "порожній блокнот не наповнюється знову")
    }

    func testRemovingPageKeepsPhotoSharedWithAnotherPage() {
        let shared = Scan(importID: UUID(), importIndex: 0), own = Scan(importID: UUID(), importIndex: 1)
        let first = Page(title: "Перша", sources: [ScanRef(scanID: shared.id), ScanRef(scanID: own.id)])
        let second = Page(title: "Друга", sources: [ScanRef(scanID: shared.id)])
        var book = Notebook(pages: [first, second], scans: [shared, own], seeded: true)
        book.removePage(first.id)
        XCTAssertEqual(book.pages, [second])
        XCTAssertEqual(book.scans, [shared])
    }

    func testUserPagesStayAsTheyAre() {
        let pages = [
            Page(title: "А, Б", titleEdited: true, hasClean: true),
            Page(title: "А, Б", hasClean: true, piece: piece("А, Б", tempo: 0)),
            Page(title: "А", hasClean: true, sources: [ScanRef(scanID: UUID())]),
            Page(title: "А, Б", hasClean: true, backtracks: [Backtrack(name: "Клік", fileExtension: "m4a", offsetSeconds: 0, bpm: 120)]),
        ]
        var book = Notebook(pages: pages, seeded: true)
        XCTAssertEqual(book.applyStarterNotes(sheets), [])
        XCTAssertEqual(book.pages, pages)
    }

    /// Справжні аркуші не в репозиторії, тож без файлу тест пропускається.
    func testBundledStarterSheetsAreComplete() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../TabNotebook/Resources/StarterSheets.json").standardizedFileURL
        guard let data = try? Data(contentsOf: url) else { throw XCTSkip("StarterSheets.json лише на цьому Mac") }
        let sheets = try JSONDecoder().decode([Sheet].self, from: data)
        let pieces = sheets.flatMap(\.pieces)
        XCTAssertEqual(pieces.count, 24)
        XCTAssertEqual(Set(pieces.map(\.title)).count, 24)
        for piece in pieces {
            let sheet = Sheet(pieces: [piece])
            XCTAssertNil(Playback.unavailableReason(sheet: sheet), piece.title)
            XCTAssertEqual(sheet.rhythmWarnings(), [], piece.title)
            XCTAssertEqual(ScoreLayout.pages(for: sheet).count, 1, piece.title)
        }
    }
}
