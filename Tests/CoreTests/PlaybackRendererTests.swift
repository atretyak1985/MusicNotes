import XCTest
@testable import Core

final class PlaybackRendererTests: XCTestCase {
    private let sampleRate = 48_000.0

    // MARK: - Helpers

    private func piece(time: String = "4/4", tempo: Int = 120, _ measures: [Measure]) -> Piece {
        Piece(title: "Тест", tempo: tempo, time: time, systems: [System(measures: measures)])
    }

    private func schedule(_ piece: Piece, speed: Double = 1, countIn: Bool = false) -> PlaybackSchedule {
        PlaybackSchedule.make(timeline: Timeline(piece: piece), tempo: Playback.effectiveTempo(piece: piece),
                              speed: speed, sampleRate: sampleRate, countIn: countIn)
    }

    /// Рендерить `frames` кадрів блоками `block`, як це робить аудіопотік.
    private func render(_ renderer: PlaybackRenderer, frames: Int, block: Int = 512) -> [Float] {
        var out = [Float](repeating: 0, count: frames)
        out.withUnsafeMutableBufferPointer { buf in
            var start = 0
            while start < frames {
                let n = min(block, frames - start)
                renderer.render(into: buf.baseAddress! + start, frames: n)
                start += n
            }
        }
        return out
    }

    /// Атаки за енергією першої різниці сигналу у вікнах 5 мс (240 кадрів).
    /// Свіжий шумовий імпульс щипка багатий на високі частоти, які петля Karplus–Strong швидко гасить,
    /// тож різниця реагує на новий щипок, а не на дзвін попередніх. Повертає кадр початку вікна атаки.
    private func onsets(_ x: [Float], window: Int = 240) -> [Int] {
        let count = x.count / window
        var energy = [Double](repeating: 0, count: count)
        for k in 0..<count {
            var sum = 0.0
            for i in (k * window)..<((k + 1) * window) where i > 0 {
                let d = Double(x[i] - x[i - 1])
                sum += d * d
            }
            energy[k] = sum
        }
        let floor = (energy.max() ?? 0) * 0.02
        var result: [Int] = []
        var lastHit = -1_000
        for k in 0..<count {
            let previous = k > 0 ? energy[k - 1] : 0
            guard energy[k] > floor, energy[k] > 3 * previous, k - lastHit > 10 else { continue }
            result.append(k * window)
            lastHit = k
        }
        return result
    }

    /// Частота за перетинами нуля знизу вгору після чотирьох однополюсних НЧ-фільтрів (як в `AudioDSPTests`).
    private func zeroCrossingFrequency(_ slice: ArraySlice<Float>, cutoff: Double) -> Double {
        var x = Array(slice)
        let a = Float(1 - exp(-2 * Double.pi * cutoff / sampleRate))
        for _ in 0..<4 {
            var y: Float = 0
            for i in x.indices { y += a * (x[i] - y); x[i] = y }
        }
        let start = Int(sampleRate * 0.02)
        var crossings: [Double] = []
        var i = start + 1
        while i < x.count {
            let a = x[i - 1], b = x[i]
            if a < 0, b >= 0 { crossings.append(Double(i - 1) + Double(-a / (b - a))) }
            i += 1
        }
        guard crossings.count > 1, let first = crossings.first, let last = crossings.last else { return 0 }
        return Double(crossings.count - 1) * sampleRate / (last - first)
    }

    private func peak(_ x: [Float], _ range: Range<Int>) -> Float {
        x[range].reduce(0) { max($0, abs($1)) }
    }

    /// Два такти 4/4 з чвертями, восьмими, паузою й акордом на верхніх струнах.
    private var melody: Piece {
        piece([
            Measure([Event([Note(1, "0")], .quarter), Event([Note(2, "1")], .quarter),
                     Event([Note(3, "2")], .eighth), Event([Note(1, "3")], .eighth),
                     Event([Note(2, "0")], .quarter)]),
            Measure([Event([], .quarter), Event([Note(1, "0"), Note(2, "1")], .quarter),
                     Event([Note(3, "2")], .half)]),
        ])
    }

