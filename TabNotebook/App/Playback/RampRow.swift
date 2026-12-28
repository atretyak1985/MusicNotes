import SwiftUI

/// «Розгін» вибраного циклу: з якого темпу почати, на скільки й після скількох повторів прискорюватись.
/// Налаштування збереженого циклу лишаються з ним; для незбереженого виділення живуть, доки відкрита панель.
struct RampRow: View {
    @Environment(NotebookStore.self) private var store
    let page: Page
    let playback: PlaybackController
    @State private var draft = TempoRamp()

    private var loop: LoopRange? {
        playback.selection.flatMap { bars in page.loops.first { $0.firstBar...$0.lastBar == bars } }
    }
    private var ramp: TempoRamp { playback.ramp ?? loop?.ramp ?? draft }
    private var on: Bool { playback.ramp != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Button("Розгін", systemImage: "speedometer") { on ? playback.stopRamp() : start() }
                        .buttonStyle(ChipStyle(outlined: on))
                        .accessibilityAddTraits(.isToggle)
                        .accessibilityValue(on ? "увімкнено" : "вимкнено")
                        .accessibilityHint("Цикл починає повільно й сам прискорюється до оригінального темпу")
                    choice("з \(ramp.start) %", "Почати з", \.start, TempoRamp.startChoices) { "\($0) %" }
                    choice("+\(ramp.step) %", "Прискорювати на", \.step, TempoRamp.stepChoices) { "+\($0) %" }
                    choice("× \(ramp.repeats)", "Після повторів", \.repeats, TempoRamp.repeatChoices) { "\($0)" }
                }
            }
            .scrollIndicators(.hidden)
            if on { Text(status).font(.subheadline).monospacedDigit().foregroundStyle(Color.muted) }
        }
    }

    private var status: String {
        let percents = ramp.percents, stage = min(playback.rampProgress.stage, percents.count - 1)
        guard stage < percents.count - 1 else { return "100 %, темп оригіналу" }
        return "\(percents[stage]) % · повтор \(playback.rampProgress.lap + 1) з \(ramp.laps), далі \(percents[stage + 1]) %"
    }

    private func start() {
        playback.startRamp(ramp)
    }

    private func choice(_ label: String, _ title: String, _ field: WritableKeyPath<TempoRamp, Int>, _ values: [Int],
                        text: @escaping (Int) -> String) -> some View {
        let value = Binding(get: { ramp[keyPath: field] }, set: { set(field, $0) })
        return Menu {
            Picker(title, selection: value) {
                // Значення з чужого файлу може не бути серед звичайних.
                ForEach(Set(values + [value.wrappedValue]).sorted(), id: \.self) { Text(text($0)).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Text(label).monospacedDigit()
        }
        .buttonStyle(ChipStyle())
        .fixedSize()
        .accessibilityLabel(title)
        .accessibilityValue(text(value.wrappedValue))
    }

    /// Зміна під час розгону починає його заново.
    private func set(_ field: WritableKeyPath<TempoRamp, Int>, _ value: Int) {
        var next = ramp
        next[keyPath: field] = value
        draft = next
        if let loop { store.setRamp(page.id, loop: loop.id, next) }
        if on { playback.startRamp(next) }
    }
}
