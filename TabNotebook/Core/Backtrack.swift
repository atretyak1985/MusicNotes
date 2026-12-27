import Foundation

/// Бектрек композиції (D-9). Файл лежить у `audio/<id>.<fileExtension>` і належить одній сторінці.
public struct Backtrack: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    /// За замовчуванням — ім'я файлу без розширення.
    public var name: String
    /// `mp3`, `m4a`, `wav` або `aac`.
    public var fileExtension: String
    /// Секунда треку, з якої починається такт 1.
    public var offsetSeconds: Double
    /// Темп треку в чвертях за хвилину.
    public var bpm: Double
    /// Початок нот задано (на екрані «Де починаються ноти» або стартовим треком). Щойно доданий трек його не має.
    public var startIsSet: Bool
    /// Грати запис від початку, разом зі вступом до такту 1 (`TrackIntro`).
    public var playsIntro: Bool

    public init(id: UUID = UUID(), name: String, fileExtension: String, offsetSeconds: Double = 0, bpm: Double,
                startIsSet: Bool? = nil, playsIntro: Bool = true) {
        self.id = id
        self.name = name
        self.fileExtension = fileExtension
        self.offsetSeconds = offsetSeconds
        self.bpm = bpm
        self.startIsSet = startIsSet ?? (offsetSeconds != 0)
        self.playsIntro = playsIntro
    }

    /// `startIsSet` і `playsIntro` з'явилися у версії 1.0 (4). У старішому блокноті ненульовий початок означає,
    /// що трек уже вирівняно.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id),
                  name: try c.decode(String.self, forKey: .name),
                  fileExtension: try c.decode(String.self, forKey: .fileExtension),
                  offsetSeconds: try c.decode(Double.self, forKey: .offsetSeconds),
                  bpm: try c.decode(Double.self, forKey: .bpm),
                  startIsSet: try c.decodeIfPresent(Bool.self, forKey: .startIsSet),
                  playsIntro: try c.decodeIfPresent(Bool.self, forKey: .playsIntro) ?? true)
    }
}

// MARK: - Один годинник (D-3, SC-24…SC-26)

extension Backtrack {
    /// Межі `AVAudioUnitTimePitch.rate`.
    public static let rateRange: ClosedRange<Double> = (1.0 / 32)...32
    /// Межі темпу треку, який дають тапи й кнопки підлаштування.
    public static let bpmRange: ClosedRange<Double> = 20...300
    /// Кроки кнопок підлаштування початку такту 1 (с): −100, −10, +10, +100 мс.
    public static let offsetSteps: [Double] = [-0.1, -0.01, 0.01, 0.1]
    /// Кроки кнопок підлаштування темпу треку (уд./хв).
    public static let bpmSteps: [Double] = [-1, -0.1, 0.1, 1]
    /// Розширення, які застосунок приймає як трек.
    public static let fileExtensions: Set<String> = ["mp3", "m4a", "wav", "aac"]

    /// Секунда виходу, на яку припадає доля `beat`: `beat · 60 / (tempo · speed)`.
    public static func outputTime(beat: Double, tempo: Int, speed: Double) -> TimeInterval {
        beat * 60 / (Double(max(1, tempo)) * (speed > 0 ? speed : 1))
    }

    /// Секунда треку, на яку припадає доля `beat`: `offsetSeconds + beat · 60 / bpm`. Буває від'ємною,
    /// якщо такт 1 у треку починається раніше за сам трек.
    public func trackTime(beat: Double) -> TimeInterval {
        offsetSeconds + beat * 60 / bpm
    }

    /// Швидкість треку `tempo · speed / bpm`, обрізана до `rateRange`. Тоді `trackTime = offset + outputTime · rate`.
    /// Непридатний `bpm` (≤ 0) грає трек без зміни швидкості.
    public func rate(tempo: Int, speed: Double) -> Double {
        guard bpm > 0 else { return 1 }
        let raw = Double(max(1, tempo)) * (speed > 0 ? speed : 1) / bpm
        return min(max(raw, Self.rateRange.lowerBound), Self.rateRange.upperBound)
    }

    /// Шматок треку для кола циклу: від `trackTime(firstBeat)` тривалістю `(lastBeat − firstBeat) · 60 / bpm`.
    /// Межі можна передати в будь-якому порядку.
    public func segment(firstBeat: Double, lastBeat: Double) -> (start: TimeInterval, duration: TimeInterval) {
        let first = min(firstBeat, lastBeat), last = max(firstBeat, lastBeat)
        return (trackTime(beat: first), (last - first) * 60 / bpm)
    }

    /// Трек після кнопки підлаштування початку такту 1.
    public func nudged(offsetBy seconds: Double) -> Backtrack {
        starting(at: offsetSeconds + seconds)
    }

    /// Трек після кнопки підлаштування темпу; темп обрізається до `bpmRange`.
    public func nudged(bpmBy step: Double) -> Backtrack {
        var track = self
        track.bpm = Self.clampedBPM(bpm + step)
        return track
    }

    public static func clampedBPM(_ bpm: Double) -> Double {
        min(max(bpm, bpmRange.lowerBound), bpmRange.upperBound)
    }

    /// Долі повного проходу, що відповідають колу циклу: від першого входження такту `firstBar`
    /// тривалістю кола `loop`. Трек — запис усієї п'єси, тож коло береться з того місця, де такт звучить уперше.
    /// `nil`, якщо такту немає в повному проході.
    public static func loopBeats(timeline: Timeline, loop: Timeline, firstBar: Int) -> ClosedRange<Double>? {
        guard let start = timeline.bars.first(where: { $0.bar == firstBar })?.startBeat else { return nil }
        return start...(start + loop.totalBeats)
    }
}
