import XCTest
@testable import Core

final class ScreenAwakeTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 0)
    private func after(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    private var opened: ScreenAwake {
        var state = ScreenAwake()
        state.setActive(true, at: start)
        state.setPageOpen(true, at: start)
        return state
    }

    func testContentsWithoutPageLetsScreenSleep() {
        var state = ScreenAwake()
        state.setActive(true, at: start)
        XCTAssertFalse(state.keepsAwake(at: start))
        XCTAssertNil(state.deadline(at: start))
    }

    func testOpenPageKeepsScreenAwakeWithoutPlayback() {
        XCTAssertTrue(opened.keepsAwake(at: after(29)))
        XCTAssertEqual(opened.deadline(at: after(1)), after(30))
    }

    func testClosingPageReleasesScreen() {
        var state = opened
        state.setPageOpen(false, at: after(1))
        XCTAssertFalse(state.keepsAwake(at: after(1)))
    }

    func testInactiveAppReleasesScreenEvenWhilePlaying() {
        var state = opened
        state.setPlaying(true, at: after(1))
        state.setActive(false, at: after(2))
        XCTAssertFalse(state.keepsAwake(at: after(2)))
        state.setActive(true, at: after(60))
        XCTAssertTrue(state.keepsAwake(at: after(60)))
    }

    func testForgottenPageIsReleasedAndTouchTurnsItOnAgain() {
        var state = opened
        XCTAssertFalse(state.keepsAwake(at: after(30)))
        XCTAssertNil(state.deadline(at: after(30)))
        state.touch(at: after(45))
        XCTAssertTrue(state.keepsAwake(at: after(74)))
        XCTAssertFalse(state.keepsAwake(at: after(75)))
    }

    func testPlaybackHasNoLimitAndPauseStartsTheCount() {
        var state = opened
        state.setPlaying(true, at: after(40))
        XCTAssertTrue(state.keepsAwake(at: after(300)))
        XCTAssertNil(state.deadline(at: after(300)))
        state.setPlaying(false, at: after(300))
        XCTAssertTrue(state.keepsAwake(at: after(329)))
        XCTAssertFalse(state.keepsAwake(at: after(330)))
    }

    func testRepeatedSameValueDoesNotProlong() {
        var state = opened
        state.setPageOpen(true, at: after(20))
        state.setActive(true, at: after(20))
        state.setPlaying(false, at: after(20))
        XCTAssertFalse(state.keepsAwake(at: after(30)))
    }
}
