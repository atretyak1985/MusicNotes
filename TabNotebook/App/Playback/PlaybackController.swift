import Foundation
import Observation

/// Транспорт сторінки: стан, позиція й регулятори програвача.
///
/// Живе як `@State` у `PageView`, тож нічого не зберігає: при новому відкритті сторінки швидкість знову 100 %.
/// Позиція рахується з відрендерених кадрів мінус відлік і затримка виходу (`Playback.beat`);
/// `tick()` оновлює її з таймера тут і з оверлея курсора у фазі 7.
@MainActor
@Observable
final class PlaybackController {
    enum State: Equatable {
        case idle, countingIn, playing, paused
    }

    struct Volumes: Equatable {
        var notes: Float = 1
        var metronome: Float = 0.8
    }

    private(set) var state: State = .idle
    /// Доля, що звучить зараз (у чвертях від початку розгорнутого Timeline).
    private(set) var beat: Double = 0
    /// Множник швидкості, 0.5…1.5. Зміна під час гри перебудовує розклад від поточної долі.
    var speed: Double = 1 {
        didSet {
            let clamped = min(max(speed, Playback.speedRange.lowerBound), Playback.speedRange.upperBound)
            if clamped != speed { speed = clamped } // присвоєння всередині didSet не викликає didSet знову
            if speed != oldValue { restartIfActive() }
        }
    }
    /// Клацання на кожну долю; діє одразу, без перебудови.
    var metronome = false {
        didSet { renderer?.metronome = metronome }
    }
    /// Один такт клацань перед стартом з початку (стан `idle`).
    var countIn = false
    /// Гучності джерел; діють одразу, без перебудови.
    var volumes = Volumes() {
        didSet { renderer?.gains = gains }
    }
    /// Текст останньої помилки аудіорушія, `nil` — усе гаразд.
    var failure: String?

    /// Чому грати нічого, або `nil`.
    private(set) var unavailableReason: String? = Playback.noNotesReason
    private(set) var tempo = Playback.defaultTempo
    /// Темп записаний в аркуші (а не `Playback.defaultTempo`).
    private(set) var tempoSpecified = false

    @ObservationIgnored private var piece: Piece?
    @ObservationIgnored private var timeline: Timeline?
    @ObservationIgnored private var engine: PlaybackEngine?
    @ObservationIgnored private var renderer: PlaybackRenderer?
    @ObservationIgnored private var schedule: PlaybackSchedule?
    @ObservationIgnored private var startBeat = 0.0
    @ObservationIgnored private var latencyFrames = 0
    @ObservationIgnored private var timer: Timer?

    /// Ініціалізація дешева: рушій створюється лише на першому `play()`.
    init() {}

    var isActive: Bool { state == .playing || state == .countingIn }

    /// Номер такту під позицією, з 1, як на аркуші (лінійний номер, повтори реприз мають той самий номер).
    var barNumber: Int {
        guard let timeline, !timeline.bars.isEmpty else { return 1 }
        let bar = timeline.bars.last { $0.startBeat <= beat + 1e-9 } ?? timeline.bars[0]
        return bar.bar + 1
    }

    /// Підставляє п'єсу сторінки: `page.sheet?.pieces.first`. Нова п'єса зупиняє програвання.
    func load(sheet: Sheet?) {
        let next = sheet?.pieces.first
        guard next != piece || timeline == nil else { return }
        stop()
        piece = next
        unavailableReason = Playback.unavailableReason(sheet: sheet)
        timeline = next.map(Timeline.init(piece:))
        tempo = next.map(Playback.effectiveTempo(piece:)) ?? Playback.defaultTempo
        tempoSpecified = (next?.tempo ?? 0) > 0
    }

    func togglePlay() {
        isActive ? pause() : play()
    }

    /// `idle → countingIn` (з відліком) або `playing`; `paused → playing` з тієї самої долі.
    func play() {
        guard unavailableReason == nil, !isActive, let timeline else { return }
        if beat >= timeline.totalBeats { beat = 0 }
        start(from: beat, countIn: state == .idle && countIn)
    }

    func pause() {
        guard isActive else { return }
        tick()
        guard isActive else { return } // tick() міг дійти до кінця п'єси й уже перевести в idle
        halt()
        state = .paused
    }

    /// Зупинка з поверненням на початок (кінець п'єси, вихід зі сторінки).
    func stop() {
        halt()
        state = .idle
        beat = 0
        startBeat = 0
    }

    /// Перехід на долю `target`. Під час гри розклад перебудовується від неї, без відліку.
    func seek(toBeat target: Double) {
        let total = timeline?.totalBeats ?? 0
        let clamped = min(max(0, target), total)
        if isActive {
            halt()
            start(from: clamped, countIn: false)
        } else {
            beat = clamped
            startBeat = clamped
        }
    }

    /// Перераховує `beat` з відрендерених кадрів; у кінці п'єси переходить в `idle` на початок.
    func tick() {
        guard isActive, let renderer, let schedule else { return }
        let frames = renderer.framesRendered
        beat = Playback.beat(startBeat: startBeat, framesRendered: frames, countInFrames: schedule.countInFrames,
                             latencyFrames: latencyFrames, sampleRate: schedule.sampleRate, tempo: tempo, speed: speed)
        let heard = frames - Int64(schedule.countInFrames + latencyFrames)
        if state == .countingIn, heard >= 0 { state = .playing }
        if heard >= Int64(schedule.lengthFrames) { stop() }
    }

    // MARK: - Private

    private var gains: Gains { Gains(notes: volumes.notes, metronome: volumes.metronome) }

    private func start(from beat: Double, countIn: Bool) {
        guard let timeline else { return }
        let engine = engine ?? makeEngine()
        let schedule = PlaybackSchedule.make(timeline: timeline, tempo: tempo, speed: speed,
                                             sampleRate: PlaybackEngine.sampleRate, countIn: countIn, startBeat: beat)
        let renderer = PlaybackRenderer(schedule: schedule, gains: gains, metronome: metronome)
        do {
            try engine.start(renderer)
        } catch {
            failure = "Не вдалося увімкнути звук: \(error.localizedDescription)"
            state = .idle
            return
        }
        failure = nil
        self.renderer = renderer
        self.schedule = schedule
        self.beat = beat
        startBeat = beat
        latencyFrames = engine.latencyFrames
        state = countIn ? .countingIn : .playing
        startTimer()
    }

    /// Зупиняє звук і таймер, не змінюючи `state` і `beat`.
    private func halt() {
        timer?.invalidate()
        timer = nil
        engine?.stop()
        renderer = nil
        schedule = nil
    }

    /// Зміна швидкості під час гри: пауза → новий розклад від поточної долі → гра.
    private func restartIfActive() {
        guard isActive else { return }
        tick()
        guard isActive else { return }
        halt()
        start(from: beat, countIn: false)
    }

    private func makeEngine() -> PlaybackEngine {
        let engine = PlaybackEngine()
        engine.onInterruption = { [weak self] in self?.pause() }
        self.engine = engine
        return engine
    }

    private func startTimer() {
        timer?.invalidate()
        // 20 разів на секунду досить для тексту «такт N»; курсор фази 7 викликатиме tick() з кадру екрана.
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
