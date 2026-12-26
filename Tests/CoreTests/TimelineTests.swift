import XCTest
@testable import Core

final class TimelineTests: XCTestCase {
    private func piece(_ name: String) throws -> Piece {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name).json")
        return try JSONDecoder().decode(Sheet.self, from: Data(contentsOf: url)).pieces[0]
    }

    private func bar(_ frets: [String], repeatStart: Bool = false, repeatEnd: Bool = false, volta: String = "") -> Measure {
        Measure(frets.map { Event([Note(1, $0)], .quarter) }, repeatStart: repeatStart, repeatEnd: repeatEnd, volta: volta)
    }

    // MARK: SC-8

    func testSC8_eventsAtTempo120LandOnHalfSecondBeats() throws {
        let sample = try piece("sample")
        let timeline = Timeline(piece: sample)
        let schedule = PlaybackSchedule.make(timeline: timeline, tempo: 120, speed: 1, sampleRate: 48_000)

        let sourceNotes = sample.systems.flatMap(\.measures).flatMap(\.events).flatMap(\.notes)
        XCTAssertEqual(schedule.notes.count, sourceNotes.count)
        XCTAssertFalse(schedule.notes.isEmpty)
        for note in schedule.notes {
            let d = timeline.events[note.event].startBeat
            XCTAssertLessThanOrEqual(abs(Double(note.frame) - d * 0.5 * 48_000), 960, "beat \(d)")
        }
        // Без реприз кожна подія звучить один раз і в порядку запису.
        XCTAssertEqual(timeline.events.count, sample.systems.flatMap(\.measures).flatMap(\.events).count)
        XCTAssertEqual(timeline.bars.map(\.bar), Array(0..<13))
        XCTAssertEqual(timeline.totalBeats, 13 * 4)
        XCTAssertEqual(schedule.lengthFrames, 13 * 4 * 24_000)
    }

    func testSC8_repeatsAndVoltasExpand() throws {
        let timeline = Timeline(piece: try piece("repeats"))
        let order = timeline.bars.map(\.bar)
        XCTAssertEqual(order, [0, 1, 2, 0, 1, 3, 4, 5])
        // Вольта «1.» (такт 2) звучить один раз, «2.» (такт 3) — лише після повтору.
        XCTAssertEqual(order.filter { $0 == 2 }.count, 1)
        XCTAssertEqual(order.filter { $0 == 3 }.count, 1)
        XCTAssertGreaterThan(order.firstIndex(of: 3)!, order.lastIndex(of: 0)!)
        // Такти йдуть впритул.
        for (a, b) in zip(timeline.bars, timeline.bars.dropFirst()) { XCTAssertEqual(a.endBeat, b.startBeat) }
        XCTAssertEqual(timeline.totalBeats, 8 * 4)
        // Події несуть вихідні координати.
        let secondPass = timeline.events.filter { $0.startBeat >= 12 && $0.startBeat < 16 }
        XCTAssertEqual(secondPass.map(\.bar), [0, 0, 0, 0])
        XCTAssertEqual(secondPass.map(\.event), [0, 1, 2, 3])
        let voltaTwo = timeline.events.filter { $0.bar == 3 }
        XCTAssertEqual(voltaTwo.map(\.system), [1, 1, 1, 1])
        XCTAssertEqual(voltaTwo.map(\.measure), [0, 0, 0, 0])
    }

    func testRepeatWithoutStartGoesBackToBeginningThenAfterPreviousRepeat() {
        let measures = [bar(["0"]), bar(["1"], repeatEnd: true), bar(["2"], repeatEnd: true), bar(["3"])]
        XCTAssertEqual(Timeline.playOrder(measures), [0, 1, 0, 1, 2, 2, 3])
        let two = [bar(["0"]), bar(["1"], repeatStart: true), bar(["2"], repeatEnd: true),
                   bar(["3"], repeatStart: true), bar(["4"], repeatEnd: true)]
        XCTAssertEqual(Timeline.playOrder(two), [0, 1, 2, 1, 2, 3, 4, 3, 4])
    }

    func testEmptyBarTakesMeterLengthAndEmptySystemsAddNoBars() {
        let p = Piece(title: "", time: "3/4", systems: [
            System(measures: [bar(["0", "1", "2"])]),
            System(measures: []),
            System(measures: [Measure([]), bar(["3"])]),
        ])
        let timeline = Timeline(piece: p)
        XCTAssertEqual(timeline.bars.map(\.bar), [0, 1, 2])
        XCTAssertEqual(timeline.bars.map(\.beats), [3, 3, 1])
        XCTAssertEqual(timeline.events.last?.system, 2)
        XCTAssertEqual(timeline.events.last?.measure, 1)
        XCTAssertEqual(timeline.events.last?.startBeat, 6)
        XCTAssertNil(timeline.event(atBeat: 4.5)) // порожній такт
        XCTAssertEqual(timeline.event(atBeat: 1.5)?.event, 1)
        XCTAssertEqual(timeline.event(atBeat: 6)?.bar, 2)
        XCTAssertNil(timeline.event(atBeat: 7))
        XCTAssertNil(timeline.event(atBeat: -1))
    }

    func testMeterParsing() {
        XCTAssertEqual(Meter("6/8"), Meter(clicks: 6, clickBeats: 0.5))
        XCTAssertEqual(Meter("3/4"), Meter(clicks: 3, clickBeats: 1))
        XCTAssertEqual(Meter(""), Meter(clicks: 4, clickBeats: 1))
        XCTAssertEqual(Meter("C"), Meter(clicks: 4, clickBeats: 1))
        XCTAssertEqual(Meter("6/8").barBeats, 3)
    }

    // MARK: Клацання й відлік

    func testClicksOnEveryMeterBeatWithAccentOnFirst() throws {
        let p = Piece(title: "", time: "6/8", systems: [System(measures: [
            Measure((0..<6).map { _ in Event([Note(2, "1")], .eighth) }),
            Measure((0..<6).map { _ in Event([Note(2, "3")], .eighth) }),
        ])])
        let schedule = PlaybackSchedule.make(timeline: Timeline(piece: p), tempo: 60, sampleRate: 1_000)
        XCTAssertEqual(schedule.clicks.map(\.frame), (0..<12).map { $0 * 500 })
        XCTAssertEqual(schedule.clicks.map(\.accent), (0..<12).map { $0 % 6 == 0 })
        XCTAssertTrue(schedule.countInClicks.isEmpty)
    }

    func testCountInDelaysNotesByOneBar() throws {
        let timeline = Timeline(piece: try piece("sample"))
        let schedule = PlaybackSchedule.make(timeline: timeline, tempo: 120, countIn: true)
        XCTAssertEqual(schedule.countInFrames, 4 * 24_000)
        XCTAssertEqual(schedule.notes.first?.frame, 4 * 24_000)
        XCTAssertEqual(schedule.countInClicks.map(\.frame), [0, 24_000, 48_000, 72_000])
        XCTAssertEqual(schedule.countInClicks.map(\.accent), [true, false, false, false])
        XCTAssertEqual(schedule.clicks.first, ScheduledClick(frame: 4 * 24_000, accent: true))
        XCTAssertEqual(schedule.totalFrames, schedule.countInFrames + schedule.lengthFrames)
    }

    func testHalfSpeedDoublesLength() throws {
        let timeline = Timeline(piece: try piece("sample"))
        let full = PlaybackSchedule.make(timeline: timeline, tempo: 96)
        let half = PlaybackSchedule.make(timeline: timeline, tempo: 96, speed: 0.5)
        XCTAssertEqual(half.lengthFrames, full.lengthFrames * 2)
    }

    func testStartBeatSkipsEarlierEvents() throws {
        let timeline = Timeline(piece: try piece("repeats"))
        let schedule = PlaybackSchedule.make(timeline: timeline, tempo: 120, startBeat: 12)
        XCTAssertEqual(schedule.notes.first?.frame, 0)
        XCTAssertEqual(timeline.events[schedule.notes.first!.event].startBeat, 12)
        XCTAssertEqual(schedule.lengthFrames, 20 * 24_000)
        XCTAssertEqual(schedule.clicks.count, 20)
    }

    func testFretParsing() {
        XCTAssertEqual(PlaybackSchedule.parse("12")?.0, 12)
        XCTAssertEqual(PlaybackSchedule.parse("(5)")?.0, 5)
        XCTAssertEqual(PlaybackSchedule.parse("(5)")?.1, 0.5)
        XCTAssertNil(PlaybackSchedule.parse("x"))
        XCTAssertNil(PlaybackSchedule.parse(""))
    }

    // MARK: SC-19

    func testSC19_loopCyclesAreGapless() throws {
        let repeats = try piece("repeats")
        let loop = Timeline.loop(piece: repeats, firstBar: 1, lastBar: 3)
        // Прямий прохід: без повтору і без пропуску вольти.
        XCTAssertEqual(loop.bars.map(\.bar), [1, 2, 3])
        XCTAssertEqual(loop.bars.first?.startBeat, 0)

        // Темп і швидкість, за яких кадри не діляться націло, — округлення не має накопичуватися.
        let schedule = PlaybackSchedule.make(timeline: loop, tempo: 97, speed: 0.73, sampleRate: 48_000)
        let length = schedule.lengthFrames
        XCTAssertGreaterThan(length, 0)
        let first = try XCTUnwrap(schedule.notes.first)
        let last = try XCTUnwrap(schedule.notes.max { $0.endFrame < $1.endFrame })
        XCTAssertEqual(first.frame, 0)

        for k in 0..<10 {
            let lastEnd = k * length + last.endFrame
            let nextStart = (k + 1) * length + first.frame
            XCTAssertEqual(lastEnd, (k + 1) * length, "lap \(k)")
            XCTAssertEqual(nextStart - lastEnd, 0, "gap after lap \(k)")
        }
        // Клацання кола теж вкладаються в його довжину.
        XCTAssertTrue(schedule.clicks.allSatisfy { $0.frame < length })
    }

    func testLoopClampsAndOrdersBounds() throws {
        let repeats = try piece("repeats")
        XCTAssertEqual(Timeline.loop(piece: repeats, firstBar: 4, lastBar: 2).bars.map(\.bar), [2, 3, 4])
        XCTAssertEqual(Timeline.loop(piece: repeats, firstBar: -3, lastBar: 99).bars.map(\.bar), [0, 1, 2, 3, 4, 5])
        XCTAssertTrue(Timeline.loop(piece: Piece(title: "", systems: []), firstBar: 0, lastBar: 1).bars.isEmpty)
    }
}
