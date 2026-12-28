import SwiftUI

/// Панель керування під нотами: ноти меншають, але лишаються видними. Гра, такт, темп, цикли, метроном, відлік,
/// трек і гучності (SC-13, SC-15, SC-16, SC-20, SC-22).
///
/// Темп і швидкість — одне число: поруч видно, скільки це відсотків від оригіналу.
struct TransportPanel: View {
    @Environment(NotebookStore.self) private var store
    let page: Page
    @Bindable var playback: PlaybackController
    /// Duo стоїть напівскладеним: панель займає всю нижню половину, кнопка гри велика.
    var stand = false
    /// Найбільша висота; на підставці — точна висота нижньої половини.
    var limit: CGFloat
    /// «Вказати темп»: відкриває «Про сторінку» з полем темпу.
    var specifyTempo: () -> Void
    var close: () -> Void
    /// Моменти тапів (с); після паузи понад `tapReset` починається новий відлік.
    @State private var taps: [TimeInterval] = []
    @State private var showingTracks = false
    @State private var contentHeight: CGFloat = 0
    @State private var width: CGFloat = 0

    private var wide: Bool { width >= 680 && !stand }

    var body: some View {
        ScrollView {
            let columns = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 32)) : AnyLayout(VStackLayout(spacing: stand ? 10 : 12))
            columns {
                VStack(alignment: .leading, spacing: stand ? 10 : 12) {
                    header
                    tempo
                    original
                }
                VStack(alignment: .leading, spacing: 12) {
                    LoopChips(page: page, playback: playback)
                    if playback.selection != nil { RampRow(page: page, playback: playback) }
                    toggles
                    sliders
                }
            }
            .frame(maxWidth: wide ? 1040 : 560)
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .frame(height: stand ? limit : min(limit, contentHeight))
        .background(Color.ground, ignoresSafeAreaEdges: .all)
        .overlay(alignment: .top) { Rectangle().fill(Color.hairline).frame(height: 1) }
        .sheet(isPresented: $showingTracks) { TracksView(pageID: page.id, playback: playback) }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Button { playback.togglePlay() } label: {
                Image(systemName: playback.isActive ? "pause.fill" : "play.fill")
                    .font(.system(size: stand ? 34 : 24))
                    .foregroundStyle(Color.onRust)
                    .frame(width: stand ? 80 : 56, height: stand ? 80 : 56)
                    .background(Color.rust, in: .circle)
            }
            .buttonStyle(.plain)
            .disabled(playback.unavailableReason != nil)
            .opacity(playback.unavailableReason == nil ? 1 : 0.4)
            .accessibilityLabel(playback.isActive ? "Пауза" : "Грати")
            VStack(alignment: .leading, spacing: 2) {
                Text(position).font(Theme.name(24)).monospacedDigit().foregroundStyle(Color.ink)
                if let reason = playback.unavailableReason { Text(reason).font(.subheadline).foregroundStyle(Color.muted) }
                if let left = playback.timeToNotes {
                    Text(IntroCountdown.text(left)).font(.subheadline).monospacedDigit().foregroundStyle(Color.muted)
                }
            }
            Spacer(minLength: 0)
            Button(action: close) {
                Image(systemName: "chevron.down").font(.body.weight(.semibold)).foregroundStyle(Color.ink)
                    .frame(width: 44, height: 44)
                    .background(Color.control, in: .circle)
                    .overlay { Circle().strokeBorder(Color.hairline) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Згорнути керування")
        }
    }

    private var position: String {
        if playback.timeToNotes != nil { return "Вступ" }
        return playback.state == .countingIn ? "Відлік" : "Такт \(playback.barNumber) з \(max(1, page.barCount))"
    }

