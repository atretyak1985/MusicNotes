import XCTest
@testable import Core

final class NotebookFilesTests: XCTestCase {
    private func temporaryFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("NotebookFilesTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    private func piece(_ title: String, systems: Int) -> Piece {
        Piece(title: title, systems: (0..<systems).map { _ in System(measures: [Measure([Event([Note(1, "0")], .whole)])]) })
    }

    // MARK: SC-1

    func testSC1_twoPiecesGiveTwoPages() {
        let scan = UUID()
        let placeholder = Page(title: "Сторінка 4", tags: ["урок"], note: "н",
                               sources: [ScanRef(scanID: scan, pieceIndex: 0, systems: nil)])
        let sheet = Sheet(pieces: [piece("Етюд 1", systems: 3), piece("Етюд 2", systems: 2)], questions: ["?"])

        let pages = Page.pages(from: sheet, scan: scan, replacing: placeholder)

        XCTAssertEqual(pages.count, 2)
        XCTAssertEqual(pages[0].id, placeholder.id)
        XCTAssertNotEqual(pages[1].id, placeholder.id)
        XCTAssertEqual(pages[0].piece?.systems, sheet.pieces[0].systems)
        XCTAssertEqual(pages[1].piece?.systems, sheet.pieces[1].systems)
        XCTAssertEqual(pages.map(\.title), ["Етюд 1", "Етюд 2"])
        XCTAssertEqual(pages[0].sources, [ScanRef(scanID: scan, pieceIndex: 0, systems: 0..<3)])
        XCTAssertEqual(pages[1].sources, [ScanRef(scanID: scan, pieceIndex: 1, systems: 0..<2)])
        XCTAssertEqual(pages[0].tags, ["урок"])
        XCTAssertEqual(pages[0].note, "н")
        XCTAssertTrue(pages[1].tags.isEmpty)
        XCTAssertTrue(pages.allSatisfy { $0.hasClean && $0.questions == ["?"] })
        XCTAssertEqual(pages[0].sheet, Sheet(pieces: [sheet.pieces[0]], questions: ["?"]))
        XCTAssertEqual(pages[0].barCount, 3)
    }

    func testRecognitionWithoutPiecesKeepsPlaceholder() {
        let scan = UUID()
        let placeholder = Page(title: "Сторінка 1", sources: [ScanRef(scanID: scan)])
        let pages = Page.pages(from: Sheet(pieces: [], questions: ["Нот не видно"]), scan: scan, replacing: placeholder)
        XCTAssertEqual(pages.map(\.id), [placeholder.id])
        XCTAssertNil(pages[0].piece)
        XCTAssertFalse(pages[0].hasClean)
        XCTAssertEqual(pages[0].questions, ["Нот не видно"])
    }

    // MARK: SC-3

    func testSC3_sharedScanDeletedWithLastPage() throws {
        let files = NotebookFiles(folder: try temporaryFolder())
        let scan = Scan(importID: UUID(), importIndex: 0)
        try files.writeScan(Data([1, 2, 3]), id: scan.id)
        let other = Scan(importID: UUID(), importIndex: 0)
        try files.writeScan(Data([4]), id: other.id)
        let placeholder = Page(title: "Сторінка 1", sources: [ScanRef(scanID: scan.id)])
        let sheet = Sheet(pieces: [piece("A", systems: 1), piece("B", systems: 1)])
        var book = Notebook(pages: Page.pages(from: sheet, scan: scan.id, replacing: placeholder)
                                + [Page(title: "Інше", sources: [ScanRef(scanID: other.id)])],
                            scans: [scan, other])
        XCTAssertEqual(book.pages.filter { $0.sources.first?.scanID == scan.id }.count, 2)

        func delete(_ id: Page.ID) throws {
            book.pages.removeAll { $0.id == id }
            book.dropUnreferencedScans()
            try files.removeUnreferencedScans(in: book)
        }

        try delete(book.pages[0].id)
        XCTAssertTrue(exists(files.scanURL(scan.id)))
        XCTAssertEqual(book.scans, [scan, other])

        try delete(book.pages[0].id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: files.scanURL(scan.id).path))
        XCTAssertEqual(book.scans, [other])
        XCTAssertTrue(exists(files.scanURL(other.id)))
    }

    // MARK: Виконавець операцій

    func testCopyRules() throws {
        let folder = try temporaryFolder()
        let files = NotebookFiles(folder: folder)
        try Data("new".utf8).write(to: folder.appendingPathComponent("a.json"))
        try Data("old".utf8).write(to: folder.appendingPathComponent("b.json"))
        try Data("jpg".utf8).write(to: folder.appendingPathComponent("c.jpg"))
        try files.perform([
            .copy(from: "a.json", to: "b.json", overwrite: false),
            .copy(from: "missing.jpg", to: "scans/missing.jpg"),
            .copy(from: "c.jpg", to: "scans/c.jpg"),
            .copy(from: "a.json", to: "scans/c.jpg"),
            .remove("nothing-here.jpg"),
        ])
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("b.json")), Data("old".utf8))
        XCTAssertFalse(exists(folder.appendingPathComponent("scans/missing.jpg")))
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("scans/c.jpg")), Data("new".utf8))
    }

    func testSweepLegacyJPEGsRemovesOnlyCopiedPhotos() throws {
        let folder = try temporaryFolder()
        let files = NotebookFiles(folder: folder)
        let copied = UUID(), lonely = UUID()
        for id in [copied, lonely] { try Data([1]).write(to: folder.appendingPathComponent("\(id.uuidString).jpg")) }
        try files.writeScan(Data([1]), id: copied)
        try files.sweepLegacyJPEGs()
        XCTAssertFalse(exists(folder.appendingPathComponent("\(copied.uuidString).jpg")))
        XCTAssertTrue(exists(folder.appendingPathComponent("\(lonely.uuidString).jpg")))
        XCTAssertTrue(exists(files.scanURL(copied)))
    }

    func testNotebookDecodingFillsDefaults() throws {
        let id = UUID()
        let json = #"{"version":2,"pages":[{"id":"\#(id.uuidString)","title":"T","createdAt":0}]}"#
        let book = try JSONDecoder().decode(Notebook.self, from: Data(json.utf8))
        XCTAssertEqual(book.pages, [Page(id: id, title: "T", createdAt: Date(timeIntervalSinceReferenceDate: 0))])
        XCTAssertTrue(book.scans.isEmpty)
        XCTAssertFalse(book.seeded)
    }
}
