import Foundation

/// Гучності двох джерел програвача, 0…1.
public struct Gains: Equatable, Sendable {
    public var notes: Float
    public var metronome: Float

    public init(notes: Float = 1, metronome: Float = 1) {
        self.notes = notes
        self.metronome = metronome
    }
}

/// Помічники програвача, що не залежать від аудіорушія.
public enum Playback {
    /// Темп, з яким грає п'єса без вказаного темпу (`Piece.tempo == 0`).
    public static let defaultTempo = 80
    /// Межі множника швидкості (50…150 %).
    public static let speedRange: ClosedRange<Double> = 0.5...1.5
    public static let noNotesReason = "Тут немає розпізнаних нот, тому грати нічого."

    /// Чому сторінку не можна програти, або `nil`, якщо можна.
    public static func unavailableReason(sheet: Sheet?) -> String? {
        guard let sheet, sheet.hasNotes else { return noNotesReason }
        return nil
    }

    /// Темп п'єси або `defaultTempo`, якщо він не вказаний.
    public static func effectiveTempo(piece: Piece) -> Int {
        piece.tempo > 0 ? piece.tempo : defaultTempo
    }

    /// Межі темпу, який можна вказати вручну, кнопками чи тапами.
    public static let tempoRange: ClosedRange<Int> = 20...300

    /// Темп у межах `tempoRange`.
    public static func clampedTempo(_ bpm: Int) -> Int {
        min(max(bpm, tempoRange.lowerBound), tempoRange.upperBound)
    }

    /// Темп після кнопки «−5», «−1», «+1» чи «+5»: обрізається до `tempoRange`.
    public static func steppedTempo(_ tempo: Int, by step: Int) -> Int {
        clampedTempo(tempo + step)
    }

    /// Темп за тапами (`TapTempo.bpm`), округлений до цілого й обрізаний до `tempoRange`. `nil`, поки тапів замало.
    public static func tapTempo(taps: [TimeInterval]) -> Int? {
        TapTempo.bpm(taps: taps).map { clampedTempo(Int($0.rounded())) }
    }

    /// Темп в аркуші не вказаний: програвач грає в `defaultTempo` і пропонує вказати справжній (SC-16).
    public static func needsTempoPrompt(piece: Piece) -> Bool {
        piece.tempo == 0
    }

    /// Доля, що звучить зараз:
    /// `startBeat + max(0, framesRendered − countInFrames − latencyFrames) / sampleRate · tempo · speed / 60`.
    /// Під час відліку й поки перші кадри ще в дорозі до динаміка, позиція стоїть на `startBeat`.
    public static func beat(startBeat: Double, framesRendered: Int64, countInFrames: Int, latencyFrames: Int,
                            sampleRate: Double, tempo: Int, speed: Double) -> Double {
        let played = max(0, framesRendered - Int64(countInFrames) - Int64(latencyFrames))
        return startBeat + Double(played) / sampleRate * Double(max(1, tempo)) * (speed > 0 ? speed : 1) / 60
    }
}

/// Мікшер програвача: грає `PlaybackSchedule` синтезом щипка (`PluckSynth`) і клацаннями (`Click`).
///
/// Усе, що потрібно для рендеру, виділяється в `init`. `render(into:frames:)` не алокує, не блокує
/// й не друкує, тож його викликає render-блок аудіопотоку. Ноти й клацання рендеряться в окремі буфери
/// і змішуються з `Gains`. Гучності й перемикач метронома лежать у сирій пам'яті як `Float`: головний потік
/// пише їх будь-коли, render-блок читає раз на виклик (вирівняне 32-бітне читання не рветься).
/// Лічильник `framesRendered` — сирий `Int64`, який пише лише render-блок, а читає головний потік.
///
/// Кадр 0 — момент старту. Перші `countInFrames` кадрів звучить лише відлік, далі — тіло п'єси довжиною
/// `lengthFrames`. З `loop` тіло повторюється (`кадр mod lengthFrames`) без відліку, без цього після кінця — тиша.
/// `LapPlan` (цикл із розгоном) — кілька таких тіл поспіль, кожне у своєму темпі й зі своєю кількістю кіл.
public final class PlaybackRenderer {
    private struct NoteEvent {
        var frame: Int
        var string: Int
        var frequency: Double
        var velocity: Float
    }

