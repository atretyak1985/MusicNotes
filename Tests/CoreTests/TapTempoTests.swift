import XCTest
@testable import Core

final class TapTempoTests: XCTestCase {
    func testSC15_fourTapsAt750msGive80bpm() throws {
        let bpm = try XCTUnwrap(TapTempo.bpm(taps: [0, 0.75, 1.5, 2.25]))
        XCTAssertTrue((79...81).contains(bpm), "bpm = \(bpm)")
    }

    func testSC15_outlierTapIsIgnored() throws {
        // Інтервал 1.25 с (пропущений тап) відхиляється від медіани 0.75 с більш ніж на 25 %.
        let taps: [TimeInterval] = [0, 0.75, 1.5, 2.25, 3.5, 4.25]
        let bpm = try XCTUnwrap(TapTempo.bpm(taps: taps))
        XCTAssertEqual(bpm, 80, accuracy: 0.01)
    }

    func testSC15_fewerThanFourTapsGiveNil() {
        XCTAssertNil(TapTempo.bpm(taps: []))
        XCTAssertNil(TapTempo.bpm(taps: [0, 0.75, 1.5]))
    }

    func testSC15_jitteredTapsStayWithinTolerance() throws {
        let taps: [TimeInterval] = [0, 0.74, 1.51, 2.25, 3.0, 3.76]
        let bpm = try XCTUnwrap(TapTempo.bpm(taps: taps))
        XCTAssertTrue((79...81).contains(bpm), "bpm = \(bpm)")
    }

    func testSC24_tapsFromTheMiddleOfTheTrackGiveItsTempo() throws {
        // Тапи в записі починаються будь-де: для темпу важать лише інтервали.
        let bpm = try XCTUnwrap(TapTempo.bpm(taps: (0..<8).map { 32.015 + Double($0) * 0.5 }))
        XCTAssertEqual(bpm, 120, accuracy: 0.5)
    }
}
