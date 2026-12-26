import XCTest
@testable import Core

final class RecognitionRequestTests: XCTestCase {
    private func piece(_ title: String, systems: Int, fret: String = "0") -> Piece {
        Piece(title: title, tempo: 100, systems: (0..<systems).map { _ in
            System(measures: [Measure([Event([Note(1, fret)], .whole)]), Measure([Event([Note(2, fret)], .whole)])])
        })
    }

    private func content(of body: Data) throws -> [[String: Any]] {
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let messages = try XCTUnwrap(json["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.count, 1)
        return try XCTUnwrap(messages[0]["content"] as? [[String: Any]])
    }

    private func imageData(_ block: [String: Any]) -> String? {
        (block["source"] as? [String: Any])?["data"] as? String
    }

    // MARK: SC-5

    func testSC5_bodyCarriesAllImagesInOrder() throws {
        let first = Data([1, 2, 3]), second = Data([4, 5, 6, 7])
        let target = ClaudeProtocol.Target(title: "Блюз у соль", firstImagePieceIndex: 1, imageCount: 2)

        let blocks = try content(of: ClaudeProtocol.body(images: [first, second], target: target, current: nil, correction: nil))

        XCTAssertEqual(blocks.count, 3)
        XCTAssertEqual(blocks.map { $0["type"] as? String }, ["image", "image", "text"])
        XCTAssertEqual(imageData(blocks[0]), first.base64EncodedString())
        XCTAssertEqual(imageData(blocks[1]), second.base64EncodedString())
        let text = try XCTUnwrap(blocks[2]["text"] as? String)
        XCTAssertTrue(text.contains("«Блюз у соль»"), text)
        XCTAssertTrue(text.contains("На фото 2 послідовні сторінки"), text)
        XCTAssertTrue(text.contains("вправою №2 на першому фото"), text)
        XCTAssertTrue(text.contains("рівно одним елементом"), text)
    }

    func testSC5_bodyWithCorrectionCarriesTargetAndCurrentPiece() throws {
        let target = ClaudeProtocol.Target(title: "Етюд", firstImagePieceIndex: 0, imageCount: 3)
        let current = Sheet(pieces: [piece("Етюд", systems: 1)], questions: [])

        let blocks = try content(of: ClaudeProtocol.body(images: [Data([1]), Data([2]), Data([3])], target: target,
                                                         current: current, correction: "такт 2"))

        XCTAssertEqual(blocks.filter { $0["type"] as? String == "image" }.count, 3)
        let text = try XCTUnwrap(blocks.last?["text"] as? String)
        XCTAssertTrue(text.contains("«Етюд»"), text)
        XCTAssertTrue(text.contains("<correction>такт 2</correction>"), text)
        XCTAssertTrue(text.contains("<current>"), text)
    }

    func testSingleImageWrapperKeepsOldPrompt() throws {
        let old = try content(of: ClaudeProtocol.body(jpeg: Data([9])))
        let new = try content(of: ClaudeProtocol.body(images: [Data([9])], target: nil, current: nil, correction: nil))
        XCTAssertEqual(old.count, 2)
        XCTAssertEqual(old[1]["text"] as? String, "Перепиши табулатуру з цього фото.")
        XCTAssertEqual(new[1]["text"] as? String, "Перепиши табулатуру з цього фото.")
        XCTAssertEqual(imageData(old[0]), imageData(new[0]))
    }

    func testSC5_pickMatchesTargetTitle() {
        let target = ClaudeProtocol.Target(title: "Блюз у Соль", firstImagePieceIndex: 0, imageCount: 1)
        let only = piece("Щось інше", systems: 1)
        let other = piece("Етюд", systems: 1), match = piece("БЛЮЗ У СОЛЬ", systems: 2)

        XCTAssertEqual(ClaudeProtocol.pick(Sheet(pieces: [only]), for: target), only)
        XCTAssertEqual(ClaudeProtocol.pick(Sheet(pieces: [other, match]), for: target), match)
        XCTAssertEqual(ClaudeProtocol.pick(Sheet(pieces: [other, piece("Ще", systems: 1)]), for: target), other)
        XCTAssertNil(ClaudeProtocol.pick(Sheet(pieces: []), for: target))
    }

    func testTargetOfStitchedPageCountsUniqueScans() {
        let s1 = UUID(), s2 = UUID()
        var page = Page(title: "Моя назва", sources: [ScanRef(scanID: s1, pieceIndex: 2, systems: 0..<1),
                                                      ScanRef(scanID: s2, systems: 1..<2),
                                                      ScanRef(scanID: s2, pieceIndex: 1, systems: 2..<3)])
        page.piece = piece("Етюд", systems: 3)
        XCTAssertEqual(page.scanOrder, [s1, s2])
        XCTAssertEqual(page.recognitionTarget, ClaudeProtocol.Target(title: "Етюд", firstImagePieceIndex: 2, imageCount: 2))
        page.piece?.title = " "
        XCTAssertEqual(page.recognitionTarget.title, "Моя назва")
    }

    func testSC5_reRecognitionTouchesOnlyTargetPage() throws {
        // Один скан з двома вправами → дві сторінки, що посилаються на нього.
        let scan = Scan(importID: UUID(), importIndex: 0)
        let placeholder = Page(title: "Сторінка 1", sources: [ScanRef(scanID: scan.id)])
        let first = piece("Етюд", systems: 2), second = piece("Блюз", systems: 1)
        var book = Notebook(pages: Page.pages(from: Sheet(pieces: [first, second], questions: ["?"]), scan: scan.id, replacing: placeholder),
                            scans: [scan])
        book.pages[1].loops = [LoopRange(name: "Усе", firstBar: 0, lastBar: 1)]
        let untouched = book.pages[0]
        let target = book.pages[1].recognitionTarget
        XCTAssertEqual(target, ClaudeProtocol.Target(title: "Блюз", firstImagePieceIndex: 1, imageCount: 1))

        // Claude повертає обидві вправи; береться та, що збігається з назвою цілі.
        var reread = piece("Блюз", systems: 2, fret: "5")
        reread.continuesOnNext = true
        let dropped = try book.reRecognize(book.pages[1].id, sheet: Sheet(pieces: [piece("Етюд", systems: 4, fret: "7"), reread],
                                                                          questions: ["нове"]),
                                           target: target)

        XCTAssertEqual(book.pages[0], untouched)
        XCTAssertTrue(dropped.isEmpty)
        XCTAssertEqual(book.pages[1].piece?.systems, reread.systems)
        XCTAssertFalse(book.pages[1].piece?.continuesOnNext ?? true)
        XCTAssertEqual(book.pages[1].questions, ["нове"])
        XCTAssertEqual(book.pages[1].sources, [ScanRef(scanID: scan.id, pieceIndex: 1, systems: 0..<2)])
        XCTAssertEqual(book.pages[1].loops.count, 1)
        XCTAssertEqual(book.scans, [scan])
    }

    func testReRecognitionWithoutPiecesThrowsNoTabs() {
        var book = Notebook(pages: [Page(title: "A", piece: piece("A", systems: 1), sources: [ScanRef(scanID: UUID(), systems: 0..<1)])])
        let before = book
        XCTAssertThrowsError(try book.reRecognize(book.pages[0].id, sheet: Sheet(pieces: [], questions: ["порожньо"]),
                                                  target: book.pages[0].recognitionTarget)) { error in
            XCTAssertEqual(error as? ClaudeProtocol.Failure, .noTabs("порожньо"))
        }
        XCTAssertEqual(book, before)
    }

    func testApplyRecognizedDropsLoopsBeyondNewEndAndResizesSources() {
        let s1 = UUID(), s2 = UUID()
        var page = Page(title: "A", sources: [ScanRef(scanID: s1, systems: 0..<2), ScanRef(scanID: s2, systems: 2..<4)],
                        loops: [LoopRange(name: "рано", firstBar: 0, lastBar: 3), LoopRange(name: "пізно", firstBar: 4, lastBar: 6)])
        page.apply(piece: piece("A", systems: 4), questions: [])
        XCTAssertEqual(page.barCount, 8)

        let dropped = page.applyRecognized(piece: piece("A", systems: 3), questions: ["q"])

        XCTAssertEqual(page.barCount, 6)
        XCTAssertEqual(dropped.map(\.name), ["пізно"])
        XCTAssertEqual(page.loops.map(\.name), ["рано"])
        XCTAssertEqual(page.sources, [ScanRef(scanID: s1, systems: 0..<2), ScanRef(scanID: s2, systems: 2..<3)])

        _ = page.applyRecognized(piece: piece("A", systems: 5), questions: [])
        XCTAssertEqual(page.sources, [ScanRef(scanID: s1, systems: 0..<2), ScanRef(scanID: s2, systems: 2..<5)])

        _ = page.applyRecognized(piece: piece("A", systems: 1), questions: [])
        XCTAssertEqual(page.sources, [ScanRef(scanID: s1, systems: 0..<1), ScanRef(scanID: s2, systems: 1..<1)])
    }
}
