import Foundation

/// Синтез щипка струни за Karplus–Strong (D-6): шість голосів, по одному на струну.
///
/// Усі буфери виділяються один раз в `init(sampleRate:seed:)`. `render(into:frames:)`
/// не алокує, не блокує і не друкує, тож його можна викликати з аудіопотоку.
/// Клас не потокобезпечний: `pluck`/`mute` і `render` мають викликатися з одного потоку
/// (у фазі 6 — з render-блоку за розкладом подій).
public final class PluckSynth {
    public static let voiceCount = 6
    /// Коефіцієнт згасання петлі (на один прохід лінії затримки).
    public static let decay: Float = 0.996
    /// Найнижча частота, на яку розраховані буфери (нижче за E2 = 82.4 Гц, із запасом на знижений стрій).
    public static let lowestFrequency = 60.0
    /// Тривалість швидкого гасіння голосу в `mute(string:)`.
    public static let muteDuration = 0.010
    /// Тривалість шумового імпульсу глухої ноти.
    public static let mutedDuration = 0.020
    /// Голос вимикається, коли сигнал тихіший за цей поріг протягом довжини лінії затримки.
    static let silenceThreshold: Float = 1e-5
    /// Коефіцієнт однополюсного згладжування шуму збудження (1 — чистий білий шум).
    static let excitationSmoothing: Float = 0.5

    private enum Mode { case idle, string, burst }

    private struct Voice {
        var mode: Mode = .idle
        var frequency = 0.0
        /// Цілу частину затримки читаємо з буфера, дробову — лінійною інтерполяцією.
        var delayInt = 1
        var delayFrac: Float = 0
        var writeIndex = 0
        var lastDelayed: Float = 0
        var gain: Float = 1
        var gainStep: Float = 0
        var rampRemaining = 0
        var quietSamples = 0
        var burstRemaining = 0
        var burstLength = 0
        var burstVelocity: Float = 0
    }

    public let sampleRate: Double
    /// Довжина буфера кожного голосу в семплах.
    public let voiceCapacity: Int
    private let lines: UnsafeMutablePointer<Float>
    private let voices: UnsafeMutablePointer<Voice>
    private var rng: UInt64
    // Копії статичних констант: render/pluck/mute не торкаються лінивої ініціалізації `static let` (swift_once).
    private let loopDecay: Float
    private let quietLevel: Float
    private let smoothing: Float
    private let muteRamp: Int
    private let burstSamples: Int

    public init(sampleRate: Double, seed: UInt64 = 0x9E37_79B9_7F4A_7C15) {
        precondition(sampleRate > 0, "sampleRate must be positive")
        self.sampleRate = sampleRate
        voiceCapacity = Int((sampleRate / Self.lowestFrequency).rounded(.up)) + 4
        lines = .allocate(capacity: Self.voiceCount * voiceCapacity)
        lines.initialize(repeating: 0, count: Self.voiceCount * voiceCapacity)
        voices = .allocate(capacity: Self.voiceCount)
        voices.initialize(repeating: Voice(), count: Self.voiceCount)
        rng = seed == 0 ? 1 : seed
        loopDecay = Self.decay
        quietLevel = Self.silenceThreshold
        smoothing = Self.excitationSmoothing
        muteRamp = max(1, Int(sampleRate * Self.muteDuration))
        burstSamples = max(1, Int(sampleRate * Self.mutedDuration))
    }

    deinit {
        lines.deinitialize(count: Self.voiceCount * voiceCapacity)
        lines.deallocate()
        voices.deinitialize(count: Self.voiceCount)
        voices.deallocate()
    }

    /// Кількість голосів, що зараз звучать.
    public var activeVoiceCount: Int {
        (0..<Self.voiceCount).reduce(0) { $0 + (voices[$1].mode == .idle ? 0 : 1) }
    }

    /// Частота щипка, що звучить на струні, або `nil`.
    public func voiceFrequency(string: Int) -> Double? {
        guard let v = index(string), voices[v].mode == .string else { return nil }
        return voices[v].frequency
    }

