import XCTest
@testable import Core

final class TrackIntroTests: XCTestCase {
    private let rate = 48_000.0

    private func track(offset: Double = 4, bpm: Double = 120, playsIntro: Bool = true) -> Backtrack {
        Backtrack(name: "Клік", fileExtension: "m4a", offsetSeconds: offset, bpm: bpm, playsIntro: playsIntro)
    }

    private func timeline(tempo: Int = 120) -> Timeline {
        Timeline(piece: Piece(title: "П'єса", tempo: tempo, systems: [
            System(measures: (0..<4).map { Measure([Event([Note(1, String($0))], .whole)]) }),
        ]))
    }

    // MARK: Довжина вступу

    func testIntroScalesWithTempoAndSpeedLikeTheTrack() {
        let track = track()
        let silence = Backtrack.introSilence
        XCTAssertEqual(track.introTime(tempo: 120, speed: 1), 4 + silence, accuracy: 1e-9)
        XCTAssertEqual(track.introTime(tempo: 120, speed: 0.75), (4 + silence) / 0.75, accuracy: 1e-9)
        XCTAssertEqual(track.introTime(tempo: 60, speed: 1), (4 + silence) * 2, accuracy: 1e-9)
        for (tempo, speed) in [(120, 1.0), (120, 0.75), (90, 1.0), (150, 1.5)] {
            XCTAssertEqual(track.introTime(tempo: tempo, speed: speed) * track.rate(tempo: tempo, speed: speed), 4 + silence, accuracy: 1e-9)
        }
    }

    func testIntroStartsBeforeSecondZeroOfTheRecording() {
        let track = track(offset: 7.4, bpm: 96.5)
        XCTAssertEqual(track.trackTime(beat: -track.introBeats), -Backtrack.introSilence, accuracy: 1e-9)
        XCTAssertEqual(track.trackTime(beat: 0), 7.4, accuracy: 1e-12)
    }

    func testNoIntroWhenOffIsNegativeShortOrUnusable() {
        XCTAssertEqual(track(playsIntro: false).introBeats, 0)
        XCTAssertEqual(track(offset: -3).introBeats, 0)
        XCTAssertEqual(track(offset: 0).introBeats, 0)
        XCTAssertEqual(track(offset: 0.1).introBeats, 0)
        XCTAssertGreaterThan(track(offset: Backtrack.shortestIntro).introBeats, 0)
        // Значення з чужого файлу не мають довести розклад до переповнення.
        for bad in [track(offset: 1e300), track(offset: .infinity), track(offset: .nan), track(bpm: 1e300), track(bpm: 0), track(bpm: -5)] {
            XCTAssertEqual(bad.introBeats, 0)
        }
    }

    // MARK: Позиція

    func testPlayFromTheBeginningStartsWithIntro() {
        let track = track()
        XCTAssertEqual(Playback.startPosition(0, track: track, looping: false), -track.introBeats)
        XCTAssertEqual(Playback.startPosition(8, track: track, looping: false), 8, "з середини — без вступу")
        XCTAssertEqual(Playback.startPosition(0, track: nil, looping: false), 0)
        XCTAssertEqual(Playback.startPosition(0, track: self.track(playsIntro: false), looping: false), 0)
        XCTAssertEqual(Playback.startPosition(0, track: self.track(offset: -2), looping: false), 0)
    }

    func testPauseInsideIntroResumesThere() {
        XCTAssertEqual(Playback.startPosition(-3, track: track(), looping: false), -3)
        // Поки стояла пауза, вступ вимкнули або вкоротили.
        XCTAssertEqual(Playback.startPosition(-3, track: track(playsIntro: false), looping: false), 0)
        let short = track(offset: 0.5)
        XCTAssertEqual(Playback.clampedPosition(-3, track: short, looping: false), -short.introBeats)
        XCTAssertEqual(Playback.clampedPosition(5, track: short, looping: false), 5)
    }

    func testLoopHasNoIntro() {
        XCTAssertEqual(Playback.startPosition(0, track: track(), looping: true), 0)
        XCTAssertEqual(Playback.startPosition(-3, track: track(), looping: true), 0)
        XCTAssertEqual(Playback.startPosition(2, track: track(), looping: true), 2)
        XCTAssertEqual(Playback.clampedPosition(-3, track: track(), looping: true), 0)
    }

