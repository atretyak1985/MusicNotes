import XCTest
@testable import Core

final class MigrationTests: XCTestCase {
    private let etude = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
    private let waltz = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
    private let photo = UUID(uuidString: "33333333-3333-4333-8333-333333333333")!
    private let starter = UUID(uuidString: "44444444-4444-4444-8444-444444444444")!
    private let lesson = UUID(uuidString: "55555555-5555-4555-8555-555555555555")!
    private var photos: [UUID] { [etude, waltz, photo, lesson] }

    private func v1Data() throws -> Data {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/notebook-v1.json")
        return try Data(contentsOf: url)
    }

    private func temporaryFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("MigrationTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    /// Тека блокнота v1: індекс, фото в корені й чисті аркуші.
    private func v1Folder() throws -> (folder: URL, index: Data) {
        let folder = try temporaryFolder()
        let index = try v1Data()
        try index.write(to: folder.appendingPathComponent("notebook.json"))
        for id in photos { try Data("jpg \(id)".utf8).write(to: folder.appendingPathComponent("\(id.uuidString).jpg")) }
        for id in [etude, waltz, starter, lesson] { try Data("pdf \(id)".utf8).write(to: folder.appendingPathComponent("\(id.uuidString).pdf")) }
        return (folder, index)
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    // MARK: Визначення версії

    func testFormatDetection() throws {
        XCTAssertEqual(try NotebookMigration.format(of: v1Data()), .v1)
        XCTAssertEqual(try NotebookMigration.format(of: Data(#"{"version":2,"pages":[],"scans":[],"seeded":true}"#.utf8)), .v2)
        XCTAssertEqual(try NotebookMigration.format(of: Data(#"{"version":3,"pages":[]}"#.utf8)), .newer(3))
        XCTAssertEqual(try NotebookMigration.format(of: Data(#"{"pages":[],"seeded":true}"#.utf8)), .v1)
        XCTAssertEqual(try NotebookMigration.format(of: Data(#"{"version":1,"pages":[]}"#.utf8)), .v1)
        XCTAssertThrowsError(try NotebookMigration.format(of: Data("not json".utf8)))
    }

    // MARK: SC-6

    func testSC6_migratesThreeKindsOfPages() throws {
        let result = try NotebookMigration.migrate(v1Data: v1Data())
        let book = result.notebook
        let pages = book.pages
        XCTAssertEqual(book.version, 2)
        XCTAssertTrue(book.seeded)
        XCTAssertEqual(pages.count, 3 + 1 + 1 + 1 + 2)

        // Сторінка з трьома п'єсами → три композиції.
        let three = Array(pages[0..<3])
        XCTAssertEqual(three[0].id, etude)
        XCTAssertEqual(Set(three.map(\.id)).count, 3)
        XCTAssertEqual(three.map(\.title), ["Етюд 1", "Етюд 2", "Етюд 1, Етюд 2 (3/3)"])
        XCTAssertEqual(three.map { $0.piece?.systems.count }, [2, 1, 1])
        XCTAssertEqual(three.map { $0.piece?.tempo }, [90, 110, 0])
        for (i, page) in three.enumerated() {
            XCTAssertEqual(page.tags, ["тест"])
            XCTAssertEqual(page.note, "н")
            XCTAssertEqual(page.sources, [ScanRef(scanID: etude, pieceIndex: i, systems: 0..<(page.piece?.systems.count ?? -1))])
            XCTAssertEqual(page.sources[0].scanID, etude)
            XCTAssertEqual(page.questions, ["Такт 2: 1 чи 3?"])
            XCTAssertTrue(page.hasClean)
            XCTAssertTrue(page.hasOriginal)
            XCTAssertFalse(page.titleEdited)
        }

        // Одна п'єса зі зміненою назвою: назва й PDF без змін.
        let one = pages[3]
        XCTAssertEqual(one.id, waltz)
        XCTAssertEqual(one.title, "Мій вальс")
        XCTAssertTrue(one.titleEdited)
        XCTAssertEqual(one.piece?.title, "Waltz")
        XCTAssertEqual(one.tags, ["вальс"])
        XCTAssertEqual(one.note, "повільно")
        XCTAssertEqual(one.sources, [ScanRef(scanID: waltz, pieceIndex: 0, systems: 0..<1)])

        // Фото без розпізнавання → одна заглушка.
        let placeholder = pages[4]
        XCTAssertEqual(placeholder.id, photo)
        XCTAssertNil(placeholder.piece)
        XCTAssertEqual(placeholder.sources.count, 1)
        XCTAssertEqual(placeholder.sources, [ScanRef(scanID: photo, pieceIndex: 0, systems: nil)])
        XCTAssertFalse(placeholder.hasClean)
        XCTAssertEqual(placeholder.title, "Сторінка 3")
        XCTAssertEqual(placeholder.note, "перемалювати")

        // Стартовий аркуш.
        let ready = pages[5]
        XCTAssertEqual(ready.id, starter)
        XCTAssertTrue(ready.sources.isEmpty)
        XCTAssertFalse(ready.hasOriginal)
        XCTAssertTrue(ready.hasClean)
        XCTAssertEqual(ready.knownChords, ["G7", "C7", "D7", "G"])
        XCTAssertEqual(ready.knownTempos, [120])
        XCTAssertEqual(ready.chords, ["G7", "C7", "D7", "G"])

        // Кілька п'єс зі зміненою назвою.
        XCTAssertEqual(pages[6].id, lesson)
        XCTAssertEqual(pages[6...7].map(\.title), ["Урок 5 · Intro", "Урок 5 · 2"])
        XCTAssertTrue(pages[6...7].allSatisfy(\.titleEdited))
        XCTAssertTrue(pages[6...7].allSatisfy { $0.tags == ["урок"] })

        // Скани: один на фото v1, id = id сторінки v1.
        XCTAssertEqual(book.scans.map(\.id), photos)
        XCTAssertTrue(book.scans.allSatisfy { $0.importIndex == 0 })
        XCTAssertEqual(Set(book.scans.map(\.importID)).count, 4)
        XCTAssertEqual(book.scans[0].createdAt, Date(timeIntervalSinceReferenceDate: 788000000))
        let scanIDs = Set(book.scans.map(\.id))
        XCTAssertTrue(pages.flatMap(\.sources).allSatisfy { scanIDs.contains($0.scanID) })
        XCTAssertTrue(pages.allSatisfy { $0.loops.isEmpty && $0.backtracks.isEmpty && $0.activeBacktrackID == nil })

        // Перемальовуються лише сторінки, що походять з кількох п'єс.
        XCTAssertEqual(result.rerender, three.map(\.id) + pages[6...7].map(\.id))
    }

    func testSC6_fileOpsKeepPhotosUntilIndexIsWritten() throws {
        let result = try NotebookMigration.migrate(v1Data: v1Data())
        let ops = result.ops
        XCTAssertEqual(ops.first, .copy(from: "notebook.json", to: "notebook.v1.json", overwrite: false))
        let copies = photos.map { FileOp.copy(from: "\($0.uuidString).jpg", to: "scans/\($0.uuidString).jpg") }
        let removes = photos.map { FileOp.remove("\($0.uuidString).jpg") }
        XCTAssertEqual(Array(ops[1...4]), copies)
        guard case let .writeIndex(data) = ops[5] else { return XCTFail("\(ops[5])") }
        XCTAssertEqual(Array(ops[6...]), removes)
        XCTAssertEqual(try JSONDecoder().decode(Notebook.self, from: data), result.notebook)
        XCTAssertEqual(try NotebookMigration.format(of: data), .v2)
    }

    func testSC6_migratedFolderKeepsEveryFile() throws {
        let (folder, index) = try v1Folder()
        let files = NotebookFiles(folder: folder)
        let result = try NotebookMigration.migrate(v1Data: index)
        var rendered: [UUID] = []
        try files.perform(result.ops) { rendered = result.rerender }
        XCTAssertEqual(rendered, result.rerender)
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("notebook.v1.json")), index)
        for id in photos {
            XCTAssertTrue(exists(files.scanURL(id)), "scans/\(id).jpg")
            XCTAssertEqual(try Data(contentsOf: files.scanURL(id)), Data("jpg \(id)".utf8))
            XCTAssertFalse(exists(folder.appendingPathComponent("\(id.uuidString).jpg")))
        }
        XCTAssertTrue(exists(files.cleanURL(starter)))
        XCTAssertTrue(exists(files.cleanURL(waltz)))
        let book = try JSONDecoder().decode(Notebook.self, from: Data(contentsOf: files.indexURL))
        XCTAssertEqual(book, result.notebook)
    }

    // MARK: SC-7

    func testSC7_interruptedMigrationLeavesV1Intact() throws {
        let (folder, original) = try v1Folder()
        let files = NotebookFiles(folder: folder)
        let first = try NotebookMigration.migrate(v1Data: original)

        // Обрив перед атомарним записом індексу (наприклад, під час малювання PDF).
        struct Interrupted: Error {}
        XCTAssertThrowsError(try files.perform(first.ops) { throw Interrupted() })
        XCTAssertEqual(try Data(contentsOf: files.indexURL), original)
        for id in photos { XCTAssertTrue(exists(folder.appendingPathComponent("\(id.uuidString).jpg"))) }

        // Усі кроки, крім запису індексу.
        try files.perform(first.ops.filter { if case .writeIndex = $0 { return false } else { return true } })
        XCTAssertEqual(try Data(contentsOf: files.indexURL), original)
        XCTAssertEqual(try NotebookMigration.format(of: Data(contentsOf: files.indexURL)), .v1)

        // Наступний запуск повторює перехід з тим самим результатом.
        let again = try NotebookMigration.migrate(v1Data: Data(contentsOf: files.indexURL))
        XCTAssertEqual(again, first)
        try files.perform(again.ops)
        XCTAssertEqual(try JSONDecoder().decode(Notebook.self, from: Data(contentsOf: files.indexURL)), first.notebook)
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("notebook.v1.json")), original)
        for id in photos { XCTAssertTrue(exists(files.scanURL(id))) }
    }

    // MARK: SC-28

    func testSC28_bookContentsListsEveryComposition() throws {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: v1Data()) as? [String: Any])
        let pages = try XCTUnwrap(object["pages"] as? [Any])
        object["pages"] = [pages[0]] // одна сторінка v1 з трьома п'єсами
        let book = try NotebookMigration.migrate(v1Data: JSONSerialization.data(withJSONObject: object)).notebook
        XCTAssertEqual(book.pages.count, 3)

        let titles = book.pages.map(\.title)
        let marks = ContentsLayout.pages(titles: titles, starts: [2, 3, 4]).joined()
        let rows = marks.compactMap { mark -> String? in
            if case let .text(text, _, _, false, .start) = mark { return text }
            return nil
        }
        XCTAssertEqual(rows, ["Етюд 1", "Етюд 2", "Етюд 1, Етюд 2 (3/3)"])
        XCTAssertEqual(rows.count, book.pages.count)
    }
}
