import XCTest
@testable import Core

final class BacktrackTests: XCTestCase {
    private func temporaryFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("BacktrackTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func piece(measures: [Int], tempo: Int = 120) -> Piece {
        Piece(title: "П'єса", tempo: tempo, systems: measures.enumerated().map { index, count in
            System(measures: (0..<count).map { _ in Measure([Event([Note(1, String(index))], .whole)]) })
        })
    }

    private func page(measures: [Int] = [2, 2], backtracks: [Backtrack] = []) -> Page {
        var page = Page(title: "Блюз", backtracks: backtracks)
        page.apply(piece: piece(measures: measures), questions: [])
        return page
    }

    private func track(_ name: String, offset: Double = 0, bpm: Double = 120) -> Backtrack {
        Backtrack(name: name, fileExtension: "m4a", offsetSeconds: offset, bpm: bpm)
    }

    /// Пише порожній «аудіофайл» треку, щоб перевіряти лише життєвий цикл файлів.
    private func writeAudio(_ track: Backtrack, files: NotebookFiles) throws {
        let url = files.audioURL(track)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([0, 1, 2]).write(to: url)
    }

    private func audioCount(_ files: NotebookFiles) throws -> Int {
        try FileManager.default.contentsOfDirectory(atPath: files.audioFolderURL.path).count
    }

    // MARK: SC-22

    func testSC22_activeSwitchingAndNoTrack() {
        var page = page()
        let a = track("Клік"), b = track("Клік 2")

        page.addBacktrack(a)
        XCTAssertEqual(page.activeBacktrackID, a.id, "перший трек стає активним")
        page.addBacktrack(b)
        XCTAssertEqual(page.backtracks.map(\.id), [a.id, b.id])
        XCTAssertEqual(page.activeBacktrackID, a.id, "другий трек не перебиває активний")

        XCTAssertTrue(page.setActiveBacktrack(b.id))
        XCTAssertEqual(page.activeBacktrack, b)
        XCTAssertTrue(page.setActiveBacktrack(nil))
        XCTAssertNil(page.activeBacktrackID, "«Без треку»")
        XCTAssertNil(page.activeBacktrack)

        XCTAssertFalse(page.setActiveBacktrack(UUID()), "чужий id не стає активним")
        XCTAssertNil(page.activeBacktrackID)

        XCTAssertTrue(page.renameBacktrack(a.id, to: "  Мінус  "))
        XCTAssertEqual(page.backtracks[0].name, "Мінус")
        XCTAssertFalse(page.renameBacktrack(a.id, to: "   "))
        XCTAssertEqual(page.backtracks[0].name, "Мінус")
    }

    func testSC22_removingActiveResetsToNone() {
        var page = page()
        let a = track("A"), b = track("B")
        page.addBacktrack(a)
        page.addBacktrack(b)
        page.setActiveBacktrack(b.id)

        XCTAssertEqual(page.removeBacktrack(a.id), a)
        XCTAssertEqual(page.activeBacktrackID, b.id, "видалення неактивного не змінює вибір")

        XCTAssertEqual(page.removeBacktrack(b.id), b)
        XCTAssertNil(page.activeBacktrackID)
        XCTAssertTrue(page.backtracks.isEmpty)
        XCTAssertNil(page.removeBacktrack(b.id))
    }

    // MARK: SC-23

