import SwiftUI

/// «Де починаються ноти» (D-11, SC-24): запис можна слухати й перемотувати, а велика кнопка ставить початок нот
/// на місце, яке чути в мить натискання. Далі — підлаштування кроками й «Перевірити»: запис, ноти й метроном
/// за `Backtrack.checkLead` секунд до початку. Темп треку — окремо: тапи не змінюють початку.
/// Нічого не змінюється, доки не натиснуто «Зберегти».
///
/// Має власний `PlaybackController`, тож транспорт сторінки (його позиція, цикл і швидкість) лишається як був.
struct TrackStartView: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let page: Page
    let track: Backtrack
    @State private var draft: Backtrack
    @State private var taps: [TimeInterval] = []
    @State private var player = PlaybackController()
    @State private var shape = TrackShape()
    /// Росте з кожним натисканням великої кнопки: телефон відповідає вібрацією.
    @State private var presses = 0

    init(page: Page, track: Backtrack) {
        self.page = page
        self.track = track
        _draft = State(initialValue: track)
    }

    private var checking: Bool { player.isActive }
    private var canCheck: Bool { player.unavailableReason == nil && draft.startIsSet }

    var body: some View {
        NavigationStack {
            Form {
                listen
                start
                tempo
                if let failure = player.failure {
                    Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }
            .navigationTitle("Де починаються ноти")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Скасувати", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Зберегти", systemImage: "checkmark", action: save)
                }
            }
            .interactiveDismissDisabled(draft != track)
            .sensoryFeedback(.success, trigger: presses)
            .onAppear {
                player.load(sheet: page.sheet)
                player.setTrack(draft, url: store.audioURL(track))
            }
            .task {
                for await next in TrackShape.load(store.audioURL(track)) { shape = next }
            }
            .onDisappear {
                player.stopAudition()
                player.stop()
            }
            .onChange(of: draft) {
                // «Перевірити» одразу чує нові значення.
                player.setTrack(draft, url: store.audioURL(track))
            }
        }
    }

    // MARK: Прослуховування

    private var listen: some View {
        Section {
            TrackScrubber(player: player, shape: shape, start: draft.startIsSet ? draft.offsetSeconds : nil)
                .listRowSeparator(.hidden)
            Button(player.auditioning ? "Пауза" : "Грати запис",
                   systemImage: player.auditioning ? "pause.fill" : "play.fill", action: toggleAudition)
            Button(action: startHere) {
                Text("Ноти починаються тут")
                    .font(.title3.bold())
                    .frame(maxWidth: .infinity, minHeight: 64)
            }
            .buttonStyle(.borderedProminent)
            .disabled(checking)
            .accessibilityHint("Ставить початок нот на місце запису, яке звучить зараз")
        } header: {
            Text(track.name).textCase(nil)
        } footer: {
            Text("Увімкни запис і натисни велику кнопку, щойно почуєш першу ноту з аркуша. Не влучилося — перемотай і натисни ще раз.")
        }
    }

    // MARK: Початок нот

    private var start: some View {
        Section {
            LabeledContent("Ноти починаються", value: draft.startIsSet ? "з " + Backtrack.clock(draft.offsetSeconds, digits: 2) : "не задано")
                .monospacedDigit()
            stepRow(Backtrack.offsetSteps, label: { "\(Int(($0 * 1000).rounded())) мс" },
                    accessibility: { "Початок нот \($0 > 0 ? "плюс" : "мінус") \(Int((abs($0) * 1000).rounded())) мілісекунд" }) {
                draft = draft.nudged(offsetBy: $0)
            }
            .disabled(!draft.startIsSet)
            Button(checking ? "Зупинити перевірку" : "Перевірити",
                   systemImage: checking ? "stop.fill" : "metronome", action: toggleCheck)
                .disabled(!canCheck)
                .opacity(canCheck ? 1 : 0.4)
        } header: {
            Text("Початок нот")
        } footer: {
            Text("Перевірка грає запис, ноти й метроном за \(Int(Backtrack.checkLead)) секунди до початку. Ноти запізнюються — тисни «−», поспішають — «+».")
        }
    }

    // MARK: Темп треку

    private var tempo: some View {
        Section {
            LabeledContent("Уд./хв", value: String(format: "%.1f", draft.bpm))
                .monospacedDigit()
            stepRow(Backtrack.bpmSteps, label: { Self.number($0) },
                    accessibility: { "Темп треку \($0 > 0 ? "плюс" : "мінус") \(Self.number(abs($0)))" }) {
                draft = draft.nudged(bpmBy: $0)
            }
            HStack {
                Button(action: tap) {
                    Text(taps.isEmpty ? "Тап у долю" : "Тап у долю · \(taps.count)")
                        .monospacedDigit()
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .disabled(!player.auditioning)
                .accessibilityHint("Тапай у кожну долю запису щонайменше \(TapTempo.minimumTaps) рази")
                if !taps.isEmpty {
                    Button("Скинути тапи", systemImage: "arrow.counterclockwise") { taps.removeAll() }
                        .labelStyle(.iconOnly)
                        .frame(minHeight: 44)
                }
            }
            .buttonStyle(.bordered)
        } header: {
            Text("Темп треку, якщо він інший")
        } footer: {
            Text("Потрібно, лише коли ноти починаються вчасно, а далі розходяться із записом. Увімкни запис і тапай у кожну долю: від \(TapTempo.minimumTaps)-го тапу зміниться темп. Початок нот тапи не змінюють.")
        }
    }

    private func stepRow(_ steps: [Double], label: @escaping (Double) -> String,
                         accessibility: @escaping (Double) -> String, apply: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 6) {
            ForEach(steps, id: \.self) { step in
                Button { apply(step) } label: {
                    Text((step > 0 ? "+" : "−") + label(abs(step)))
                        .font(.subheadline)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity, minHeight: 30)
                }
                    .accessibilityLabel(accessibility(step))
            }
        }
        .buttonStyle(.bordered)
    }

    private static func number(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }

    // MARK: Дії

    private func toggleAudition() {
        if player.auditioning {
            player.stopAudition()
        } else {
            player.stop()
            taps.removeAll()
            player.auditionTrack()
        }
    }

    /// Секунда запису, яку чути зараз (уже з поправкою на затримку виходу), або місце, куди його перемотано.
    private func startHere() {
        draft = draft.starting(at: max(0, player.trackTime ?? player.auditionTime))
        presses += 1
    }

    /// Час тапу — секунда треку, яку чути зараз. Змінюється лише темп.
    private func tap() {
        guard let time = player.trackTime else { return }
        taps.append(time)
        if let bpm = TapTempo.bpm(taps: taps) { draft.bpm = Backtrack.clampedBPM(bpm) }
    }

    private func toggleCheck() {
        if checking {
            player.stop()
            return
        }
        player.stopAudition()
        player.metronome = true
        player.play(lead: Backtrack.checkLead)
    }

    private func save() {
        store.alignBacktrack(page.id, to: draft)
        dismiss()
    }
}

