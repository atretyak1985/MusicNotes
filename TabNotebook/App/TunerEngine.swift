import AVFoundation
import Observation

/// Слухає мікрофон, поки відкрито тюнер. Звук живе лише в буфері на десяту частку секунди: з нього береться висота,
/// і він одразу перезаписується. Нічого не зберігається й нікуди не надсилається.
@MainActor
@Observable
final class TunerEngine {
    enum Status: Equatable { case starting, listening, denied, noInput }

    private(set) var status = Status.starting
    /// Згладжена частота струни, `nil` — тихо.
    private(set) var frequency: Double?

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var smoother = PitchSmoother()
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    /// Відрізняє виміри нинішнього запуску від тих, що ще в дорозі після зупинки.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var wanted = false

    func start() async {
        guard !wanted else { return }
        wanted = true
        #if DEBUG
        // Симулятор: -tunerTone 82.4 проганяє через той самий аналіз синтетичний тон замість мікрофона.
        let tone = UserDefaults.standard.double(forKey: "tunerTone")
        if tone > 0 { return await playTone(tone) }
        #endif
        guard await AVAudioApplication.requestRecordPermission() else {
            status = .denied
            wanted = false
            return
        }
        if wanted { listen() } // поки питали, тюнер могли закрити
    }

    /// Вимикає мікрофон і повертає сесію плеєру.
    func stop() {
        guard wanted else { return }
        wanted = false
        silence()
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        try? session.setCategory(.playback, mode: .default)
        if status == .listening { status = .starting }
    }

    private func silence() {
        generation += 1
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        smoother = PitchSmoother()
        frequency = nil
    }

    private func listen() {
        silence()
        let session = AVAudioSession.sharedInstance()
        do {
            // `.measurement` вимикає обробку голосу, яка глушить довгі рівні тони.
            try session.setCategory(.record, mode: .measurement)
            try session.setActive(true)
            guard session.isInputAvailable else { throw CocoaError(.featureUnsupported) }
            let engine = AVAudioEngine()
            let format = engine.inputNode.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw CocoaError(.featureUnsupported) }
            Self.tap(engine.inputNode, format: format) { [weak self, generation] measured in
                Task { @MainActor in self?.heard(measured, generation: generation) }
            }
            engine.prepare()
            self.engine = engine
            try engine.start()
            status = .listening
        } catch {
            silence()
            status = .noInput
        }
        observe()
    }

    /// Навушники, дзвінок чи інший мікрофон міняють формат входу: слухаємо заново.
    private func observe() {
        func on(_ name: Notification.Name, _ object: Any?, when: @escaping @Sendable (Notification) -> Bool = { _ in true }) {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] note in
                guard when(note) else { return }
                MainActor.assumeIsolated { if let self, self.wanted { self.listen() } }
            })
        }
        if let engine { on(.AVAudioEngineConfigurationChange, engine) }
        on(AVAudioSession.interruptionNotification, nil) { note in
            (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.ended.rawValue
        }
        // Мікрофон під'єднали, коли його не було.
        if engine == nil {
            on(AVAudioSession.routeChangeNotification, nil) { note in
                (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue
            }
        }
    }

    private func heard(_ measured: Double?, generation: Int) {
        guard generation == self.generation else { return }
        smoother.add(measured)
        if frequency != smoother.frequency { frequency = smoother.frequency }
    }

    /// Блок виконується на аудіопотоці, тож створюється поза головним актором.
    private nonisolated static func tap(_ node: AVAudioInputNode, format: AVAudioFormat, report: @escaping @Sendable (Double?) -> Void) {
        let analyzer = Analyzer(sampleRate: format.sampleRate)
        node.installTap(onBus: 0, bufferSize: 4_096, format: format) { buffer, _ in
            guard let channel = buffer.floatChannelData?[0] else { return }
            // Крок не залежить від розміру буфера: інакше згладжування тривало б по-різному на різних пристроях.
            for measured in analyzer.add(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))) { report(measured) }
        }
    }

    #if DEBUG
    private func playTone(_ tone: Double) async {
        silence()
        status = .listening
        let analyzer = Analyzer(sampleRate: 48_000), generation = generation
        var start = 0
        while wanted, generation == self.generation {
            let samples = (start..<start + 4_800).map { Float(0.1 * sin(2 * .pi * tone * Double($0) / 48_000) + 0.06 * sin(4 * .pi * tone * Double($0) / 48_000)) }
            start += 4_800
            samples.withUnsafeBufferPointer { for measured in analyzer.add($0) { heard(measured, generation: generation) } }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
    #endif
}

/// Тримає останні семпли й міряє висоту десять разів на секунду. Викликається лише з одного потоку.
private final class Analyzer: @unchecked Sendable {
    private let detector: PitchDetector
    private let hop: Int
    private var recent: [Float] = []
    private var waiting = 0

    init(sampleRate: Double) {
        detector = PitchDetector(sampleRate: sampleRate)
        hop = Int(sampleRate / 10)
    }

    func add(_ samples: UnsafeBufferPointer<Float>) -> [Double?] {
        var measured: [Double?] = []
        var rest = samples[...]
        while !rest.isEmpty {
            let part = rest.prefix(hop - waiting)
            rest = rest.dropFirst(part.count)
            recent.append(contentsOf: part)
            recent.removeFirst(max(0, recent.count - detector.sampleCount))
            waiting += part.count
            if waiting >= hop {
                waiting = 0
                measured.append(detector.frequency(of: recent))
            }
        }
        return measured
    }
}
