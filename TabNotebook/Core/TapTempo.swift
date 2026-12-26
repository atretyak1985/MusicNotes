import Foundation

/// Темп за тапами: медіана інтервалів, викиди понад 25 % від медіани відкидаються.
public enum TapTempo {
    public static let minimumTaps = 4
    /// Допустиме відхилення інтервалу від медіани (частка медіани).
    public static let outlierTolerance = 0.25

    /// BPM або `nil`, якщо тапів менше чотирьох чи інтервали непридатні.
    public static func bpm(taps: [TimeInterval]) -> Double? {
        period(taps: taps).map { 60 / $0 }
    }

    /// Медіанний інтервал між тапами (с) після відкидання викидів.
    static func period(taps: [TimeInterval]) -> TimeInterval? {
        guard taps.count >= minimumTaps else { return nil }
        let sorted = taps.sorted()
        let intervals = zip(sorted.dropFirst(), sorted).map { $0 - $1 }.filter { $0 > 0 }
        guard let rough = median(intervals) else { return nil }
        let kept = intervals.filter { abs($0 - rough) <= rough * outlierTolerance }
        return median(kept)
    }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let s = values.sorted()
        let mid = s.count / 2
        return s.count.isMultiple(of: 2) ? (s[mid - 1] + s[mid]) / 2 : s[mid]
    }
}

/// Вирівнювання бектрека тапами (D-11): перший тап позначає такт 1.
public enum TapAlignment {
    /// `bpm` — темп треку; `offsetSeconds` — перший тап, скоригований на медіанну сітку
    /// (середнє відхилення тапів від сітки з кроком медіанного інтервалу).
    public static func align(taps: [TimeInterval]) -> (bpm: Double, offsetSeconds: Double)? {
        guard let p = TapTempo.period(taps: taps) else { return nil }
        let sorted = taps.sorted()
        let t0 = sorted[0]
        var sum = 0.0
        var count = 0
        for t in sorted {
            let beat = ((t - t0) / p).rounded()
            let residual = t - beat * p - t0
            // Тапи, що не лягають на сітку (понад 25 % періоду), не впливають на початок.
            guard abs(residual) <= p * TapTempo.outlierTolerance else { continue }
            sum += residual
            count += 1
        }
        return (60 / p, t0 + sum / Double(max(count, 1)))
    }
}