    func testCursorWaitsAtBarOneAndTimeRunsDown() {
        XCTAssertEqual(Playback.shownBeat(-3), 0)
        XCTAssertEqual(Playback.shownBeat(2.5), 2.5)
        XCTAssertEqual(try XCTUnwrap(Playback.timeToNotes(-3, tempo: 120, speed: 1)), 1.5, accuracy: 1e-12)
        XCTAssertEqual(try XCTUnwrap(Playback.timeToNotes(-3, tempo: 120, speed: 0.75)), 2, accuracy: 1e-12)
        XCTAssertNil(Playback.timeToNotes(0, tempo: 120, speed: 1))
        XCTAssertNil(Playback.timeToNotes(4, tempo: 120, speed: 1))
    }

    func testCheckStartsGivenSecondsBeforeNotes() {
        for (tempo, speed) in [(120, 1.0), (75, 1.0), (120, 0.5)] {
            let position = Playback.leadPosition(seconds: 2, tempo: tempo, speed: speed)
            XCTAssertEqual(try XCTUnwrap(Playback.timeToNotes(position, tempo: tempo, speed: speed)), 2, accuracy: 1e-9)
        }
    }

    // MARK: Розклад зі вступом

    /// Перша нота й секунда `offsetSeconds` запису припадають на той самий кадр виходу, хоч би звідки у вступі почали.
    func testFirstNoteAndStartOfNotesInTrackShareTheFrame() throws {
        let track = track(offset: 7.4, bpm: 96.5), timeline = timeline()
        for (tempo, speed) in [(120, 1.0), (120, 0.75), (90, 1.0), (63, 1.25)] {
            for position in [-track.introBeats, -5.3, -0.001, 0] {
                let schedule = PlaybackSchedule.make(timeline: timeline, tempo: tempo, speed: speed, sampleRate: rate, startBeat: position)
                let first = try XCTUnwrap(schedule.notes.first)
                let heard = (track.offsetSeconds - track.trackTime(beat: position)) / track.rate(tempo: tempo, speed: speed)
                XCTAssertEqual(Double(first.frame) / rate, heard, accuracy: 0.0001)
                XCTAssertEqual(first.frame, schedule.clicks.first?.frame, "метроном у вступі мовчить")
                XCTAssertEqual(schedule.lengthFrames - first.frame,
                               PlaybackSchedule.make(timeline: timeline, tempo: tempo, speed: speed, sampleRate: rate).lengthFrames, accuracy: 1)
                XCTAssertEqual(Playback.beat(startBeat: position, framesRendered: Int64(first.frame), countInFrames: 0, latencyFrames: 0,
                                             sampleRate: rate, tempo: tempo, speed: speed), 0, accuracy: 0.0001)
            }
        }
    }

    /// Зміна темпу посеред вступу: ті самі долі до нот, інша тривалість.
    func testTempoChangeInsideIntroKeepsTrackPosition() {
        let track = track()
        let position = Playback.beat(startBeat: -track.introBeats, framesRendered: 96_000, countInFrames: 0, latencyFrames: 0,
                                     sampleRate: rate, tempo: 120, speed: 1)
        XCTAssertEqual(track.trackTime(beat: position), 2 - Backtrack.introSilence, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(Playback.timeToNotes(position, tempo: 90, speed: 1)),
                       (4 - track.trackTime(beat: position)) / track.rate(tempo: 90, speed: 1), accuracy: 1e-9)
    }

    func testRendererIsSilentUntilNotesStart() {
        let schedule = PlaybackSchedule.make(timeline: timeline(), tempo: 120, sampleRate: rate, startBeat: -2)
        let renderer = PlaybackRenderer(schedule: schedule, metronome: true)
        var buffer = [Float](repeating: 0, count: 60_000)
        buffer.withUnsafeMutableBufferPointer { renderer.render(into: $0.baseAddress!, frames: $0.count) }
        XCTAssertNil(buffer[..<48_000].firstIndex { $0 != 0 })
        XCTAssertNotNil(buffer[48_000...].firstIndex { abs($0) > 0.01 })
    }

    /// Пастка з падіння в циклі: діапазон кадрів не буває перевернутим, хоч би де лежав початок.
    func testIntroFrameRangesAreNeverInverted() {
        for offset in [-10.0, 0.3, 4, 500] {
            let track = track(offset: offset)
            for length: Int64 in [0, 1, 48_000, 480_000] {
                let from = TrackSegment.frame(seconds: track.trackTime(beat: -track.introBeats), sampleRate: rate)
                let range = from..<max(from, length)
                let pieces = TrackSegment.split(range, fileLength: length)
                XCTAssertEqual(pieces.reduce(0) { $0 + $1.frames.count }, range.count)
            }
        }
    }

