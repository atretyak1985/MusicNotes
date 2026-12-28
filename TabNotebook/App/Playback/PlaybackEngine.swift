import AVFoundation

/// Що грати з бектрека (D-3). Усі часи — секунди треку, крім `leadIn`.
struct TrackPlan: Equatable {
    var url: URL
    /// Секунда треку, що має звучати разом з першою долею тіла. Від'ємна — спершу тиша.
    var startTime: TimeInterval
    /// `Backtrack.rate(tempo:speed:)`, швидкість `AVAudioUnitTimePitch`.
    var rate: Double
    /// Секунди виходу від спільного старту до першої долі тіла (відлік).
    var leadIn: TimeInterval
    /// Коло циклу (`Backtrack.segment`); `nil` — трек грає до кінця файлу.
    var loopStart: TimeInterval?
    var loopDuration: TimeInterval?
    /// Розгін: відрізки треку в різних темпах, що звучать поспіль від `leadIn` (`StretchedTrack`). Решта полів тоді не діє.
    var stages: [StretchStage] = []
}

/// Аудіограф програвача (D-3, D-5, D-6): один `AVAudioEngine` з одним `AVAudioSourceNode`,
/// який на аудіопотоці викликає `PlaybackRenderer.render(into:frames:)`, і бектрек
/// `AVAudioPlayerNode → AVAudioUnitTimePitch → mainMixer`.
///
/// Рендерер міняється лише тоді, коли рушій зупинено (`engine.stop()` синхронний), тож render-блок
/// ніколи не бачить заміни посередині. Сам блок не алокує й не блокується.
///
/// Один годинник: з треком і ноти, і трек стартують з того самого `AVAudioTime` (зараз + `startDelay`).
/// Render-блок мовчить, поки host-час буфера не дійде до старту, тож `framesRendered` рахує кадри з того самого
/// моменту, з якого грає трек, і курсор лишається на `framesRendered` без змін.
@MainActor
final class PlaybackEngine {
    /// Формат вузла-джерела: 48 кГц mono Float32. Мікшер сам переводить його в частоту виходу.
    nonisolated static let sampleRate = 48_000.0

    /// Викликається на головному потоці, коли систему перервала відтворення (дзвінок, інший застосунок,
    /// зміна аудіомаршруту).
    var onInterruption: (@MainActor () -> Void)?

    /// Запас від «зараз» до спільного старту: за цей час плеєр встигає підготувати перший сегмент.
    static let startDelay: TimeInterval = 0.1

    private let engine = AVAudioEngine()
    private let slot = RendererSlot()
    private var configured = false
    private let observers = ObserverTokens()

    private let player = AVAudioPlayerNode()
    private let timePitch = AVAudioUnitTimePitch()
    private var trackFormat: AVAudioFormat?
    /// Для розгону: грає вже розтягнутий трек (`StretchedTrack`), тож стоїть повз time pitch.
    private let rampPlayer = AVAudioPlayerNode()
    private var stretched: StretchedTrack?
    private var file: AVAudioFile?
    private var fileURL: URL?
    /// Трек, що грає зараз, і секунда треку, яку чути, коли плеєр на кадрі 0 (з поправкою на затримку time pitch).
    private var plan: TrackPlan?
    private var trackOrigin: TimeInterval = 0
    /// `TrackSegment.stretchLag` поточної швидкості, у секундах треку.
    private var trackLag: TimeInterval = 0
    /// Росте з кожним стартом і зупинкою: callback кола від попереднього старту нічого не планує.
    private var generation = 0
    private var active = false

    /// Гучність треку (SC-13); діє одразу, ноти й метроном не зачіпає.
    var trackVolume: Float = 1 {
        didSet {
            player.volume = trackVolume
            rampPlayer.volume = trackVolume
        }
    }

    /// Затримка виходу в кадрах вузла-джерела: скільки звуку вже відрендерено, але ще не почуто.
    var latencyFrames: Int {
        Int((AVAudioSession.sharedInstance().outputLatency * Self.sampleRate).rounded())
    }

    var isRunning: Bool { engine.isRunning }

    /// Секунда треку, що звучить зараз (рахується з позиції плеєра мінус затримка виходу), або `nil`, якщо трек не грає.
    /// Для екрана «Де починаються ноти»: там трек грає сам, без циклу.
    var trackTime: TimeInterval? {
        guard let plan, let nodeTime = player.lastRenderTime, nodeTime.isSampleTimeValid,
              let playerTime = player.playerTime(forNodeTime: nodeTime), playerTime.sampleTime >= 0 else { return nil }
        let played = Double(playerTime.sampleTime) / playerTime.sampleRate
        return trackOrigin + played - AVAudioSession.sharedInstance().outputLatency * plan.rate
    }

    /// Довжина відкритого файлу треку в секундах.
    var trackLength: TimeInterval? { file.map { Double($0.length) / $0.processingFormat.sampleRate } }