    private struct ClickEvent {
        var frame: Int
        var accent: Bool
    }

    /// Тіло одного темпу з подіями у кадрах від свого початку, відсортованими за кадром.
    private struct Body {
        var notes: UnsafeMutablePointer<NoteEvent>
        var noteCount: Int
        var clicks: UnsafeMutablePointer<ClickEvent>
        var clickCount: Int
        var length: Int
        /// 0 — без кінця.
        var laps: Int
    }

    /// Найбільший шматок, який рендериться за раз; довші запити діляться на шматки.
    public let maxFrames: Int
    public let countInFrames: Int
    public let lengthFrames: Int
    public let loop: Bool

    private let synth: PluckSynth
    private let click: Click
    private let clickLength: Int
    private let bodies: UnsafeMutablePointer<Body>
    private let bodyCount: Int
    // Клацання відліку з кадрами від старту.
    private let countInClicks: UnsafeMutablePointer<ClickEvent>
    private let countInCount: Int
    private let noteBuffer: UnsafeMutablePointer<Float>
    private let clickBuffer: UnsafeMutablePointer<Float>
    /// [ноти, метроном, метроном увімкнено (0/1)].
    private let controls: UnsafeMutablePointer<Float>
    private let counter: UnsafeMutablePointer<Int64>

    // Стан render-потоку.
    private var position = 0
    private var bodyIndex = 0
    /// Кадр (без відліку), з якого почалося поточне тіло.
    private var bodyStart = 0
    private var lap = 0
    private var noteIndex = 0
    private var clickIndex = 0
    private var countInIndex = 0

    /// - Parameters:
    ///   - metronome: клацання на кожну долю тіла; відлік звучить незалежно від нього.
    ///   - loop: повторювати тіло без кінця (цикл фази 7).
    public convenience init(schedule: PlaybackSchedule, gains: Gains = Gains(), metronome: Bool = false, loop: Bool = false,
                            maxFrames: Int = 4_096, seed: UInt64 = 0x9E37_79B9_7F4A_7C15) {
        self.init(bodies: [(schedule, loop && schedule.lengthFrames > 0 ? nil : 1)], gains: gains, metronome: metronome,
                  maxFrames: maxFrames, seed: seed)
    }

    /// Цикл із розгоном: відрізки плану звучать поспіль, останній — без кінця.
    public convenience init(plan: LapPlan, gains: Gains = Gains(), metronome: Bool = false,
                            maxFrames: Int = 4_096, seed: UInt64 = 0x9E37_79B9_7F4A_7C15) {
        self.init(bodies: plan.stages.map { ($0.schedule, $0.schedule.lengthFrames > 0 ? $0.laps : 1) }, gains: gains, metronome: metronome,
                  maxFrames: maxFrames, seed: seed)
    }

