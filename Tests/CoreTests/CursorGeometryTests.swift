import XCTest
@testable import Core

final class CursorGeometryTests: XCTestCase {
    private func sheet(_ name: String) throws -> Sheet {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name).json")
        return try JSONDecoder().decode(Sheet.self, from: Data(contentsOf: url))
    }

    private func key(_ event: TimedEvent) -> EventKey {
        EventKey(system: event.system, measure: event.measure, event: event.event)
    }

    // MARK: SC-9

    func testSC9_scrollWhenLineLeavesVisibleRect() throws {
        let sample = try sheet("sample")
        let map = ScoreLayout.layout(for: sample).map
        let timeline = Timeline(piece: sample.pieces[0])

        // Рядок — об'єднання всіх тактів системи: такти 3 і 4 (індекси 2, 3) стоять на одному рядку.
        let line = try XCTUnwrap(CursorGeometry.lineRect(bar: 2, map: map))
        let third = try XCTUnwrap(map.boxes(bar: 2).first)
        XCTAssertEqual(line.page, third.page)
        XCTAssertTrue(line.rect.contains(third.rect))
        XCTAssertEqual(line.rect.minY, third.rect.minY, accuracy: 0.001)
        XCTAssertEqual(line.rect.height, third.rect.height, accuracy: 0.001)
        let sameRow = map.bars.values.flatMap { $0 }.filter { abs($0.rect.minY - third.rect.minY) < 0.001 && $0.page == third.page }
        XCTAssertGreaterThan(sameRow.count, 1)
        for box in sameRow { XCTAssertTrue(line.rect.contains(box.rect)) }
        // Наступний рядок — інший прямокутник нижче.
        let fifth = try XCTUnwrap(CursorGeometry.lineRect(bar: 4, map: map))
        XCTAssertGreaterThan(fifth.rect.minY, line.rect.maxY)

        let r = line.rect
        // Рядок повністю видно — прокрутки немає.
        XCTAssertFalse(CursorGeometry.needsScroll(line: r, visible: r.insetBy(dx: -10, dy: -10)))
        XCTAssertFalse(CursorGeometry.needsScroll(line: r, visible: r))
        // Нижній край рядка під видимою областю.
        XCTAssertTrue(CursorGeometry.needsScroll(line: r, visible: CGRect(x: r.minX - 10, y: r.minY - 300, width: r.width + 20, height: 300 + r.height / 2)))
        // Рядок цілком поза видимою областю (вище або нижче).
        XCTAssertTrue(CursorGeometry.needsScroll(line: r, visible: r.offsetBy(dx: 0, dy: r.height * 3)))
        XCTAssertTrue(CursorGeometry.needsScroll(line: r, visible: r.offsetBy(dx: 0, dy: -r.height * 3)))
        // Порожня видима область (view ще не розкладено) — не прокручувати.
        XCTAssertFalse(CursorGeometry.needsScroll(line: r, visible: .zero))

        // Рядок видно за висотою, навіть якщо збільшений аркуш ширший за екран.
        XCTAssertTrue(CursorGeometry.showsRow(r, visible: r.insetBy(dx: r.width / 4, dy: 0)))
        XCTAssertTrue(CursorGeometry.showsRow(r, visible: .zero))
        // Панель керування знизу закрила рядок, або його прокрутили вгору.
        let above = CGRect(x: r.minX, y: r.minY - 300, width: r.width, height: 300 + r.height / 2)
        XCTAssertFalse(CursorGeometry.showsRow(r, visible: above))
        XCTAssertFalse(CursorGeometry.showsRow(r, visible: r.offsetBy(dx: 0, dy: r.height / 2)))

        // Рядок курсора: доля всередині такту 5 дає рядок такту 5.
        let beat = try XCTUnwrap(CursorGeometry.seekBeat(forBar: 4, timeline: timeline)) + 0.5
        let current = try XCTUnwrap(CursorGeometry.lineRect(beat: beat, timeline: timeline, map: map))
        XCTAssertEqual(current.rect, fifth.rect)
    }

    // MARK: SC-10

    func testSC10_seekToBarStartsAtFirstEventOfBar() throws {
        let timeline = Timeline(piece: try sheet("repeats").pieces[0])
        // Порядок гри [0, 1, 2, 0, 1, 3, 4, 5], кожен такт по 4 чверті.
        // «Такт 3» на аркуші — лінійний індекс 2 (вольта «1.»), звучить на долі 8.
        XCTAssertEqual(CursorGeometry.seekBeat(forBar: 2, timeline: timeline), 8)
        let firstEvent = try XCTUnwrap(timeline.events.first { $0.bar == 2 })
        XCTAssertEqual(CursorGeometry.seekBeat(forBar: 2, timeline: timeline), firstEvent.startBeat)
        // Індекс 3 (вольта «2.») — лише після повтору.
        XCTAssertEqual(CursorGeometry.seekBeat(forBar: 3, timeline: timeline), 20)
        // Такт під репризою звучить двічі — береться перше входження, а не друге.
        XCTAssertEqual(CursorGeometry.seekBeat(forBar: 1, timeline: timeline), 4)
        XCTAssertEqual(CursorGeometry.seekBeat(forBar: 0, timeline: timeline), 0)
        // Такту немає.
        XCTAssertNil(CursorGeometry.seekBeat(forBar: 99, timeline: timeline))
        XCTAssertNil(CursorGeometry.seekBeat(forBar: -1, timeline: timeline))
    }

    /// Тап по ноті: кожна подія першого проходу знаходиться за своїм x і трохи збоку від нього.
    func testTapFindsTheNearestNote() throws {
        for name in ["sample", "repeats"] {
            let piece = try sheet(name)
            let map = ScoreLayout.layout(for: piece).map, timeline = Timeline(piece: piece.pieces[0])
            for event in timeline.events {
                let box = try XCTUnwrap(map.events[key(event)])
                for x in [box.x - 1, box.x, box.x + 1] {
                    XCTAssertEqual(CursorGeometry.seekBeat(x: x, bar: event.bar, near: event.startBeat, timeline: timeline, map: map), event.startBeat)
                }
            }
        }
    }

    func testTapUnderRepeatKeepsTheClosestPass() throws {
        let piece = try sheet("repeats")
        let map = ScoreLayout.layout(for: piece).map, timeline = Timeline(piece: piece.pieces[0])
        // Порядок [0, 1, 2, 0, 1, 3, 4, 5] по 4 чверті: такт 1 звучить на долях 4 і 16.
        let events = timeline.events.filter { $0.bar == 1 }
        let last = try XCTUnwrap(events.last), first = try XCTUnwrap(events.last { $0.startBeat < 8 })
        let x = try XCTUnwrap(map.events[key(last)]).x
        func tap(_ near: Double) -> Double? { CursorGeometry.seekBeat(x: x, bar: 1, near: near, timeline: timeline, map: map) }
        XCTAssertEqual(tap(0), first.startBeat)
        XCTAssertEqual(tap(5), first.startBeat)
        XCTAssertEqual(tap(12.1), last.startBeat, "другий прохід щойно почався")
        XCTAssertEqual(tap(11.9), first.startBeat)
        XCTAssertEqual(tap(25), last.startBeat)
        // Без x (VoiceOver) — початок такту в тому самому проході; такту немає — nil.
        XCTAssertEqual(CursorGeometry.seekBeat(x: nil, bar: 1, near: 13, timeline: timeline, map: map), 16)
        XCTAssertNil(CursorGeometry.seekBeat(x: x, bar: 99, near: 0, timeline: timeline, map: map))
    }

    func testTapInsideLoopUsesLoopBeats() throws {
        let piece = try sheet("repeats")
        let map = ScoreLayout.layout(for: piece).map
        let loop = Timeline.loop(piece: piece.pieces[0], firstBar: 1, lastBar: 2)
        let event = try XCTUnwrap(loop.events.last)
        let x = try XCTUnwrap(map.events[key(event)]).x
        XCTAssertEqual(CursorGeometry.seekBeat(x: x, bar: 2, near: 0, timeline: loop, map: map), event.startBeat)
        XCTAssertGreaterThanOrEqual(event.startBeat, 4)
        XCTAssertNil(CursorGeometry.seekBeat(x: x, bar: 0, near: 0, timeline: loop, map: map), "такт поза циклом")
    }

    func testTapInEmptyBarGoesToItsStart() {
        let piece = Piece(title: "", systems: [System(measures: [Measure([Event([Note(1, "0")], .whole)]), Measure([])])])
        let map = ScoreLayout.layout(for: Sheet(pieces: [piece])).map
        XCTAssertEqual(CursorGeometry.seekBeat(x: 300, bar: 1, near: 0, timeline: Timeline(piece: piece), map: map), 4)
    }

    /// «Екран»: тап по ребрах під нотоносцем — це тап по такту, а між рядками перемагає ближчий.
    func testDurationStripBelongsToItsBar() {
        let box = { (y: CGFloat) in BarBox(piece: 0, page: 0, rect: CGRect(x: 0, y: y, width: 100, height: 40), below: 50) }
        let map = LayoutMap(bars: [0: [box(100)], 1: [box(200)]])
        XCTAssertEqual(map.bar(at: CGPoint(x: 50, y: 178), page: 0), 0)
        XCTAssertEqual(map.bar(at: CGPoint(x: 50, y: 188), page: 0), 0)
        XCTAssertEqual(map.bar(at: CGPoint(x: 50, y: 197), page: 0), 1)
        XCTAssertNil(map.bar(at: CGPoint(x: 50, y: 60), page: 0))
    }

    func testMapBeatBetweenLoopAndFullTimeline() throws {
        let piece = try sheet("repeats").pieces[0]
        let full = Timeline(piece: piece)
        let loop = Timeline.loop(piece: piece, firstBar: 1, lastBar: 2)
        // Доля 1.5 циклу — такт 1, зсув 1.5 → перше входження такту 1 у повному проході (доля 4) + 1.5.
        XCTAssertEqual(CursorGeometry.mapBeat(1.5, from: loop, to: full), 5.5)
        // Доля 13.5 повного проходу — друге входження такту 0; у циклі 1...2 такту 0 немає → початок циклу.
        XCTAssertEqual(CursorGeometry.mapBeat(13.5, from: full, to: loop), 0)
        // Друге входження такту 1 (доля 16) → такт 1 циклу (доля 0) + 0.25.
        XCTAssertEqual(CursorGeometry.mapBeat(16.25, from: full, to: loop), 0.25)
    }

    // MARK: SC-11

    func testSC11_cursorRectSitsOnSoundingEvent() throws {
        let sample = try sheet("sample")
        let map = ScoreLayout.layout(for: sample).map
        let timeline = Timeline(piece: sample.pieces[0])
        XCTAssertFalse(timeline.events.isEmpty)

        for event in timeline.events {
            let box = try XCTUnwrap(map.events[key(event)], "\(event)")
            let cursor = try XCTUnwrap(CursorGeometry.cursorRect(beat: event.startBeat, timeline: timeline, map: map), "\(event)")
            XCTAssertEqual(cursor.page, box.page)
            XCTAssertLessThanOrEqual(abs(cursor.rect.midX - box.x), 0.5, "beat \(event.startBeat)")
            XCTAssertEqual(cursor.rect.width, CursorGeometry.lineWidth, accuracy: 0.001)
            XCTAssertEqual(cursor.rect.minY, box.staffTop - CursorGeometry.overhang, accuracy: 0.001)
            XCTAssertEqual(cursor.rect.maxY, box.staffBottom + CursorGeometry.overhang, accuracy: 0.001)

            // Посеред події курсор між її цифрою і наступною (або правою межею рядка), а не стрибком.
            let middle = try XCTUnwrap(CursorGeometry.cursorRect(beat: event.startBeat + event.beats / 2, timeline: timeline, map: map))
            XCTAssertEqual(middle.page, box.page)
            XCTAssertGreaterThanOrEqual(middle.rect.midX, box.x - 0.001)
            let line = try XCTUnwrap(CursorGeometry.lineRect(bar: event.bar, map: map))
            XCTAssertLessThanOrEqual(middle.rect.midX, line.rect.maxX + 0.001)
        }

        // Інтерполяція лінійна за часткою долі між сусідніми подіями одного рядка.
        let (a, b) = try XCTUnwrap(zip(timeline.events, timeline.events.dropFirst()).first { a, b in
            map.events[key(a)]!.staffTop == map.events[key(b)]!.staffTop && map.events[key(b)]!.x > map.events[key(a)]!.x
        })
        let ax = map.events[key(a)]!.x, bx = map.events[key(b)]!.x
        let quarter = try XCTUnwrap(CursorGeometry.cursorRect(beat: a.startBeat + a.beats * 0.25, timeline: timeline, map: map))
        XCTAssertEqual(quarter.rect.midX, ax + (bx - ax) * 0.25, accuracy: 0.5)

        // Поза п'єсою курсора немає.
        XCTAssertNil(CursorGeometry.cursorRect(beat: timeline.totalBeats + 1, timeline: timeline, map: map))
        XCTAssertNil(CursorGeometry.cursorRect(beat: -1, timeline: timeline, map: map))

        // PDFPage має початок унизу: y' = 841.89 − y − h.
        let rect = CGRect(x: 40, y: 100, width: 2, height: 72)
        let flipped = CursorGeometry.pdfRect(rect, pageHeight: 841.89)
        XCTAssertEqual(flipped.origin.x, 40)
        XCTAssertEqual(flipped.origin.y, 841.89 - 100 - 72, accuracy: 0.0001)
        XCTAssertEqual(flipped.size, rect.size)
        XCTAssertEqual(CursorGeometry.pdfRect(flipped, pageHeight: 841.89).origin.y, rect.origin.y, accuracy: 0.0001)
        // Точка дотику з PDFPage назад в А4.
        XCTAssertEqual(CursorGeometry.a4Point(CGPoint(x: 10, y: 841.89 - 120), pageHeight: 841.89).y, 120, accuracy: 0.0001)
    }

    func testCursorInEmptyBarSlidesAcrossBar() {
        let quarter = Measure((0..<4).map { _ in Event([Note(1, "0")], .quarter) })
        let piece = Piece(title: "", systems: [System(measures: [quarter, Measure([]), quarter])])
        let map = ScoreLayout.layout(for: Sheet(pieces: [piece])).map
        let timeline = Timeline(piece: piece)
        let empty = map.boxes(bar: 1)[0]
        let start = CursorGeometry.cursorRect(beat: 4, timeline: timeline, map: map)
        let middle = CursorGeometry.cursorRect(beat: 6, timeline: timeline, map: map)
        XCTAssertEqual(start?.rect.midX ?? 0, empty.rect.minX, accuracy: 0.001)
        XCTAssertEqual(middle?.rect.midX ?? 0, empty.rect.midX, accuracy: 0.001)
    }

    // MARK: SC-18

    func testSC18_selectionSnapsToWholeBars() throws {
        let map = ScoreLayout.layout(for: try sheet("sample")).map
        let third = try XCTUnwrap(map.boxes(bar: 2).first)
        let fifth = try XCTUnwrap(map.boxes(bar: 4).first)
        // Перетягування від правого краю такту 3 до лівого краю такту 5, через межу рядка.
        let start = (third.page, CGPoint(x: third.rect.maxX - 1, y: third.rect.midY))
        let end = (fifth.page, CGPoint(x: fifth.rect.minX + 1, y: fifth.rect.midY))
        let range = try XCTUnwrap(map.bars(from: start, to: end))
        XCTAssertEqual(range, 2...4)

        // Підсвічування — рівно прямокутники цілих тактів діапазону, без часток.
        let rects = CursorGeometry.selectionRects(range, map: map)
        let expected = (2...4).flatMap { map.boxes(bar: $0) }
        XCTAssertEqual(rects.count, 3)
        XCTAssertEqual(rects.map(\.rect), expected.map(\.rect))
        XCTAssertEqual(rects.map(\.page), expected.map(\.page))
        XCTAssertTrue(CursorGeometry.selectionRects(90...95, map: map).isEmpty)
    }

    // MARK: SC-19

    func testSC19_loopScheduleRepeatsSelectedBarsOnly() throws {
        let piece = try sheet("sample").pieces[0]
        let loop = Timeline.loop(piece: piece, firstBar: 2, lastBar: 3)
        let schedule = PlaybackSchedule.loop(timeline: loop, tempo: 120, sampleRate: 48_000)

        // Лише події тактів 2 і 3.
        XCTAssertFalse(schedule.notes.isEmpty)
        XCTAssertEqual(Set(schedule.notes.map { loop.events[$0.event].bar }), [2, 3])
        let measures = piece.systems.flatMap(\.measures)
        let sourceNotes = measures[2...3].flatMap(\.events).flatMap(\.notes)
        XCTAssertEqual(schedule.notes.count, sourceNotes.count)
        // Довжина кола — сумарна довжина тактів 2 і 3: при 120 ♩ одна чверть = 24 000 кадрів.
        let beats = measures[2...3].map { $0.events.reduce(0) { $0 + $1.quarters } }.reduce(0, +)
        XCTAssertEqual(loop.totalBeats, beats)
        XCTAssertEqual(schedule.lengthFrames, Int(beats * 24_000))
        XCTAssertEqual(schedule.countInFrames, 0)
        // Коло без зазору: усі події всередині кола.
        XCTAssertTrue(schedule.notes.allSatisfy { (0..<schedule.lengthFrames).contains($0.frame) })
        XCTAssertEqual(schedule.notes.first?.frame, 0)

        // Повтор з середини кола (пауза → гра): спершу такт 3, потім знову такт 2, та сама довжина кола.
        let barThree = try XCTUnwrap(CursorGeometry.seekBeat(forBar: 3, timeline: loop))
        let rotated = PlaybackSchedule.loop(timeline: loop, tempo: 120, sampleRate: 48_000, startBeat: barThree)
        XCTAssertEqual(rotated.lengthFrames, schedule.lengthFrames)
        XCTAssertEqual(rotated.notes.count, schedule.notes.count)
        XCTAssertEqual(rotated.notes.map(\.frame), rotated.notes.map(\.frame).sorted())
        XCTAssertEqual(loop.events[rotated.notes.first!.event].bar, 3)
        XCTAssertEqual(rotated.notes.first?.frame, 0)
        XCTAssertEqual(loop.events[rotated.notes.last!.event].bar, 2)
        XCTAssertTrue(rotated.notes.allSatisfy { (0..<rotated.lengthFrames).contains($0.frame) })

        // Рендерер повторює коло: 10 кіл поспіль — та сама кількість кадрів на коло.
        let renderer = PlaybackRenderer(schedule: schedule, loop: true)
        XCTAssertTrue(renderer.loop)
        let buffer = UnsafeMutablePointer<Float>.allocate(capacity: schedule.lengthFrames)
        defer { buffer.deallocate() }
        for _ in 0..<10 { renderer.render(into: buffer, frames: schedule.lengthFrames) }
        XCTAssertEqual(renderer.framesRendered, Int64(schedule.lengthFrames * 10))
        XCTAssertFalse(renderer.isFinished)

        // Відлік перед першим колом: тіло зсунуте на такт, саме коло не змінилось.
        let counted = PlaybackSchedule.loop(timeline: loop, tempo: 120, sampleRate: 48_000, countIn: true)
        XCTAssertEqual(counted.countInFrames, 4 * 24_000)
        XCTAssertEqual(counted.lengthFrames, schedule.lengthFrames)
        XCTAssertEqual(counted.notes.map { $0.frame - counted.countInFrames }, schedule.notes.map(\.frame))
    }

    func testLoopBeatWrapsAroundLap() {
        XCTAssertEqual(CursorGeometry.loopBeat(9, total: 8), 1)
        XCTAssertEqual(CursorGeometry.loopBeat(3, total: 8), 3)
        XCTAssertEqual(CursorGeometry.loopBeat(16, total: 8), 0)
        XCTAssertEqual(CursorGeometry.loopBeat(3, total: 0), 0)
    }
}
