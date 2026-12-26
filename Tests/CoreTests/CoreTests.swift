import XCTest
@testable import Core

final class CoreTests: XCTestCase {
    private func fixture(_ name: String) throws -> Sheet {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name).json")
        return try JSONDecoder().decode(Sheet.self, from: Data(contentsOf: url))
    }

    private func points(_ mark: Mark) -> [CGPoint] {
        switch mark {
        case let .line(a, b, _): return [a, b]
        case let .fill(r, _), let .frame(r, _, _), let .ellipse(r):
            return [r.origin, CGPoint(x: r.maxX, y: r.maxY)]
        case let .path(steps, _):
            return steps.flatMap { step -> [CGPoint] in
                switch step {
                case let .move(p), let .line(p): return [p]
                case let .curve(_, _, p): return [p]
                case .close: return []
                }
            }
        case let .text(_, p, _, _, _): return [p]
        }
    }

    private func assertInside(_ pages: [[Mark]], file: StaticString = #filePath, line: UInt = #line) {
        let area = CGRect(origin: .zero, size: ScoreLayout.pageSize).insetBy(dx: 28, dy: 28)
        for mark in pages.joined() {
            for p in points(mark) { XCTAssertTrue(area.contains(p), "\(mark)", file: file, line: line) }
        }
    }

    func testSampleFitsOnePageAndKeepsEveryDigit() throws {
        let sheet = try fixture("sample")
        let pages = ScoreLayout.pages(for: sheet)
        XCTAssertEqual(pages.count, 1)
        assertInside(pages)
        let notes = sheet.pieces.flatMap(\.systems).flatMap(\.measures).flatMap(\.events).flatMap(\.notes)
        let texts = pages[0].compactMap { mark -> String? in
            if case let .text(t, _, _, true, .middle) = mark, Int(t) != nil { return t }
            return nil
        }
        XCTAssertEqual(texts.count, notes.count + 2) // + розмір 4/4
        XCTAssertEqual(sheet.chords, ["C", "Am", "F", "G"])
        XCTAssertTrue(sheet.rhythmWarnings().isEmpty)
    }

    func testAllMarksStayInside() throws {
        assertInside(ScoreLayout.pages(for: try fixture("all-marks")))
    }

    func testLongSheetFlowsToMorePages() throws {
        var sheet = try fixture("sample")
        sheet.pieces = Array(repeating: sheet.pieces[0], count: 4)
        let pages = ScoreLayout.pages(for: sheet)
        XCTAssertGreaterThan(pages.count, 1)
        XCTAssertFalse(pages.contains { $0.isEmpty })
        assertInside(pages)
    }

    func testEmptyAndCrowdedInputDoesNotCrash() {
        assertInside(ScoreLayout.pages(for: Sheet(pieces: [])))
        let empty = Piece(title: "x", systems: [System(measures: []), System(measures: [Measure([])])])
        assertInside(ScoreLayout.pages(for: Sheet(pieces: [empty])))
        let crowded = System(measures: (0..<8).map { _ in Measure((0..<16).map { _ in Event([Note(1, "12")], .sixteenth, beam: .middle) }) })
        assertInside(ScoreLayout.pages(for: Sheet(pieces: [Piece(title: String(repeating: "Довга назва ", count: 20), systems: [crowded])])))
    }

    func testWrongRhythmIsReported() {
        let ok = Measure([Event([Note(1, "0")], .whole)])
        let bad = Measure([Event([Note(1, "0")], .half)])
        let sheet = Sheet(pieces: [Piece(title: "T", systems: [System(measures: [ok, bad, ok])])])
        XCTAssertEqual(sheet.rhythmWarnings().count, 1)
    }

    func testDecodingDropsImpossibleStrings() throws {
        let json = #"{"pieces":[{"title":"T","systems":[{"measures":[{"events":[{"notes":[{"string":7,"fret":"1"},{"string":2,"fret":"3"}],"duration":"quarter"}]}]}]}]}"#
        let sheet = try JSONDecoder().decode(Sheet.self, from: Data(json.utf8))
        XCTAssertEqual(sheet.pieces[0].systems[0].measures[0].events[0].notes, [Note(2, "3")])
    }

    // MARK: Пошук

    func testSearch() {
        let book = Notebook(pages: [
            Page(title: "G Blues", knownChords: ["G7", "C7"], knownTempos: [120]),
            Page(title: "Hold For Two", tags: ["Ліги"], note: "Спитати вчителя", knownChords: ["Em7", "Am7"], knownTempos: [150]),
            Page(title: "Chord Play", knownChords: ["C", "Dm"]),
        ])
        func find(_ q: String) -> [Int] { book.search(q).map(\.number) }
        XCTAssertEqual(find(""), [1, 2, 3])
        XCTAssertEqual(find("blues"), [1])
        XCTAssertEqual(find("am"), [2])
        XCTAssertEqual(find("150"), [2])
        XCTAssertEqual(find("ЛІГИ"), [2])
        XCTAssertEqual(find("вчителя em7"), [2])
        XCTAssertEqual(find("blues dm"), [])
    }

    func testRecognitionKeepsEditedTitle() {
        let piece = Piece(title: "A", systems: [])
        var page = Page(title: "Нова сторінка")
        page.apply(piece: piece, questions: [])
        XCTAssertEqual(page.title, "A")
        page.title = "Моє"; page.titleEdited = true
        page.apply(piece: Piece(title: "B", systems: []), questions: [])
        XCTAssertEqual(page.title, "Моє")
    }

    func testNotebookRoundTrip() throws {
        let sample = try fixture("sample")
        let book = Notebook(pages: [Page(title: "G", piece: sample.pieces[0], questions: sample.questions)], seeded: true)
        let back = try JSONDecoder().decode(Notebook.self, from: JSONEncoder().encode(book))
        XCTAssertEqual(back.pages[0].sheet, book.pages[0].sheet)
        XCTAssertEqual(back.version, 2)
        XCTAssertTrue(back.seeded)
    }

    func testContentsPages() {
        XCTAssertEqual(ContentsLayout.pages(titles: Array(repeating: "x", count: 35), starts: Array(1...35)).count, 2)
        XCTAssertEqual(ContentsLayout.pageCount(for: 35), 2)
        XCTAssertEqual(ContentsLayout.pages(titles: [], starts: []).count, ContentsLayout.pageCount(for: 0))
    }

    // MARK: Claude API

    func testRequestBody() throws {
        let body = try ClaudeProtocol.body(jpeg: Data([1, 2, 3]), current: fixture("sample"), correction: "такт 2")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["stream"] as? Bool, true)
        // Кожне поле моделі є у схемі, інакше Claude не зможе його повернути.
        let text = String(decoding: try JSONSerialization.data(withJSONObject: ClaudeProtocol.schema), as: UTF8.self)
        let event = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Event([], .whole))) as! [String: Any]
        let measure = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Measure([]))) as! [String: Any]
        let piece = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Piece(title: "", systems: []))) as! [String: Any]
        for key in Array(event.keys) + Array(measure.keys) + Array(piece.keys) { XCTAssertTrue(text.contains("\"\(key)\""), key) }
    }

    private func stream(_ text: String, stop: String, end: Bool = true) throws -> ClaudeProtocol.StreamReader {
        var reader = ClaudeProtocol.StreamReader()
        func send(_ object: [String: Any]) throws {
            try reader.read(line: "data: " + String(decoding: JSONSerialization.data(withJSONObject: object), as: UTF8.self))
        }
        try reader.read(line: "event: ping")
        try send(["type": "content_block_start", "index": 0, "content_block": ["type": "thinking", "thinking": ""]])
        try send(["type": "content_block_start", "index": 1, "content_block": ["type": "text", "text": ""]])
        let half = text.index(text.startIndex, offsetBy: text.count / 2)
        for part in [text[..<half], text[half...]] {
            try send(["type": "content_block_delta", "index": 1, "delta": ["type": "text_delta", "text": String(part)]])
        }
        try send(["type": "message_delta", "delta": ["stop_reason": stop]])
        if end { try send(["type": "message_stop"]) }
        return reader
    }

    func testStream() throws {
        let sheet = try fixture("sample")
        let json = String(decoding: try JSONEncoder().encode(sheet), as: UTF8.self)
        XCTAssertEqual(try stream(json, stop: "end_turn").sheet(), sheet)
        func failure(_ reader: ClaudeProtocol.StreamReader) -> ClaudeProtocol.Failure? {
            do { _ = try reader.sheet(); return nil } catch { return error as? ClaudeProtocol.Failure }
        }
        XCTAssertEqual(failure(try stream(json, stop: "max_tokens")), .tooLong)
        XCTAssertEqual(failure(try stream(json, stop: "refusal")), .refused)
        XCTAssertEqual(failure(try stream(json, stop: "schema_enforcement_failed")), .unreadable)
        XCTAssertEqual(failure(try stream(json, stop: "end_turn", end: false)), .unreadable)
        XCTAssertEqual(failure(try stream(#"{"pieces":[],"questions":["Це кіт."]}"#, stop: "end_turn")), .noTabs("Це кіт."))
    }

    func testErrors() {
        func f(_ s: Int, _ t: String, _ m: String = "m") -> ClaudeProtocol.Failure {
            ClaudeProtocol.failure(status: s, body: Data(#"{"error":{"type":"\#(t)","message":"\#(m)"}}"#.utf8))
        }
        XCTAssertEqual(f(401, "authentication_error"), .badKey)
        XCTAssertEqual(f(529, "overloaded_error"), .busy)
        XCTAssertEqual(f(400, "invalid_request_error", "Your credit balance is too low"), .noCredit)
        XCTAssertEqual(f(400, "invalid_request_error", "bad"), .server("bad"))
        var reader = ClaudeProtocol.StreamReader()
        XCTAssertThrowsError(try reader.read(line: #"data: {"type":"error","error":{"type":"overloaded_error","message":"x"}}"#)) {
            XCTAssertEqual($0 as? ClaudeProtocol.Failure, .busy)
        }
    }
}
