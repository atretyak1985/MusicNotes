import Accelerate
import Foundation

/// Висота одного звуку за алгоритмом YIN: шукає зсув, з яким сигнал найточніше повторює сам себе. Період видно й тоді,
/// коли основний тон слабший за обертони, як у басових струн через мікрофон телефону.
public struct PitchDetector: Sendable {
    public static let range: ClosedRange<Double> = 60...500
    /// Тихіше за це (середньоквадратичне) — тиша.
    static let silence: Float = 0.001
    /// Найбільша неперіодичність, 0…1, з якою звук ще вважаємо нотою.
    static let clarity: Float = 0.25
    /// Наскільки коротший період може бути гіршим за найкращий. Подвоєний період підходить так само добре,
    /// тож береться найкоротший з майже однакових.
    static let margin: Float = 0.04

    public let sampleRate: Double
    private let minLag: Int, maxLag: Int, window: Int
    /// Скільки останніх семплів потрібно для одного виміру (близько 0,1 с).
    public var sampleCount: Int { window + maxLag + 1 }

    public init(sampleRate: Double) {
        self.sampleRate = sampleRate
        minLag = max(2, Int(sampleRate / Self.range.upperBound))
        maxLag = Int((sampleRate / Self.range.lowerBound).rounded(.up))
        window = Int(sampleRate * 0.085)
    }

    /// Частота в герцах за останніми `sampleCount` семплами; `nil` — тиша, шум або замало семплів.
    public func frequency(of samples: [Float]) -> Double? {
        guard samples.count >= sampleCount else { return nil }
        let input = Array(samples.suffix(sampleCount))
        var mean: Float = 0, rms: Float = 0
        vDSP_meanv(input, 1, &mean, vDSP_Length(input.count))
        let x = input.map { $0 - mean }
        vDSP_rmsqv(x, 1, &rms, vDSP_Length(x.count))
        guard rms.isFinite, rms > Self.silence else { return nil }

        // Квадрат різниці сигналу й самого себе зі зсувом; далі — поділений на середній за менші зсуви.
        var difference = [Float](repeating: 0, count: maxLag + 2)
        x.withUnsafeBufferPointer { p in
            for lag in 1...(maxLag + 1) where lag + window <= p.count {
                vDSP_distancesq(p.baseAddress!, 1, p.baseAddress! + lag, 1, &difference[lag], vDSP_Length(window))
            }
        }
        var normalized = [Float](repeating: 1, count: maxLag + 1), sum: Float = 0
        for lag in 1...maxLag {
            sum += difference[lag]
            normalized[lag] = sum > 0 ? difference[lag] * Float(lag) / sum : 1
        }
        guard let best = normalized[minLag...maxLag].min(), best < Self.clarity,
              var lag = (minLag...maxLag).first(where: { normalized[$0] <= best + Self.margin }) else { return nil }
        while lag < maxLag, normalized[lag + 1] < normalized[lag] { lag += 1 }
        guard lag > minLag, lag < maxLag else { return nil }

        // Точніше — за найдальшим повтором, що вміщається: та сама похибка в семплах ділиться на кілька періодів.
        var period = Self.dip(difference, near: Double(lag), span: lag / 20)
        let repeats = (maxLag - lag / 20 - 1) / lag
        if repeats > 1 {
            period = Self.dip(difference, near: period * Double(repeats), span: lag / 20) / Double(repeats)
        }
        return sampleRate / period
    }

    /// Дно ями різниці біля `near`: вершина параболи, проведеної методом найменших квадратів через `span` точок з обох боків.
    /// Дно майже пласке, тож за трьома сусідніми точками його зсував би найменший шум.
    private static func dip(_ values: [Float], near: Double, span: Int) -> Double {
        let span = max(1, span)
        var center = near
        for _ in 0..<2 {
            let middle = min(max(Int(center.rounded()), span), values.count - 1 - span)
            var y = 0.0, xy = 0.0, x2 = 0.0, x4 = 0.0, x2y = 0.0
            for x in -span...span {
                let value = Double(values[middle + x]), square = Double(x * x)
                y += value
                xy += Double(x) * value
                x2 += square
                x4 += square * square
                x2y += square * value
            }
            let n = Double(2 * span + 1), curve = (n * x2y - x2 * y) / (n * x4 - x2 * x2)
            guard curve > 0 else { return center }
            center = Double(middle) + min(max(-(xy / x2) / (2 * curve), -Double(span)), Double(span))
        }
        return center
    }
}

/// Стрій EADGBE від заданої частоти A4.
public struct Tuning: Equatable, Sendable {
    public static let a4Range = 430...450
    public static let names = ["E", "B", "G", "D", "A", "E"]
    /// У цих межах струна строїть.
    public static let tolerance = 5.0

    public var a4: Int

    public init(a4: Int = 440) { self.a4 = min(max(a4, Self.a4Range.lowerBound), Self.a4Range.upperBound) }

    /// Частота відкритої струни 1…6.
    public func frequency(string: Int) -> Double {
        Double(a4) * pow(2, Double(Fretboard.openMIDI[string - 1] - 69) / 12)
    }

    /// Найближча струна й відхилення від неї в центах.
    public func reading(_ frequency: Double) -> TunerReading? {
        guard frequency > 0, frequency.isFinite else { return nil }
        return (1...6).map { TunerReading(string: $0, cents: 1_200 * log2(frequency / self.frequency(string: $0)), frequency: frequency) }
            .min { abs($0.cents) < abs($1.cents) }
    }
}

public struct TunerReading: Equatable, Sendable {
    public var string: Int
    /// Від'ємні — струна нижча, ніж треба.
    public var cents: Double
    public var frequency: Double

    public var name: String { Tuning.names[string - 1] }
    public var inTune: Bool { abs(cents) <= Tuning.tolerance }
}

/// Заспокоює стрілку: медіана останніх вимірів. Поодинокий хибний вимір нічого не міняє, а після тиші показ тримається
/// ще трохи, щоб устигнути глянути.
public struct PitchSmoother: Sendable {
    static let span = 5, needed = 3
    /// Скільки порожніх вимірів поспіль тримати останній показ (близько півтори секунди).
    static let hold = 15
    private var recent: [Double] = []
    private var misses = 0
    public private(set) var frequency: Double?

    public init() {}

    public mutating func add(_ measured: Double?) {
        guard let measured else {
            misses += 1
            if misses >= 2 { recent = [] } // нова нота не змішується з попередньою
            if misses >= Self.hold { frequency = nil }
            return
        }
        misses = 0
        recent = Array((recent + [measured]).suffix(Self.span))
        guard recent.count >= Self.needed else { return }
        frequency = recent.sorted()[recent.count / 2]
    }
}
