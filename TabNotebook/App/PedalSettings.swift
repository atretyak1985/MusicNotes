import SwiftUI

/// Розділ «Педаль» у налаштуваннях: дія кожної з двох педалей і клавіша, яку вона надсилає.
struct PedalSettings: View {
    static let key = "pedals"
    @AppStorage(key) private var stored = ""
    /// Педаль, натискання якої чекаємо.
    @State private var learning: PedalSide?

    private var setup: PedalSetup { PedalSetup(stored: stored) }

    var body: some View {
        Section {
            ForEach(PedalSide.allCases, id: \.self) { side in
                Picker(side.title, selection: action(side)) {
                    ForEach(PedalAction.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Button { learning = learning == side ? nil : side } label: {
                    HStack {
                        Text(learning == side ? "Натисни педаль…" : "Навчити педаль")
                        Spacer(minLength: 8)
                        Text(learning == side ? "Скасувати" : setup.keyNames(side)).foregroundStyle(Color.muted).lineLimit(1)
                    }
                }
                .accessibilityLabel("\(side.title): \(learning == side ? "натисни педаль" : "навчити")")
                .accessibilityValue(learning == side ? "" : setup.keyNames(side))
            }
            if setup != PedalSetup() {
                Button("Скинути педалі") {
                    learning = nil
                    stored = ""
                }
            }
        } header: {
            Text("Педаль")
        } footer: {
            Text("Підійде Bluetooth-педаль для гортання нот. З'єднай її в налаштуваннях iPhone чи iPad. Якщо вона не реагує, торкни «Навчити педаль» і натисни її. Пробіл на клавіатурі вмикає гру й паузу.")
        }
        .background { if let learning { KeyCatcher { learn($0, learning) } } }
        .sensoryFeedback(.success, trigger: stored)
    }

    private func action(_ side: PedalSide) -> Binding<PedalAction> {
        Binding(get: { setup[side].action }, set: { action in
            var next = setup
            next[side].action = action
            stored = next.stored
        })
    }

    private func learn(_ key: Int, _ side: PedalSide) -> Bool {
        var next = setup
        guard next.learn(key, for: side) else { return false }
        stored = next.stored
        learning = nil
        return true
    }
}
