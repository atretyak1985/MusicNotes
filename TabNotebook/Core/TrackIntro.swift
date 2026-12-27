import Foundation

/// Вступ бектрека: усе, що звучить у записі до секунди, з якої починаються ноти (`offsetSeconds`).
///
/// Позиція у вступі — від'ємна доля: `−introBeats` на початку запису, 0 на такті 1. `trackTime(beat:)`,
/// `PlaybackSchedule` і `Playback.beat` рахують її тими самими формулами, що й решту п'єси, тож зміна темпу,
/// пауза й продовження у вступі окремих правил не потребують. Екран показує долю, обрізану до 0.
extension Backtrack {
    /// Коротший вступ не граємо: там нема чого слухати, зате він забрав би звичайний відлік.
    public static let shortestIntro: TimeInterval = 0.25
    /// Тиша перед секундою 0 запису. Рушій пропускає початок треку на затримку time pitch,
    /// і без запасу перше клацання запису було б обрізане.
    public static let introSilence: TimeInterval = 0.25
    /// За скільки секунд до початку нот стартує «Перевірити».
    public static let checkLead: TimeInterval = 2

    /// Чи є в записі що грати до такту 1. Межі відсікають значення з чужого файлу, на яких кадри не вмістилися б у `Int`.
    public var hasIntro: Bool {
        (Self.shortestIntro...86_400).contains(offsetSeconds) && (1...10_000).contains(bpm)
    }

    /// Довжина вступу в долях разом із `introSilence`; 0, якщо вступу немає або його вимкнено.
    public var introBeats: Double {
        playsIntro && hasIntro ? (offsetSeconds + Self.introSilence) * bpm / 60 : 0
    }

    /// Скільки секунд триває вступ у темпі `tempo · speed`: запис і вступ сповільнюються разом.
    public func introTime(tempo: Int, speed: Double) -> TimeInterval {
        Self.outputTime(beat: introBeats, tempo: tempo, speed: speed)
    }

    /// Трек, у якому ноти починаються з секунди `seconds`.
    public func starting(at seconds: TimeInterval) -> Backtrack {
        var track = self
        track.offsetSeconds = seconds
        track.startIsSet = true
        return track
    }

    /// `ноти з 0:07.4` або `не задано`.
    public var startLabel: String {
        startIsSet ? "ноти з \(Self.clock(offsetSeconds))" : "не задано"
    }

    /// `1:07.4`; від'ємний час — з мінусом.
    public static func clock(_ seconds: TimeInterval, digits: Int = 1) -> String {
        guard seconds.isFinite else { return "0:00" }
        let scale = Int(pow(10, Double(max(0, digits))))
        let units = Int((min(abs(seconds), 86_400) * Double(scale)).rounded())
        let whole = units / scale
        let fraction = digits > 0 ? "." + String(format: "%0\(digits)d", units % scale) : ""
        return (seconds < 0 && units > 0 ? "−" : "") + "\(whole / 60):" + String(format: "%02d", whole % 60) + fraction
    }
}

extension Playback {
    /// Звідки почати гру. З самого початку п'єси (доля 0) — з початку вступу; з будь-якого іншого місця,
    /// зокрема з паузи посеред вступу, — звідти ж. Цикл вступу не має.
    public static func startPosition(_ position: Double, track: Backtrack?, looping: Bool) -> Double {
        guard !looping else { return max(0, position) }
        return position == 0 ? -(track?.introBeats ?? 0) : clampedPosition(position, track: track, looping: false)
    }

    /// Позиція після зміни треку чи циклу: не раніше за початок вступу, якщо він узагалі є.
    public static func clampedPosition(_ position: Double, track: Backtrack?, looping: Bool) -> Double {
        max(position, looping ? 0 : -(track?.introBeats ?? 0))
    }

    /// Доля, яку показує курсор: увесь вступ він чекає на такті 1.
    public static func shownBeat(_ position: Double) -> Double { max(0, position) }

    /// Скільки секунд лишилося до першої ноти, або `nil`, якщо вступ уже минув.
    public static func timeToNotes(_ position: Double, tempo: Int, speed: Double) -> TimeInterval? {
        position < 0 ? Backtrack.outputTime(beat: -position, tempo: tempo, speed: speed) : nil
    }

    /// Позиція за `seconds` секунд до такту 1.
    public static func leadPosition(seconds: TimeInterval, tempo: Int, speed: Double) -> Double {
        -max(0, seconds) * Double(max(1, tempo)) * (speed > 0 ? speed : 1) / 60
    }
}

/// Обриси запису для екрана «Де починаються ноти».
public enum Waveform {
    /// У який стовпчик із `buckets` потрапляє кадр `frame` запису довжиною `length` кадрів.
    public static func bucket(frame: Int64, length: Int64, buckets: Int) -> Int {
        guard length > 0, buckets > 0 else { return 0 }
        return min(buckets - 1, max(0, Int(Double(frame) / Double(length) * Double(buckets))))
    }

    /// Піки, розтягнуті до 0…1. Тихий запис видно так само добре, як гучний; тиша лишається нулем.
    public static func normalized(_ peaks: [Float]) -> [Float] {
        guard let top = peaks.max(), top > 0.0001 else { return peaks.map { _ in 0 } }
        return peaks.map { $0 / top }
    }
}
