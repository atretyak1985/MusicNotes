import XCTest
@testable import Core

final class PitchDetectorTests: XCTestCase {
    /// Тон із гармоніками `partials` (амплітуди від основного тону) і білим шумом.
    private func tone(_ frequency: Double, partials: [Double] = [1, 0.6, 0.4, 0.25, 0.15], noise: Double = 0, level: Double = 0.1,
                      rate: Double = 48_000, seconds: Double = 0.12) -> [Float] {
        var seed: UInt64 = 7
        return (0..<Int(rate * seconds)).map { i in
            let t = Double(i) / rate
            var value = 0.0
            for (k, amplitude) in partials.enumerated() { value += amplitude * sin(2 * .pi * frequency * Double(k + 1) * t + Double(k)) }
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Float(level * (value + noise * (Double(seed >> 33) / Double(1 << 30) - 1)))
        }
    }

    private func cents(_ measured: Double?, _ expected: Double) throws -> Double { 1_200 * log2(try XCTUnwrap(measured) / expected) }

    private let strings = (1...6).map { Tuning().frequency(string: $0) }

    func testOpenStringsAndEveryNoteBetweenThem() throws {
        for (string, known) in zip(1...6, [329.63, 246.94, 196.00, 146.83, 110.00, 82.41]) {
            XCTAssertEqual(Tuning().frequency(string: string), known, accuracy: 0.01)
        }
        for rate in [16_000.0, 44_100, 48_000] {
            let detector = PitchDetector(sampleRate: rate)
            for midi in 40...64 {
                let f = 440 * pow(2, Double(midi - 69) / 12)
                XCTAssertEqual(try cents(detector.frequency(of: tone(f, rate: rate)), f), 0, accuracy: 1, "\(midi) при \(rate)")
            }
        }
    }

    func testDetunedStringsShowTheRightCents() throws {
        let detector = PitchDetector(sampleRate: 48_000)
        for string in 1...6 {
            for off in [-45.0, -12, -3, 4, 30] {
                let f = Tuning().frequency(string: string) * pow(2, off / 1_200)
                let reading = try XCTUnwrap(detector.frequency(of: tone(f)).flatMap(Tuning().reading))
                XCTAssertEqual(reading.string, string)
                XCTAssertEqual(reading.cents, off, accuracy: 1)
                XCTAssertEqual(reading.inTune, abs(off) <= 5)
            }
        }
    }

    /// Мікрофон телефону майже не чує 82 Гц: другий і третій обертони значно гучніші.
    func testWeakOrMissingFundamentalKeepsTheOctave() throws {
        let detector = PitchDetector(sampleRate: 48_000)
        for f in strings {
            for partials in [[0.05, 1, 0.7, 0.5, 0.3], [0, 1, 0.8, 0.4], [0.1, 1, 0.3, 0.2]] {
                XCTAssertEqual(try cents(detector.frequency(of: tone(f, partials: partials)), f), 0, accuracy: 1.5, "\(f) \(partials)")
            }
        }
    }

    func testNoiseIsToleratedButNotMistakenForANote() throws {
        let detector = PitchDetector(sampleRate: 48_000)
        for f in strings { XCTAssertEqual(try cents(detector.frequency(of: tone(f, noise: 0.4)), f), 0, accuracy: 3) }
        XCTAssertNil(detector.frequency(of: tone(110, partials: [], noise: 1)))
        XCTAssertNil(detector.frequency(of: tone(110, level: 0.0002)), "надто тихо")
        XCTAssertNil(detector.frequency(of: [Float](repeating: 0.5, count: 9_600)), "постійна напруга")
        XCTAssertNil(detector.frequency(of: tone(110, seconds: 0.05)), "замало семплів")
        XCTAssertNil(detector.frequency(of: [Float](repeating: .nan, count: 9_600)))
    }

    func testReferencePitchMovesEveryString() throws {
        XCTAssertEqual(Tuning(a4: 430).frequency(string: 5), 107.5, accuracy: 0.001)
        XCTAssertEqual(Tuning(a4: 450).frequency(string: 5), 112.5, accuracy: 0.001)
        XCTAssertEqual(Tuning(a4: 300).a4, 430)
        XCTAssertEqual(Tuning(a4: 900).a4, 450)
        let reading = try XCTUnwrap(Tuning(a4: 450).reading(110))
        XCTAssertEqual(reading.string, 5)
        XCTAssertEqual(reading.cents, -38.9, accuracy: 0.1)
        XCTAssertNil(Tuning().reading(0))
    }

    func testSmootherIgnoresOneBadReadingAndHoldsAfterSilence() {
        var smoother = PitchSmoother()
        smoother.add(110)
        smoother.add(110)
        XCTAssertNil(smoother.frequency)
        smoother.add(110.2)
        XCTAssertEqual(smoother.frequency, 110)
        smoother.add(220)
        XCTAssertEqual(smoother.frequency ?? 0, 110, accuracy: 0.3)
        for _ in 0..<14 { smoother.add(nil) }
        XCTAssertNotNil(smoother.frequency)
        smoother.add(nil)
        XCTAssertNil(smoother.frequency)
        // Після паузи нова нота не усереднюється з попередньою.
        for _ in 0..<3 { smoother.add(196) }
        XCTAssertEqual(smoother.frequency, 196)
    }
}
