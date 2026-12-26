import AVFoundation

/// Аудіограф програвача (D-3, D-5, D-6): один `AVAudioEngine` з одним `AVAudioSourceNode`,
/// який на аудіопотоці викликає `PlaybackRenderer.render(into:frames:)`.
///
/// Рендерер міняється лише тоді, коли рушій зупинено (`engine.stop()` синхронний), тож render-блок
/// ніколи не бачить заміни посередині. Сам блок не алокує й не блокується.
@MainActor
final class PlaybackEngine {
    /// Формат вузла-джерела: 48 кГц mono Float32. Мікшер сам переводить його в частоту виходу.
    static let sampleRate = 48_000.0

    /// Викликається на головному потоці, коли систему перервала відтворення (дзвінок, інший застосунок,
    /// зміна аудіомаршруту).
    var onInterruption: (@MainActor () -> Void)?

    private let engine = AVAudioEngine()
    private let slot = RendererSlot()
    private var configured = false
    private let observers = ObserverTokens()

    /// Затримка виходу в кадрах вузла-джерела: скільки звуку вже відрендерено, але ще не почуто.
    var latencyFrames: Int {
        Int((AVAudioSession.sharedInstance().outputLatency * Self.sampleRate).rounded())
    }

    var isRunning: Bool { engine.isRunning }

    /// Зупиняє попереднє програвання й починає грати `renderer` з його кадру 0.
    func start(_ renderer: PlaybackRenderer) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
        configureIfNeeded()
        engine.stop()
        slot.renderer = renderer
        engine.prepare()
        do {
            try engine.start()
        } catch {
            slot.renderer = nil
            throw error
        }
    }

    /// Зупиняє звук і відпускає рендерер. Безпечно викликати повторно.
    func stop() {
        engine.stop()
        slot.renderer = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func configureIfNeeded() {
        guard !configured else { return }
        configured = true
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Self.sampleRate,
                                         channels: 1, interleaved: false) else { return }
        let source = Self.makeSource(slot: slot, format: format)
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)

        let center = NotificationCenter.default
        observers.add(center.addObserver(forName: AVAudioSession.interruptionNotification,
                                            object: AVAudioSession.sharedInstance(), queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard raw.flatMap(AVAudioSession.InterruptionType.init(rawValue:)) == .began else { return }
            MainActor.assumeIsolated { self?.interrupted() }
        })
        // Зміна маршруту (навушники, AirPlay) зупиняє рушій сама; транспорт переходить на паузу.
        observers.add(center.addObserver(forName: .AVAudioEngineConfigurationChange,
                                            object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.interrupted() }
        })
    }

    private func interrupted() {
        guard slot.renderer != nil else { return }
        onInterruption?()
    }

    /// Render-блок створюється поза головним актором: він виконується на аудіопотоці.
    nonisolated private static func makeSource(slot: RendererSlot, format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { isSilence, _, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let frames = Int(frameCount)
            guard let first = buffers.first, let data = first.mData?.assumingMemoryBound(to: Float.self) else {
                return noErr
            }
            if let renderer = slot.renderer {
                renderer.render(into: data, frames: frames)
            } else {
                data.update(repeating: 0, count: frames)
                isSilence.pointee = true
            }
            return noErr
        }
    }
}

/// Поточний рендерер для render-блоку. Пишеться лише при зупиненому рушії.
private final class RendererSlot: @unchecked Sendable {
    var renderer: PlaybackRenderer?
}

/// Підписки `NotificationCenter`, що знімаються разом із рушієм.
private final class ObserverTokens {
    private var tokens: [NSObjectProtocol] = []

    func add(_ token: NSObjectProtocol) { tokens.append(token) }

    deinit { tokens.forEach(NotificationCenter.default.removeObserver) }
}
