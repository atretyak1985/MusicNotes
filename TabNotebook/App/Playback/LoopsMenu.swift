import SwiftUI

/// Меню збережених циклів сторінки (D-8, SC-20): вибір виділяє такти циклу, далі перейменувати чи видалити.
struct LoopsMenu: View {
    @Environment(NotebookStore.self) private var store
    let page: Page
    let playback: PlaybackController
    @State private var renaming: LoopRange?
    @State private var newName = ""

    var body: some View {
        Menu {
            if page.loops.isEmpty {
                Text("Збережених циклів ще немає")
            }
            ForEach(page.loops) { loop in
                Menu {
                    Button("Вибрати", systemImage: "repeat") { playback.selection = loop.firstBar...loop.lastBar }
                    Button("Перейменувати", systemImage: "pencil") {
                        newName = loop.name
                        renaming = loop
                    }
                    Button("Видалити", systemImage: "trash", role: .destructive) { store.deleteLoop(page.id, loop: loop.id) }
                } label: {
                    Label("\(loop.name) · \(Self.bars(loop.firstBar...loop.lastBar))",
                          systemImage: playback.selection == loop.firstBar...loop.lastBar ? "checkmark" : "repeat")
                }
            }
        } label: {
            Label("Цикли", systemImage: "list.bullet")
        }
        .accessibilityLabel("Збережені цикли")
        .alert("Перейменувати цикл", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Назва", text: $newName)
            Button("Скасувати", role: .cancel) {}
            Button("Зберегти") {
                if let loop = renaming { store.renameLoop(page.id, loop: loop.id, to: newName) }
            }
            .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    /// «такт 3» або «такти 2–4», з 1, як на аркуші.
    static func bars(_ range: ClosedRange<Int>) -> String {
        range.lowerBound == range.upperBound ? "такт \(range.lowerBound + 1)"
            : "такти \(range.lowerBound + 1)–\(range.upperBound + 1)"
    }
}

/// Виділення, яке зберігається циклом (для `.sheet(item:)`).
struct LoopDraft: Identifiable {
    let id = UUID()
    let bars: ClosedRange<Int>
}

/// Лист «Зберегти цикл»: назва непорожня після обрізання пробілів, межі — виділені такти.
struct SaveLoopSheet: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let pageID: Page.ID
    let draft: LoopDraft
    @State private var name = ""
    @FocusState private var focused: Bool

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("соло", text: $name)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(save)
                } header: {
                    Text("Назва")
                } footer: {
                    Text("Цикл: \(LoopsMenu.bars(draft.bars)). Його можна вибрати в меню «Цикли».")
                }
            }
            .navigationTitle("Зберегти цикл")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Скасувати", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Зберегти", systemImage: "checkmark", action: save).disabled(trimmed.isEmpty)
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        guard !trimmed.isEmpty else { return }
        store.saveLoop(pageID, name: trimmed, bars: draft.bars)
        dismiss()
    }
}
