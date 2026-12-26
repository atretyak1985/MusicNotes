import XCTest
@testable import Core

final class MergeSplitTests: XCTestCase {
    /// `measures[i]` — кількість тактів у i-й системі. Лад у першій ноті кодує номер системи, тож системи різні.
    private func piece(_ title: String, measures: [Int], offset: Int = 0) -> Piece {
        Piece(title: title, tempo: 90, systems: measures.enumerated().map { index, count in
            System(measures: (0..<count).map { _ in Measure([Event([Note(1, String(offset + index))], .whole)]) })
        })
    }

    private func page(_ title: String, measures: [Int], offset: Int = 0, sources: [ScanRef],
                      loops: [LoopRange] = [], backtracks: [Backtrack] = []) -> Page {
        var page = Page(title: title, sources: sources, loops: loops, backtracks: backtracks)
        page.apply(piece: piece(title, measures: measures, offset: offset), questions: ["\(title)?"])
        return page
    }

    private func track(_ name: String) -> Backtrack {
        Backtrack(name: name, fileExtension: "m4a", offsetSeconds: 0, bpm: 90)
    }

    // MARK: SC-4

    func testSC4_mergeConcatenatesSystemsAndSources() {
        let s1 = UUID(), s2 = UUID(), s3 = UUID()
        let t1 = track("A"), t2 = track("B")
        var a = page("Блюз", measures: [2, 2], sources: [ScanRef(scanID: s1, systems: 0..<2)], backtracks: [t1])
        a.tags = ["блюз", "урок"]
        a.note = "перша"
        var b = page("Друга", measures: [3, 1, 2], offset: 10,
                     sources: [ScanRef(scanID: s2, pieceIndex: 1, systems: 0..<1), ScanRef(scanID: s3, systems: 1..<3)],
                     backtracks: [t2])
        b.tags = ["урок", "джаз"]
        b.note = "друга"
        b.activeBacktrackID = t2.id

        let merged = a.merged(with: b)

        XCTAssertEqual(merged.id, a.id)
        XCTAssertEqual(merged.title, "Блюз")
        XCTAssertEqual(merged.piece?.systems, a.piece!.systems + b.piece!.systems)
        XCTAssertEqual(merged.sources, [ScanRef(scanID: s1, systems: 0..<2),
                                        ScanRef(scanID: s2, pieceIndex: 1, systems: 2..<3),
                                        ScanRef(scanID: s3, systems: 3..<5)])
        XCTAssertEqual(merged.backtracks, [t1, t2])
        XCTAssertEqual(merged.activeBacktrackID, t2.id, "a без активного треку бере активний трек b")
        XCTAssertEqual(merged.questions, ["Блюз?", "Друга?"])
        XCTAssertEqual(merged.tags, ["блюз", "урок", "джаз"])
        XCTAssertEqual(merged.note, "перша\nдруга")
        XCTAssertEqual(merged.barCount, a.barCount + b.barCount)
    }

    func testSC4_mergeNoteSkipsEmptyAndKeepsActiveTrackOfFirst() {
        let t1 = track("A"), t2 = track("B")
        var a = page("A", measures: [1], sources: [ScanRef(scanID: UUID(), systems: 0..<1)], backtracks: [t1])
        a.activeBacktrackID = t1.id
        var b = page("B", measures: [1], sources: [ScanRef(scanID: UUID(), systems: 0..<1)], backtracks: [t2])
        b.activeBacktrackID = t2.id
        b.note = "лише друга"

        let merged = a.merged(with: b)

        XCTAssertEqual(merged.note, "лише друга")
        XCTAssertEqual(merged.activeBacktrackID, t1.id)
    }

    func testSC4_splitAtSystemK() throws {
        let s1 = UUID(), s2 = UUID()
        let t = track("A")
        var original = page("Етюд", measures: [2, 3, 1, 2, 2],
                            sources: [ScanRef(scanID: s1, systems: 0..<3, continuesOnNext: true), ScanRef(scanID: s2, systems: 3..<5)],
                            backtracks: [t])
        original.titleEdited = true
        original.activeBacktrackID = t.id
        original.tags = ["урок"]

        let result = try XCTUnwrap(original.split(atSystem: 2))

        XCTAssertEqual(result.first.piece?.systems.count, 2)
        XCTAssertEqual(result.second.piece?.systems.count, 3)
        XCTAssertEqual(result.first.piece?.systems, Array(original.piece!.systems[0..<2]))
        XCTAssertEqual(result.second.piece?.systems, Array(original.piece!.systems[2..<5]))
        // Скан, що перетинає межу, є в обох частинах з обрізаними діапазонами.
        XCTAssertEqual(result.first.sources, [ScanRef(scanID: s1, systems: 0..<2)])
        XCTAssertEqual(result.second.sources, [ScanRef(scanID: s1, systems: 0..<1, continuesOnNext: true),
                                               ScanRef(scanID: s2, systems: 1..<3)])
        XCTAssertEqual(result.first.id, original.id)
        XCTAssertNotEqual(result.second.id, original.id)
        XCTAssertEqual(result.first.title, "Етюд")
        XCTAssertEqual(result.second.title, "Етюд (2)")
        XCTAssertFalse(result.second.titleEdited)
        XCTAssertTrue(result.second.hasClean)
        XCTAssertEqual(result.first.backtracks, [t])
        XCTAssertEqual(result.first.activeBacktrackID, t.id)
        XCTAssertTrue(result.second.backtracks.isEmpty)
        XCTAssertNil(result.second.activeBacktrackID)
        XCTAssertEqual(result.second.tags, ["урок"])
        XCTAssertTrue(result.droppedLoops.isEmpty)

        let merged = result.first.merged(with: result.second)
        XCTAssertEqual(merged.piece?.systems.count, 5)
        XCTAssertEqual(merged.piece?.systems, original.piece?.systems)
        // Сусідні шматки того самого скана знову зливаються в одне посилання.
        XCTAssertEqual(merged.sources, original.sources)
    }

