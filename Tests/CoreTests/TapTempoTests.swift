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

    func testSC24_tapsEvery500msFrom2sGive120bpmAndOffset2s() throws {
        let taps: [TimeInterval] = (0..<8).map { 2.0 + Double($0) * 0.5 }
        let result = try XCTUnwrap(TapAlignment.align(taps: taps))
        XCTAssertTrue((119.5...120.5).contains(result.bpm), "bpm = \(result.bpm)")
        XCTAssertTrue((1.98...2.02).contains(result.offsetSeconds), "offset = \(result.offsetSeconds)")
    }

    func testSC24_jitteredFirstTapIsPulledToGrid() throws {
        // Перший тап запізнився на 15 мс; сітка решти тапів тягне початок такту 1 назад до ~2.0 с.
        let taps: [TimeInterval] = [2.015, 2.5, 3.0, 3.5, 4.0, 4.5]
        let result = try XCTUnwrap(TapAlignment.align(taps: taps))
        XCTAssertEqual(result.bpm, 120, accuracy: 0.5)
        XCTAssertTrue((1.98...2.02).contains(result.offsetSeconds), "offset = \(result.offsetSeconds)")
    }

    func testSC24_alignNeedsFourTaps() {
        XCTAssertNil(TapAlignment.align(taps: [2, 2.5, 3]))
    }
}