    func testSC23_deletingTrackAndPageLeavesNoAudioFiles() throws {
        let files = NotebookFiles(folder: try temporaryFolder())
        var page = page()
        let a = track("Клік"), b = track("Клік 2")
        page.addBacktrack(a)
        page.addBacktrack(b)
        try writeAudio(a, files: files)
        try writeAudio(b, files: files)
        var book = Notebook(pages: [page])
        XCTAssertEqual(try audioCount(files), 2)

        // Видалення треку.
        let removed = try XCTUnwrap(book.pages[0].removeBacktrack(b.id))
        try files.removeAudio(removed, unusedIn: book)
        XCTAssertEqual(try audioCount(files), 1)
        XCTAssertTrue(try files.unreferencedAudio(in: book).isEmpty)

        // Видалення сторінки.
        let deleted = book.pages.removeFirst()
        try files.removeUnreferencedAudio(in: book)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: files.audioFolderURL.path).count, 0)
        // Повторне видалення, коли файлів уже немає, не кидає.
        XCTAssertNoThrow(try files.removeAudio(deleted.backtracks[0], unusedIn: book))
    }

    func testSC23_mergeSplitLeaveNoOrphanAudio() throws {
        let files = NotebookFiles(folder: try temporaryFolder())
        let a = track("A"), b = track("B")
        let first = page(measures: [2, 2], backtracks: [a])
        let second = page(measures: [1, 3], backtracks: [b])
        try writeAudio(a, files: files)
        try writeAudio(b, files: files)
        var book = Notebook(pages: [first, second])

        XCTAssertNotNil(book.merge(first.id))
        XCTAssertEqual(book.pages[0].backtracks.map(\.id), [a.id, b.id])
        XCTAssertTrue(try files.unreferencedAudio(in: book).isEmpty)

        XCTAssertNotNil(book.split(first.id, atSystem: 2))
        XCTAssertEqual(book.pages.flatMap(\.backtracks).map(\.id).sorted { $0.uuidString < $1.uuidString },
                       [a.id, b.id].sorted { $0.uuidString < $1.uuidString })
        XCTAssertTrue(try files.unreferencedAudio(in: book).isEmpty)
        XCTAssertEqual(try audioCount(files), 2)

        // Файл без власника (збій посеред імпорту) знаходиться й прибирається, чужі імена не чіпаються.
        let orphan = track("Сирота")
        try writeAudio(orphan, files: files)
        try Data().write(to: files.audioFolderURL.appendingPathComponent("readme.txt"))
        XCTAssertEqual(try files.unreferencedAudio(in: book), [files.audioURL(orphan).lastPathComponent])
        try files.removeUnreferencedAudio(in: book)
        XCTAssertFalse(FileManager.default.fileExists(atPath: files.audioURL(orphan).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: files.audioURL(a).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: files.audioURL(b).path))
        XCTAssertTrue(try files.unreferencedAudio(in: book).isEmpty)
    }

    // MARK: SC-24

    func testSC24_tapsAlignTrack() throws {
        var page = page()
        let a = track("Клік", bpm: 90)
        page.addBacktrack(a)
        let taps = (0..<8).map { 2.0 + Double($0) * 0.5 }
        let alignment = try XCTUnwrap(TapAlignment.align(taps: taps))

        XCTAssertTrue(page.align(a.id, bpm: alignment.bpm, offset: alignment.offsetSeconds))

        XCTAssertEqual(page.backtracks[0].bpm, 120, accuracy: 0.5)
        XCTAssertEqual(page.backtracks[0].offsetSeconds, 2.0, accuracy: 0.02)
        XCTAssertFalse(page.align(UUID(), bpm: 100, offset: 0))
        XCTAssertFalse(page.align(a.id, bpm: 0, offset: 0), "темп треку має бути додатним")
    }

    func testSC24_alignmentStepsChangeValuesByStep() {
        let base = track("Клік", offset: 2.0, bpm: 120)

        XCTAssertEqual(base.nudged(offsetBy: 0.010).offsetSeconds, base.offsetSeconds + 0.010, accuracy: 1e-9)
        XCTAssertEqual(base.nudged(offsetBy: -0.100).offsetSeconds, base.offsetSeconds - 0.100, accuracy: 1e-9)
        XCTAssertEqual(base.nudged(bpmBy: -0.1).bpm, base.bpm - 0.1, accuracy: 1e-9)
        XCTAssertEqual(base.nudged(bpmBy: 1).bpm, base.bpm + 1, accuracy: 1e-9)
        XCTAssertEqual(base.nudged(offsetBy: 0.010).bpm, base.bpm, "зсув не змінює темп")
        XCTAssertEqual(base.nudged(bpmBy: 0.1).offsetSeconds, base.offsetSeconds, "темп не змінює зсув")

        XCTAssertEqual(Backtrack.offsetSteps, [-0.1, -0.01, 0.01, 0.1])
        XCTAssertEqual(Backtrack.bpmSteps, [-1, -0.1, 0.1, 1])

        // Темп треку не виходить за межі.
        XCTAssertEqual(track("x", bpm: Backtrack.bpmRange.lowerBound).nudged(bpmBy: -1).bpm, Backtrack.bpmRange.lowerBound)
        XCTAssertEqual(track("x", bpm: Backtrack.bpmRange.upperBound).nudged(bpmBy: 1).bpm, Backtrack.bpmRange.upperBound)
    }

    // MARK: SC-25

    func testSC25_trackAndNotesNeverDrift() {
        let track = track("Клік", offset: 2.04, bpm: 96.5)
        let tempo = 120
        for speed in [1.0, 0.7] {
            let rate = track.rate(tempo: tempo, speed: speed)
            var worst = 0.0
            for step in 0...3000 {
                let beat = Double(step) / 10 // 300 долей з кроком 0.1
                let output = Backtrack.outputTime(beat: beat, tempo: tempo, speed: speed)
                worst = max(worst, abs(track.offsetSeconds + output * rate - track.trackTime(beat: beat)))
            }
            XCTAssertLessThan(worst, 0.001, "speed \(speed)")
            XCTAssertEqual(rate, Double(tempo) * speed / track.bpm, accuracy: 1e-12)
        }
    }

    func testRateStaysInTimePitchRange() {
        XCTAssertEqual(track("x", bpm: 1).rate(tempo: 300, speed: 1.5), Backtrack.rateRange.upperBound)
        XCTAssertEqual(track("x", bpm: 1000).rate(tempo: 20, speed: 0.5), Backtrack.rateRange.lowerBound)
        XCTAssertEqual(track("x", bpm: 0).rate(tempo: 120, speed: 1), 1, "непридатний темп треку грає без зміни швидкості")
    }

    func testTrackTimeBeforeTrackStartIsNegative() {
        let t = track("x", offset: -1, bpm: 60)
        XCTAssertEqual(t.trackTime(beat: 0), -1, accuracy: 1e-12)
        XCTAssertEqual(t.trackTime(beat: 3), 2, accuracy: 1e-12)
    }

    // MARK: SC-26

    func testSC26_loopSegmentStartsAtFirstBarTrackTime() {
        let track = track("Клік", offset: 2.04, bpm: 90)
        let firstBeat = 4.0, lastBeat = 12.0

        let segment = track.segment(firstBeat: firstBeat, lastBeat: lastBeat)

        XCTAssertEqual(segment.start, track.offsetSeconds + firstBeat * 60 / track.bpm, accuracy: 1e-12)
        XCTAssertEqual(segment.duration, (lastBeat - firstBeat) * 60 / track.bpm, accuracy: 1e-12)
        // Тривалість кола треку після `rate` дорівнює тривалості кола нот.
        for speed in [1.0, 0.7] {
            let rate = track.rate(tempo: 120, speed: speed)
            XCTAssertEqual(segment.duration / rate,
                           Backtrack.outputTime(beat: lastBeat - firstBeat, tempo: 120, speed: speed), accuracy: 1e-9)
        }
        let reversed = track.segment(firstBeat: lastBeat, lastBeat: firstBeat)
        XCTAssertEqual(reversed.start, segment.start, accuracy: 1e-12)
        XCTAssertEqual(reversed.duration, segment.duration, accuracy: 1e-12)
    }

    func testSC26_loopBeatsComeFromFirstOccurrenceInFullTimeline() {
        let piece = piece(measures: [2, 2])
        let timeline = Timeline(piece: piece)
        let loop = Timeline.loop(piece: piece, firstBar: 1, lastBar: 2)
        let beats = Backtrack.loopBeats(timeline: timeline, loop: loop, firstBar: 1)
        XCTAssertEqual(beats?.lowerBound, 4)
        XCTAssertEqual(beats?.upperBound, 12)
        XCTAssertNil(Backtrack.loopBeats(timeline: timeline, loop: loop, firstBar: 99))
    }

    // MARK: Дублі

    func testDeletingADuplicateKeepsTheOtherPlayable() throws {
        let files = NotebookFiles(folder: try temporaryFolder())
        var page = page()
        let a = track("Клік"), b = track("Клік")
        page.addBacktrack(a)
        page.addBacktrack(b)
        page.addLoop(name: "Соло", firstBar: 1, lastBar: 2)
        try writeAudio(a, files: files)
        try writeAudio(b, files: files)
        var book = Notebook(pages: [page])

        // Перший трек активний: після видалення треку немає, решта сторінки така сама.
        let removed = try XCTUnwrap(book.pages[0].removeBacktrack(a.id))
        try files.removeAudio(removed, unusedIn: book)
        XCTAssertNil(book.pages[0].activeBacktrack)
        XCTAssertEqual(book.pages[0].backtracks, [b])
        XCTAssertEqual(book.pages[0].loops, page.loops)
        XCTAssertEqual(book.pages[0].piece, page.piece)
        XCTAssertFalse(FileManager.default.fileExists(atPath: files.audioURL(a).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: files.audioURL(b).path))
    }

    func testSharedFileLivesUntilTheLastReference() throws {
        let files = NotebookFiles(folder: try temporaryFolder())
        let shared = track("Клік")
        var one = page(), two = page()
        one.addBacktrack(shared)
        two.addBacktrack(shared)
        try writeAudio(shared, files: files)
        var book = Notebook(pages: [one, two])

        book.pages[0].removeBacktrack(shared.id)
        try files.removeAudio(shared, unusedIn: book)
        XCTAssertEqual(try audioCount(files), 1)
        book.pages[1].removeBacktrack(shared.id)
        try files.removeAudio(shared, unusedIn: book)
        XCTAssertEqual(try audioCount(files), 0)
    }

    func testDuplicateIsFoundByContentNotByName() throws {
        let folder = try temporaryFolder(), files = NotebookFiles(folder: folder)
        var page = page()
        let a = track("Клік")
        page.addBacktrack(a)
        try writeAudio(a, files: files)
        let same = folder.appendingPathComponent("Інша назва.m4a"), other = folder.appendingPathComponent("Клік.m4a")
        try Data([0, 1, 2]).write(to: same)
        try Data([0, 1, 3]).write(to: other)
        XCTAssertEqual(files.duplicate(of: same, in: page)?.id, a.id)
        XCTAssertNil(files.duplicate(of: other, in: page))
        XCTAssertNil(files.duplicate(of: same, in: self.page()))
    }
}
