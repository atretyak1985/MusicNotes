import CoreGraphics
import XCTest
@testable import Core

final class ScreenLayoutTests: XCTestCase {
    private func n(_ duration: NoteValue, beam: Beam = .none, string: Int = 3, fret: String = "2", arc: Bool = false, chord: String = "") -> Event {
        Event([Note(string, fret)], duration, beam: beam, chord: chord, arc: arc)
    }

    /// Чверті, вісімки, шістнадцяті й ліга; сім тактів у рядках рукопису 3 + 4.
    private var piece: Piece {
        let quarters = Measure([n(.quarter), n(.quarter), n(.quarter), n(.quarter, arc: true)])
        let mixed = Measure([n(.eighth, beam: .start), n(.sixteenth, beam: .middle), n(.sixteenth, beam: .end),
                             n(.eighth, beam: .start), n(.eighth, beam: .end), n(.half)])
        return Piece(title: "Вправа", tempo: 90, systems: [System(measures: [quarters, mixed, quarters]),
                                                           System(measures: [mixed, quarters, mixed, Measure([n(.whole)])])])
    }

    private func box(_ layout: ScreenLayout, _ bar: Int) throws -> BarBox { try XCTUnwrap(layout.map.boxes(bar: bar).first) }

    private func fills(_ row: ScreenLayout.Row) -> [CGRect] {
        row.marks.compactMap { if $0.role == .stem, case let .fill(rect, _) = $0.mark { rect } else { nil } }
    }

    private func stems(_ row: ScreenLayout.Row) -> [(x: CGFloat, top: CGFloat, bottom: CGFloat)] {
        row.marks.compactMap {
            if $0.role == .stem, case let .line(a, b, _) = $0.mark, a.x == b.x { (a.x, min(a.y, b.y), max(a.y, b.y)) } else { nil }
        }
    }

    func testBarsPerRowFollowWidth() {
        for (width, bars) in [(402, 2), (466, 2), (626, 2), (520, 2), (820, 4), (375, 2), (1032, 4), (1376, 4)] as [(CGFloat, Int)] {
            XCTAssertEqual(ScreenLayout(piece: piece, width: width).barsPerRow, bars, "\(width)")
        }
    }

    /// 642 — сторінка поруч зі змістом на iPad 13″ у портреті: чотири такти, а в щільній п'єсі три, щоб цифри не налазили.
    func testNarrowPadPageKeepsDensePiecesReadable() {
        let quarters = Measure([n(.quarter), n(.quarter), n(.quarter), n(.quarter)])
        let simple = Piece(title: "Вправа", tempo: 90, systems: [System(measures: Array(repeating: quarters, count: 4))])
        XCTAssertEqual(ScreenLayout(piece: simple, width: 642).barsPerRow, 4)
        XCTAssertEqual(ScreenLayout(piece: piece, width: 642).barsPerRow, 3)
    }

    func testAllBarsHaveTheSameWidthIncludingTheLastRow() throws {
        for width in [402, 626, 820] as [CGFloat] {
            let layout = ScreenLayout(piece: piece, width: width)
            let boxes = try (0..<7).map { try box(layout, $0) }
            for (i, item) in boxes.enumerated() {
                XCTAssertEqual(item.rect.width, layout.barWidth, accuracy: 0.001)
                XCTAssertEqual(item.rect.minX, boxes[i % layout.barsPerRow].rect.minX, accuracy: 0.001)
                XCTAssertLessThanOrEqual(item.rect.maxX, width)
            }
        }
    }

    func testEveryBarHasItsNumber() {
        let layout = ScreenLayout(piece: piece, width: 402)
        let numbers = layout.rows.flatMap(\.marks).compactMap { item -> String? in
            if item.role == .number, case let .text(text, _, _, _, _) = item.mark { text } else { nil }
        }
        XCTAssertEqual(numbers, (1...7).map(String.init))
    }

    func testStemsStandUnderTheirNotesAndBelowTheStaff() throws {
        let layout = ScreenLayout(piece: piece, width: 402)
        for (r, row) in layout.rows.enumerated() {
            guard layout.barsPerRow == 2 else { return XCTFail("рядки не по два такти") }
            let bars = (r * 2)..<min(r * 2 + 2, 7)
            let staffBottom = try box(layout, bars.lowerBound).rect.maxY - row.frame.minY
            let columns = piece.systems.enumerated().flatMap { s, system in
                system.measures.enumerated().flatMap { m, measure in
                    measure.events.indices.map { (bar: piece.barIndex(system: s, measure: m), event: measure.events[$0],
                                                  key: EventKey(system: s, measure: m, event: $0)) }
                }
            }.filter { bars.contains($0.bar) && $0.event.duration != .whole }
            let expected = columns.compactMap { layout.map.events[$0.key]?.x }.sorted()
            let found = stems(row)
            XCTAssertEqual(found.map(\.x).sorted(), expected)
            XCTAssertTrue(found.allSatisfy { $0.top > staffBottom })
        }
    }