    /// Відлік береться з першого розкладу. `laps == nil` — без кінця.
    private init(bodies items: [(schedule: PlaybackSchedule, laps: Int?)], gains: Gains, metronome: Bool, maxFrames: Int, seed: UInt64) {
        let schedule = items[0].schedule
        self.maxFrames = max(1, maxFrames)
        countInFrames = max(0, schedule.countInFrames)
        lengthFrames = max(0, schedule.lengthFrames)
        loop = items[items.count - 1].laps == nil
        synth = PluckSynth(sampleRate: schedule.sampleRate, seed: seed)
        click = Click(sampleRate: schedule.sampleRate)
        clickLength = click.length

        (bodies, bodyCount) = Self.copy(items.map { schedule, laps in
            let start = schedule.countInFrames
            let (notes, noteCount) = Self.copy(schedule.notes.compactMap { note -> NoteEvent? in
                guard let open = Fretboard.openMIDI(string: note.string) else { return nil }
                return NoteEvent(frame: note.frame - start, string: note.string,
                                 frequency: Fretboard.frequency(midi: open + note.fret), velocity: note.velocity)
            }.sorted { $0.frame < $1.frame })
            let (clicks, clickCount) = Self.copy(schedule.clicks.map { ClickEvent(frame: $0.frame - start, accent: $0.accent) }
                .sorted { $0.frame < $1.frame })
            return Body(notes: notes, noteCount: noteCount, clicks: clicks, clickCount: clickCount,
                        length: max(0, schedule.lengthFrames), laps: laps ?? 0)
        })
        let countInEvents = schedule.countInClicks.map { ClickEvent(frame: $0.frame, accent: $0.accent) }
            .sorted { $0.frame < $1.frame }
        (countInClicks, countInCount) = Self.copy(countInEvents)

        noteBuffer = .allocate(capacity: self.maxFrames)
        noteBuffer.initialize(repeating: 0, count: self.maxFrames)
        clickBuffer = .allocate(capacity: self.maxFrames)
        clickBuffer.initialize(repeating: 0, count: self.maxFrames)
        controls = .allocate(capacity: 3)
        controls.initialize(repeating: 0, count: 3)
        counter = .allocate(capacity: 1)
        counter.initialize(to: 0)
        self.gains = gains
        self.metronome = metronome
    }

    deinit {
        for buffer in [noteBuffer, clickBuffer] {
            buffer.deinitialize(count: maxFrames)
            buffer.deallocate()
        }
        for index in 0..<bodyCount {
            bodies[index].notes.deinitialize(count: bodies[index].noteCount)
            bodies[index].notes.deallocate()
            bodies[index].clicks.deinitialize(count: bodies[index].clickCount)
            bodies[index].clicks.deallocate()
        }
        bodies.deinitialize(count: bodyCount)
        bodies.deallocate()
        countInClicks.deinitialize(count: countInCount)
        countInClicks.deallocate()
        controls.deinitialize(count: 3)
        controls.deallocate()
        counter.deinitialize(count: 1)
        counter.deallocate()
    }

    private static func copy<T>(_ items: [T]) -> (UnsafeMutablePointer<T>, Int) {
        let pointer = UnsafeMutablePointer<T>.allocate(capacity: max(1, items.count))
        _ = UnsafeMutableBufferPointer(start: pointer, count: items.count).initialize(from: items)
        return (pointer, items.count)
    }

    /// Гучності нот і метронома; зміна діє з наступного блоку, без перебудови розкладу.
    public var gains: Gains {
        get { Gains(notes: controls[0], metronome: controls[1]) }
        set {
            controls[0] = max(0, newValue.notes)
            controls[1] = max(0, newValue.metronome)
        }
    }

    /// Клацання на кожну долю тіла п'єси; зміна діє з наступного блоку.
    public var metronome: Bool {
        get { controls[2] != 0 }
        set { controls[2] = newValue ? 1 : 0 }
    }

    /// Скільки кадрів відрендерено від старту, разом з відліком.
    public var framesRendered: Int64 { counter.pointee }

    /// Без циклу: тіло п'єси повністю відрендерене.
    public var isFinished: Bool { !loop && position >= countInFrames + lengthFrames }

    /// Записує (а не додає) `frames` кадрів суміші в `buffer`. Без алокацій і блокувань.
    public func render(into buffer: UnsafeMutablePointer<Float>, frames: Int) {
        guard frames > 0 else { return }
        let notesGain = controls[0], metronomeGain = controls[1]
        let metronomeOn = controls[2] != 0
        var done = 0
        while done < frames {
            let chunk = min(frames - done, maxFrames)
            noteBuffer.update(repeating: 0, count: chunk)
            clickBuffer.update(repeating: 0, count: chunk)
            renderChunk(chunk, metronome: metronomeOn)
            let out = buffer + done
            for i in 0..<chunk { out[i] = noteBuffer[i] * notesGain + clickBuffer[i] * metronomeGain }
            done += chunk
            position += chunk
            counter.pointee = Int64(position)
        }
    }