    /// Щипок струни `string` (1…6). Нова нота на струні замінює попередню.
    public func pluck(string: Int, frequency: Double, velocity: Float) {
        guard let v = index(string), frequency > 0 else { return }
        let minF = sampleRate / Double(voiceCapacity - 4)
        let f = min(max(frequency, minF), sampleRate / 4)
        // Усереднення двох сусідніх семплів додає пів семпла затримки.
        let delay = sampleRate / f - 0.5
        let delayInt = Int(delay)
        let line = lines + v * voiceCapacity
        let amp = max(0, min(velocity, 1))
        let fill = delayInt + 2
        // Збудження білим шумом, злегка згладженим (м'якший, «пальцевий» щипок),
        // без постійної складової.
        var mean: Float = 0
        var smooth: Float = 0
        for i in 0..<fill {
            smooth += smoothing * (nextNoise() - smooth)
            line[i] = smooth
            mean += smooth
        }
        mean /= Float(fill)
        for i in 0..<fill { line[i] = (line[i] - mean) * amp }
        for i in fill..<voiceCapacity { line[i] = 0 }

        var voice = Voice()
        voice.mode = .string
        voice.frequency = frequency
        voice.delayInt = delayInt
        voice.delayFrac = Float(delay - Double(delayInt))
        voice.writeIndex = fill % voiceCapacity
        voices[v] = voice
    }

    /// Глуха нота (`x`): шумовий імпульс 20 мс на струні замість тону.
    public func mutedPluck(string: Int, velocity: Float) {
        guard let v = index(string) else { return }
        var voice = Voice()
        voice.mode = .burst
        voice.burstLength = burstSamples
        voice.burstRemaining = voice.burstLength
        voice.burstVelocity = max(0, min(velocity, 1))
        voices[v] = voice
    }

    /// Плавно гасить струну за 10 мс (без клацання).
    public func mute(string: Int) {
        guard let v = index(string), voices[v].mode != .idle else { return }
        voices[v].rampRemaining = muteRamp
        voices[v].gainStep = voices[v].gain / Float(muteRamp)
    }

    /// Додає (мікшує) звук усіх голосів у `buffer[0..<frames]`. Без алокацій.
    public func render(into buffer: UnsafeMutablePointer<Float>, frames: Int) {
        guard frames > 0 else { return }
        for v in 0..<Self.voiceCount {
            switch voices[v].mode {
            case .idle: continue
            case .string: renderString(v, into: buffer, frames: frames)
            case .burst: renderBurst(v, into: buffer, frames: frames)
            }
        }
    }

    // MARK: - Private

    private func index(_ string: Int) -> Int? {
        (1...Self.voiceCount).contains(string) ? string - 1 : nil
    }

    /// xorshift64 → [-1, 1).
    private func nextNoise() -> Float {
        rng ^= rng << 13
        rng ^= rng >> 7
        rng ^= rng << 17
        return Float(rng >> 40) / Float(1 << 23) - 1
    }

    private func renderString(_ v: Int, into buffer: UnsafeMutablePointer<Float>, frames: Int) {
        let line = lines + v * voiceCapacity
        let cap = voiceCapacity
        var s = voices[v]
        let frac = s.delayFrac
        for frame in 0..<frames {
            // Читаємо семпли з затримкою delayInt і delayInt + 1, інтерполюємо дріб.
            var r0 = s.writeIndex - s.delayInt
            if r0 < 0 { r0 += cap }
            let r1 = r0 == 0 ? cap - 1 : r0 - 1
            let delayed = line[r0] + frac * (line[r1] - line[r0])
            let y = loopDecay * 0.5 * (delayed + s.lastDelayed)
            s.lastDelayed = delayed
            line[s.writeIndex] = y
            s.writeIndex += 1
            if s.writeIndex == cap { s.writeIndex = 0 }

            buffer[frame] += y * s.gain
            if s.rampRemaining > 0 {
                s.gain -= s.gainStep
                s.rampRemaining -= 1
                if s.rampRemaining == 0 { s.mode = .idle; break }
            }
            s.quietSamples = abs(y) < quietLevel ? s.quietSamples + 1 : 0
            if s.quietSamples > s.delayInt + 1 { s.mode = .idle; break }
        }
        voices[v] = s
    }

    private func renderBurst(_ v: Int, into buffer: UnsafeMutablePointer<Float>, frames: Int) {
        var s = voices[v]
        let length = Float(s.burstLength)
        for frame in 0..<frames {
            guard s.burstRemaining > 0 else { s.mode = .idle; break }
            // Лінійне згасання по всій довжині імпульсу.
            var env = s.burstVelocity * Float(s.burstRemaining) / length
            if s.rampRemaining > 0 {
                env *= s.gain
                s.gain -= s.gainStep
                s.rampRemaining -= 1
                if s.rampRemaining == 0 { s.burstRemaining = 0 }
            }
            buffer[frame] += nextNoise() * env * 0.5
            s.burstRemaining -= 1
        }
        if s.burstRemaining <= 0 { s.mode = .idle }
        voices[v] = s
    }
}
