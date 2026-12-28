import Foundation
import Observation

/// Транспорт сторінки: стан, позиція й регулятори програвача.
///
/// Живе як `@State` у `PageView`, тож нічого не зберігає: при новому відкритті сторінки швидкість знову 100 %.
/// Позиція рахується з відрендерених кадрів мінус відлік і затримка виходу (`Playback.beat`);
/// `tick()` оновлює її з таймера тут і з кадру екрана в `PlaybackOverlay`.
///
/// Виділення тактів (`selection`, D-8) грається по колу: `Timeline.loop` → `PlaybackSchedule.loop` →
/// `PlaybackRenderer(loop: true)`. Поки виділення є, `beat` рахується в долях циклу (`cursorTimeline`).
///
/// Активний бектрек (D-3, D-9) грає з тим самим стартом, що й ноти: `TrackPlan` рахується з `Backtrack.trackTime`
/// поточної долі, а в циклі — з `Backtrack.segment` кола від першого входження першого такту виділення.
///
/// «Розгін» (`ramp`) грає той самий цикл за `LapPlan`: темп росте на межі кола, а `tempo` показує поточну сходинку.
///
/// З самого початку п'єси трек грає разом зі вступом (`TrackIntro`): позиція тоді від'ємна, а курсор чекає на такті 1.
@MainActor
@Observable
final class PlaybackController {
    enum State: Equatable {
        case idle, countingIn, playing, paused
    }

    struct Volumes: Equatable {
        var notes: Float = 1
        var metronome: Float = 0.8
        var track: Float = 1
    }