    func testSecondBeamCoversOnlySixteenths() throws {
        // Рядок 1: такт 2 — вісімка, дві шістнадцяті, дві вісімки.
        let layout = ScreenLayout(piece: piece, width: 402)
        let beams = fills(layout.rows[0])
        let bottom = try XCTUnwrap(beams.map(\.maxY).max())
        let second = beams.filter { $0.maxY < bottom - 1 }
        XCTAssertEqual(beams.count - second.count, 2) // з шістнадцятими групи не зливаються
        XCTAssertEqual(second.count, 1)
        let from = try XCTUnwrap(layout.map.events[EventKey(system: 0, measure: 1, event: 1)]).x
        let to = try XCTUnwrap(layout.map.events[EventKey(system: 0, measure: 1, event: 2)]).x
        XCTAssertEqual(second[0].minX, from, accuracy: 1)
        XCTAssertEqual(second[0].maxX, to, accuracy: 1)
    }

    func testHalfStemIsShorterAndLower() throws {
        let layout = ScreenLayout(piece: piece, width: 402)
        let x = try XCTUnwrap(layout.map.events[EventKey(system: 0, measure: 1, event: 5)]).x
        let all = stems(layout.rows[0])
        let half = try XCTUnwrap(all.first { $0.x == x }), quarter = try XCTUnwrap(all.first)
        XCTAssertEqual(half.bottom, quarter.bottom, accuracy: 0.001)
        XCTAssertGreaterThan(half.top, quarter.top)
    }

    func testNotesStandInProportionToTime() throws {
        let layout = ScreenLayout(piece: piece, width: 402)
        let x = try (0..<6).map { try XCTUnwrap(layout.map.events[EventKey(system: 0, measure: 1, event: $0)]).x }
        XCTAssertEqual(x[1] - x[0], (x[2] - x[1]) * 2, accuracy: 0.001)
        XCTAssertEqual(x[5] - x[0], (x[1] - x[0]) * 4, accuracy: 0.001)
    }

    func testDenseBarMakesAllRowsShorter() throws {
        var dense = piece
        dense.systems[0].measures[1] = Measure((0..<16).map { n(.sixteenth, beam: $0 % 4 == 0 ? .start : $0 % 4 == 3 ? .end : .middle, fret: "12") })
        let layout = ScreenLayout(piece: dense, width: 402)
        XCTAssertEqual(layout.barsPerRow, 1)
        XCTAssertEqual(Set(try (0..<7).map { try box(layout, $0).rect.width }).count, 1)
    }

    func testRowsDoNotOverlapAndCoverTheBand() throws {
        let layout = ScreenLayout(piece: piece, width: 402)
        for (a, b) in zip(layout.rows, layout.rows.dropFirst()) { XCTAssertGreaterThan(b.frame.minY, a.frame.maxY) }
        let region = CursorGeometry.regionRects(0...2, map: layout.map)
        XCTAssertEqual(region.count, 2)
        let bar = try box(layout, 0)
        XCTAssertGreaterThan(bar.below, 0)
        XCTAssertGreaterThanOrEqual(region[0].rect.maxY, bar.rect.maxY + bar.below)
    }

    func testCursorColumnStaysOnTheSoundingNote() throws {
        let layout = ScreenLayout(piece: piece, width: 402), timeline = Timeline(piece: piece)
        let x = try XCTUnwrap(layout.map.events[EventKey(system: 0, measure: 0, event: 1)]).x
        XCTAssertEqual(CursorGeometry.columnRect(beat: 1, timeline: timeline, map: layout.map)?.rect.minX, x)
        XCTAssertEqual(CursorGeometry.columnRect(beat: 1.9, timeline: timeline, map: layout.map)?.rect.minX, x)
        XCTAssertNil(CursorGeometry.columnRect(beat: timeline.totalBeats, timeline: timeline, map: layout.map))
    }

    func testEighthsBeamByHalfBar() {
        let pairs = Measure((0..<8).map { n(.eighth, beam: $0.isMultiple(of: 2) ? .start : .end) })
        func beams(_ time: String) -> Int {
            fills(ScreenLayout(piece: Piece(title: "", time: time, systems: [System(measures: [pairs])]), width: 402).rows[0]).count
        }
        XCTAssertEqual(beams("4/4"), 2)
        XCTAssertEqual(beams("3/4"), 4)
    }

    func testTwoRowsFitTheHalfFoldedScreen() {
        var chords = piece
        for s in chords.systems.indices { for m in chords.systems[s].measures.indices { chords.systems[s].measures[m].events[0].chord = "Am" } }
        for tempo in [0, 120] {
            chords.tempo = tempo
            let layout = ScreenLayout(piece: chords, width: 626, height: 330)
            XCTAssertLessThanOrEqual(layout.rows[1].frame.maxY, 330, "темп \(tempo)")
        }
    }

