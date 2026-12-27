import XCTest
@testable import Core

final class StarterTracksTests: XCTestCase {
    private let tracks = [StarterTrack(title: "А", file: "a.mp3", bpm: 75, offsetSeconds: 4)]
    private func page(_ title: String) -> Page { Page(title: title, hasClean: true, piece: Piece(title: title, tempo: 70, systems: [])) }

    func testTracksAreAddedOnceAndStayDeleted() throws {
        var book = Notebook(pages: [page("А"), page("Б")], seeded: true)
        let added = book.applyStarterTracks(tracks)
        XCTAssertEqual(added.map(\.file), ["a.mp3"])
        let track = try XCTUnwrap(book.pages[0].activeBacktrack)
        XCTAssertEqual([track.bpm, track.offsetSeconds], [75, 4])
        XCTAssertEqual(track.fileExtension, "mp3")
        XCTAssertTrue(book.pages[1].backtracks.isEmpty)

        book.pages[0].removeBacktrack(track.id)
        var reopened = try JSONDecoder().decode(Notebook.self, from: book.encoded())
        XCTAssertTrue(reopened.applyStarterTracks(tracks).isEmpty)
        XCTAssertTrue(reopened.pages[0].backtracks.isEmpty)
    }

    func testOwnTrackIsKeptAndMissingListDoesNotCountAsAdded() {
        var mine = page("А")
        mine.addBacktrack(Backtrack(name: "Мій", fileExtension: "wav", bpm: 70))
        var book = Notebook(pages: [mine], seeded: true)
        XCTAssertTrue(book.applyStarterTracks([]).isEmpty)
        XCTAssertFalse(book.starterTracksAdded)
        XCTAssertTrue(book.applyStarterTracks(tracks).isEmpty)
        XCTAssertEqual(book.pages, [mine])
    }

    func testSameStarterTrackFromAnotherPhoneIsNotADuplicate() {
        var first = Notebook(pages: [page("А")], seeded: true), second = Notebook(pages: [page("А")], seeded: true)
        _ = first.applyStarterTracks(tracks)
        _ = second.applyStarterTracks(tracks)
        XCTAssertTrue(first.merge(second).pages.isEmpty)
    }

    func testSingleStarterTrackIsShownAsGuitar() {
        let starter = Backtrack(name: "Без гітари", fileExtension: "mp3", bpm: 100), own = Backtrack(name: "Клік", fileExtension: "mp3", bpm: 100)
        var page = Page(title: "Тест", backtracks: [starter])
        XCTAssertEqual(page.label(of: starter), "Гітара")
        XCTAssertEqual(page.backtracks[0].name, "Без гітари", "збережена назва не змінюється")
        page.backtracks.append(own)
        XCTAssertEqual(page.backtracks.map(page.label), ["Без гітари", "Клік"])
        page.backtracks.removeFirst()
        XCTAssertEqual(page.label(of: own), "Клік")
    }
}
