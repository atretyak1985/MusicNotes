import Foundation

/// Щипок струни в точному кадрі.
public struct ScheduledNote: Equatable, Sendable {
    public var frame: Int
    /// Кадр, у який подія закінчується (початок наступної події на тій самій долі).
    public var endFrame: Int
    /// 1 — найтонша струна.
    public var string: Int
    public var fret: Int
    /// 0…1.
    public var velocity: Float
    /// Індекс у `Timeline.events`.
    public var event: Int
}

/// Клацання метронома або відліку.
public struct ScheduledClick: Equatable, Sendable {
    public var frame: Int
    /// Перша доля такту.
    public var accent: Bool
}

/// Timeline, переведений у кадри для заданих темпу, швидкості й частоти дискретизації.
///
/// `frame = countInFrames + round((beat − startBeat) · 60 / (tempo · speed) · sampleRate)`.
/// `lengthFrames` — довжина програвання без відліку; для циклу коло k зсувається на `k · lengthFrames`
/// без зазору, бо кінець останньої події рахується тією самою формулою, що й `lengthFrames`.
public struct PlaybackSchedule: Equatable, Sendable {
    public var notes: [ScheduledNote]
    /// Клацання метронома на кожну долю розміру, сильна — перша в такті.
    public var clicks: [ScheduledClick]
    /// Один такт клацань перед першою нотою; порожньо без відліку.
    public var countInClicks: [ScheduledClick]
    public var countInFrames: Int
    public var lengthFrames: Int
    public var sampleRate: Double
    /// Кадрів на одну чверть.
    public var framesPerBeat: Double

    /// Повна тривалість першого проходу разом з відліком.
    public var totalFrames: Int { countInFrames + lengthFrames }

    /// - Parameters:
    ///   - tempo: чвертей за хвилину (`♩ =`); значення менше 1 вважається 1.
    ///   - speed: множник швидкості (0.5 — удвічі повільніше); значення ≤ 0 вважається 1.
    ///   - startBeat: доля, з якої почати; події, що почалися раніше, не звучать.
    public static func make(timeline: Timeline, tempo: Int, speed: Double = 1, sampleRate: Double = 48_000,
                            countIn: Bool = false, startBeat: Double = 0) -> PlaybackSchedule {
        let effective = Double(max(1, tempo)) * (speed > 0 ? speed : 1)
        let perBeat = 60 / effective * sampleRate
        func offset(_ beats: Double) -> Int { Int((beats * perBeat).rounded()) }

        let meter = timeline.meter
        let countInFrames = countIn ? offset(meter.barBeats) : 0
        func frame(_ beat: Double) -> Int { countInFrames + offset(beat - startBeat) }
        let epsilon = 1e-9

        var notes: [ScheduledNote] = []
        for (index, event) in timeline.events.enumerated() where event.startBeat >= startBeat - epsilon {
            let start = frame(event.startBeat), end = frame(event.endBeat)
            for note in event.notes {
                guard let (fret, velocity) = parse(note.fret) else { continue }
                notes.append(ScheduledNote(frame: start, endFrame: end, string: note.string, fret: fret,
                                           velocity: velocity, event: index))
            }
        }

        var clicks: [ScheduledClick] = []
        for bar in timeline.bars where bar.endBeat > startBeat + epsilon {
            var k = 0
            while true {
                let beat = bar.startBeat + Double(k) * meter.clickBeats
                guard beat < bar.endBeat - epsilon else { break }
                if beat >= startBeat - epsilon { clicks.append(ScheduledClick(frame: frame(beat), accent: k == 0)) }
                k += 1
            }
        }

        let countInClicks = countIn
            ? (0..<meter.clicks).map { ScheduledClick(frame: offset(Double($0) * meter.clickBeats), accent: $0 == 0) }
            : []

        return PlaybackSchedule(notes: notes, clicks: clicks, countInClicks: countInClicks,
                                countInFrames: countInFrames,
                                lengthFrames: offset(max(0, timeline.totalBeats - startBeat)),
                                sampleRate: sampleRate, framesPerBeat: perBeat)
    }

    /// Лад із запису табулатури: `"5"` → 5; `"(5)"` (примарна нота) → 5 тихіше; без цифр (`"x"`) — не звучить.
    static func parse(_ fret: String) -> (Int, Float)? {
        let digits = fret.filter(\.isASCII).filter(\.isNumber)
        guard let value = Int(digits), value <= 36 else { return nil }
        return (value, fret.contains("(") ? 0.5 : 1)
    }
}
