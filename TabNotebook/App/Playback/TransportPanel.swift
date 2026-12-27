import SwiftUI

/// Регулятори програвача в модалці, що відкривається кнопкою біля «Грати», тож ноти вони не перекривають: гра/пауза, темп, позиція, швидкість, метроном, відлік і гучності,
/// кнопки темпу й тап-темп (SC-15), пропозиція вказати темп (SC-16), збережені цикли (SC-20),
/// бектреки з гучністю треку (SC-13, SC-22).
struct TransportPanel: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let page: Page
    @Bindable var playback: PlaybackController
    /// «Вказати темп»: відкриває «Про сторінку» з полем темпу.
    var specifyTempo: () -> Void = {}
    /// Моменти тапів (с); після паузи понад `tapReset` починається новий відлік.
    @State private var taps: [TimeInterval] = []
    @State private var savingLoop: LoopDraft?
    /// Значення повзунка швидкості під час перетягування: розклад перебудовується лише на відпусканні.
    @State private var speedDraft: Double?
    @State private var draggingSpeed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    controls
                    PlaybackNotice(playback: playback)
                }
                .font(.callout)
                .frame(maxWidth: 560, alignment: .leading)
                .padding()
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Програвач")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Згорнути", systemImage: "chevron.down") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button(playback.isActive ? "Пауза" : "Грати",
                   systemImage: playback.isActive ? "pause.fill" : "play.fill") { playback.togglePlay() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(playback.isActive ? "Пауза" : "Грати")
            Text(tempoText)
                .monospacedDigit()
                .accessibilityLabel(tempoAccessibility)
            if !playback.tempoSpecified, !tempoChanged {
                Button("Вказати темп", action: specifyTempo)
                    .buttonStyle(.bordered)
                    .accessibilityHint("Відкриває поле темпу в інформації про сторінку")
            }
            Spacer(minLength: 0)
            Text(positionText)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityLabel(positionText)
        }
    }

    @ViewBuilder private var controls: some View {
        HStack(spacing: 6) {
            ForEach([-5, -1, 1, 5], id: \.self) { step in
                Button(step > 0 ? "+\(step)" : "−\(-step)") {
                    playback.changeTempo(to: Playback.steppedTempo(playback.tempo, by: step))
                }
                .monospacedDigit()
                .disabled(!canStep(step))
                .accessibilityLabel(step > 0 ? "Темп плюс \(step)" : "Темп мінус \(-step)")
            }
            Button(taps.isEmpty ? "Тап" : "Тап · \(taps.count)", systemImage: "hand.tap") { tap() }
                .accessibilityLabel("Тап-темп")
                .accessibilityHint("Тапай у такт щонайменше чотири рази")
        }
        .buttonStyle(.bordered)
        if tempoChanged { originalTempo }
        HStack(spacing: 8) {
            LoopsMenu(page: page, playback: playback)
            Button("Зберегти цикл", systemImage: "plus.circle") {
                if let bars = playback.selection { savingLoop = LoopDraft(bars: bars) }
            }
            .disabled(playback.selection == nil)
            .accessibilityHint(playback.selection == nil ? "Спершу виділи такти на аркуші" : "")
        }
        .buttonStyle(.bordered)
        .sheet(item: $savingLoop) { SaveLoopSheet(pageID: page.id, draft: $0) }
        TrackMenu(page: page, playback: playback)
            .buttonStyle(.bordered)
        HStack(spacing: 8) {
            Text("Швидкість")
            Slider(value: speedBinding, in: Playback.speedRange, step: 0.05) { editing in
                draggingSpeed = editing
                if !editing, let draft = speedDraft {
                    speedDraft = nil
                    playback.speed = draft
                }
            }
            .accessibilityLabel("Швидкість")
            .accessibilityValue("\(percent(speedDraft ?? playback.speed)) відсотків")
            Text("\(percent(speedDraft ?? playback.speed)) %")
                .monospacedDigit()
                .frame(minWidth: 52, alignment: .trailing)
        }
        HStack(spacing: 16) {
            Toggle("Метроном", isOn: $playback.metronome)
                .accessibilityLabel("Метроном")
            Toggle("Відлік", isOn: $playback.countIn)
                .accessibilityLabel("Відлік перед стартом")
        }
        .toggleStyle(.button)
        HStack(spacing: 8) {
            Label("Ноти", systemImage: "guitars")
                .labelStyle(.iconOnly)
                .frame(width: 24)
            Slider(value: $playback.volumes.notes, in: 0...1)
                .accessibilityLabel("Гучність нот")
            Label("Метроном", systemImage: "metronome")
                .labelStyle(.iconOnly)
                .frame(width: 24)
            Slider(value: $playback.volumes.metronome, in: 0...1)
                .accessibilityLabel("Гучність метронома")
        }
        if page.activeBacktrack != nil {
            HStack(spacing: 8) {
                Label("Трек", systemImage: "waveform")
                    .labelStyle(.iconOnly)
                    .frame(width: 24)
                Slider(value: $playback.volumes.track, in: 0...1)
                    .accessibilityLabel("Гучність треку")
            }
        }
    }

    /// Під час перетягування пише в чернетку; зміни без перетягування (VoiceOver) застосовує одразу.
    private var speedBinding: Binding<Double> {
        Binding(get: { speedDraft ?? playback.speed }, set: { value in
            if draggingSpeed { speedDraft = value } else { playback.speed = value }
        })
    }

    private var tempoChanged: Bool { playback.tempo != playback.originalTempo }

    /// Оригінал видно, поки грає інший темп: до нього можна повернутись або замінити його поточним.
    private var originalTempo: some View {
        HStack(spacing: 8) {
            Text(playback.tempoSpecified ? "Оригінал: \(playback.originalTempo)" : "Не вказано")
                .monospacedDigit()
                .lineLimit(1)
                .foregroundStyle(.secondary)
                .accessibilityLabel(playback.tempoSpecified ? "Оригінальний темп \(playback.originalTempo)" : "В аркуші темп не вказано")
            Spacer(minLength: 0)
            Button("Повернути") { playback.changeTempo(to: playback.originalTempo) }
                .accessibilityLabel("Повернути темп \(playback.originalTempo)")
            Button("Зберегти") { store.setTempo(page.id, bpm: playback.tempo) }
                .accessibilityLabel("Зберегти темп \(playback.tempo) як оригінальний")
        }
        .buttonStyle(.bordered)
    }

    private var tempoText: String {
        playback.tempoSpecified || tempoChanged ? "♩ = \(playback.tempo)" : "♩ = \(playback.tempo) (не вказано)"
    }

    private var tempoAccessibility: String {
        playback.tempoSpecified || tempoChanged ? "Темп \(playback.tempo) чвертей за хвилину"
            : "Темп \(playback.tempo) чвертей за хвилину, в аркуші не вказано"
    }

    private var positionText: String {
        playback.state == .countingIn ? "Відлік" : "Такт \(playback.barNumber)"
    }

    private func percent(_ speed: Double) -> Int { Int((speed * 100).rounded()) }

    /// Пауза між тапами, після якої відлік починається знову.
    private static let tapReset: TimeInterval = 2
    /// Скільки останніх тапів враховувати: темп іде за грою, а не за першими тапами.
    private static let tapWindow = 8

    private func canStep(_ step: Int) -> Bool {
        Playback.steppedTempo(playback.tempo, by: step) != playback.tempo
    }

    /// Тап-темп (SC-15): від четвертого тапу кожен тап тимчасово ставить округлений темп (`Playback.tapTempo`).
    private func tap() {
        let now = ProcessInfo.processInfo.systemUptime
        if let last = taps.last, now - last > Self.tapReset { taps.removeAll() }
        taps.append(now)
        if taps.count > Self.tapWindow { taps.removeFirst(taps.count - Self.tapWindow) }
        if let bpm = Playback.tapTempo(taps: taps) { playback.changeTempo(to: bpm) }
        let mark = now
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.tapReset))
            if taps.last == mark { taps.removeAll() } // лічильник на кнопці гасне після паузи
        }
    }
}

/// Чому грати нічого (SC-27) або остання помилка звуку. Порожньо, коли все гаразд, тож місця під аркушем не займає.
struct PlaybackNotice: View {
    let playback: PlaybackController

    var body: some View {
        if let failure = playback.failure {
            Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
        } else if let reason = playback.unavailableReason {
            Label(reason, systemImage: "speaker.slash").foregroundStyle(.secondary)
        }
    }
}
