import XCTest
@testable import Core

/// «Розгін»: цикл, темп якого зростає кожні кілька повторів.
final class TempoRampTests: XCTestCase {
    private let rate = 48_000.0

    /// Чотири чверті в такті, щипок на кожну.
    private func piece(bars: Int = 2) -> Piece {
        Piece(title: "Вправа", tempo: 120, time: "4/4", systems: [System(measures: (0..<bars).map { _ in
            Measure((0..<4).map { _ in Event([Note(1, "3")], .quarter) })
        })])
    }

    private func plan(_ ramp: TempoRamp, from progress: RampProgress = RampProgress(), countIn: Bool = false, startBeat: Double = 0) -> LapPlan {
        LapPlan(ramp: ramp, from: progress, timeline: Timeline(piece: piece()), original: 120, sampleRate: rate, countIn: countIn, startBeat: startBeat)
    }

    func testPercentsGrowToHundred() {
        XCTAssertEqual(TempoRamp().percents, [60, 65, 70, 75, 80, 85, 90, 95, 100])
        XCTAssertEqual(TempoRamp(start: 50, step: 15).percents, [50, 65, 80, 95, 100])
        XCTAssertEqual(TempoRamp(start: 100).percents, [100])
        // Непридатні значення з чужого файлу не зациклюють і не ламають розгін.
        XCTAssertEqual(TempoRamp(start: 90, step: 0, repeats: -1).percents.count, 11)
        XCTAssertEqual(TempoRamp(start: -500, step: 90).percents, [10, 100])
        XCTAssertEqual(TempoRamp(repeats: -1).laps, 1)
        XCTAssertEqual(TempoRamp.tempo(percent: 65, original: 90), 59)
        XCTAssertEqual(TempoRamp.tempo(percent: 40, original: 30), Playback.tempoRange.lowerBound)
    }

    func testStagesFollowEachOtherWithoutGap() {
        let plan = plan(TempoRamp(start: 80, step: 10, repeats: 3))
        XCTAssertEqual(plan.stages.map(\.tempo), [96, 108, 120])
        XCTAssertEqual(plan.stages.map(\.laps), [3, 3, nil])
        XCTAssertEqual(plan.startFrame(of: 0), 0)
        XCTAssertEqual(plan.startFrame(of: 1), Int64(3 * plan.stages[0].schedule.lengthFrames))
        XCTAssertEqual(plan.startFrame(of: 2) - plan.startFrame(of: 1), Int64(3 * plan.stages[1].schedule.lengthFrames))

        let edge = plan.startFrame(of: 1)
        let before = plan.position(atBodyFrame: edge - 1), after = plan.position(atBodyFrame: edge)
        XCTAssertEqual(before.progress, RampProgress(stage: 0, lap: 2))
        XCTAssertEqual(before.beat, 8, accuracy: 0.001)
        XCTAssertEqual(before.lapsDone, 2)
        XCTAssertEqual(after.progress, RampProgress(stage: 1, lap: 0))
        XCTAssertEqual(after.beat, 0, accuracy: 1e-9)
        XCTAssertEqual(after.lapsDone, 3)
        // На 100 % цикл грає далі без кінця.
        let far = plan.position(atBodyFrame: plan.startFrame(of: 2) + Int64(50 * plan.stages[2].schedule.lengthFrames))
        XCTAssertEqual(far.stage, 2)
        XCTAssertEqual(far.lapsDone, 56)
    }

