import XCTest
@testable import Core

final class NotebookTransferTests: XCTestCase {
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("NotebookTransferTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func sample(in files: NotebookFiles) throws -> Notebook {
        let scan = Scan(importID: UUID(), importIndex: 0, createdAt: Date(timeIntervalSinceReferenceDate: 1))
        let track = Backtrack(name: "Клік", fileExtension: "m4a", offsetSeconds: 0, bpm: 120)
        let page = Page(title: "Блюз", createdAt: Date(timeIntervalSinceReferenceDate: 2), tags: ["тег"], hasClean: true,
                        sources: [ScanRef(scanID: scan.id)], backtracks: [track], activeBacktrackID: track.id)
        try Data("pdf".utf8).write(to: files.cleanURL(page.id))
        try files.writeScan(Data("jpg".utf8), id: scan.id)
        let audio = files.folder.appendingPathComponent("source.m4a")
        try Data("m4a".utf8).write(to: audio)
        try files.copyAudio(from: audio, for: track)
        return Notebook(pages: [page], scans: [scan], seeded: true)
    }

    func testExportedNotebookOpensWithAllFiles() throws {
        let files = NotebookFiles(folder: try folder()), book = try sample(in: files)
        let archive = try folder().appendingPathComponent("a.tabnotebook")
        try NotebookTransfer.export(book, from: files, to: archive)

        let opened = try NotebookTransfer.open(archive)
        defer { try? FileManager.default.removeItem(at: opened.files.folder) }
        XCTAssertEqual(opened.notebook, book)
        XCTAssertEqual(try Data(contentsOf: opened.files.cleanURL(book.pages[0].id)), Data("pdf".utf8))
        XCTAssertEqual(try Data(contentsOf: opened.files.scanURL(book.scans[0].id)), Data("jpg".utf8))
        XCTAssertEqual(try Data(contentsOf: opened.files.audioURL(book.pages[0].backtracks[0])), Data("m4a".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: opened.files.folder.appendingPathComponent("source.m4a").path))
    }

    func testForeignAndNewerFilesAreRejected() throws {
        let garbage = try folder().appendingPathComponent("x.tabnotebook")
        try Data("не архів".utf8).write(to: garbage)
        XCTAssertThrowsError(try NotebookTransfer.open(garbage)) { XCTAssertEqual($0 as? NotebookTransfer.Failure, .unreadable) }

        var book = Notebook(seeded: true)
        book.version = Notebook.currentVersion + 1
        let newer = try folder().appendingPathComponent("n.tabnotebook")
        try NotebookTransfer.export(book, from: NotebookFiles(folder: try folder()), to: newer)
        XCTAssertThrowsError(try NotebookTransfer.open(newer)) { XCTAssertEqual($0 as? NotebookTransfer.Failure, .newer) }
    }

    func testMergeAddsOnlyNewPagesAndTheirScans() {
        let shared = Scan(importID: UUID(), importIndex: 0), fresh = Scan(importID: UUID(), importIndex: 0)
        let mine = Page(title: "Моя", note: "тут", sources: [ScanRef(scanID: shared.id)]), starter = Page(title: "Стартова", hasClean: true)
        var theirs = mine
        theirs.note = "там"
        let twin = Page(title: "Стартова", hasClean: true), new = Page(title: "Нова", sources: [ScanRef(scanID: fresh.id)])
        var book = Notebook(pages: [mine, starter], scans: [shared], seeded: true)
        let added = book.merge(Notebook(pages: [theirs, twin, new], scans: [shared, fresh]))

        XCTAssertEqual(added.pages, [new])
        XCTAssertEqual(added.scans, [fresh])
        XCTAssertEqual(book.pages, [mine, starter, new])
        XCTAssertEqual(book.scans, [shared, fresh])
    }

    func testUnsafeTrackExtensionIsDropped() {
        let bad = Backtrack(name: "x", fileExtension: "m4a/../../x", offsetSeconds: 0, bpm: 120)
        let page = Page(title: "П", backtracks: [bad])
        let book = NotebookTransfer.cleaned(Notebook(pages: [page, page]))
        XCTAssertEqual(book.pages.count, 1)
        XCTAssertEqual(book.pages[0].backtracks, [])
    }
}
