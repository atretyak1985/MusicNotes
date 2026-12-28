import XCTest
@testable import Core

final class LayoutMapTests: XCTestCase {
    private func fixture(_ name: String) throws -> Sheet {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name).json")
        return try JSONDecoder().decode(Sheet.self, from: Data(contentsOf: url))
    }

    // MARK: Аркуш не змінився

    /// Значення зафіксовано на `ScoreLayout.pages(for:)` до фази 4 (коміт 479f69c).
    func testLayoutMarksUnchanged() throws {
        struct Expected {
            let name: String
            let counts: [Int]
            let checksum: Double
            let first: Mark
            let last: Mark
        }
        let expected: [Expected] = [
            Expected(name: "sample", counts: [343], checksum: 21466662.354,
                     first: .text("Проба пера", CGPoint(x: 297.64, y: 55.599999999999994), size: 17.599999999999994, bold: true, anchor: .middle),
                     last: .text("C", CGPoint(x: 71.6, y: 730.2175), size: 11.199999999999998, bold: true, anchor: .start)),
            Expected(name: "all-marks", counts: [194], checksum: 13625649.63,
                     first: .text("Усі знаки", CGPoint(x: 297.64, y: 55.0), size: 17.0, bold: true, anchor: .middle),
                     last: .text("Gmaj7", CGPoint(x: 322.64000000000004, y: 661.6514285714286), size: 14.0, bold: true, anchor: .start)),
            // `g-blues.json` не відстежується git (.gitignore), тож третьою фікстурою служить `blues-shuffle.json`.
            Expected(name: "blues-shuffle", counts: [521], checksum: 24294074.061,
                     first: .text("Shuffle in G", CGPoint(x: 297.64, y: 60.0), size: 22.0, bold: true, anchor: .middle),
                     last: .text("Shuffle feel: play eighths swung.", CGPoint(x: 38.0, y: 728.0), size: 10.0, bold: false, anchor: .start)),
        ]
        for e in expected {
            let pages = ScoreLayout.pages(for: try fixture(e.name))
            XCTAssertEqual(pages.map(\.count), e.counts, e.name)
            XCTAssertEqual(LayoutFingerprint.checksum(pages), e.checksum, accuracy: 0.01, e.name)
            XCTAssertEqual(pages.first?.first, e.first, e.name)
            XCTAssertEqual(pages.last?.last, e.last, e.name)
        }

        // Кілька сторінок: той самий шлях розбиття на сторінки.
        var long = try fixture("sample")
        long.pieces = Array(repeating: long.pieces[0], count: 4)
        let pages = ScoreLayout.pages(for: long)
        XCTAssertEqual(pages.map(\.count), [343, 343, 343, 343])
        XCTAssertEqual(LayoutFingerprint.checksum(pages), 87932510.878, accuracy: 0.01)
        XCTAssertEqual(ScoreLayout.layout(for: long).pages, pages)
    }

    // MARK: SC-18

    private func center(_ box: BarBox) -> (page: Int, point: CGPoint) {
        (box.page, CGPoint(x: box.rect.midX, y: box.rect.midY))
    }

    func testSC18_dragAcrossLinesSelectsWholeBars() throws {
        let map = ScoreLayout.layout(for: try fixture("sample")).map
        // Такти 3 і 5 (від 1) — індекси 2 і 4, на різних рядках.
        let third = try XCTUnwrap(map.boxes(bar: 2).first)
        let fifth = try XCTUnwrap(map.boxes(bar: 4).first)
        XCTAssertGreaterThan(fifth.rect.minY, third.rect.maxY, "такт 5 стоїть на наступному рядку")

        XCTAssertEqual(map.bars(from: center(third), to: center(fifth)), 2...4)
        XCTAssertEqual(map.bars(from: center(fifth), to: center(third)), 2...4)
        // Кінець між рядками прилипає до найближчого такту.
        let below = (third.page, CGPoint(x: fifth.rect.midX, y: fifth.rect.maxY + 6))
        XCTAssertEqual(map.bars(from: center(third), to: below), 2...4)
    }

    func testSC18_dragAcrossPagesStaysInsideOnePiece() throws {
        var long = try fixture("sample")
        long.pieces = Array(repeating: long.pieces[0], count: 2)
        let map = ScoreLayout.layout(for: long).map
        let last = try XCTUnwrap(map.boxes(bar: 12, piece: 0).first)
        let firstOfNext = try XCTUnwrap(map.boxes(bar: 0, piece: 1).first)
        XCTAssertEqual(last.page, 0)
        XCTAssertEqual(firstOfNext.page, 1)
        let tenth = try XCTUnwrap(map.boxes(bar: 10, piece: 0).first)
        XCTAssertEqual(map.bars(from: center(tenth), to: center(firstOfNext)), 10...12)
        XCTAssertEqual(map.bars(from: center(firstOfNext), to: center(tenth)), 0...0)
    }

    // MARK: Карта

    func testEveryEventHasABoxInsideItsBar() throws {
        let sheet = try fixture("all-marks")
        let (pages, map) = ScoreLayout.layout(for: sheet)
        for (p, piece) in sheet.pieces.enumerated() {
            var bar = 0
            for (s, system) in piece.systems.enumerated() {
                for (m, measure) in system.measures.enumerated() {
                    let box = try XCTUnwrap(map.boxes(bar: bar, piece: p).first, "piece \(p) bar \(bar)")
                    XCTAssertEqual(map.boxes(bar: bar, piece: p).count, 1)
                    XCTAssertTrue(pages.indices.contains(box.page))
                    XCTAssertEqual(box.rect.height, ScoreLayout.staff, accuracy: 0.001) // масштаб 1
                    for e in measure.events.indices {
                        let key = EventKey(piece: p, system: s, measure: m, event: e)
                        let event = try XCTUnwrap(map.events[key], "\(key)")
                        XCTAssertEqual(event.page, box.page)
                        XCTAssertTrue((box.rect.minX...box.rect.maxX).contains(event.x), "\(key)")
                        XCTAssertEqual(event.staffTop, box.rect.minY)
                        XCTAssertEqual(event.staffBottom, box.rect.maxY)
                    }
                    bar += 1
                }
            }
        }
        XCTAssertEqual(map.events.count, sheet.pieces.flatMap(\.systems).flatMap(\.measures).flatMap(\.events).count)
    }

    func testEventKeysUseSourceSystemIndexWithEmptySystems() {
        let quarter = Measure((0..<4).map { _ in Event([Note(1, "0")], .quarter) })
        let piece = Piece(title: "", systems: [
            System(measures: [quarter, quarter]),
            System(measures: []),
            System(measures: [quarter]),
        ])
        let map = ScoreLayout.layout(for: Sheet(pieces: [piece])).map
        XCTAssertNotNil(map.events[EventKey(system: 2, measure: 0, event: 3)])
        XCTAssertNil(map.events[EventKey(system: 1, measure: 0, event: 0)])
        XCTAssertEqual(map.bars.keys.sorted(), [0, 1, 2])
        // Такт 2 — на третьому (вихідному) рядку, нижче за такти 0 і 1.
        XCTAssertGreaterThan(map.boxes(bar: 2)[0].rect.minY, map.boxes(bar: 1)[0].rect.maxY)
        XCTAssertEqual(map.events[EventKey(system: 2, measure: 0, event: 0)]?.staffTop, map.boxes(bar: 2)[0].rect.minY)

        // Timeline і LayoutMap нумерують такти й події однаково.
        let timeline = Timeline(piece: piece)
        XCTAssertEqual(timeline.events.count, 12)
        for event in timeline.events {
            let box = map.events[EventKey(system: event.system, measure: event.measure, event: event.event)]
            let bar = map.boxes(bar: event.bar).first
            XCTAssertNotNil(box)
            XCTAssertNotNil(bar)
            if let box, let bar { XCTAssertTrue((bar.rect.minX...bar.rect.maxX).contains(box.x)) }
        }
    }

    /// Подвійний тап: два дотики поруч і поспіль, обидва в тому самому такті.
    func testSecondTapOnTheSameBarIsADoubleTap() {
        let box = { (x: CGFloat, y: CGFloat, piece: Int) in BarBox(piece: piece, page: 0, rect: CGRect(x: x, y: y, width: 100, height: 40)) }
        let map = LayoutMap(bars: [0: [box(0, 100, 0), box(0, 400, 1)], 1: [box(100, 100, 0)]])
        let tap = BarTap(bar: 0, page: 0, point: CGPoint(x: 90, y: 120), location: CGPoint(x: 300, y: 500), time: 10)
        func double(_ dx: CGFloat, _ dy: CGFloat, after: TimeInterval = 0.2, scale: CGFloat = 1) -> Bool {
            tap.isDoubled(by: CGPoint(x: 300 + dx, y: 500 + dy), at: 10 + after, scale: scale, map: map)
        }
        XCTAssertTrue(double(0, 0))
        XCTAssertTrue(double(-15, 10))
        XCTAssertTrue(double(0, 0, after: BarTap.interval))
        XCTAssertFalse(double(0, 0, after: BarTap.interval + 0.01), "два окремі тапи")
        XCTAssertFalse(double(0, 0, after: -1))
        XCTAssertFalse(double(-BarTap.slop - 1, 0), "той самий такт, але інша нота")
        XCTAssertFalse(double(15, 0), "сусідній такт")
        // На збільшеному аркуші ті самі 15 pt екрана — лише 7,5 pt аркуша: це ще такт 1.
        XCTAssertTrue(double(15, 0, scale: 2))
        XCTAssertFalse(double(0, 0, scale: 0), "аркуша немає на екрані")
        // Такт з тим самим номером в іншій п'єсі аркуша.
        let other = BarTap(bar: 0, page: 0, point: CGPoint(x: 50, y: 420), location: .zero, time: 0)
        XCTAssertFalse(other.isDoubled(by: .zero, at: 0.1, scale: 1, map: map))
    }

    func testTapFindsBarUnderPointOnlyOnItsPage() throws {
        let map = ScoreLayout.layout(for: try fixture("sample")).map
        let box = try XCTUnwrap(map.boxes(bar: 7).first)
        XCTAssertEqual(map.bar(at: CGPoint(x: box.rect.midX, y: box.rect.midY), page: box.page), 7)
        // Над нотоносцем у межах половини його висоти — ще той самий такт.
        XCTAssertEqual(map.bar(at: CGPoint(x: box.rect.midX, y: box.rect.minY - box.rect.height * 0.4), page: box.page), 7)
        XCTAssertNil(map.bar(at: CGPoint(x: box.rect.midX, y: box.rect.midY), page: box.page + 1))
        XCTAssertNil(map.bar(at: CGPoint(x: 5, y: 5), page: box.page))
    }

    func testScaledLayoutMovesMapWithMarks() throws {
        // Довгий рядок зменшує масштаб: прямокутник такту має той самий масштаб, що й лінії нотоносця.
        let crowded = System(measures: (0..<8).map { _ in Measure((0..<16).map { _ in Event([Note(1, "12")], .sixteenth, beam: .middle) }) })
        let rows = Array(repeating: crowded, count: 12)
        let (pages, map) = ScoreLayout.layout(for: Sheet(pieces: [Piece(title: "", systems: rows)]))
        let box = try XCTUnwrap(map.boxes(bar: 0).first)
        let staffLines = pages[box.page].compactMap { mark -> CGFloat? in
            if case let .line(a, b, _) = mark, a.y == b.y, a.x < b.x { return a.y }
            return nil
        }
        XCTAssertTrue(staffLines.contains { abs($0 - box.rect.minY) < 0.001 }, "верхня струна")
        XCTAssertTrue(staffLines.contains { abs($0 - box.rect.maxY) < 0.001 }, "нижня струна")
        XCTAssertLessThan(box.rect.height, ScoreLayout.staff)
    }
}