    func testResumeInTheMiddleKeepsStageAndRepeat() {
        let plan = plan(TempoRamp(start: 80, step: 10, repeats: 4), from: RampProgress(stage: 1, lap: 2), startBeat: 5)
        XCTAssertEqual(plan.stages.map(\.tempo), [108, 108, 120])
        XCTAssertEqual(plan.stages.map(\.laps), [1, 1, nil])
        XCTAssertEqual(plan.stages.map(\.startBeat), [5, 0, 0])
        XCTAssertEqual(plan.position(atBodyFrame: 0).progress, RampProgress(stage: 1, lap: 2))
        XCTAssertEqual(plan.position(atBodyFrame: 0).beat, 5, accuracy: 1e-9)
        XCTAssertEqual(plan.position(atBodyFrame: plan.startFrame(of: 1)).progress, RampProgress(stage: 1, lap: 3))

        // Останній повтор сходинки, початий посередині: далі одразу наступний темп.
        let last = self.plan(TempoRamp(start: 80, step: 10, repeats: 1), startBeat: 2)
        XCTAssertEqual(last.stages.map(\.tempo), [96, 108, 120])
        // Доля в самому кінці кола — це початок кола.
        XCTAssertEqual(self.plan(TempoRamp(), startBeat: 8).stages[0].startBeat, 0)
        // Прогрес поза сходинками не виходить за останню.
        XCTAssertEqual(self.plan(TempoRamp(), from: RampProgress(stage: 99, lap: 7)).stages.map(\.tempo), [120])
    }

    func testRendererChangesTempoExactlyOnTheBoundary() {
        let plan = plan(TempoRamp(start: 50, step: 50, repeats: 2), countIn: true)
        XCTAssertGreaterThan(plan.countInFrames, 0)
        XCTAssertEqual(plan.stages[1].schedule.countInFrames, 0, "відлік лише перед першим колом")
        let renderer = PlaybackRenderer(plan: plan, gains: Gains(notes: 0, metronome: 1), metronome: true)
        XCTAssertTrue(renderer.loop)
        let total = plan.countInFrames + Int(plan.startFrame(of: 1)) + 2 * plan.stages[1].schedule.lengthFrames
        var out = [Float](repeating: 0, count: total)
        out.withUnsafeMutableBufferPointer { buffer in
            var at = 0
            while at < total {
                let count = min(499, total - at)
                renderer.render(into: buffer.baseAddress! + at, frames: count)
                at += count
            }
        }
        // Клацання: 60 уд./хв двічі по 8, далі 120 без пропуску й без зайвого відліку.
        let slow = (0..<16).map { plan.countInFrames + $0 * 48_000 }
        let edge = plan.countInFrames + 16 * 48_000
        let fast = (0..<16).map { edge + $0 * 24_000 }
        let length = Click(sampleRate: rate).length
        for frame in slow + fast {
            XCTAssertGreaterThan(out[frame..<(frame + length)].map(abs).max() ?? 0, 0.2, "клацання в кадрі \(frame)")
            XCTAssertEqual(out[(frame + length)..<(frame + length + 500)].map(abs).max() ?? 1, 0, "тиша після \(frame)")
        }
    }

    func testRampIsSavedWithTheLoopAndOldLoopsStillOpen() throws {
        var page = Page(title: "Вправа")
        page.apply(piece: piece(), questions: [])
        let loop = try XCTUnwrap(page.addLoop(name: "соло", firstBar: 0, lastBar: 1))
        XCTAssertNil(loop.ramp)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(loop), as: UTF8.self).contains("ramp"))
        XCTAssertTrue(page.setRamp(TempoRamp(start: 70, step: 10, repeats: 2), loop: loop.id))
        XCTAssertFalse(page.setRamp(TempoRamp(), loop: UUID()))
        let decoded = try JSONDecoder().decode(Notebook.self, from: Notebook(pages: [page]).encoded())
        XCTAssertEqual(decoded.pages[0].loops[0].ramp, TempoRamp(start: 70, step: 10, repeats: 2))
        XCTAssertEqual(page.loops[0].shifted(by: 3).ramp, page.loops[0].ramp)

        let old = #"{"id":"11111111-1111-4111-8111-111111111111","name":"соло","firstBar":0,"lastBar":1}"#
        XCTAssertNil(try JSONDecoder().decode(LoopRange.self, from: Data(old.utf8)).ramp)
    }
}