/// Повзунок позиції в записі поверх його обрисів. Частина з нотами — кольорова, вступ — сірий.
private struct TrackScrubber: View {
    let player: PlaybackController
    let shape: TrackShape
    let start: TimeInterval?
    /// Місце під пальцем; у програвач іде, коли палець відпущено.
    @State private var dragged: TimeInterval?

    private static let knob: CGFloat = 16
    private var time: TimeInterval { min(dragged ?? player.auditionTime, max(shape.duration, 0)) }

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { proxy in
                let width = max(1, proxy.size.width - Self.knob)
                let x = { (time: TimeInterval) in shape.duration > 0 ? Self.knob / 2 + width * min(max(time / shape.duration, 0), 1) : Self.knob / 2 }
                ZStack(alignment: .topLeading) {
                    bars(startX: start.map(x), inset: Self.knob / 2, width: width)
                    if let start {
                        Rectangle().fill(Color.ink).frame(width: 2).offset(x: x(start) - 1)
                    }
                    Rectangle().fill(Color.rust).frame(width: 2)
                        .overlay(alignment: .bottom) { Circle().fill(Color.rust).frame(width: Self.knob, height: Self.knob) }
                        .offset(x: x(time) - 1)
                }
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { value in
                    dragged = min(max((value.location.x - Self.knob / 2) / width, 0), 1) * shape.duration
                }.onEnded { _ in
                    if let dragged { player.seekAudition(to: dragged) }
                    dragged = nil
                })
            }
            .frame(height: 72)
            HStack {
                Text(Backtrack.clock(time))
                Spacer()
                Text(Backtrack.clock(shape.duration))
            }
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(Color.muted)
        }
        .disabled(shape.duration <= 0)
        .accessibilityRepresentation {
            Slider(value: Binding(get: { time }, set: { player.seekAudition(to: $0) }), in: 0...max(shape.duration, 1), step: 1) {
                Text("Місце в записі")
            }
            .accessibilityValue("\(Backtrack.clock(time)) з \(Backtrack.clock(shape.duration))")
        }
    }

    private func bars(startX: CGFloat?, inset: CGFloat, width: CGFloat) -> some View {
        Canvas { context, size in
            let count = max(1, shape.peaks.count), step = width / CGFloat(count), middle = size.height / 2
            for (index, peak) in shape.peaks.enumerated() {
                let x = inset + CGFloat(index) * step, height = max(2, CGFloat(peak) * (size.height - 8))
                let played = startX.map { x + step / 2 >= $0 } ?? false
                context.fill(Path(roundedRect: CGRect(x: x, y: middle - height / 2, width: max(1, step * 0.65), height: height), cornerRadius: 1),
                             with: .color(played ? Color.rust.opacity(0.55) : Color.line.opacity(0.7)))
            }
        }
    }
}