    private var twoBarsOfQuarters: Piece {
        let bar = Measure((0..<4).map { _ in Event([Note(1, "0")], .quarter) })
        return piece([bar, bar])
    }

    // MARK: - SC-8

    func testSC8_noteOnsetsAtTempo120() {
        let melody = melody
        let renderer = PlaybackRenderer(schedule: schedule(melody), gains: Gains(notes: 1, metronome: 0))
        let out = render(renderer, frames: 8 * 24_000)
        let expected = Timeline(piece: melody).events.filter { !$0.notes.isEmpty }.map { Int($0.startBeat * 0.5 * sampleRate) }
        XCTAssertEqual(expected, [0, 24_000, 48_000, 60_000, 72_000, 120_000, 144_000])
        let found = onsets(out)
        XCTAssertEqual(found.count, expected.count, "found \(found)")
        for (f, e) in zip(found, expected) {
            XCTAssertLessThanOrEqual(abs(f - e), 960, "onset \(f) vs expected \(e)")
        }
    }

    // MARK: - SC-12

    func testSC12_clicksOnEveryBeatAccentLouder() {
        let renderer = PlaybackRenderer(schedule: schedule(twoBarsOfQuarters), gains: Gains(notes: 0, metronome: 1),
                                        metronome: true)
        let out = render(renderer, frames: 8 * 24_000)
        let clickLength = Click(sampleRate: sampleRate).length
        for beat in 0..<8 {
            let start = beat * 24_000
            XCTAssertGreaterThan(peak(out, start..<(start + clickLength)), 0.2, "click on beat \(beat)")
            XCTAssertEqual(peak(out, (start + clickLength)..<(start + 24_000)), 0, "silence after beat \(beat)")
        }
        // Перша доля такту гучніша за другу, в обох тактах.
        for bar in 0..<2 {
            let one = peak(out, (bar * 96_000)..<(bar * 96_000 + clickLength))
            let two = peak(out, (bar * 96_000 + 24_000)..<(bar * 96_000 + 24_000 + clickLength))
            XCTAssertGreaterThan(one, two * 1.5, "bar \(bar)")
        }
    }

    func testSC12_countInDelaysNotesByOneBar() {
        let s = schedule(twoBarsOfQuarters, countIn: true)
        XCTAssertEqual(s.countInFrames, 96_000)

        // Лише ноти: перша атака рівно через такт 4/4 при ♩ = 120.
        let notesOnly = render(PlaybackRenderer(schedule: s, gains: Gains(notes: 1, metronome: 0)), frames: 120_000)
        let first = notesOnly.firstIndex { abs($0) > 1e-3 } ?? -1
        XCTAssertLessThanOrEqual(abs(first - 96_000), 960, "first note at \(first)")
        XCTAssertLessThanOrEqual(abs((onsets(notesOnly).first ?? -1) - 96_000), 960)

        // Відлік клацає на кожну долю першого такту навіть із вимкненим метрономом, сильна доля — перша.
        let clicks = render(PlaybackRenderer(schedule: s, gains: Gains(notes: 0, metronome: 1), metronome: false),
                            frames: 6 * 24_000)
        let clickLength = Click(sampleRate: sampleRate).length
        let peaks = (0..<4).map { peak(clicks, ($0 * 24_000)..<($0 * 24_000 + clickLength)) }
        XCTAssertTrue(peaks.allSatisfy { $0 > 0.2 }, "\(peaks)")
        XCTAssertGreaterThan(peaks[0], peaks[1] * 1.5)
        XCTAssertEqual(peak(clicks, 96_000..<(6 * 24_000)), 0, "metronome off after the count-in")
    }

    // MARK: - SC-13