    private(set) var state: State = .idle
    /// Де зараз гра, у чвертях від початку `cursorTimeline`; у вступі бектрека — від'ємна.
    private var position: Double = 0
    /// Доля, що звучить зараз. Увесь вступ — 0: курсор чекає на такті 1.
    var beat: Double { Playback.shownBeat(position) }
    /// Скільки секунд лишилося до першої ноти, поки грає (або стоїть на паузі) вступ; інакше `nil`.
    var timeToNotes: TimeInterval? { Playback.timeToNotes(position, tempo: tempo, speed: speed) }
    /// Виділені такти (лінійні індекси п'єси, цілі такти), що грають по колу; `nil` — звичайний прохід.
    /// Нове виділення ставить позицію на його початок; зняття переносить позицію в повний прохід на той самий такт.
    /// Під час гри розклад перебудовується одразу.
    var selection: ClosedRange<Int>? {
        didSet {
            guard selection != oldValue else { return }
            if let oldValue { lastSelection = oldValue }
            selectionChanged()
        }
    }
    /// Цикл, який грав останнім: його повертає педаль (`toggleLoop`).
    @ObservationIgnored private var lastSelection: ClosedRange<Int>?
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
        didSet {
            renderer?.gains = gains
            engine?.trackVolume = volumes.track
        }
    }
    /// Цикл або п'єсу зіграно від початку до кінця в одному темпі (♩ за хвилину).
    @ObservationIgnored var onPass: ((Int) -> Void)?
    /// Поточний прохід почався з першої долі й не переривався перемотуванням чи зміною темпу. Пауза його не псує.
    @ObservationIgnored private var wholePass = false
    @ObservationIgnored private var lapsHeard = 0
    /// Текст останньої помилки аудіорушія, `nil` — усе гаразд.
    var failure: String?

    /// Чому грати нічого, або `nil`.
    private(set) var unavailableReason: String? = Playback.noNotesReason
    /// Темп, у якому грає програвач: оригінал або тимчасовий (`changeTempo`).
    private(set) var tempo = Playback.defaultTempo
    /// Темп з аркуша. Його міняє лише збереження (`NotebookStore.setTempo`).
    private(set) var originalTempo = Playback.defaultTempo
    /// Темп записаний в аркуші (а не `Playback.defaultTempo`).
    private(set) var tempoSpecified = false
    /// Розгін поточного циклу; `nil` — цикл грає в сталому темпі. Ручна зміна темпу чи циклу його вимикає.
    private(set) var ramp: TempoRamp?
    private(set) var rampProgress = RampProgress()
    /// Темп, який був до розгону: до нього повертаємось, коли розгін вимкнено.
    @ObservationIgnored private var tempoBeforeRamp = Playback.defaultTempo
    @ObservationIgnored private var lapPlan: LapPlan?
    /// Грає лише трек (`auditionTrack`, екран «Де починаються ноти»).
    private(set) var auditioning = false
    /// Секунда треку, з якої продовжиться прослуховування; під час гри йде за звуком.
    private(set) var auditionTime: TimeInterval = 0
    /// Трек, що грає з нотами; `nil` — «Без треку».
    private(set) var track: Backtrack?
    @ObservationIgnored private var trackURL: URL?

    @ObservationIgnored private var piece: Piece?
    @ObservationIgnored private var timeline: Timeline?
    @ObservationIgnored private var loopTimeline: Timeline?
    @ObservationIgnored private var engine: PlaybackEngine?
    @ObservationIgnored private var renderer: PlaybackRenderer?
    @ObservationIgnored private var schedule: PlaybackSchedule?
    @ObservationIgnored private var startBeat = 0.0
    @ObservationIgnored private var latencyFrames = 0
    @ObservationIgnored private var timer: Timer?

    /// Ініціалізація дешева: рушій створюється лише на першому `play()`.
    init() {}

    var isActive: Bool { state == .playing || state == .countingIn }

    /// Порядок гри, у долях якого рахується `beat`: цикл виділення або повний прохід за репризами.
    var cursorTimeline: Timeline? { loopTimeline ?? timeline }

    /// Номер такту під позицією, з 1, як на аркуші (лінійний номер, повтори реприз мають той самий номер).
    var barNumber: Int {
        guard let timeline = cursorTimeline, !timeline.bars.isEmpty else { return 1 }
        let bar = timeline.bars.last { $0.startBeat <= beat + 1e-9 } ?? timeline.bars[0]
        return bar.bar + 1
    }

    /// Підставляє п'єсу сторінки: `page.sheet?.pieces.first`. Нова п'єса зупиняє програвання;
    /// та сама п'єса з іншим темпом (`NotebookStore.setTempo`) лише міняє темп (`applyTempo`).
    func load(sheet: Sheet?) {
        let next = sheet?.pieces.first
        guard next != piece || timeline == nil else { return }
        if let next, let current = piece, timeline != nil, Self.differsOnlyInTempo(next, current) {
            piece = next
            applyTempo(of: next)
            return
        }
        stop()
        selection = nil
        lastSelection = nil
        // Зняття виділення переносить позицію за старими Timeline; нова п'єса завжди починається з початку.
        position = 0
        startBeat = 0
        piece = next
        unavailableReason = Playback.unavailableReason(sheet: sheet)
        timeline = next.map(Timeline.init(piece:))
        originalTempo = next.map(Playback.effectiveTempo(piece:)) ?? Playback.defaultTempo
        tempo = originalTempo
        tempoSpecified = next.map { !Playback.needsTempoPrompt(piece: $0) } ?? false
    }

    /// Новий оригінальний темп тієї самої п'єси; тимчасовий темп після цього скидається.
    private func applyTempo(of piece: Piece) {
        tempoSpecified = !Playback.needsTempoPrompt(piece: piece)
        originalTempo = Playback.effectiveTempo(piece: piece)
        changeTempo(to: originalTempo)
    }

    /// Тимчасовий темп: аркуш лишається з оригінальним, і при новому відкритті сторінки грає знову він.
    /// Під час гри розклад перебудовується від поточної долі (і в циклі виділення), без відліку;
    /// позиція рахується ще за старим темпом, тож береться до зміни.
    func changeTempo(to bpm: Int) {
        let next = Playback.clampedTempo(bpm)
        guard next != tempo || ramp != nil else { return }
        if isActive { tick() }
        let wasActive = isActive
        if wasActive { halt() }
        ramp = nil
        tempo = next
        wholePass = false
        if wasActive { start(from: position, countIn: false) }
    }

    /// Вмикає розгін поточного циклу з першої сходинки й першого такту; повторний виклик починає його заново.
    func startRamp(_ settings: TempoRamp) {
        guard loopTimeline != nil else { return }
        let wasActive = isActive
        if wasActive { halt() }
        if ramp == nil { tempoBeforeRamp = tempo }
        ramp = settings
        stop()
        if wasActive { start(from: 0, countIn: false) }
    }

    /// Вимикає розгін: цикл грає далі в темпі, який був до нього.
    func stopRamp() {
        if ramp != nil { changeTempo(to: tempoBeforeRamp) }
    }

    /// Розгін на першу сходинку.
    private func rewindRamp() {
        guard let ramp else { return }
        rampProgress = RampProgress()
        tempo = TempoRamp.tempo(percent: ramp.percents[0], original: originalTempo)
    }

    private static func differsOnlyInTempo(_ a: Piece, _ b: Piece) -> Bool {
        var a = a
        a.tempo = b.tempo
        a.tempoSource = b.tempoSource
        return a == b
    }

    /// Активний трек сторінки (або `nil`). Зміна треку, його темпу чи такту 1 під час гри перебудовує розклад
    /// від поточної долі, без відліку.
    func setTrack(_ backtrack: Backtrack?, url: URL?) {
        let next = url == nil ? nil : backtrack
        guard next != track || url != trackURL else { return }
        if isActive { tick() }
        let wasActive = isActive
        if wasActive { halt() }
        track = next
        trackURL = next == nil ? nil : url
        // Новий трек може мати коротший вступ або не мати його зовсім.
        position = Playback.clampedPosition(position, track: next, looping: loopTimeline != nil)
        if wasActive { start(from: position, countIn: false) }
    }

    /// Грає лише трек із секунди `auditionTime` без зміни швидкості й без нот: так користувач шукає, де починаються ноти.
    func auditionTrack() {
        guard let url = trackURL else { return }
        if isActive { pause() }
        halt()
        let engine = engine ?? makeEngine()
        engine.trackVolume = volumes.track
        do {
            try engine.start(nil, track: TrackPlan(url: url, startTime: auditionTime, rate: 1, leadIn: 0))
        } catch {
            failure = "Не вдалося увімкнути трек: \(error.localizedDescription)"
            return
        }
        failure = nil
        auditioning = true
        startTimer()
    }

    /// Зупиняє прослуховування; наступне почнеться з того самого місця.
    func stopAudition() {
        guard auditioning else { return }
        followAudition()
        halt()
    }

    /// Перемотує прослуховування: під час гри трек одразу звучить з нового місця.
    func seekAudition(to time: TimeInterval) {
        let wasAuditioning = auditioning
        if wasAuditioning { halt() }
        auditionTime = max(0, time)
        if wasAuditioning { auditionTrack() }
    }

    /// Оновлює `auditionTime` за звуком; у кінці запису зупиняється й повертається на його початок.
    private func followAudition() {
        guard let time = trackTime else { return }
        auditionTime = max(auditionTime, time)
        if let length = engine?.trackLength, time >= length {
            halt()
            auditionTime = 0
        }
    }

    /// Секунда треку, яку чути зараз, під час `auditionTrack`.
    var trackTime: TimeInterval? { auditioning ? engine?.trackTime : nil }

    func togglePlay() {
        isActive ? pause() : play()
    }

    /// `idle → countingIn` (з відліком) або `playing`; `paused → playing` з тієї самої долі, також і посеред вступу.
    /// З початку п'єси грає вступ треку, якщо він є; відлік тоді зайвий.
    func play() {
        guard unavailableReason == nil, !isActive, let timeline = cursorTimeline else { return }
        if position >= timeline.totalBeats { position = 0 }
        let target = Playback.startPosition(position, track: trackURL == nil ? nil : track, looping: loopTimeline != nil)
        start(from: target, countIn: state == .idle && countIn && target >= 0)
    }

    /// Грає з початку п'єси, але за `lead` секунд до такту 1: щоб почути, як вступають ноти («Перевірити»).
    func play(lead: TimeInterval) {
        guard unavailableReason == nil, timeline != nil else { return }
        stop()
        selection = nil
        start(from: Playback.leadPosition(seconds: lead, tempo: tempo, speed: speed), countIn: false)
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
        position = 0
        startBeat = 0
        rewindRamp()
    }

    /// Перехід на долю `target`. Під час гри розклад перебудовується від неї, без відліку.
    func seek(toBeat target: Double) {
        let total = cursorTimeline?.totalBeats ?? 0
        let clamped = min(max(0, target), total)
        wholePass = false
        if isActive {
            halt()
            start(from: clamped, countIn: false)
        } else {
            position = clamped
            startBeat = clamped
        }
    }

    /// На початок циклу або п'єси; під час гри звучить одразу звідти. Розгін лишається на своїй сходинці.
    func restart() {
        let wasActive = isActive
        if wasActive { halt() }
        position = 0
        startBeat = 0
        if wasActive { start(from: Playback.startPosition(0, track: trackURL == nil ? nil : track, looping: loopTimeline != nil), countIn: false) }
    }

    /// Знімає цикл або повертає останній. Якщо його ще не було, бере перший збережений, інакше поточний такт із наступним.
    func toggleLoop(saved: [LoopRange], barCount: Int) {
        guard unavailableReason == nil, barCount > 0 else { return }
        let last = lastSelection ?? saved.first.map { $0.firstBar...$0.lastBar }
        selection = selection == nil ? last ?? loopFromCursor(barCount: barCount) : nil
    }

    /// Поточний такт і наступний, а коли цикл уже є — два такти після нього.
    func loopFromCursor(barCount: Int) -> ClosedRange<Int> {
        let last = max(0, barCount - 1)
        let first = min(last, selection.map { $0.upperBound + 1 } ?? barNumber - 1)
        return first...min(last, first + 1)
    }

    /// Тап по аркушу (SC-10): позиція на ноту такту `bar` (лінійний індекс), найближчу до `x`; без `x` — на початок такту.
    /// Під час гри звучить одразу звідти, без відліку; цикл і сходинка розгону лишаються.
    /// Перша нота п'єси — її початок, тож з неї знову звучить вступ. Такт поза виділенням знімає виділення,
    /// а з `leavingLoop` (подвійний тап у циклі) його знімає будь-який такт.
    func seek(toBar bar: Int, x: CGFloat? = nil, map: LayoutMap? = nil, leavingLoop: Bool = false) {
        if isActive { tick() }
        let wasActive = isActive
        let leaves = selection.map { leavingLoop || !$0.contains(bar) } ?? false
        guard let current = cursorTimeline, let next = leaves ? timeline : current else { return }
        let near = leaves ? CursorGeometry.mapBeat(beat, from: current, to: next) : beat
        guard let target = CursorGeometry.seekBeat(x: x, bar: bar, near: near, timeline: next, map: map) else { return }
        if leaves {
            // Звук стартує один раз, уже з нової ноти, а не ще й після зняття виділення.
            if wasActive {
                halt()
                state = .paused
            }
            selection = nil
        }
        wholePass = false
        if wasActive {
            halt()
            start(from: target > 0 ? target : Playback.startPosition(0, track: trackURL == nil ? nil : track, looping: loopTimeline != nil),
                  countIn: false)
        } else {
            position = target
            startBeat = target
        }
    }

    /// Перераховує `beat` з відрендерених кадрів; у кінці п'єси переходить в `idle` на початок.
    /// Цикл не закінчується: позиція береться за модулем довжини кола.
    func tick() {
        guard isActive, let renderer, let schedule else { return }
        let frames = renderer.framesRendered
        if let lapPlan {
            followRamp(lapPlan, frames: frames)
            return
        }
        let elapsed = Playback.beat(startBeat: startBeat, framesRendered: frames, countInFrames: schedule.countInFrames,
                                    latencyFrames: latencyFrames, sampleRate: schedule.sampleRate, tempo: tempo, speed: speed)
        let heard = frames - Int64(schedule.countInFrames + latencyFrames)
        if state == .countingIn, heard >= 0 { state = .playing }
        if renderer.loop, let loopTimeline {
            position = CursorGeometry.loopBeat(elapsed, total: loopTimeline.totalBeats)
            passed(laps: Int(max(0, elapsed) / loopTimeline.totalBeats))
        } else {
            position = elapsed
            if heard >= Int64(schedule.lengthFrames) {
                passed(laps: 1)
                stop()
            }
        }
    }

    /// Позиція, темп і повтор розгону за кадром, який зараз чути.
    private func followRamp(_ plan: LapPlan, frames: Int64) {
        let heard = frames - Int64(plan.countInFrames + latencyFrames)
        if state == .countingIn, heard >= 0 { state = .playing }
        let at = plan.position(atBodyFrame: heard)
        position = at.beat
        passed(laps: at.lapsDone) // коло, що скінчилося, звучало ще в попередньому темпі
        if rampProgress != at.progress { rampProgress = at.progress }
        if tempo != plan.stages[at.stage].tempo { tempo = plan.stages[at.stage].tempo }
    }

    /// Повідомляє про нове зігране коло; наступне починається з першої долі, тож уже ціле.
    private func passed(laps: Int) {
        guard laps > lapsHeard else { return }
        lapsHeard = laps
        if wholePass { onPass?(Int((Double(tempo) * speed).rounded())) }
        wholePass = true
    }

    // MARK: - Private

    private var gains: Gains { Gains(notes: volumes.notes, metronome: volumes.metronome) }

    private func start(from beat: Double, countIn: Bool) {
        guard let timeline = cursorTimeline else { return }
        let engine = engine ?? makeEngine()
        let looping = loopTimeline != nil
        let plan = looping ? ramp.map {
            LapPlan(ramp: $0, from: rampProgress, timeline: timeline, original: originalTempo, speed: speed,
                    sampleRate: PlaybackEngine.sampleRate, countIn: countIn, startBeat: beat)
        } : nil
        let schedule = plan?.stages[0].schedule ?? (looping
            ? PlaybackSchedule.loop(timeline: timeline, tempo: tempo, speed: speed,
                                    sampleRate: PlaybackEngine.sampleRate, countIn: countIn, startBeat: beat)
            : PlaybackSchedule.make(timeline: timeline, tempo: tempo, speed: speed,
                                    sampleRate: PlaybackEngine.sampleRate, countIn: countIn, startBeat: beat))
        let renderer = plan.map { PlaybackRenderer(plan: $0, gains: gains, metronome: metronome) }
            ?? PlaybackRenderer(schedule: schedule, gains: gains, metronome: metronome, loop: looping)
        let trackPlan = trackPlan(from: beat, schedule: schedule, ramp: plan)
        engine.trackVolume = volumes.track
        do {
            try engine.start(renderer, track: trackPlan)
        } catch {
            failure = "Не вдалося увімкнути звук: \(error.localizedDescription)"
            state = .idle
            return
        }
        failure = nil
        self.renderer = renderer
        self.schedule = schedule
        lapPlan = plan
        lapsHeard = 0
        if beat <= 0 { wholePass = true }
        position = beat
        startBeat = beat
        latencyFrames = engine.latencyFrames
        state = countIn ? .countingIn : .playing
        startTimer()
    }

    /// Що грати з активного треку від долі `beat` курсорного Timeline (D-3): секунда треку цієї долі
    /// і швидкість `tempo · speed / bpm`. У циклі доля перекладається в повний прохід від першого входження
    /// першого такту виділення, а коло треку — `Backtrack.segment` (SC-26). Трек звучить після відліку.
    private func trackPlan(from beat: Double, schedule: PlaybackSchedule, ramp: LapPlan? = nil) -> TrackPlan? {
        guard let track, let url = trackURL, track.bpm > 0 else { return nil }
        let rate = track.rate(tempo: tempo, speed: speed)
        let leadIn = Double(schedule.countInFrames) / schedule.sampleRate
        if let loopTimeline, let selection, let timeline,
           let beats = Backtrack.loopBeats(timeline: timeline, loop: loopTimeline, firstBar: selection.lowerBound) {
            let lap = track.segment(firstBeat: beats.lowerBound, lastBeat: beats.upperBound)
            let stages = ramp?.stages.map { stage in
                StretchStage(startTime: track.trackTime(beat: beats.lowerBound + stage.startBeat), loopStart: lap.start,
                             loopDuration: lap.duration, rate: track.rate(tempo: stage.tempo, speed: speed), frames: stage.frames)
            }
            return TrackPlan(url: url, startTime: track.trackTime(beat: beats.lowerBound + beat), rate: rate,
                             leadIn: leadIn, loopStart: lap.start, loopDuration: lap.duration, stages: stages ?? [])
        }
        return TrackPlan(url: url, startTime: track.trackTime(beat: beat), rate: rate, leadIn: leadIn)
    }

    /// Зупиняє звук і таймер, не змінюючи `state` і `beat`.
    private func halt() {
        auditioning = false
        timer?.invalidate()
        timer = nil
        engine?.stop()
        renderer = nil
        schedule = nil
        lapPlan = nil
    }

    /// Нове виділення — позиція на початок циклу; зняте — той самий такт у повному проході. Під час гри — новий розклад.
    private func selectionChanged() {
        let previous = cursorTimeline
        let wasLooping = loopTimeline != nil
        if isActive { tick() }
        let wasActive = isActive
        if wasActive { halt() }
        if ramp != nil {
            ramp = nil
            tempo = tempoBeforeRamp
        }
        if let selection, let piece {
            let loop = Timeline.loop(piece: piece, firstBar: selection.lowerBound, lastBar: selection.upperBound)
            loopTimeline = loop.totalBeats > 0 ? loop : nil
        } else {
            loopTimeline = nil
        }
        wholePass = false
        let target: Double
        if loopTimeline != nil {
            target = 0
        } else if wasLooping, let previous, let full = timeline {
            target = CursorGeometry.mapBeat(beat, from: previous, to: full)
        } else {
            target = position
        }
        if wasActive {
            start(from: target, countIn: false)
        } else {
            position = target
            startBeat = target
        }
    }

    /// Зміна швидкості під час гри: пауза → новий розклад від поточної долі → гра.
    private func restartIfActive() {
        guard isActive else { return }
        tick()
        guard isActive else { return }
        halt()
        wholePass = false
        start(from: position, countIn: false)
    }

    private func makeEngine() -> PlaybackEngine {
        let engine = PlaybackEngine()
        engine.onInterruption = { [weak self] in
            self?.pause()
            self?.stopAudition()
        }
        self.engine = engine
        return engine
    }

    private func startTimer() {
        timer?.invalidate()
        // 20 разів на секунду досить для тексту «такт N»; курсор `PlaybackOverlay` викликає tick() ще й з кадру екрана.
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.auditioning { self.followAudition() } else { self.tick() }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
