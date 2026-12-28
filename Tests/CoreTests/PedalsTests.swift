import XCTest
@testable import Core

final class PedalsTests: XCTestCase {
    func testUsualPedalKeysWorkWithoutSetup() {
        let setup = PedalSetup()
        for key in [80, 82, 75] { XCTAssertEqual(setup.action(forKey: key), .loopStart) }
        for key in [79, 81, 78, 40] { XCTAssertEqual(setup.action(forKey: key), .playPause) }
        XCTAssertNil(setup.action(forKey: PedalSetup.space), "пробіл обслуговує кнопка «Грати»")
        XCTAssertNil(setup.action(forKey: 4))
    }

    func testLearnedKeyBelongsToOnePedal() {
        var setup = PedalSetup()
        setup.left.action = .nextScreen
        XCTAssertTrue(setup.learn(79, for: .left))
        XCTAssertEqual(setup.action(forKey: 79), .nextScreen)
        XCTAssertEqual(setup.right.keys, [81, 78, 40])
        XCTAssertNil(setup.action(forKey: 80), "стара клавіша лівої педалі більше не діє")
        XCTAssertTrue(setup.learn(PedalSetup.space, for: .right))
        XCTAssertEqual(setup.action(forKey: PedalSetup.space), .playPause)
        XCTAssertEqual(setup.keyNames(.left), "→")
        XCTAssertEqual(setup.keyNames(.right), "пробіл")
        for key in [41, 57, 224, 231, 0] { XCTAssertFalse(setup.learn(key, for: .left)) }
        XCTAssertEqual(setup.left.keys, [79])
        XCTAssertTrue(setup.learn(79, for: .right))
        XCTAssertEqual(setup.keyNames(.left), "не задано")
    }

    func testSetupSurvivesStorageAndGarbage() {
        var setup = PedalSetup()
        setup.right.action = .toggleLoop
        setup.learn(5, for: .left)
        XCTAssertEqual(PedalSetup(stored: setup.stored), setup)
        XCTAssertEqual(PedalSetup(stored: ""), PedalSetup())
        XCTAssertEqual(PedalSetup(stored: "{\"left\":1}"), PedalSetup())
        XCTAssertEqual(PedalSetup.name(ofKey: 5), "B")
        XCTAssertEqual(PedalSetup.name(ofKey: 39), "0")
        XCTAssertEqual(PedalSetup.name(ofKey: 200), "клавіша 200")
    }

    func testPagingStartsWithTheRowThatDidNotFit() {
        let rows: [ClosedRange<CGFloat>] = (0..<6).map { CGFloat($0) * 100 + 50...CGFloat($0) * 100 + 130 }
        func next(_ top: CGFloat, _ forward: Bool) -> CGFloat? { ScreenPaging.top(rows: rows, top: top, height: 300, content: 700, forward: forward) }
        // Видно 0…300: рядок 250…330 обрізано, тож він стає першим.
        XCTAssertEqual(next(0, true), 250)
        XCTAssertEqual(next(250, true), 400)
        XCTAssertNil(next(400, true))
        XCTAssertEqual(next(400, false), 150)
        XCTAssertEqual(next(150, false), 0)
        XCTAssertNil(next(0, false))
        // Рядок, вищий за екран, не зациклює гортання.
        XCTAssertEqual(ScreenPaging.top(rows: [0...1_000], top: 0, height: 300, content: 1_000, forward: true), 300)
        XCTAssertEqual(ScreenPaging.top(rows: [], top: 0, height: 300, content: 1_000, forward: true), 270)
        XCTAssertEqual(ScreenPaging.top(rows: [], top: 270, height: 300, content: 1_000, forward: false), 0)
        XCTAssertNil(ScreenPaging.top(rows: [], top: 0, height: 300, content: 200, forward: true))
    }
}