    func testSC4_splitRejectsOutOfRangeSystem() {
        let original = page("Етюд", measures: [1, 1, 1], sources: [ScanRef(scanID: UUID(), systems: 0..<3)])
        XCTAssertNil(original.split(atSystem: 0))
        XCTAssertNil(original.split(atSystem: 3))
        XCTAssertNil(Page(title: "Заглушка").split(atSystem: 1))
    }

    func testSC4_mergeThenSplitRoundTrip() throws {
        let s1 = UUID(), s2 = UUID(), s3 = UUID()
        let a = page("A", measures: [2, 1], sources: [ScanRef(scanID: s1, systems: 0..<1), ScanRef(scanID: s2, systems: 1..<2)],
                     loops: [LoopRange(name: "a", firstBar: 0, lastBar: 2)])
        let b = page("B", measures: [3, 2, 2], offset: 10, sources: [ScanRef(scanID: s3, systems: 0..<3)],
                     loops: [LoopRange(name: "b", firstBar: 1, lastBar: 4)])

        let merged = a.merged(with: b)
        let result = try XCTUnwrap(merged.split(atSystem: a.piece!.systems.count))

        XCTAssertEqual(result.first.piece?.systems, a.piece?.systems)
        XCTAssertEqual(result.second.piece?.systems, b.piece?.systems)
        XCTAssertEqual(result.first.sources, a.sources)
        XCTAssertEqual(result.second.sources, b.sources)
        XCTAssertEqual(result.first.loops, a.loops)
        XCTAssertEqual(result.second.loops, b.loops)
        XCTAssertTrue(result.droppedLoops.isEmpty)
    }

    func testBarIndexCountsMeasuresOfEarlierSystems() {
        let p = page("A", measures: [2, 3, 1], sources: [])
        XCTAssertEqual(p.barIndex(system: 0, measure: 0), 0)
        XCTAssertEqual(p.barIndex(system: 1, measure: 0), 2)
        XCTAssertEqual(p.barIndex(system: 2, measure: 0), 5)
        XCTAssertEqual(p.barIndex(system: 2, measure: 0), p.barIndex(system: 1, measure: 3))
        XCTAssertEqual(p.barIndex(system: 3, measure: 0), p.barCount)
    }

    // MARK: SC-21

    func testSC21_mergeShiftsLoops() {
        let loopA = LoopRange(name: "Вступ", firstBar: 0, lastBar: 1)
        let loopB = LoopRange(name: "Соло", firstBar: 1, lastBar: 3)
        let a = page("A", measures: [2, 3], sources: [ScanRef(scanID: UUID(), systems: 0..<2)], loops: [loopA])
        let b = page("B", measures: [4], offset: 10, sources: [ScanRef(scanID: UUID(), systems: 0..<1)], loops: [loopB])

        let merged = a.merged(with: b)

        XCTAssertEqual(merged.loops, [loopA, LoopRange(id: loopB.id, name: "Соло", firstBar: 6, lastBar: 8)])
        // Той самий такт: другий цикл починається з 2-го такту b, тобто з такту 5 + 1 об'єднаної п'єси.
        XCTAssertEqual(merged.piece?.systems.flatMap(\.measures)[6], b.piece?.systems.flatMap(\.measures)[1])
    }

    func testSC21_splitDropsCrossingLoop() throws {
        let before = LoopRange(name: "Початок", firstBar: 0, lastBar: 3)
        let crossing = LoopRange(name: "Через межу", firstBar: 3, lastBar: 5)
        let after = LoopRange(name: "Кінець", firstBar: 6, lastBar: 8)
        let original = page("Етюд", measures: [2, 2, 3, 2], sources: [ScanRef(scanID: UUID(), systems: 0..<4)],
                            loops: [before, crossing, after])
        let barK = original.barIndex(system: 2, measure: 0)
        XCTAssertEqual(barK, 4)

        let result = try XCTUnwrap(original.split(atSystem: 2))

        XCTAssertEqual(result.droppedLoops, [crossing])
        XCTAssertEqual(result.first.loops, [before])
        XCTAssertEqual(result.second.loops, [LoopRange(id: after.id, name: "Кінець", firstBar: 6 - barK, lastBar: 8 - barK)])
        XCTAssertEqual(result.first.barCount + result.second.barCount, original.barCount)
    }

