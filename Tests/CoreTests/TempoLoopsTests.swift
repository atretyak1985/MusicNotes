import XCTest
@testable import Core

/// Фаза 8: збережений темп (SC-14…SC-16) і збережені цикли (SC-20, SC-21).
final class TempoLoopsTests: XCTestCase {
    private func sheet(_ name: String) throws -> Sheet {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name).json")
        return try JSONDecoder().decode(Sheet.self, from: Data(contentsOf: url))
    }

    /// `measures[i]` — кількість тактів у i-й системі (0 — порожня система).
    private func piece(tempo: Int = 0, measures: [Int]) -> Piece {
        Piece(title: "Вправа", tempo: tempo, systems: measures.map { count in
            System(measures: (0..<count).map { _ in Measure([Event([Note(1, "3")], .whole)]) })
        })
    }

    private func page(tempo: Int = 120, measures: [Int] = [4, 4]) -> Page {
        var page = Page(title: "Вправа")
        page.apply(piece: piece(tempo: tempo, measures: measures), questions: [])
        return page
    }

    private func json(_ value: some Encodable) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }

    // MARK: SC-14

    func testSC14_userTempoSurvivesReRecognition() {
        var page = page(tempo: 0)
        XCTAssertTrue(page.setTempo(80))
        XCTAssertEqual(page.piece?.tempo, 80)
        XCTAssertEqual(page.piece?.tempoSource, .user)

        _ = page.applyRecognized(piece: piece(tempo: 120, measures: [4, 4]), questions: [])

        XCTAssertEqual(page.piece?.tempo, 80)
        XCTAssertEqual(page.piece?.tempoSource, .user)
    }

    func testSC14_recognizedTempoIsReplacedByReRecognition() {
        var page = page(tempo: 90)
        _ = page.applyRecognized(piece: piece(tempo: 120, measures: [4, 4]), questions: [])
        XCTAssertEqual(page.piece?.tempo, 120)
        XCTAssertEqual(page.piece?.tempoSource, .recognized)
    }

    func testSC14_userTempoIsSearchable() {
        var page = page(tempo: 0)
        var book = Notebook(pages: [page])
        XCTAssertTrue(book.search("80").isEmpty)

        XCTAssertTrue(page.setTempo(80))
        book.pages[0] = page
        XCTAssertEqual(book.search("80").map(\.page.id), [page.id])
        XCTAssertEqual(page.tempos, [80])
    }

    func testSC14_tempoSourceEncodedOnlyForUser() throws {
        let plain = try json(Piece(title: "", systems: []))
        XCTAssertFalse(plain.contains("\"tempoSource\""), plain)

        var page = page(tempo: 0)
        XCTAssertTrue(page.setTempo(96))
        let edited = try json(XCTUnwrap(page.piece))
        XCTAssertTrue(edited.contains("\"tempoSource\":\"user\""), edited)

        let decoded = try JSONDecoder().decode(Piece.self, from: Data(edited.utf8))
        XCTAssertEqual(decoded, page.piece)
        // Старий `notebook.json` без ключа читається як розпізнаний темп.
        XCTAssertEqual(try JSONDecoder().decode(Piece.self, from: Data(plain.utf8)).tempoSource, .recognized)
    }

    func testSC14_setTempoClampsAndNeedsPiece() {
        var page = page(tempo: 0)
        XCTAssertTrue(page.setTempo(1000))
        XCTAssertEqual(page.piece?.tempo, Playback.tempoRange.upperBound)
        XCTAssertTrue(page.setTempo(1))
        XCTAssertEqual(page.piece?.tempo, Playback.tempoRange.lowerBound)

        var empty = Page(title: "PDF")
        XCTAssertFalse(empty.setTempo(80))
        XCTAssertNil(empty.piece)
    }

    // MARK: SC-15

    func testSC15_tapTempoSetsRoundedBpm() {
        XCTAssertEqual(Playback.tapTempo(taps: [0, 0.75, 1.5, 2.25]), 80)
        // 0.74 с → 81.08 → 81: округлення до цілого.
        XCTAssertEqual(Playback.tapTempo(taps: [10, 10.74, 11.48, 12.22]), 81)
        XCTAssertNil(Playback.tapTempo(taps: [0, 0.75, 1.5]))
        // Дуже повільні тапи обрізаються до нижньої межі.
        XCTAssertEqual(Playback.tapTempo(taps: [0, 5, 10, 15]), Playback.tempoRange.lowerBound)

        var page = page(tempo: 0)
        XCTAssertTrue(page.setTempo(Playback.tapTempo(taps: [0, 0.75, 1.5, 2.25])!))
        XCTAssertEqual(page.piece?.tempo, 80)
    }

    func testSC15_tempoStepsStayInRange() {
        XCTAssertEqual(Playback.steppedTempo(80, by: 5), 85)
        XCTAssertEqual(Playback.steppedTempo(80, by: -1), 79)
        XCTAssertEqual(Playback.steppedTempo(298, by: 5), 300)
        XCTAssertEqual(Playback.steppedTempo(22, by: -5), 20)
    }

    // MARK: SC-16

    func testSC16_missingTempoPromptsAndPlaysAt80() {
        let missing = piece(tempo: 0, measures: [2])
        XCTAssertTrue(Playback.needsTempoPrompt(piece: missing))
        XCTAssertEqual(Playback.effectiveTempo(piece: missing), 80)

        let given = piece(tempo: 96, measures: [2])
        XCTAssertFalse(Playback.needsTempoPrompt(piece: given))
        XCTAssertEqual(Playback.effectiveTempo(piece: given), 96)
    }

    // MARK: SC-20

    func testSC20_loopsRoundTripThroughNotebookJSON() throws {
        var page = page(measures: [3, 3])
        let solo = try XCTUnwrap(page.addLoop(name: "  соло ", firstBar: 2, lastBar: 4))
        XCTAssertEqual(solo.name, "соло")
        XCTAssertEqual(solo.firstBar, 2)
        XCTAssertEqual(solo.lastBar, 4)
        let book = Notebook(pages: [page])

        let decoded = try JSONDecoder().decode(Notebook.self, from: book.encoded())

        XCTAssertEqual(decoded.pages[0].loops, [solo])
        XCTAssertEqual(decoded, book)
    }

    func testSC20_loopCRUD() throws {
        var page = page(measures: [4])
        XCTAssertNil(page.addLoop(name: "   ", firstBar: 0, lastBar: 1), "назва порожня після trim")
        XCTAssertNil(page.addLoop(name: "поза", firstBar: 2, lastBar: 4), "такт 4 поза п'єсою з 4 тактів")
        XCTAssertNil(page.addLoop(name: "мінус", firstBar: -1, lastBar: 1))
        let reversed = try XCTUnwrap(page.addLoop(name: "назад", firstBar: 3, lastBar: 1))
        XCTAssertEqual(reversed.firstBar...reversed.lastBar, 1...3)
        let intro = try XCTUnwrap(page.addLoop(name: "вступ", firstBar: 0, lastBar: 0))
        XCTAssertEqual(page.loops.map(\.name), ["назад", "вступ"])

        XCTAssertTrue(page.renameLoop(intro.id, to: " початок "))
        XCTAssertEqual(page.loops[1].name, "початок")
        XCTAssertFalse(page.renameLoop(intro.id, to: "  "))
        XCTAssertFalse(page.renameLoop(UUID(), to: "нема"))
        XCTAssertEqual(page.loops[1].name, "початок")

        XCTAssertTrue(page.removeLoop(reversed.id))
        XCTAssertFalse(page.removeLoop(reversed.id))
        XCTAssertEqual(page.loops.map(\.id), [intro.id])

        var empty = Page(title: "PDF")
        XCTAssertNil(empty.addLoop(name: "x", firstBar: 0, lastBar: 0))
    }

    // MARK: SC-21

    func testSC21_reRecognitionDropsOutOfRangeLoops() throws {
        var page = page(measures: [4, 4])
        let kept = try XCTUnwrap(page.addLoop(name: "вступ", firstBar: 0, lastBar: 3))
        let lost = try XCTUnwrap(page.addLoop(name: "кода", firstBar: 5, lastBar: 7))

        let dropped = page.applyRecognized(piece: piece(tempo: 90, measures: [4, 2]), questions: [])

        XCTAssertEqual(dropped, [lost])
        XCTAssertEqual(page.loops, [kept])
    }

    // MARK: Нумерація тактів

    /// Для кожного такту п'єси: лінійний індекс `Timeline` (і в повному проході, і в циклі з одного такту)
    /// дорівнює `Page.barIndex`, а `Piece.firstBars` — індексу першого такту кожної системи.
    func testTimelineBarNumberingMatchesPageBarIndex() throws {
        let withEmpty = Piece(title: "", systems: [
            System(measures: [Measure([Event([Note(1, "0")], .whole)]), Measure([Event([Note(1, "1")], .whole)])]),
            System(measures: []),
            System(measures: [Measure([Event([Note(2, "2")], .whole)]),
                              Measure([Event([Note(2, "3")], .whole)], repeatEnd: true),
                              Measure([Event([Note(2, "4")], .whole)])]),
        ])
        let pieces = [try sheet("repeats").pieces[0], withEmpty]
        for piece in pieces {
            var page = Page(title: "x")
            page.apply(piece: piece, questions: [])
            let full = Timeline(piece: piece)
            XCTAssertFalse(full.events.isEmpty)
            for event in full.events {
                XCTAssertEqual(event.bar, page.barIndex(system: event.system, measure: event.measure))
            }
            var expectedFirst = 0
            for (s, system) in piece.systems.enumerated() {
                XCTAssertEqual(piece.firstBars[s], expectedFirst)
                XCTAssertEqual(page.barIndex(system: s, measure: 0), expectedFirst)
                for m in system.measures.indices {
                    let index = page.barIndex(system: s, measure: m)
                    XCTAssertEqual(piece.barIndex(system: s, measure: m), index)
                    let loop = Timeline.loop(piece: piece, firstBar: index, lastBar: index)
                    XCTAssertEqual(loop.bars.map(\.bar), [index])
                    XCTAssertEqual(loop.events.first.map { [$0.system, $0.measure] }, [s, m])
                }
                expectedFirst += system.measures.count
            }
            XCTAssertEqual(page.barCount, expectedFirst)
        }
    }
}