    func testEmptyPiece() {
        let layout = ScreenLayout(piece: Piece(title: "", systems: []), width: 402)
        XCTAssertTrue(layout.rows.isEmpty)
        XCTAssertEqual(layout.size.height, 0)
    }

    // MARK: Краї циклу

    private func point(_ layout: ScreenLayout, bar: Int, right: Bool, dx: CGFloat = 0) throws -> CGPoint {
        let rect = try box(layout, bar).rect
        return CGPoint(x: (right ? rect.maxX : rect.minX) + dx, y: rect.midY)
    }

    func testEdgesSnapToBarBoundaries() throws {
        let layout = ScreenLayout(piece: piece, width: 402), map = layout.map
        XCTAssertEqual(map.moving(.end, of: 0...0, to: try point(layout, bar: 1, right: true, dx: -40), page: 0), 0...1)
        XCTAssertEqual(map.moving(.end, of: 0...1, to: try point(layout, bar: 0, right: true, dx: 40), page: 0), 0...0)
        XCTAssertEqual(map.moving(.start, of: 0...1, to: try point(layout, bar: 1, right: false, dx: 40), page: 0), 1...1)
        XCTAssertEqual(map.moving(.start, of: 1...1, to: try point(layout, bar: 0, right: false, dx: 40), page: 0), 0...1)
    }

    func testEdgesCrossRowsButNotEachOther() throws {
        let layout = ScreenLayout(piece: piece, width: 402), map = layout.map
        XCTAssertEqual(map.moving(.end, of: 1...1, to: try point(layout, bar: 4, right: true), page: 0), 1...4)
        XCTAssertEqual(map.moving(.start, of: 5...5, to: try point(layout, bar: 2, right: false), page: 0), 2...5)
        XCTAssertEqual(map.moving(.end, of: 3...4, to: try point(layout, bar: 0, right: true), page: 0), 3...3)
        XCTAssertEqual(map.moving(.start, of: 1...2, to: try point(layout, bar: 6, right: false), page: 0), 2...2)
        // Далеко під аркушем — останній такт.
        XCTAssertEqual(map.moving(.end, of: 1...1, to: CGPoint(x: 390, y: 9000), page: 0), 1...6)
        XCTAssertEqual(map.moving(.end, of: 1...1, to: .zero, page: 3), 1...1)
    }

    func testEdgesWorkOnA4() {
        let map = ScoreLayout.layout(for: Sheet(pieces: [piece])).map
        let target = map.boxes(bar: 4)[0].rect
        XCTAssertEqual(map.moving(.end, of: 1...1, to: CGPoint(x: target.maxX, y: target.midY), page: 0), 1...4)
    }

    func testAdjustableStep() {
        XCTAssertEqual(LoopRange.moved(.start, of: 2...4, by: -1, barCount: 7), 1...4)
        XCTAssertEqual(LoopRange.moved(.start, of: 4...4, by: 1, barCount: 7), 4...4)
        XCTAssertEqual(LoopRange.moved(.start, of: 0...4, by: -1, barCount: 7), 0...4)
        XCTAssertEqual(LoopRange.moved(.end, of: 2...6, by: 1, barCount: 7), 2...6)
        XCTAssertEqual(LoopRange.moved(.end, of: 2...2, by: -1, barCount: 7), 2...2)
    }

    // MARK: Зміст

    func testCheckLabelPlural() {
        XCTAssertEqual([1, 2, 5, 11, 12, 21, 22, 25, 111].map(Plural.check), [
            "Звірити 1 місце", "Звірити 2 місця", "Звірити 5 місць", "Звірити 11 місць", "Звірити 12 місць",
            "Звірити 21 місце", "Звірити 22 місця", "Звірити 25 місць", "Звірити 111 місць",
        ])
    }

    func testFiltersComeFromTheNotebookTagsFirst() {
        let a = Page(title: "A", tags: ["блюз"], knownChords: ["G", "G7"]), b = Page(title: "B", knownChords: ["Am", "G7"])
        let book = Notebook(pages: [a, b])
        XCTAssertEqual(book.filters(), [.tag("блюз"), .chord("G7"), .chord("G"), .chord("Am")])
        XCTAssertEqual(book.filters(limit: 2).count, 2)
        XCTAssertTrue(a.matches(.chord("G")))
        XCTAssertFalse(b.matches(.chord("G")))
        XCTAssertTrue(a.matches(.tag("Блюз")))
    }

    func testRhythmIssueKnowsItsBar() {
        var broken = piece
        broken.systems[1].measures[1].events.removeLast()
        let sheet = Sheet(pieces: [broken], questions: ["?"])
        XCTAssertEqual(sheet.rhythmIssues().map(\.bar), [4])
        XCTAssertEqual(sheet.rhythmWarnings(), ["«Вправа», рядок 2, такт 2: тривалості не складаються в 4/4."])
        XCTAssertEqual(Page(title: "", piece: broken, questions: ["?"]).checkCount, 2)
    }
}
