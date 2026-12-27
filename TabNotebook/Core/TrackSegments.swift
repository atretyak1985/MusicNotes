import Foundation

/// Шматок кола треку в кадрах файлу: звук із файлу або тиша там, де файлу немає.
public struct TrackSegment: Equatable, Sendable {
    public var frames: Range<Int64>
    public var isSilence: Bool

    public init(_ frames: Range<Int64>, isSilence: Bool) {
        self.frames = frames
        self.isSilence = isSilence
    }

    /// Ділить `range` на тишу до кадру 0, звук у межах файлу й тишу після його кінця. Шматки йдуть поспіль
    /// і разом дають рівно `range`, тож кола лишаються однакової довжини. Тиша ділиться на частини
    /// не довші за `maxSilence`: інакше довге коло поза треком просило б один величезний буфер.
    public static func split(_ range: Range<Int64>, fileLength: Int64, maxSilence: Int64 = 480_000) -> [TrackSegment] {
        let file = 0..<max(0, fileLength)
        // Кожна межа затиснута в range, тому start ≤ end завжди, хоч би де лежало коло.
        let start = min(max(file.lowerBound, range.lowerBound), range.upperBound)
        let end = max(start, min(file.upperBound, range.upperBound))
        var pieces = silence(range.lowerBound..<start, maxSilence: maxSilence)
        if start < end { pieces.append(TrackSegment(start..<end, isSilence: false)) }
        return pieces + silence(end..<range.upperBound, maxSilence: maxSilence)
    }

    /// Кадр секунди `seconds`. Нечислове значення дає 0, а завелике обрізається до доби: `Int64(_:)` на них аварійно завершується.
    public static func frame(seconds: TimeInterval, sampleRate: Double) -> Int64 {
        let day = 86_400.0
        guard seconds.isFinite, sampleRate.isFinite else { return 0 }
        return Int64((min(max(seconds, -day), day) * sampleRate).rounded())
    }

    /// На скільки секунд запису пізніше починати трек, щоб почуте збіглося з нотами попри затримку `AVAudioUnitTimePitch`.
    ///
    /// Властивість `latency` правильна лише без зміни швидкості: на половинній трек спізнювався на 63 мс, на 75 % — на 19 мс,
    /// на 150 % поспішав на 22 мс. Справжню затримку виміряно за звуком застосунку: `unity · (1,24 / rate − 0,24)` секунд виходу.
    /// - Parameter unity: `latency` на швидкості 1.
    public static func stretchLag(unity: TimeInterval, rate: Double) -> TimeInterval {
        guard unity.isFinite, rate.isFinite else { return 0 }
        return max(0, unity * (1.24 - 0.24 * rate))
    }

    private static func silence(_ range: Range<Int64>, maxSilence: Int64) -> [TrackSegment] {
        stride(from: range.lowerBound, to: range.upperBound, by: Int64.Stride(max(1, maxSilence))).map {
            TrackSegment($0..<min($0 + max(1, maxSilence), range.upperBound), isSilence: true)
        }
    }
}
