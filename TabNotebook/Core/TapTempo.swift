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