    func testSC13_zeroNotesGainLeavesOnlyClicks() {
        let melody = melody
        let s = schedule(melody)
        let frames = 8 * 24_000
        let out = render(PlaybackRenderer(schedule: s, gains: Gains(notes: 0, metronome: 1), metronome: true), frames: frames)
        let clickLength = Click(sampleRate: sampleRate).length
        var inClick = [Bool](repeating: false, count: frames)
        for click in s.clicks { for i in click.frame..<min(frames, click.frame + clickLength) { inClick[i] = true } }
        var outside = 0.0
        for i in 0..<frames where !inClick[i] { outside += Double(out[i]) * Double(out[i]) }
        XCTAssertEqual(outside, 0)

        // Кожна гучність масштабує лише своє джерело: (ноти + метроном) = ноти + метроном.
        let both = render(PlaybackRenderer(schedule: s, gains: Gains(notes: 0.7, metronome: 0.3), metronome: true), frames: frames)
        let notes = render(PlaybackRenderer(schedule: s, gains: Gains(notes: 0.7, metronome: 0), metronome: true), frames: frames)
        let clicks = render(PlaybackRenderer(schedule: s, gains: Gains(notes: 0, metronome: 0.3), metronome: true), frames: frames)
        var maxError: Float = 0
        for i in 0..<frames { maxError = max(maxError, abs(both[i] - notes[i] - clicks[i])) }
        XCTAssertLessThan(maxError, 1e-5)
    }

    func testSC13_gainChangeAppliesLiveWithoutRebuild() {
        let s = schedule(twoBarsOfQuarters)
        let renderer = PlaybackRenderer(schedule: s, gains: Gains(notes: 1, metronome: 1), metronome: true)
        _ = render(renderer, frames: 24_000)
        renderer.gains = Gains(notes: 0, metronome: 0)
        let rest = render(renderer, frames: 24_000)
        XCTAssertEqual(peak(rest, 0..<rest.count), 0)
        XCTAssertEqual(renderer.gains, Gains(notes: 0, metronome: 0))
    }

    // MARK: - SC-17

    func testSC17_halfSpeedDoublesLengthKeepsPitch() {
        let openA = piece([Measure([Event([Note(5, "0")], .whole)]), Measure([Event([Note(5, "0")], .whole)])])
        let normal = schedule(openA, speed: 1)
        let half = schedule(openA, speed: 0.5)
        XCTAssertEqual(Double(half.lengthFrames), Double(normal.lengthFrames) * 2, accuracy: Double(normal.lengthFrames) * 2 * 0.01)

        for s in [normal, half] {
            let out = render(PlaybackRenderer(schedule: s, gains: Gains(notes: 1, metronome: 0)), frames: 48_000)
            let measured = zeroCrossingFrequency(out[4_096...], cutoff: 165)
            XCTAssertEqual(measured, 110, accuracy: 110 * 0.02, "speed \(s.framesPerBeat)")
        }
    }

    // MARK: - SC-27

    func testSC27_noNotesMeansUnavailable() {
        let reason = "Тут немає розпізнаних нот, тому грати нічого."
        XCTAssertEqual(Playback.unavailableReason(sheet: nil), reason)
        XCTAssertEqual(Playback.unavailableReason(sheet: Sheet(pieces: [])), reason)
        XCTAssertEqual(Playback.unavailableReason(sheet: Sheet(pieces: [piece([Measure([])])])), reason)
        XCTAssertNil(Playback.unavailableReason(sheet: Sheet(pieces: [melody])))
    }

    // MARK: - Темп, лічильник кадрів, цикл

    func testEffectiveTempoDefaultsTo80() {
        XCTAssertEqual(Playback.defaultTempo, 80)
        XCTAssertEqual(Playback.effectiveTempo(piece: piece(tempo: 0, [])), 80)
        XCTAssertEqual(Playback.effectiveTempo(piece: piece(tempo: 96, [])), 96)
    }

    func testFramesRenderedCountsEveryFrame() {
        let renderer = PlaybackRenderer(schedule: schedule(melody), gains: Gains())
        XCTAssertEqual(renderer.framesRendered, 0)
        _ = render(renderer, frames: 10_000, block: 333)
        XCTAssertEqual(renderer.framesRendered, 10_000)
        // Блок, більший за внутрішній буфер, ділиться на частини.
        _ = render(renderer, frames: 20_000, block: 20_000)
        XCTAssertEqual(renderer.framesRendered, 30_000)
    }

