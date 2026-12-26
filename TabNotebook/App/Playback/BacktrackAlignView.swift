import SwiftUI

/// Вирівнювання бектрека (D-11, SC-24): «Грати трек» від 0 с, тапи в долю (від четвертого — темп треку й такт 1
/// через `TapAlignment`), кнопки підлаштування й «Перевірити» — трек з метрономом від такту 1.
/// Нічого не змінюється, доки не натиснуто «Зберегти».
///
/// Має власний `PlaybackController`, тож транспорт сторінки (його позиція, цикл і швидкість) лишається як був.
struct BacktrackAlignView: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let page: Page
    let track: Backtrack
    @State private var draft: Backtrack
    @State private var taps: [TimeInterval] = []
    @State private var player = PlaybackController()

    init(page: Page, track: Backtrack) {
        self.page = page
        self.track = track
        _draft = State(initialValue: track)
    }

    private var checking: Bool { player.isActive }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button(player.auditioning ? "Зупинити трек" : "Грати трек",
                           systemImage: player.auditioning ? "stop.fill" : "play.fill", action: toggleAudition)
                    Button(action: tap) {
                        Text(taps.isEmpty ? "Тап" : "Тап · \(taps.count)")
                            .font(.title2.bold())
                            .frame(maxWidth: .infinity, minHeight: 88)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!player.auditioning)
                    .accessibilityLabel("Тап у долю")
                    .accessibilityHint("Тапай у кожну долю треку щонайменше \(TapTempo.minimumTaps) рази, перший тап — такт 1")
                    if !taps.isEmpty {
                        Button("Скинути тапи", systemImage: "arrow.counterclockwise") { taps.removeAll() }
                    }
                } header: {
                    Text("Тапи")
                } footer: {
                    Text("Увімкни трек і тапай у кожну долю з такту 1. Від \(TapTempo.minimumTaps)-го тапу темп і початок рахуються самі.")
                }

                Section("Такт 1 у треку") {
                    LabeledContent("Початок", value: String(format: "%.3f с", draft.offsetSeconds))
                        .monospacedDigit()
                    stepRow(Backtrack.offsetSteps, label: { "\(Int(($0 * 1000).rounded())) мс" },
                            accessibility: { "Початок \($0 > 0 ? "плюс" : "мінус") \(Int((abs($0) * 1000).rounded())) мілісекунд" }) {
                        draft = draft.nudged(offsetBy: $0)
                    }
                }

                Section("Темп треку") {
                    LabeledContent("Уд./хв", value: String(format: "%.1f", draft.bpm))
                        .monospacedDigit()
                    stepRow(Backtrack.bpmSteps, label: { Self.number($0) },
                            accessibility: { "Темп треку \($0 > 0 ? "плюс" : "мінус") \(Self.number(abs($0)))" }) {
                        draft = draft.nudged(bpmBy: $0)
                    }
                }

                Section {
                    Button(checking ? "Зупинити перевірку" : "Перевірити",
                           systemImage: checking ? "stop.fill" : "metronome", action: toggleCheck)
                        .disabled(player.unavailableReason != nil)
                } footer: {
                    Text("Трек і метроном від такту 1: клацання мають збігатися.")
                }

                if let failure = player.failure {
                    Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                }
            }
            .navigationTitle("Вирівняти «\(track.name)»")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Скасувати", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Зберегти", systemImage: "checkmark", action: save)
                }
            }
            .onAppear {
                player.load(sheet: page.sheet)
                player.setTrack(draft, url: store.audioURL(track))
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

    private func stepRow(_ steps: [Double], label: @escaping (Double) -> String,
                         accessibility: @escaping (Double) -> String, apply: @escaping (Double) -> Void) -> some View {
        HStack {
            ForEach(steps, id: \.self) { step in
                Button((step > 0 ? "+" : "−") + label(abs(step))) { apply(step) }
                    .monospacedDigit()
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(accessibility(step))
            }
        }
        .buttonStyle(.bordered)
    }

    private static func number(_ value: Double) -> String {
        value.rounded() == value ? String(Int(value)) : String(format: "%.1f", value)
    }

    private func toggleAudition() {
        if player.auditioning {
            player.stopAudition()
        } else {
            player.stop()
            taps.removeAll()
            player.auditionTrack()
        }
    }

    /// Час тапу — секунда треку, яку чути зараз. Від четвертого тапу темп і такт 1 перераховуються.
    private func tap() {
        guard let time = player.trackTime else { return }
        taps.append(time)
        if let alignment = TapAlignment.align(taps: taps) {
            var next = draft
            next.bpm = Backtrack.clampedBPM(alignment.bpm)
            next.offsetSeconds = alignment.offsetSeconds
            draft = next
        }
    }

    private func toggleCheck() {
        if checking {
            player.stop()
            return
        }
        player.stopAudition()
        player.metronome = true
        player.countIn = false
        player.volumes.notes = 0
        player.stop() // від такту 1
        player.play()
    }

    private func save() {
        store.alignBacktrack(page.id, track: track.id, bpm: draft.bpm, offset: draft.offsetSeconds)
        dismiss()
    }
}
