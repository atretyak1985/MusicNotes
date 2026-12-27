import XCTest
@testable import Core

final class MarksTests: XCTestCase {
    private func date(_ seconds: Double) -> Date { Date(timeIntervalSinceReferenceDate: seconds) }

    private func page(_ title: String, _ marks: PageMark..., opened: Double? = nil) -> Page {
        var page = Page(title: title, createdAt: date(0), hasClean: true)
        for mark in marks { page.set(mark, true, at: date(1)) }
        page.openedAt = opened.map(date)
        return page
    }

    private func titles(_ book: Notebook, _ mark: PageMark) -> [String] { book.shelf(mark).map(\.page.title) }

    func testNotebookFromEarlierVersionsLoadsUnchanged() throws {
        let id = UUID()
        let old = Data(#"{"pages":[{"createdAt":5,"hasClean":true,"id":"\#(id.uuidString)","note":"н","tags":["т"],"title":"Стара"}],"seeded":true,"version":2}"#.utf8)
        let book = try JSONDecoder().decode(Notebook.self, from: old)
        XCTAssertEqual(book.pages, [Page(id: id, title: "Стара", createdAt: date(5), tags: ["т"], note: "н", hasClean: true)])
        XCTAssertTrue(PageMark.allCases.allSatisfy { book.shelf($0).isEmpty })
    }

    func testUnmarkedNotebookHasNoNewKeys() throws {
        let json = String(decoding: try Notebook(pages: [page("А")]).encoded(), as: UTF8.self)
        for key in ["learningSince", "favoriteSince", "openedAt"] { XCTAssertFalse(json.contains(key), key) }
    }

    func testMarksAreIndependentAndCanBeRemoved() {
        var item = page("А", .learning, .favorite)
        item.set(.learning, false)
        XCTAssertFalse(item.has(.learning))
        XCTAssertTrue(item.has(.favorite))
    }

    func testShelvesAreOrderedByLastOpeningAndKeepNumbers() {
        let book = Notebook(pages: [page("А", .learning), page("Б", .learning, opened: 10), page("В"),
                                    page("Г", .learning, opened: 20), page("Д", .learning), page("Е", .favorite, opened: 5)])
        XCTAssertEqual(titles(book, .learning), ["Г", "Б", "А", "Д"])
        XCTAssertEqual(book.shelf(.learning).map(\.number), [4, 2, 1, 5])
        XCTAssertEqual(titles(book, .favorite), ["Е"])
        XCTAssertEqual(book.pages.map(\.title), ["А", "Б", "В", "Г", "Д", "Е"])
    }

    func testPageWithBothMarksIsOnlyInLearning() {
        let book = Notebook(pages: [page("А", .learning, .favorite), page("Б", .favorite)])
        XCTAssertEqual(titles(book, .learning), ["А"])
        XCTAssertEqual(titles(book, .favorite), ["Б"])
    }

    func testDeletedPageLeavesShelves() {
        var book = Notebook(pages: [page("А", .learning), page("Б", .favorite)])
        for item in book.pages { book.removePage(item.id) }
        XCTAssertTrue(PageMark.allCases.allSatisfy { book.shelf($0).isEmpty })
    }

    func testMarksSurviveExportAndImport() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("MarksTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let book = Notebook(pages: [page("А", .learning, .favorite, opened: 7), page("Б", .favorite)], seeded: true)
        let archive = folder.appendingPathComponent("a.tabnotebook")
        try NotebookTransfer.export(book, from: NotebookFiles(folder: folder), to: archive)
        let opened = try NotebookTransfer.open(archive)
        defer { try? FileManager.default.removeItem(at: opened.files.folder) }
        XCTAssertEqual(opened.notebook, book)
    }

    /// Та сама п'єса на двох пристроях з різними позначками — не нова сторінка, а її позначки додаються.
    func testImportDoesNotDuplicateMarkedPageAndAdoptsItsMarks() {
        var book = Notebook(pages: [page("А", .favorite, opened: 3)])
        let added = book.merge(Notebook(pages: [page("А", .learning, opened: 9)]))
        XCTAssertTrue(added.pages.isEmpty)
        XCTAssertEqual(book.pages.count, 1)
        XCTAssertTrue(book.pages[0].has(.learning) && book.pages[0].has(.favorite))
        XCTAssertEqual(book.pages[0].openedAt, date(3))
    }

    func testMergingPiecesKeepsBothMarks() {
        let merged = page("А", .learning).merged(with: page("Б", .favorite))
        XCTAssertTrue(PageMark.allCases.allSatisfy(merged.has))
    }
}
