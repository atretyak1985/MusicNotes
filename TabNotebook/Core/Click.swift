import Foundation

/// Клацання метронома: синус 2 кГц (сильна доля) або 1.5 кГц, 15 мс, експоненційне згасання.
/// Сильна доля на +6 дБ гучніша. Хвилі обчислюються один раз в `init`, `render` не алокує.
public struct Click: Sendable {
    public static let duration = 0.015
    public static let accentFrequency = 2_000.0
    public static let beatFrequency = 1_500.0
    public static let accentGain: Float = 0.8
    /// −6 дБ від сильної долі.
    public static let beatGain: Float = accentGain / 2

    public let sampleRate: Double
    /// Довжина клацання в семплах.
    public let length: Int
    private let accentWave: [Float]
    private let beatWave: [Float]

    public init(sampleRate: Double) {
        let length = Int(sampleRate * Self.duration)
        self.sampleRate = sampleRate
        self.length = length
        accentWave = Self.wave(Self.accentFrequency, Self.accentGain, length: length, sampleRate: sampleRate)
        beatWave = Self.wave(Self.beatFrequency, Self.beatGain, length: length, sampleRate: sampleRate)
    }

    private static func wave(_ frequency: Double, _ gain: Float, length: Int, sampleRate: Double) -> [Float] {
        // До кінця клацання обвідна спадає до −60 дБ.
        let tau = duration / log(1000)
        return (0..<length).map { i in
            let t = Double(i) / sampleRate
            return gain * Float(sin(2 * .pi * frequency * t) * exp(-t / tau))
        }
    }

    /// Додає (мікшує) клацання в `buffer[0..<frames]`.
    /// `offset` — номер семпла клацання, що припадає на `buffer[0]`: `0` — клацання
    /// починається з першого кадру, від'ємне — починається на кадрі `-offset`,
    /// додатне — продовження клацання, розпочатого в попередньому блоці.
    public func render(accent: Bool, into buffer: UnsafeMutablePointer<Float>, frames: Int, offset: Int) {
        let firstFrame = max(0, -offset)
        let lastFrame = min(frames, length - offset)
        guard firstFrame < lastFrame else { return }
        if accent {
            accentWave.withUnsafeBufferPointer { Self.mix($0, into: buffer, frames: firstFrame..<lastFrame, offset: offset) }
        } else {
            beatWave.withUnsafeBufferPointer { Self.mix($0, into: buffer, frames: firstFrame..<lastFrame, offset: offset) }
        }
    }

    private static func mix(_ wave: UnsafeBufferPointer<Float>, into buffer: UnsafeMutablePointer<Float>,
                            frames: Range<Int>, offset: Int) {
        for frame in frames { buffer[frame] += wave[frame + offset] }
    }
}