    /// Зупиняє попереднє програвання й починає грати `renderer` з його кадру 0, а з `track` — і трек
    /// з того самого моменту. `renderer == nil` грає лише трек (`auditionTrack`).
    func start(_ renderer: PlaybackRenderer?, track: TrackPlan? = nil) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default)
        try session.setActive(true)
        configureIfNeeded()
        halt()
        // Файл відкривається до старту рушія: помилка читання не лишає півзапущеного графа.
        let ramped = try track.flatMap { track in
            track.stages.isEmpty ? nil : try StretchedTrack(url: track.url, stages: track.stages, player: rampPlayer)
        }
        let file = ramped == nil ? try track.map { try openFile($0.url) } : nil
        if let file { connectTrack(format: file.processingFormat) }
        slot.renderer = renderer
        // З треком render-блок чекає на спільний старт; без треку грає одразу, як і раніше.
        slot.setStart(track == nil ? 0 : .max)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            ramped?.cancel()
            rampPlayer.stop()
            slot.renderer = nil
            slot.setStart(0)
            throw error
        }
        active = true
        guard let track else { return }
        let start = mach_absolute_time() + AVAudioTime.hostTime(forSeconds: Self.startDelay)
        if let file {
            schedule(track, file: file, start: start)
        } else {
            stretched = ramped
            rampPlayer.volume = trackVolume
            rampPlayer.play(at: AVAudioTime(hostTime: start + AVAudioTime.hostTime(forSeconds: max(0, track.leadIn))))
        }
        slot.setStart(start)
    }

    /// Зупиняє звук і відпускає рендерер. Безпечно викликати повторно.
    func stop() {
        halt()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func halt() {
        generation += 1
        active = false
        engine.stop()
        player.stop()
        stretched?.cancel()
        stretched = nil
        rampPlayer.stop()
        plan = nil
        slot.renderer = nil
        slot.setStart(0)
    }

    // MARK: Трек

    private func openFile(_ url: URL) throws -> AVAudioFile {
        if let file, fileURL == url { return file }
        let opened = try AVAudioFile(forReading: url)
        file = opened
        fileURL = url
        return opened
    }

    /// Плеєр → time pitch → мікшер у форматі файлу; перепідключення лише коли формат змінився (рушій зупинено).
    private func connectTrack(format: AVAudioFormat) {
        guard trackFormat != format else { return }
        trackFormat = format
        engine.connect(player, to: timePitch, format: format)
        engine.connect(timePitch, to: engine.mainMixerNode, format: format)
    }

    /// Планує трек від `track.startTime` і вмикає плеєр на `start + leadIn`. Затримку time pitch компенсуємо,
    /// починаючи трек на стільки ж секунд треку пізніше: тоді почуте збігається з нотами.
    private func schedule(_ track: TrackPlan, file: AVAudioFile, start: UInt64) {
        plan = track
        timePitch.rate = 1
        trackLag = TrackSegment.stretchLag(unity: timePitch.latency, rate: track.rate)
        timePitch.rate = Float(track.rate)
        player.volume = trackVolume
        let rate = file.processingFormat.sampleRate
        let lag = trackLag
        let from = TrackSegment.frame(seconds: track.startTime + lag, sampleRate: rate)
        trackOrigin = Double(from) / rate - lag
        let gen = generation
        if let loopStart = track.loopStart, let loopDuration = track.loopDuration, loopDuration > 0 {
            let lapStart = TrackSegment.frame(seconds: loopStart + lag, sampleRate: rate)
            let lapFrames = max(1, TrackSegment.frame(seconds: loopDuration, sampleRate: rate))
            let lapEnd = lapStart + lapFrames
            // Перше коло з поточної долі циклу, далі повні кола; два кола завжди заплановано наперед (SC-26).
            let first = min(max(from, lapStart), lapEnd - 1)
            trackOrigin = Double(first) / rate - lag
            scheduleRange(first..<lapEnd, file: file) { [weak self] in self?.lapPlayed(gen) }
            scheduleRange(lapStart..<lapEnd, file: file) { [weak self] in self?.lapPlayed(gen) }
        } else {
            scheduleRange(from..<max(from, file.length), file: file, completion: nil)
        }
        let leadIn = AVAudioTime.hostTime(forSeconds: max(0, track.leadIn))
        player.play(at: AVAudioTime(hostTime: start + leadIn))
    }

    /// Callback кола приходить з аудіопотоку; наступне коло планує головний актор, якщо старт той самий.
    nonisolated private func lapPlayed(_ gen: Int) {
        Task { @MainActor [weak self] in
            guard let self, gen == self.generation, let plan = self.plan, let file = self.file,
                  let loopStart = plan.loopStart, let loopDuration = plan.loopDuration else { return }
            let rate = file.processingFormat.sampleRate
            let lag = self.trackLag
            let lapStart = TrackSegment.frame(seconds: loopStart + lag, sampleRate: rate)
            let lapFrames = max(1, TrackSegment.frame(seconds: loopDuration, sampleRate: rate))
            self.scheduleRange(lapStart..<(lapStart + lapFrames), file: file) { [weak self] in self?.lapPlayed(gen) }
        }
    }

    /// Планує кадри треку `range`: частину до 0 і після кінця файлу — тишею, щоб кола лишались однакової довжини.
    /// `completion` — коли зіграно останній шматок.
    private func scheduleRange(_ range: Range<Int64>, file: AVAudioFile, completion: (@Sendable () -> Void)?) {
        let format = file.processingFormat
        // Буфери готуємо наперед: якщо тиші не вийшло, completion має лишитися на останньому справжньому шматку.
        let pieces = TrackSegment.split(range, fileLength: file.length).compactMap { piece -> (TrackSegment, AVAudioPCMBuffer?)? in
            guard piece.isSilence else { return (piece, nil) }
            return silence(frames: piece.frames.count, format: format).map { (piece, $0) }
        }
        for (index, (piece, buffer)) in pieces.enumerated() {
            var handler: (@Sendable (AVAudioPlayerNodeCompletionCallbackType) -> Void)?
            if index == pieces.count - 1, let completion { handler = { _ in completion() } }
            if let buffer {
                player.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack,
                                      completionHandler: handler)
            } else {
                player.scheduleSegment(file, startingFrame: piece.frames.lowerBound,
                                       frameCount: AVAudioFrameCount(clamping: piece.frames.count),
                                       at: nil, completionCallbackType: .dataPlayedBack, completionHandler: handler)
            }
        }
    }

    private func silence(frames: Int, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { return nil }
        buffer.frameLength = AVAudioFrameCount(frames)
        if let channels = buffer.floatChannelData {
            for channel in 0..<Int(format.channelCount) { channels[channel].update(repeating: 0, count: frames) }
        }
        return buffer
    }

    private func configureIfNeeded() {
        guard !configured else { return }
        configured = true
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Self.sampleRate,
                                         channels: 1, interleaved: false) else { return }
        let source = Self.makeSource(slot: slot, format: format)
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        engine.attach(player)
        engine.attach(timePitch)
        engine.attach(rampPlayer)
        engine.connect(rampPlayer, to: engine.mainMixerNode, format: StretchedTrack.format)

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
        guard active else { return }
        onInterruption?()
    }

    /// Render-блок створюється поза головним актором: він виконується на аудіопотоці.
    nonisolated private static func makeSource(slot: RendererSlot, format: AVAudioFormat) -> AVAudioSourceNode {
        let sampleRate = format.sampleRate
        return AVAudioSourceNode(format: format) { isSilence, timestamp, frameCount, audioBufferList -> OSStatus in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            let frames = Int(frameCount)
            guard let first = buffers.first, let data = first.mData?.assumingMemoryBound(to: Float.self) else {
                return noErr
            }
            // Скільки кадрів цього буфера ще до спільного старту (D-3): їх лишаємо тихими й не рендеримо.
            let skip = slot.framesBeforeStart(timestamp.pointee, frames: frames, sampleRate: sampleRate)
            if let renderer = slot.renderer, skip < frames {
                if skip > 0 { data.update(repeating: 0, count: skip) }
                renderer.render(into: data + skip, frames: frames - skip)
            } else {
                data.update(repeating: 0, count: frames)
                isSilence.pointee = true
            }
            return noErr
        }
    }
}

