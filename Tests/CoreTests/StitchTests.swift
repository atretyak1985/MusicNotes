import XCTest
@testable import Core

final class StitchTests: XCTestCase {
    private func fixture(_ name: String) throws -> Sheet {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name).json")
        return try JSONDecoder().decode(Sheet.self, from: Data(contentsOf: url))
    }

    private func placeholder(for scan: Scan, number: Int) -> Page {
        Page(title: "Сторінка \(number)", sources: [ScanRef(scanID: scan.id)])
    }

    /// Імітує `NotebookStore.recognize`: шукає хвіст, склеює й підставляє результат на місце заглушки.
    private func recognize(_ sheet: Sheet, scan: Scan, in book: inout Notebook) -> StitchResult {
        let index = book.pages.firstIndex { $0.sources.first?.scanID == scan.id && $0.piece == nil }!
        let result = Stitcher.attach(sheet, scan: scan, placeholder: book.pages[index],
                                     previousTail: Stitcher.previousTail(for: scan, in: book))
        book.pages.replaceSubrange(index...index, with: result.newPages)
        if let tail = result.updatedTail, let at = book.pages.firstIndex(where: { $0.id == tail.id }) { book.pages[at] = tail }
        return result
    }

    /// Скани й заглушки одного чи кількох імпортів, ще без розпізнавання.
    private func importBook(importIDs: [UUID]) -> Notebook {
        var book = Notebook()
        let scans = importIDs.enumerated().map { i, importID in
            Scan(importID: importID, importIndex: importIDs[..<i].filter { $0 == importID }.count)
        }
        book.scans = scans
        book.pages = scans.enumerated().map { placeholder(for: $1, number: $0 + 1) }
        return book
    }

    // MARK: SC-1

    func testSC1_twoPiecesOnOneScanStaySeparate() throws {
        let sheet = try fixture("two-pieces")
        let scan = Scan(importID: UUID(), importIndex: 0)
        let stub = placeholder(for: scan, number: 1)
        let result = Stitcher.attach(sheet, scan: scan, placeholder: stub, previousTail: nil)
        XCTAssertNil(result.updatedTail)
        XCTAssertEqual(result.newPages.count, 2)
        XCTAssertEqual(result.newPages[0].id, stub.id, "перша сторінка успадковує id заглушки")
        XCTAssertEqual(result.newPages.map(\.title), ["Вправа 1", "Вправа 2"])
        XCTAssertEqual(result.newPages.map { $0.sources.map(\.pieceIndex) }, [[0], [1]])
        XCTAssertEqual(result.newPages[1].sources[0].systems, 0..<2)
    }

    // MARK: SC-2

    func testSC2_continuedPieceIsStitched() throws {
        let a = try fixture("continued-a"), b = try fixture("continued-b")
        let importID = UUID()
        var book = importBook(importIDs: [importID, importID])
        let (scanA, scanB) = (book.scans[0], book.scans[1])
        let tailID = book.pages[0].id, stubB = book.pages[1].id

        let first = recognize(a, scan: scanA, in: &book)
        XCTAssertNil(first.updatedTail)
        XCTAssertEqual(book.pages[0].sources, [ScanRef(scanID: scanA.id, pieceIndex: 0, systems: 0..<2, continuesOnNext: true)])

        let second = recognize(b, scan: scanB, in: &book)
        let tail = try XCTUnwrap(second.updatedTail)
        XCTAssertEqual(tail.id, tailID)
        XCTAssertEqual(tail.piece?.systems.count, a.pieces[0].systems.count + b.pieces[0].systems.count)
        XCTAssertEqual(tail.piece?.systems, a.pieces[0].systems + b.pieces[0].systems, "системи обох частин у порядку")
        XCTAssertEqual(tail.sources.count, 2)
        XCTAssertEqual(tail.sources[1], ScanRef(scanID: scanB.id, pieceIndex: 0, systems: 2..<5, continuesOnNext: false))
        XCTAssertEqual(tail.title, "Етюд мі мінор")
        XCTAssertEqual(tail.piece?.title, "Етюд мі мінор")
        XCTAssertEqual(tail.piece?.tempo, 80)
        XCTAssertEqual(tail.questions, a.questions + b.questions)
        XCTAssertEqual(tail.piece?.continuesOnNext, false, "прапорці не зберігаються")

        XCTAssertEqual(second.newPages.count, 1)
        XCTAssertEqual(second.newPages[0].id, stubB, "нова вправа успадковує id заглушки")
        XCTAssertEqual(second.newPages[0].title, "Вальс")
        XCTAssertEqual(second.newPages[0].sources, [ScanRef(scanID: scanB.id, pieceIndex: 1, systems: 0..<1)])
        XCTAssertEqual(book.pages.map(\.id), [tailID, stubB])
    }

    func testSC2_wholeScanStitchedRemovesPlaceholder() throws {
        let a = try fixture("continued-a")
        var b = try fixture("continued-b")
        b.pieces.removeLast()
        let importID = UUID()
        var book = importBook(importIDs: [importID, importID])
        _ = recognize(a, scan: book.scans[0], in: &book)
        let result = recognize(b, scan: book.scans[1], in: &book)
        XCTAssertNotNil(result.updatedTail)
        XCTAssertTrue(result.newPages.isEmpty)
        XCTAssertEqual(book.pages.count, 1)
    }

    func testSC2_untitledFirstPieceJoinsTailThatContinues() throws {
        let a = try fixture("continued-a")
        var b = try fixture("continued-b")
        b.pieces[0].continuesFromPrevious = false
        let importID = UUID()
        var book = importBook(importIDs: [importID, importID])
        _ = recognize(a, scan: book.scans[0], in: &book)
        XCTAssertNotNil(recognize(b, scan: book.scans[1], in: &book).updatedTail)

        // Назва без прапорців — це нова вправа.
        b.pieces[0].title = "Інша"
        var other = importBook(importIDs: [importID, importID])
        _ = recognize(a, scan: other.scans[0], in: &other)
        XCTAssertNil(recognize(b, scan: other.scans[1], in: &other).updatedTail)
        XCTAssertEqual(other.pages.count, 3)
    }

    func testSC2_noStitchAcrossImports() throws {
        let a = try fixture("continued-a"), b = try fixture("continued-b")
        var book = importBook(importIDs: [UUID(), UUID()])
        let scanB = book.scans[1]
        _ = recognize(a, scan: book.scans[0], in: &book)
        XCTAssertNil(Stitcher.previousTail(for: scanB, in: book))
        let result = recognize(b, scan: scanB, in: &book)
        XCTAssertNil(result.updatedTail)
        // Частини A і B — 2 окремі сторінки (плюс третя — «Вальс»).
        XCTAssertEqual(book.pages[0].piece?.systems, a.pieces[0].systems)
        XCTAssertEqual(book.pages[1].piece?.systems, b.pieces[0].systems)
        XCTAssertEqual(book.pages.count, 3)
        XCTAssertEqual(book.pages.map { $0.sources.count }, [1, 1, 1])
    }

    func testSC2_noStitchWhenPreviousScanFailed() throws {
        let b = try fixture("continued-b")
        let importID = UUID()
        var book = importBook(importIDs: [importID, importID])
        // Скан 0 не розпізнано: його сторінка лишилась заглушкою без piece.
        let tail = Stitcher.previousTail(for: book.scans[1], in: book)
        XCTAssertEqual(tail?.id, book.pages[0].id)
        let result = recognize(b, scan: book.scans[1], in: &book)
        XCTAssertNil(result.updatedTail)
        XCTAssertEqual(result.newPages.count, 2)
        XCTAssertNil(book.pages[0].piece)
        XCTAssertEqual(book.pages.count, 3)
    }

    func testSC2_tailIsLastPageOfPreviousScan() throws {
        let importID = UUID()
        var book = importBook(importIDs: [importID, importID])
        _ = recognize(try fixture("two-pieces"), scan: book.scans[0], in: &book)
        XCTAssertEqual(Stitcher.previousTail(for: book.scans[1], in: book)?.title, "Вправа 2")
        XCTAssertNil(Stitcher.previousTail(for: book.scans[0], in: book))
    }

    // MARK: Повторне читання склеєної композиції

    /// Склеєний хвіст `continued-a` + `continued-b` (2 + 3 системи).
    private func stitchedTail() throws -> (tail: Page, a: Sheet, b: Sheet) {
        let a = try fixture("continued-a"), b = try fixture("continued-b")
        let importID = UUID()
        var book = importBook(importIDs: [importID, importID])
        _ = recognize(a, scan: book.scans[0], in: &book)
        let tail = try XCTUnwrap(recognize(b, scan: book.scans[1], in: &book).updatedTail)
        return (tail, a, b)
    }

    func testSC2_rereadOfFirstScanKeepsStitchedPart() throws {
        let (tail, a, b) = try stitchedTail()
        var piece = a.pieces[0]
        piece.systems.append(piece.systems[0]) // Claude цього разу побачив 3 системи замість 2
        piece.continuesOnNext = true

        let reread = Stitcher.reread(tail, piece: piece, questions: ["нове питання"])
        XCTAssertEqual(reread.piece?.systems, piece.systems + b.pieces[0].systems, "частина з другого фото лишилась")
        XCTAssertEqual(reread.sources.map(\.systems), [0..<3, 3..<6], "діапазони сканів зсунулись разом із системами")
        XCTAssertEqual(reread.sources.map(\.scanID), tail.sources.map(\.scanID))
        XCTAssertEqual(reread.piece?.continuesOnNext, false, "прапорці не зберігаються")
        XCTAssertEqual(reread.questions, ["нове питання"])
        XCTAssertEqual(reread.title, "Етюд мі мінор")
    }

    func testSC2_rereadWithSameSystemsKeepsTail() throws {
        let (tail, a, _) = try stitchedTail()
        let reread = Stitcher.reread(tail, piece: a.pieces[0], questions: tail.questions)
        XCTAssertEqual(reread.piece?.systems, tail.piece?.systems)
        XCTAssertEqual(reread.sources, tail.sources)
    }

    func testSC2_firstPartOfStitchedPageIsFirstScanOnly() throws {
        let (tail, a, _) = try stitchedTail()
        let part = try XCTUnwrap(Stitcher.firstPart(of: tail))
        XCTAssertEqual(part.pieces.map(\.systems), [a.pieces[0].systems], "виправлення бачить лише частину з цього фото")
        XCTAssertEqual(part.pieces.first?.title, "Етюд мі мінор")
    }

    func testRereadOfSingleScanPageReplacesWholePiece() throws {
        let sheet = try fixture("continued-a")
        let scan = Scan(importID: UUID(), importIndex: 0)
        let page = Stitcher.attach(sheet, scan: scan, placeholder: placeholder(for: scan, number: 1), previousTail: nil).newPages[0]
        let piece = Piece(title: "Інша", systems: [sheet.pieces[0].systems[0]])
        let reread = Stitcher.reread(page, piece: piece, questions: [])
        XCTAssertEqual(reread.piece?.systems, piece.systems)
        XCTAssertEqual(reread.sources.map(\.systems), [0..<1])
        XCTAssertEqual(reread.sources[0].continuesOnNext, page.sources[0].continuesOnNext)
        XCTAssertEqual(reread.title, "Інша")
        XCTAssertEqual(Stitcher.firstPart(of: reread), reread.sheet)
    }

    // MARK: Контракт розпізнавання

    func testSchemaRequiresContinuationFlags() throws {
        let pieces = try XCTUnwrap(ClaudeProtocol.schema["properties"] as? [String: Any])["pieces"] as? [String: Any]
        let piece = try XCTUnwrap(pieces?["items"] as? [String: Any])
        let required = try XCTUnwrap(piece["required"] as? [String])
        XCTAssertTrue(required.contains("continuesFromPrevious"))
        XCTAssertTrue(required.contains("continuesOnNext"))
        let properties = try XCTUnwrap(piece["properties"] as? [String: Any])
        XCTAssertEqual((properties["continuesFromPrevious"] as? [String: Any])?["type"] as? String, "boolean")
        XCTAssertEqual((properties["continuesOnNext"] as? [String: Any])?["type"] as? String, "boolean")
        // Абзац із contracts/claude-recognition.md дослівно.
        let rule = "Кожна вправа на сторінці — окремий елемент pieces. continuesFromPrevious = true, якщо перша вправа на фото не має назви "
            + "і її перший рядок не починається з розміру, тобто це продовження вправи з попередньої сторінки. continuesOnNext = true, "
            + "якщо остання вправа на фото обривається без кінцевої подвійної риски внизу сторінки. В усіх інших випадках обидва false. "
            + "Для вправ посередині сторінки обидва завжди false."
        XCTAssertTrue(ClaudeProtocol.instructions.contains(rule))
    }

    func testOldFixturesDecodeWithFalseFlags() throws {
        for name in ["sample", "all-marks", "blues-shuffle", "repeats"] {
            for piece in try fixture(name).pieces {
                XCTAssertFalse(piece.continuesFromPrevious, name)
                XCTAssertFalse(piece.continuesOnNext, name)
            }
        }
        let a = try fixture("continued-a")
        XCTAssertTrue(a.pieces[0].continuesOnNext)
        // Прапорці не кодуються: збережена п'єса їх не містить.
        let json = String(decoding: try JSONEncoder().encode(a.pieces[0]), as: UTF8.self)
        XCTAssertFalse(json.contains("continues"))
    }

    func testScanRefDecodesWithoutContinuationFlag() throws {
        let id = UUID()
        let old = Data(#"{"scanID":"\#(id.uuidString)","pieceIndex":0,"systems":[0,2]}"#.utf8)
        let ref = try JSONDecoder().decode(ScanRef.self, from: old)
        XCTAssertEqual(ref, ScanRef(scanID: id, pieceIndex: 0, systems: 0..<2))
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(ref), as: UTF8.self).contains("continuesOnNext"))
        let flagged = ScanRef(scanID: id, pieceIndex: 0, systems: 0..<2, continuesOnNext: true)
        XCTAssertEqual(try JSONDecoder().decode(ScanRef.self, from: JSONEncoder().encode(flagged)), flagged)
    }
}
