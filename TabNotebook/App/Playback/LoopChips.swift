import SwiftUI

/// Цикли сторінки в панелі керування (D-8, SC-20): плашка вмикає цикл, друга дія над вибраним — перейменувати чи видалити,
/// «+ Цикл» виділяє поточний такт із наступним або зберігає вже виділене.
struct LoopChips: View {
    @Environment(NotebookStore.self) private var store
    let page: Page
    let playback: PlaybackController
    @State private var saving: LoopDraft?
    @State private var renaming: LoopRange?
    @State private var newName = ""

    private var selected: LoopRange? {
        playback.selection.flatMap { bars in page.loops.first { $0.firstBar...$0.lastBar == bars } }
    }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(page.loops) { loop in
                    let on = loop.id == selected?.id
                    Button {
                        playback.selection = on ? nil : loop.firstBar...loop.lastBar
                    } label: {
                        HStack(spacing: 4) {
                            AtMost(width: 180) { Text(loop.name) }
                            Text("· \(PlaybackOverlay.numbers(loop.firstBar...loop.lastBar))").fixedSize()
                        }
                    }
                    .buttonStyle(ChipStyle(outlined: on))
                    .accessibilityLabel("Цикл \(loop.name), \(Self.bars(loop.firstBar...loop.lastBar))")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
                if let selected {
                    Menu {
                        Button("Перейменувати", systemImage: "pencil") {
                            newName = selected.name
                            renaming = selected
                        }
                        Button("Видалити", systemImage: "trash", role: .destructive) { store.deleteLoop(page.id, loop: selected.id) }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .buttonStyle(ChipStyle())
                    .accessibilityLabel("Дії з циклом \(selected.name)")
                }
                if let bars = playback.selection, selected == nil {
                    Button("Зберегти \(PlaybackOverlay.numbers(bars))", systemImage: "plus") { saving = LoopDraft(bars: bars, ramp: playback.ramp) }
                        .buttonStyle(ChipStyle(outlined: true))
                        .accessibilityLabel("Зберегти цикл, \(Self.bars(bars))")
                } else {
                    Button("Цикл", systemImage: "plus", action: selectNew)
                        .buttonStyle(ChipStyle())
                        .accessibilityLabel("Новий цикл")
                        .accessibilityHint("Виділяє два такти. Далі тягни ручки на нотах")
                }
                if playback.selection != nil {
                    Button("Без циклу") { playback.selection = nil }.buttonStyle(ChipStyle())
                }
            }
        }
        .scrollIndicators(.hidden)
        .sheet(item: $saving) { SaveLoopSheet(pageID: page.id, draft: $0) }
        .alert("Перейменувати цикл", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Назва", text: $newName)
            Button("Скасувати", role: .cancel) {}
            Button("Зберегти") {
                if let loop = renaming { store.renameLoop(page.id, loop: loop.id, to: newName) }
            }
            .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    /// Поточний такт і наступний, а коли збережений цикл уже вибрано — два такти після нього.
    private func selectNew() {
        let last = max(0, page.barCount - 1)
        let first = min(last, playback.selection.map { $0.upperBound + 1 } ?? playback.barNumber - 1)
        playback.selection = first...min(last, first + 1)
    }

    /// «такт 3» або «такти 2–4», з 1, як на аркуші.
    static func bars(_ range: ClosedRange<Int>) -> String {
        (range.count == 1 ? "такт " : "такти ") + PlaybackOverlay.numbers(range)
    }
}

/// Виділення, яке зберігається циклом (для `.sheet(item:)`).
struct LoopDraft: Identifiable {
    let id = UUID()
    let bars: ClosedRange<Int>
    let ramp: TempoRamp?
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
                    Text("Цикл: \(LoopChips.bars(draft.bars)).")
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
        store.saveLoop(pageID, name: trimmed, bars: draft.bars, ramp: draft.ramp)
        dismiss()
    }
}

/// Обмежує ширину вмісту: у горизонтальній прокрутці довга назва інакше не скорочувалась би.
private struct AtMost: Layout {
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width: min(width, proposal.width ?? width), height: proposal.height)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