/// Поточний рендерер для render-блоку. Пишеться лише при зупиненому рушії.
///
/// Host-час спільного старту лежить у сирій пам'яті: головний потік пише його один раз після `engine.start()`,
/// render-блок читає раз на виклик (вирівняне 64-бітне читання не рветься). `0` — грати одразу, `.max` — чекати.
private final class RendererSlot: @unchecked Sendable {
    var renderer: PlaybackRenderer?
    private let start = UnsafeMutablePointer<UInt64>.allocate(capacity: 1)
    /// Секунд в одному тіку host-часу.
    private let secondsPerTick: Double

    init() {
        start.initialize(to: 0)
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        secondsPerTick = Double(info.numer) / Double(info.denom) / 1_000_000_000
    }

    deinit { start.deallocate() }

    func setStart(_ hostTime: UInt64) { start.pointee = hostTime }

    /// Кадри буфера до старту: 0 — старт уже був (або чекати не треба), `frames` — увесь буфер до старту.
    func framesBeforeStart(_ timestamp: AudioTimeStamp, frames: Int, sampleRate: Double) -> Int {
        let start = start.pointee
        guard start != 0 else { return 0 }
        guard start != .max, timestamp.mFlags.contains(.hostTimeValid) else { return frames }
        let now = timestamp.mHostTime
        guard now < start else { return 0 }
        let ahead = Double(start - now) * secondsPerTick * sampleRate
        return min(frames, Int(ahead.rounded()))
    }
}

/// Підписки `NotificationCenter`, що знімаються разом із рушієм.
private final class ObserverTokens {
    private var tokens: [NSObjectProtocol] = []

    func add(_ token: NSObjectProtocol) { tokens.append(token) }

    deinit { tokens.forEach(NotificationCenter.default.removeObserver) }
}