    func testOutputDoesNotDependOnBlockSize() {
        let s = schedule(melody, countIn: true)
        let a = render(PlaybackRenderer(schedule: s, gains: Gains(), metronome: true), frames: 150_000, block: 512)
        let b = render(PlaybackRenderer(schedule: s, gains: Gains(), metronome: true), frames: 150_000, block: 4_099)
        XCTAssertEqual(a, b)
    }

    func testLoopWrapsAndRestartsSchedule() {
        let s = schedule(twoBarsOfQuarters, countIn: true)
        let renderer = PlaybackRenderer(schedule: s, gains: Gains(notes: 0, metronome: 1), metronome: true, loop: true)
        let out = render(renderer, frames: s.countInFrames + 2 * s.lengthFrames)
        let clickLength = Click(sampleRate: sampleRate).length
        // Друге коло починається одразу після першого, з сильної долі, без відліку.
        for lap in 0..<2 {
            let start = s.countInFrames + lap * s.lengthFrames
            for beat in 0..<8 {
                XCTAssertGreaterThan(peak(out, (start + beat * 24_000)..<(start + beat * 24_000 + clickLength)), 0.2,
                                     "lap \(lap) beat \(beat)")
            }
            let one = peak(out, start..<(start + clickLength))
            let two = peak(out, (start + 24_000)..<(start + 24_000 + clickLength))
            XCTAssertGreaterThan(one, two * 1.5)
        }
        XCTAssertEqual(renderer.framesRendered, Int64(s.countInFrames + 2 * s.lengthFrames))
    }

    func testLoopRepeatsNotesWithoutReplayingCountIn() {
        let melody = melody
        let s = schedule(melody, countIn: true)
        let renderer = PlaybackRenderer(schedule: s, gains: Gains(notes: 1, metronome: 0), loop: true)
        let out = render(renderer, frames: s.countInFrames + 2 * s.lengthFrames)
        let lap = Timeline(piece: melody).events.filter { !$0.notes.isEmpty }.map { Int($0.startBeat * 0.5 * sampleRate) }
        let expected = (0..<2).flatMap { k in lap.map { s.countInFrames + k * s.lengthFrames + $0 } }
        let found = onsets(out)
        XCTAssertEqual(found.count, expected.count, "found \(found)")
        for (f, e) in zip(found, expected) {
            XCTAssertLessThanOrEqual(abs(f - e), 960, "onset \(f) vs expected \(e)")
        }
    }

    func testWithoutLoopNothingSoundsAfterTheEnd() {
        let s = schedule(twoBarsOfQuarters)
        let renderer = PlaybackRenderer(schedule: s, gains: Gains(notes: 0, metronome: 1), metronome: true)
        let out = render(renderer, frames: s.lengthFrames + 48_000)
        XCTAssertEqual(peak(out, s.lengthFrames..<out.count), 0)
        XCTAssertTrue(renderer.isFinished)
    }

    func testBeatSubtractsCountInAndLatency() {
        // 1.5 с після старту, відлік 0.5 с, затримка виходу 0.25 с → 0.75 с гри при ♩ = 120 · 1.0 = 1.5 долі.
        let beat = Playback.beat(startBeat: 2, framesRendered: 72_000, countInFrames: 24_000, latencyFrames: 12_000,
                                 sampleRate: sampleRate, tempo: 120, speed: 1)
        XCTAssertEqual(beat, 3.5, accuracy: 1e-9)
        // Під час відліку позиція стоїть на стартовій долі.
        XCTAssertEqual(Playback.beat(startBeat: 2, framesRendered: 10_000, countInFrames: 24_000, latencyFrames: 0,
                                     sampleRate: sampleRate, tempo: 120, speed: 0.5), 2)
        XCTAssertEqual(Playback.beat(startBeat: 0, framesRendered: 48_000, countInFrames: 0, latencyFrames: 0,
                                     sampleRate: sampleRate, tempo: 120, speed: 0.5), 1, accuracy: 1e-9)
    }
}