    // MARK: - Private (render-потік)

    /// Рендерить кадри `position..<position + count` у `noteBuffer`/`clickBuffer` з нуля.
    /// Шматок ділиться на межі відліку й кола, щоб усередині кожної частини час тіла йшов рівно.
    private func renderChunk(_ count: Int, metronome: Bool) {
        var offset = 0
        while offset < count {
            let frame = position + offset
            if frame < countInFrames {
                let length = min(count - offset, countInFrames - frame)
                renderClicks(countInClicks, countInCount, index: &countInIndex, from: frame, frames: length,
                             into: clickBuffer + offset, audible: true)
                synth.render(into: noteBuffer + offset, frames: length)
                offset += length
                continue
            }
            var body = frame - countInFrames - bodyStart
            while bodyIndex < bodyCount - 1, body >= bodies[bodyIndex].length * bodies[bodyIndex].laps {
                // Наступний темп: його тіло починається в тому самому кадрі, де закінчилося попереднє.
                bodyStart += bodies[bodyIndex].length * bodies[bodyIndex].laps
                body = frame - countInFrames - bodyStart
                bodyIndex += 1
                lap = 0
                noteIndex = 0
                clickIndex = 0
            }
            let lengthFrames = bodies[bodyIndex].length
            var length = count - offset
            if bodies[bodyIndex].laps == 0 || bodyIndex < bodyCount - 1 {
                let current = body / lengthFrames
                body -= current * lengthFrames
                if current != lap {
                    // Нове коло: розклад знову з початку.
                    lap = current
                    noteIndex = 0
                    clickIndex = 0
                }
                length = min(length, lengthFrames - body)
            }
            renderClicks(bodies[bodyIndex].clicks, bodies[bodyIndex].clickCount, index: &clickIndex, from: body, frames: length,
                         into: clickBuffer + offset, audible: metronome)
            renderNotes(from: body, frames: length, into: noteBuffer + offset)
            offset += length
        }
    }

    /// Щипки в точному кадрі: вікно ділиться на під-вікна до наступної ноти.
    private func renderNotes(from start: Int, frames: Int, into buffer: UnsafeMutablePointer<Float>) {
        let notes = bodies[bodyIndex].notes, noteCount = bodies[bodyIndex].noteCount
        var offset = 0
        while offset < frames {
            let now = start + offset
            while noteIndex < noteCount, notes[noteIndex].frame <= now {
                let note = notes[noteIndex]
                synth.pluck(string: note.string, frequency: note.frequency, velocity: note.velocity)
                noteIndex += 1
            }
            var next = frames
            if noteIndex < noteCount { next = min(frames, notes[noteIndex].frame - start) }
            synth.render(into: buffer + offset, frames: next - offset)
            offset = next
        }
    }

    /// Клацання, що звучать у вікні `start..<start + frames` (у тому самому відліку часу, що й `list`).
    /// Клацання, розпочате в попередньому вікні, продовжується; `audible == false` лише просуває курсор.
    private func renderClicks(_ list: UnsafeMutablePointer<ClickEvent>, _ count: Int, index: inout Int,
                              from start: Int, frames: Int, into buffer: UnsafeMutablePointer<Float>, audible: Bool) {
        while index < count, list[index].frame + clickLength <= start { index += 1 }
        guard audible else { return }
        var i = index
        while i < count, list[i].frame < start + frames {
            click.render(accent: list[i].accent, into: buffer, frames: frames, offset: start - list[i].frame)
            i += 1
        }
    }
}