    private var tempo: some View {
        HStack(spacing: 6) {
            step(-5)
            step(-1)
            Text("\(playback.tempo)")
                .font(Theme.title(50, relativeTo: .largeTitle))
                .monospacedDigit()
                .foregroundStyle(Color.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .accessibilityLabel("Темп \(playback.tempo) чвертей за хвилину")
            step(1)
            step(5)
        }
    }

    private func step(_ delta: Int) -> some View {
        let next = Playback.steppedTempo(playback.tempo, by: delta)
        return Button { playback.changeTempo(to: next) } label: {
            Text(delta > 0 ? "+\(delta)" : "−\(-delta)").font(Theme.name(20)).monospacedDigit()
        }
        .buttonStyle(ChipStyle())
        .disabled(next == playback.tempo)
        .accessibilityLabel(delta > 0 ? "Темп плюс \(delta)" : "Темп мінус \(-delta)")
    }

    private var changed: Bool { playback.tempo != playback.originalTempo }

    /// Оригінал видно завжди: до нього можна повернутись або замінити його поточним темпом.
    private var original: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(originalText).monospacedDigit().foregroundStyle(Color.muted).frame(maxWidth: .infinity, alignment: .leading)
                if changed, playback.ramp == nil {
                    link("Повернути") { playback.changeTempo(to: playback.originalTempo) }
                        .accessibilityLabel("Повернути темп \(playback.originalTempo)")
                } else if !playback.tempoSpecified {
                    link("Вказати", action: specifyTempo).accessibilityHint("Відкриває поле темпу в інформації про сторінку")
                }
                link(taps.isEmpty ? "Тап" : "Тап · \(taps.count)", action: tap)
                    .accessibilityLabel("Тап-темп")
                    .accessibilityHint("Тапай у такт щонайменше чотири рази")
            }
            if changed, playback.ramp == nil {
                link("Зберегти \(playback.tempo) як оригінал") { store.setTempo(page.id, bpm: playback.tempo) }.padding(.leading, -8)
            }
        }
        .font(.subheadline)
    }

    private var originalText: String {
        guard playback.tempoSpecified else { return changed ? "В аркуші темп не вказано" : "Темп не вказано, граю \(playback.originalTempo)" }
        guard changed else { return "Оригінальний темп" }
        return "\(Int((Double(playback.tempo) / Double(playback.originalTempo) * 100).rounded())) % від оригіналу \(playback.originalTempo)"
    }

    private func link(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).fontWeight(.semibold).monospacedDigit().foregroundStyle(Color.rust).lineLimit(1)
                .padding(.horizontal, 8).frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .fixedSize()
    }

    private var toggles: some View {
        HStack(spacing: 8) {
            toggle("Метроном", $playback.metronome)
            toggle("Відлік", $playback.countIn).accessibilityLabel("Відлік перед стартом")
            Button { showingTracks = true } label: {
                Label(source, systemImage: "waveform")
            }
            .buttonStyle(ChipStyle(outlined: page.activeBacktrack != nil))
            .accessibilityLabel("Що грає")
            .accessibilityValue(source)
        }
    }

    /// «Ноти» — лише ноти з аркуша, інакше запис, що грає разом із ними.
    private var source: String { page.activeBacktrack.map(page.label) ?? "Ноти" }

    private func toggle(_ title: String, _ isOn: Binding<Bool>) -> some View {
        Button(title) { isOn.wrappedValue.toggle() }
            .buttonStyle(ChipStyle(outlined: isOn.wrappedValue))
            .fixedSize()
            .accessibilityAddTraits(.isToggle)
            .accessibilityValue(isOn.wrappedValue ? "увімкнено" : "вимкнено")
    }

    private var sliders: some View {
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 0) {
            slider("Ноти", $playback.volumes.notes, label: "Гучність нот")
            slider("Метроном", $playback.volumes.metronome, label: "Гучність метронома")
            if page.activeBacktrack != nil { slider("Трек", $playback.volumes.track, label: "Гучність треку") }
        }
    }

    private func slider(_ title: String, _ value: Binding<Float>, label: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(Color.ink)
            Slider(value: value, in: 0...1).accessibilityLabel(label)
                .accessibilityValue("\(Int((value.wrappedValue * 100).rounded())) %")
        }
        .frame(minHeight: 44)
    }

    /// Пауза між тапами, після якої відлік починається знову.
    private static let tapReset: TimeInterval = 2
    /// Скільки останніх тапів враховувати: темп іде за грою, а не за першими тапами.
    private static let tapWindow = 8

    /// Тап-темп (SC-15): від четвертого тапу кожен тап тимчасово ставить округлений темп (`Playback.tapTempo`).
    private func tap() {
        let now = ProcessInfo.processInfo.systemUptime
        if let last = taps.last, now - last > Self.tapReset { taps.removeAll() }
        taps.append(now)
        if taps.count > Self.tapWindow { taps.removeFirst(taps.count - Self.tapWindow) }
        if let bpm = Playback.tapTempo(taps: taps) { playback.changeTempo(to: bpm) }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Self.tapReset))
            if taps.last == now { taps.removeAll() } // лічильник на кнопці гасне після паузи
        }
    }
}

/// Скільки лишилося до перших нот, поки грає вступ запису. Окремий вигляд, щоб лічба не перемальовувала всю сторінку.
struct IntroCountdown: View {
    let playback: PlaybackController

    var body: some View {
        if let left = playback.timeToNotes {
            Text(Self.text(left))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Color.muted)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.control, in: .capsule)
                .overlay { Capsule().strokeBorder(Color.hairline) }
                .padding(.bottom, 12)
                .allowsHitTesting(false)
        }
    }

    static func text(_ seconds: TimeInterval) -> String { "Ноти через \(Int(seconds.rounded(.up))) с" }
}

/// Стежить за петлею Duo: `true`, поки телефон напівскладений. На інших пристроях і старіших системах завжди `false`.
struct HalfFoldedReader: ViewModifier {
    @Binding var isHalfFolded: Bool

    func body(content: Content) -> some View {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            content.onHingeChange { _, context in isHalfFolded = context.hinge?.status == .partiallyOpen }
        } else {
            content
        }
        #else
        content
        #endif
    }
}
