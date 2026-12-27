import XCTest
@testable import Core

/// Коло циклу поверх файлу треку. Цикл усередині треку раніше аварійно закривав застосунок.
final class TrackSegmentsTests: XCTestCase {
    private func split(_ range: Range<Int64>, length: Int64 = 1000, maxSilence: Int64 = 480_000) -> [TrackSegment] {
        TrackSegment.split(range, fileLength: length, maxSilence: maxSilence)
    }

    private func sound(_ range: Range<Int64>) -> TrackSegment { TrackSegment(range, isSilence: false) }
    private func silence(_ range: Range<Int64>) -> TrackSegment { TrackSegment(range, isSilence: true) }

    func testLapInsideFile() {
        XCTAssertEqual(split(200..<400), [sound(200..<400)])
        XCTAssertEqual(split(0..<1000), [sound(0..<1000)])
    }

    func testLapCrossesStart() {
        XCTAssertEqual(split(-100..<300), [silence(-100..<0), sound(0..<300)])
    }

    func testLapCrossesEnd() {
        XCTAssertEqual(split(900..<1200), [sound(900..<1000), silence(1000..<1200)])
    }

    func testLapLongerThanFile() {
        XCTAssertEqual(split(-50..<1050), [silence(-50..<0), sound(0..<1000), silence(1000..<1050)])
    }

    func testLapBeforeFile() {
        XCTAssertEqual(split(-300 ..< -100), [silence(-300 ..< -100)])
        XCTAssertEqual(split(-300..<0), [silence(-300..<0)])
    }

    func testLapAfterFile() {
        XCTAssertEqual(split(1200..<1500), [silence(1200..<1500)])
        XCTAssertEqual(split(1000..<1500), [silence(1000..<1500)])
    }

    func testEmptyLapAndEmptyFile() {
        XCTAssertEqual(split(300..<300), [])
        XCTAssertEqual(split(-100..<200, length: 0), [silence(-100..<0), silence(0..<200)])
    }

    func testLongSilenceIsChunked() {
        XCTAssertEqual(split(900..<1250, maxSilence: 100),
                       [sound(900..<1000), silence(1000..<1100), silence(1100..<1200), silence(1200..<1250)])
    }

    /// Хоч би де лежало коло, шматки йдуть поспіль і разом дають рівно його.
    func testPiecesAlwaysCoverLap() {
        for lower in stride(from: Int64(-30), through: 30, by: 1) {
            for upper in lower...31 {
                let pieces = split(lower..<upper, length: 10, maxSilence: 7)
                XCTAssertEqual(pieces.flatMap { Array($0.frames) }, Array(lower..<upper))
                XCTAssertTrue(pieces.allSatisfy { piece in piece.frames.allSatisfy { (0..<10).contains($0) != piece.isSilence } })
            }
        }
    }

    func testFrameSurvivesBadSeconds() {
        XCTAssertEqual(TrackSegment.frame(seconds: 1.5, sampleRate: 48_000), 72_000)
        XCTAssertEqual(TrackSegment.frame(seconds: .infinity, sampleRate: 48_000), 0)
        XCTAssertEqual(TrackSegment.frame(seconds: .nan, sampleRate: 48_000), 0)
        XCTAssertEqual(TrackSegment.frame(seconds: 1e300, sampleRate: 48_000), 4_147_200_000)
        XCTAssertEqual(TrackSegment.frame(seconds: -1e300, sampleRate: 48_000), -4_147_200_000)
    }

    func testStretchLagMatchesMeasuredDelay() {
        // Швидкість → виміряна затримка виходу, с (48 кГц, `latency` на швидкості 1 — 4096 кадрів).
        let measured = [0.5: 0.1914, 0.75: 0.1185, 0.9: 0.0953, 1: 0.0853, 1.25: 0.0653, 1.5: 0.0491]
        for (rate, delay) in measured {
            XCTAssertEqual(TrackSegment.stretchLag(unity: 4_096 / 48_000, rate: rate) / rate, delay, accuracy: 0.003, "швидкість \(rate)")
        }
        XCTAssertEqual(TrackSegment.stretchLag(unity: 0.085, rate: 32), 0)
        XCTAssertEqual(TrackSegment.stretchLag(unity: .nan, rate: 1), 0)
        // Запас тиші перед вступом більший за найбільшу затримку, тож перше клацання запису не губиться.
        XCTAssertLessThan(TrackSegment.stretchLag(unity: 4_096 / 44_100, rate: Backtrack.rateRange.lowerBound), Backtrack.introSilence)
    }
}