    func testLoopSplitBoundaries() {
        let ending = LoopRange(name: "x", firstBar: 0, lastBar: 3)
        let starting = LoopRange(name: "y", firstBar: 4, lastBar: 4)
        let crossing = LoopRange(name: "z", firstBar: 3, lastBar: 4)
        let parts = LoopRange.split([ending, starting, crossing], at: 4)
        XCTAssertEqual(parts.first, [ending])
        XCTAssertEqual(parts.second, [starting.shifted(by: -4)])
        XCTAssertEqual(parts.dropped, [crossing])
        XCTAssertEqual(starting.shifted(by: -4).firstBar, 0)
        XCTAssertEqual(starting.shifted(by: -4).id, starting.id)
    }

    // MARK: Блокнот і файли

    private func temporaryFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MergeSplitTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func scanFiles(_ files: NotebookFiles) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: files.scansURL.path).filter { $0.hasSuffix(".jpg") }.sorted()
    }

    func testMergeAndSplitLeaveNoOrphanScans() throws {
        let files = NotebookFiles(folder: try temporaryFolder())
        let importID = UUID()
        let scans = (0..<3).map { Scan(importID: importID, importIndex: $0) }
        for scan in scans { try files.writeScan(Data([1]), id: scan.id) }
        var book = Notebook(pages: [
            page("A", measures: [1, 1], sources: [ScanRef(scanID: scans[0].id, systems: 0..<2)]),
            page("B", measures: [1, 1, 1], sources: [ScanRef(scanID: scans[1].id, systems: 0..<2),
                                                     ScanRef(scanID: scans[2].id, systems: 2..<3)]),
            page("C", measures: [2], sources: [ScanRef(scanID: scans[2].id, pieceIndex: 1, systems: 0..<1)]),
        ], scans: scans)
        let (a, b) = (book.pages[0].id, book.pages[1].id)

        let merge = try XCTUnwrap(book.merge(a))
        XCTAssertEqual(merge.removed, [b])
        XCTAssertEqual(merge.rerender, [a])
        XCTAssertTrue(merge.droppedScans.isEmpty)
        XCTAssertEqual(book.pages.map(\.title), ["A", "C"])
        try files.removeUnreferencedScans(in: book)
        XCTAssertEqual(try scanFiles(files).count, book.scans.count)

        let split = try XCTUnwrap(book.split(a, atSystem: 3))
        XCTAssertEqual(split.rerender.count, 2)
        XCTAssertEqual(book.pages.map(\.title), ["A", "A (2)", "C"])
        try files.removeUnreferencedScans(in: book)
        XCTAssertEqual(try scanFiles(files).count, book.scans.count)
        XCTAssertEqual(Set(try scanFiles(files)), Set(book.scans.map { "\($0.id.uuidString).jpg" }))

        // Друга частина ділить обидва свої скани з іншими сторінками, тож її видалення не забирає жодного.
        book.pages.removeAll { $0.id == split.rerender[1] }
        XCTAssertTrue(book.dropUnreferencedScans().isEmpty)
        try files.removeUnreferencedScans(in: book)
        XCTAssertEqual(try scanFiles(files).count, book.scans.count)
    }

    func testMergeRefusesLastPageAndPlaceholders() {
        let recognized = page("A", measures: [1], sources: [ScanRef(scanID: UUID(), systems: 0..<1)])
        let placeholder = Page(title: "Заглушка", sources: [ScanRef(scanID: UUID())])
        var book = Notebook(pages: [recognized, placeholder])
        XCTAssertNil(book.merge(recognized.id))
        XCTAssertNil(book.merge(placeholder.id))
        XCTAssertEqual(book.pages, [recognized, placeholder])
        XCTAssertFalse(book.canMerge(recognized.id))
        XCTAssertNil(book.split(recognized.id, atSystem: 1))
    }

    func testSplitInBookReportsDroppedLoops() throws {
        let crossing = LoopRange(name: "Через межу", firstBar: 0, lastBar: 1)
        var book = Notebook(pages: [page("A", measures: [1, 1], sources: [ScanRef(scanID: UUID(), systems: 0..<2)], loops: [crossing])])
        let edit = try XCTUnwrap(book.split(book.pages[0].id, atSystem: 1))
        XCTAssertEqual(edit.droppedLoops, [crossing])
        XCTAssertEqual(book.pages.count, 2)
        XCTAssertTrue(book.pages.allSatisfy(\.loops.isEmpty))
    }
}
