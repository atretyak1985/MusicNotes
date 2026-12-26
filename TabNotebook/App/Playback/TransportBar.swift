import SwiftUI

/// Панель програвача під аркушем: гра/пауза, темп, позиція, швидкість, метроном, відлік і гучності.
/// Для сторінки без розпізнаних нот показує лише причину, чому грати нічого (SC-27).
struct TransportBar: View {
    @Bindable var playback: PlaybackController
    @State private var expanded = true
    /// Значення повзунка швидкості під час перетягування: розклад перебудовується лише на відпусканні.
    @State private var speedDraft: Double?
    @State private var draggingSpeed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let reason = playback.unavailableReason {
                Label(reason, systemImage: "speaker.slash")
                    .foregroundStyle(.secondary)
            } else {
                header
                if expanded { controls }
            }
            if let failure = playback.failure {
                Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            }
        }
        .font(.callout)
        .padding(12)
        .frame(maxWidth: 560, alignment: .leading)
        .background(.regularMaterial, in: .rect(cornerRadius: 16))
        .padding(.horizontal)
        .padding(.bottom, 8)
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
            Spacer(minLength: 0)
            Text(positionText)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityLabel(positionText)
            Button(expanded ? "Сховати регулятори" : "Показати регулятори",
                   systemImage: expanded ? "chevron.down" : "slider.horizontal.3") {
                withAnimation(.snappy) { expanded.toggle() }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.bordered)
            .accessibilityLabel(expanded ? "Сховати регулятори" : "Показати регулятори")
        }
    }

    @ViewBuilder private var controls: some View {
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
    }

    /// Під час перетягування пише в чернетку; зміни без перетягування (VoiceOver) застосовує одразу.
    private var speedBinding: Binding<Double> {
        Binding(get: { speedDraft ?? playback.speed }, set: { value in
            if draggingSpeed { speedDraft = value } else { playback.speed = value }
        })
    }

    private var tempoText: String {
        playback.tempoSpecified ? "♩ = \(playback.tempo)" : "♩ = \(playback.tempo) (не вказано)"
    }

    private var tempoAccessibility: String {
        playback.tempoSpecified ? "Темп \(playback.tempo) чвертей за хвилину"
            : "Темп \(playback.tempo) чвертей за хвилину, в аркуші не вказано"
    }

    private var positionText: String {
        playback.state == .countingIn ? "Відлік" : "Такт \(playback.barNumber)"
    }

    private func percent(_ speed: Double) -> Int { Int((speed * 100).rounded()) }
}
