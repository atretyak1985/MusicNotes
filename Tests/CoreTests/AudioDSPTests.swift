import XCTest
@testable import Core

final class AudioDSPTests: XCTestCase {
    private let sampleRate = 48_000.0

    // MARK: - Helpers

    private func render(_ synth: PluckSynth, frames: Int, block: Int = 512) -> [Float] {
        var out = [Float](repeating: 0, count: frames)
        out.withUnsafeMutableBufferPointer { buf in
            var start = 0
            while start < frames {
                let n = min(block, frames - start)
                synth.render(into: buf.baseAddress! + start, frames: n)
                start += n
            }
        }
        return out
    }

    /// Частота за перетинами нуля знизу вгору (з лінійною інтерполяцією).
    /// Сигнал спершу проходить чотири однополюсні НЧ-фільтри із зрізом `cutoff`,
    /// щоб гармоніки щипка не додавали зайвих перетинів.
    private func zeroCrossingFrequency(_ slice: ArraySlice<Float>, cutoff: Double) -> Double {
        var x = Array(slice)
        let a = Float(1 - exp(-2 * Double.pi * cutoff / sampleRate))
        for _ in 0..<4 {
            var y: Float = 0
            for i in x.indices { y += a * (x[i] - y); x[i] = y }
        }
        // Пропускаємо перехідний процес фільтрів.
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

    private func rms(_ x: ArraySlice<Float>) -> Double {
        let sum = x.reduce(0.0) { $0 + Double($1) * Double($1) }
        return (sum / Double(max(x.count, 1))).squareRoot()
    }

    // MARK: - Fretboard

    func testFretboardOpenStringsAndFrets() {
        XCTAssertEqual(Fretboard.openMIDI, [64, 59, 55, 50, 45, 40])
        XCTAssertEqual(Fretboard.pitch(string: 1, fret: "0"), .note(midi: 64, velocity: 1))
        XCTAssertEqual(Fretboard.pitch(string: 6, fret: "0"), .note(midi: 40, velocity: 1))
        XCTAssertEqual(Fretboard.pitch(string: 6, fret: "5"), .note(midi: 45, velocity: 1))
        XCTAssertEqual(Fretboard.pitch(string: 5, fret: "5"), .note(midi: 50, velocity: 1))
        XCTAssertEqual(Fretboard.pitch(string: 1, fret: "24"), .note(midi: 88, velocity: 1))
        XCTAssertNil(Fretboard.pitch(string: 0, fret: "3"))
        XCTAssertNil(Fretboard.pitch(string: 7, fret: "3"))
        XCTAssertEqual(Fretboard.frequency(midi: 69), 440, accuracy: 1e-9)
        XCTAssertEqual(Fretboard.frequency(midi: 45), 110, accuracy: 1e-9)
        XCTAssertEqual(Fretboard.frequency(midi: 40), 82.4069, accuracy: 1e-3)
    }

    func testFretParsing() {
        XCTAssertEqual(Fretboard.pitch(string: 6, fret: "(5)"), .note(midi: 45, velocity: 0.5))
        XCTAssertEqual(Fretboard.pitch(string: 3, fret: "x"), .muted)
        XCTAssertEqual(Fretboard.pitch(string: 3, fret: "X"), .muted)
        XCTAssertEqual(Fretboard.pitch(string: 1, fret: "12h"), .note(midi: 76, velocity: 1))
        XCTAssertNil(Fretboard.pitch(string: 1, fret: "?"))
        XCTAssertNil(Fretboard.pitch(string: 1, fret: ""))
        XCTAssertNil(Fretboard.pitch(string: 1, fret: "25"))
        XCTAssertNil(Fretboard.pitch(string: 1, fret: "h12"))
    }

    // MARK: - PluckSynth

    func testVoiceBuffersCoverLowE() {
        let synth = PluckSynth(sampleRate: sampleRate)
        XCTAssertGreaterThanOrEqual(synth.voiceCapacity, 583)
    }

    func testPluckPitch() {
        let synth = PluckSynth(sampleRate: sampleRate)
        let f = Fretboard.frequency(midi: Fretboard.openMIDI[4])
        synth.pluck(string: 5, frequency: f, velocity: 1)
        let out = render(synth, frames: 4096 + 24_000)
        let measured = zeroCrossingFrequency(out[4096...], cutoff: 165)
        XCTAssertEqual(measured, 110, accuracy: 110 * 0.02, "measured \(measured) Hz")
    }

    func testPluckPitchLowE() {
        let synth = PluckSynth(sampleRate: sampleRate)
        synth.pluck(string: 6, frequency: Fretboard.frequency(midi: 40), velocity: 1)
        let out = render(synth, frames: 4096 + 24_000)
        let measured = zeroCrossingFrequency(out[4096...], cutoff: 124)
        XCTAssertEqual(measured, 82.4069, accuracy: 82.4069 * 0.02, "measured \(measured) Hz")
    }

    func testPluckDecays() {
        let synth = PluckSynth(sampleRate: sampleRate)
        synth.pluck(string: 5, frequency: 110, velocity: 1)
        let total = Int(sampleRate * 2)
        let window = Int(sampleRate * 0.1)
        let out = render(synth, frames: total)
        let head = rms(out[0..<window])
        let tail = rms(out[(total - window)..<total])
        XCTAssertGreaterThan(head, 0)
        XCTAssertLessThan(tail, head * 0.25, "head \(head) tail \(tail)")
    }

    func testSeededNoiseIsDeterministic() {
        let a = PluckSynth(sampleRate: sampleRate, seed: 42)
        let b = PluckSynth(sampleRate: sampleRate, seed: 42)
        a.pluck(string: 2, frequency: 246.94, velocity: 0.8)
        b.pluck(string: 2, frequency: 246.94, velocity: 0.8)
        XCTAssertEqual(render(a, frames: 2048), render(b, frames: 2048))
    }

    func testNewNoteOnSameStringReplacesVoice() {
        let synth = PluckSynth(sampleRate: sampleRate)
        synth.pluck(string: 5, frequency: 110, velocity: 1)
        _ = render(synth, frames: 4800)
        synth.pluck(string: 5, frequency: 220, velocity: 1)
        XCTAssertEqual(synth.activeVoiceCount, 1)
        XCTAssertEqual(synth.voiceFrequency(string: 5) ?? 0, 220, accuracy: 1e-9)
        let out = render(synth, frames: 4096 + 24_000)
        let measured = zeroCrossingFrequency(out[4096...], cutoff: 330)
        XCTAssertEqual(measured, 220, accuracy: 220 * 0.02, "measured \(measured) Hz")
    }

    func testDifferentStringsSoundTogether() {
        let synth = PluckSynth(sampleRate: sampleRate)
        synth.pluck(string: 5, frequency: 110, velocity: 1)
        synth.pluck(string: 1, frequency: 329.63, velocity: 1)
        XCTAssertEqual(synth.activeVoiceCount, 2)
    }

    func testMuteSilencesWithinTenMilliseconds() {
        let synth = PluckSynth(sampleRate: sampleRate)
        synth.pluck(string: 4, frequency: 146.83, velocity: 1)
        _ = render(synth, frames: 2400)
        synth.mute(string: 4)
        let fade = render(synth, frames: Int(sampleRate * 0.01))
        // Плавне згасання: без стрибка на першому семплі після mute.
        XCTAssertLessThan(abs(fade[0]), 1.0)
        let after = render(synth, frames: 2048)
        XCTAssertEqual(rms(after[...]), 0, accuracy: 1e-9)
        XCTAssertEqual(synth.activeVoiceCount, 0)
    }

    func testMutedNoteIsShortNoiseBurst() {
        let synth = PluckSynth(sampleRate: sampleRate)
        synth.mutedPluck(string: 3, velocity: 1)
        let burst = Int(sampleRate * 0.02)
        let out = render(synth, frames: burst + 2048)
        XCTAssertGreaterThan(rms(out[0..<burst]), 0)
        XCTAssertEqual(rms(out[burst...]), 0, accuracy: 1e-9)
    }

    func testRenderAddsIntoBuffer() {
        let synth = PluckSynth(sampleRate: sampleRate)
        var buf = [Float](repeating: 0.25, count: 64)
        buf.withUnsafeMutableBufferPointer { synth.render(into: $0.baseAddress!, frames: 64) }
        XCTAssertEqual(buf, [Float](repeating: 0.25, count: 64))
    }

    // MARK: - Click

    func testClickAccentLouder() {
        let click = Click(sampleRate: sampleRate)
        var accent = [Float](repeating: 0, count: click.length)
        var normal = [Float](repeating: 0, count: click.length)
        accent.withUnsafeMutableBufferPointer { click.render(accent: true, into: $0.baseAddress!, frames: $0.count, offset: 0) }
        normal.withUnsafeMutableBufferPointer { click.render(accent: false, into: $0.baseAddress!, frames: $0.count, offset: 0) }
        let peakA = accent.map(abs).max() ?? 0
        let peakN = normal.map(abs).max() ?? 0
        XCTAssertGreaterThan(peakN, 0)
        let db = 20 * log10(Double(peakA / peakN))
        XCTAssertEqual(db, 6, accuracy: 0.5)
        XCTAssertEqual(click.length, Int(sampleRate * 0.015))
    }

    func testClickSpansBlocks() {
        let click = Click(sampleRate: sampleRate)
        var whole = [Float](repeating: 0, count: click.length)
        whole.withUnsafeMutableBufferPointer { click.render(accent: true, into: $0.baseAddress!, frames: $0.count, offset: 0) }
        // Клацання починається на кадрі 100 першого блоку й продовжується в другому.
        let block = 512
        var split = [Float](repeating: 0, count: block * 2)
        split.withUnsafeMutableBufferPointer { buf in
            click.render(accent: true, into: buf.baseAddress!, frames: block, offset: -100)
            click.render(accent: true, into: buf.baseAddress! + block, frames: block, offset: block - 100)
        }
        XCTAssertEqual(Array(split[0..<100]), [Float](repeating: 0, count: 100))
        XCTAssertEqual(Array(split[100..<(100 + click.length)]), whole)
        XCTAssertEqual(Array(split[(100 + click.length)...]), [Float](repeating: 0, count: block * 2 - 100 - click.length))
    }
}