    // MARK: Дані

    func testOldTrackDecodesWithDefaults() throws {
        func decode(_ offset: String) throws -> Backtrack {
            let json = #"{"id":"6F0F6C0E-3A0B-4E4C-9C0E-1B6E5B0A0001","name":"Клік","fileExtension":"mp3","offsetSeconds":\#(offset),"bpm":118.04}"#
            return try JSONDecoder().decode(Backtrack.self, from: Data(json.utf8))
        }
        let aligned = try decode("2.687"), untouched = try decode("0")
        XCTAssertEqual(aligned.offsetSeconds, 2.687)
        XCTAssertEqual(aligned.bpm, 118.04)
        XCTAssertTrue(aligned.startIsSet)
        XCTAssertTrue(aligned.playsIntro)
        XCTAssertFalse(untouched.startIsSet, "невирівняний трек просить задати початок")
        XCTAssertEqual(untouched.introBeats, 0)
    }

    func testNewFieldsSurviveEncoding() throws {
        let track = Backtrack(name: "x", fileExtension: "wav", offsetSeconds: 0, bpm: 100, startIsSet: true, playsIntro: false)
        XCTAssertEqual(try JSONDecoder().decode(Backtrack.self, from: JSONEncoder().encode(track)), track)
    }

    func testStartAndTempoAreIndependent() {
        var page = Page(title: "П")
        let new = Backtrack(name: "x", fileExtension: "wav", bpm: 100)
        page.addBacktrack(new)
        XCTAssertFalse(page.backtracks[0].startIsSet)
        XCTAssertTrue(page.align(new.id, bpm: 90, offset: 0, startIsSet: false))
        XCTAssertFalse(page.backtracks[0].startIsSet, "змінено лише темп")
        XCTAssertTrue(page.align(new.id, bpm: 90, offset: 7.4))
        XCTAssertTrue(page.backtracks[0].startIsSet)
        XCTAssertTrue(page.setPlaysIntro(new.id, false))
        XCTAssertFalse(page.backtracks[0].playsIntro)
        XCTAssertFalse(page.setPlaysIntro(UUID(), false))
        XCTAssertTrue(new.nudged(offsetBy: 0.01).startIsSet)
        XCTAssertFalse(new.nudged(bpmBy: 1).startIsSet)
    }

    func testIntroSwitchDoesNotDuplicateTheSameStarterPage() {
        func book(_ plays: Bool) -> Notebook {
            var page = Page(title: "Стартова", hasClean: true)
            page.addBacktrack(track(playsIntro: plays))
            return Notebook(pages: [page])
        }
        var mine = book(true)
        XCTAssertTrue(mine.merge(book(false)).pages.isEmpty)
        XCTAssertEqual(mine.pages.count, 1)
        XCTAssertTrue(mine.pages[0].backtracks[0].playsIntro)
    }

    // MARK: Підписи й обриси

    func testClock() {
        XCTAssertEqual(Backtrack.clock(7.42), "0:07.4")
        XCTAssertEqual(Backtrack.clock(7.42, digits: 2), "0:07.42")
        XCTAssertEqual(Backtrack.clock(59.96), "1:00.0")
        XCTAssertEqual(Backtrack.clock(67), "1:07.0")
        XCTAssertEqual(Backtrack.clock(-0.5), "−0:00.5")
        XCTAssertEqual(Backtrack.clock(-0.01), "0:00.0")
        XCTAssertEqual(Backtrack.clock(.nan), "0:00")
        XCTAssertEqual(track(offset: 7.4).startLabel, "ноти з 0:07.4")
        XCTAssertEqual(track(offset: 0).startLabel, "не задано")
        XCTAssertEqual(track(offset: 7).starting(at: 0).startLabel, "ноти з 0:00.0")
    }

    func testWaveformBucketsStayInRange() {
        XCTAssertEqual(Waveform.bucket(frame: 0, length: 1_000, buckets: 10), 0)
        XCTAssertEqual(Waveform.bucket(frame: 999, length: 1_000, buckets: 10), 9)
        XCTAssertEqual(Waveform.bucket(frame: 5_000, length: 1_000, buckets: 10), 9)
        XCTAssertEqual(Waveform.bucket(frame: 5, length: 0, buckets: 10), 0)
        XCTAssertEqual(Waveform.normalized([0.1, 0.2, 0]), [0.5, 1, 0])
        XCTAssertEqual(Waveform.normalized([0, 0]), [0, 0])
        XCTAssertEqual(Waveform.normalized([]), [])
    }
}
