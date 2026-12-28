import Foundation

/// «Розгін» циклу: темп починається з частки оригіналу й зростає кожні кілька повторів, доки не дійде до 100 %.
/// Зберігається разом із циклом (`LoopRange.ramp`).
public struct TempoRamp: Codable, Equatable, Sendable {
    /// Відсоток від оригінального темпу, з якого починати.
    public var start: Int
    /// На скільки відсотків оригіналу темп зростає щоразу.
    public var step: Int
    /// Скільки повторів циклу грає кожен темп.
    public var repeats: Int

    public init(start: Int = 60, step: Int = 5, repeats: Int = 4) {
        self.start = start
        self.step = step
        self.repeats = repeats
    }

    public static let startChoices = [40, 50, 60, 70, 80, 90]
    public static let stepChoices = [2, 5, 10, 15, 20]
    public static let repeatChoices = [1, 2, 3, 4, 6, 8]

    /// Усі сходинки від початку до 100. Значення з чужого файлу обрізаються до розумних меж.
    public var percents: [Int] {
        Array(stride(from: min(max(start, 10), 100), to: 100, by: min(max(step, 1), 100))) + [100]
    }

    public var laps: Int { min(max(repeats, 1), 99) }

    public static func tempo(percent: Int, original: Int) -> Int {
        Playback.clampedTempo(Int((Double(original) * Double(percent) / 100).rounded()))
    }
}

/// Де зараз розгін: сходинка в `TempoRamp.percents` і повтор на ній, обидва з 0.
public struct RampProgress: Equatable, Sendable {
    public var stage: Int
    public var lap: Int

    public init(stage: Int = 0, lap: Int = 0) {
        self.stage = stage
        self.lap = lap
    }
}

/// Відрізок гри в одному темпі: `laps` однакових кіл циклу поспіль.
public struct LapStage: Equatable, Sendable {
    public var schedule: PlaybackSchedule
    /// `nil` — без кінця.
    public var laps: Int?
    /// Доля циклу, з якої починається коло: не нуль лише в першому, неповному колі.
    public var startBeat: Double
    public var tempo: Int
    /// Сходинка й повтор, на які припадає перше коло відрізка.
    public var progress: RampProgress

    /// Довжина відрізка в кадрах; `nil` — без кінця.
    public var frames: Int64? { laps.map { Int64($0) * Int64(schedule.lengthFrames) } }
}

/// Цикл із розгоном, розкладений на відрізки. Темп міняється точно на межі кола: наступний відрізок починається
/// в кадрі, де закінчився попередній, тож зазору немає.
public struct LapPlan: Equatable, Sendable {
    public struct Position: Equatable, Sendable {
        public var stage: Int
        public var beat: Double
        public var progress: RampProgress
        /// Скільки повних чи неповних кіл уже пройдено від старту.
        public var lapsDone: Int
    }

    public let stages: [LapStage]

    /// - Parameters:
    ///   - progress: звідки продовжити (після паузи чи перемотування).
    ///   - startBeat: доля циклу, з якої почати; перше коло тоді коротше, але рахується як повтор.
    public init(ramp: TempoRamp, from progress: RampProgress = RampProgress(), timeline: Timeline, original: Int, speed: Double = 1,
                sampleRate: Double = 48_000, countIn: Bool = false, startBeat: Double = 0) {
        let percents = ramp.percents, last = percents.count - 1
        let first = min(max(progress.stage, 0), last)
        let start = startBeat > 1e-9 && startBeat < timeline.totalBeats - 1e-9 ? startBeat : 0
        var stages: [LapStage] = []

        func add(_ step: Int, lap: Int, laps: Int?, from beat: Double = 0) {
            let tempo = TempoRamp.tempo(percent: percents[step], original: original)
            let schedule = PlaybackSchedule.make(timeline: timeline, tempo: tempo, speed: speed, sampleRate: sampleRate,
                                                 countIn: countIn && stages.isEmpty, startBeat: beat)
            stages.append(LapStage(schedule: schedule, laps: laps, startBeat: beat, tempo: tempo, progress: RampProgress(stage: step, lap: lap)))
        }

        for step in first...last {
            var lap = step == first ? min(max(progress.lap, 0), step == last ? .max : ramp.laps - 1) : 0
            if step == first, start > 0 {
                add(step, lap: lap, laps: 1, from: start)
                lap += lap == .max ? 0 : 1
            }
            if step == last {
                add(step, lap: lap, laps: nil)
            } else if lap < ramp.laps {
                add(step, lap: lap, laps: ramp.laps - lap)
            }
        }
        self.stages = stages
    }

    public var countInFrames: Int { stages[0].schedule.countInFrames }

    /// Кадр тіла (без відліку), з якого починається відрізок `index`.
    public func startFrame(of index: Int) -> Int64 {
        stages[..<index].reduce(0) { $0 + ($1.frames ?? 0) }
    }

    /// Що звучить у кадрі тіла `frame`.
    public func position(atBodyFrame frame: Int64) -> Position {
        var rest = max(0, frame), done = 0, index = 0
        while index < stages.count - 1, let frames = stages[index].frames, rest >= frames {
            rest -= frames
            done += stages[index].laps ?? 0
            index += 1
        }
        let stage = stages[index], length = Int64(max(1, stage.schedule.lengthFrames))
        let lap = Int(rest / length)
        let beat = stage.startBeat + Double(rest % length) / stage.schedule.framesPerBeat
        return Position(stage: index, beat: beat, progress: RampProgress(stage: stage.progress.stage, lap: stage.progress.lap + lap),
                        lapsDone: done + lap)
    }
}
