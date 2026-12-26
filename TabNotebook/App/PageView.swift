import PDFKit
import SwiftUI

struct PageView: View {
    @Environment(NotebookStore.self) private var store
    let page: Page
    @Binding var selection: Page.ID?
    @State private var showingOriginal = false
    @State private var document: PDFDocument?
    /// Карта показаного чистого аркуша для курсора й виділення; `nil`, коли показано рукопис.
    @State private var layoutMap: LayoutMap?
    @State private var loaded = false
    @State private var share: ShareItem?
    @State private var editing = false
    @State private var fixing = false
    @State private var showingSettings = false
    @State private var splitting = false
    /// Транспорт живе стільки, скільки відкрита сторінка: швидкість не зберігається й при новому відкритті знову 100 %.
    @State private var playback = PlaybackController()

    private struct LoadKey: Equatable { var original: Bool; var clean: Bool; var revision: Int }

    var body: some View {
        VStack(spacing: 0) { // банер під аркушем, а не поверх нього: інакше він закриває останній рядок
            Group {
                if let document {
                    PDFPreview(document: document, playback: layoutMap == nil ? nil : playback, map: layoutMap)
                } else if loaded {
                    ContentUnavailableView("Файл сторінки не знайдено", systemImage: "doc.questionmark")
                } else {
                    Color(.secondarySystemBackground)
                }
            }
            .ignoresSafeArea(edges: .bottom)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                TransportBar(page: page, playback: playback) { editing = true }
            }
            status
        }
        .background(Color(.secondarySystemBackground))
        .navigationTitle(page.title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: LoadKey(original: showingOriginal, clean: page.hasClean, revision: store.revision)) {
            document = store.document(for: page, original: showingOriginal)
            // Та сама розкладка, з якої `PDFRenderer` зробив чистий аркуш.
            layoutMap = page.hasClean && !showingOriginal ? page.sheet.map { ScoreLayout.layout(for: $0).map } : nil
            loaded = true
        }
        .toolbar { toolbar }
        .onChange(of: page.piece, initial: true) { playback.load(sheet: page.sheet) }
        .onDisappear { playback.stop() }
        .sheet(item: $share) { ShareSheet(url: $0.url) }
        .sheet(isPresented: $editing) { PageInfoView(page: page) }
        .sheet(isPresented: $fixing) { FixView(page: page) }
        .sheet(isPresented: $showingSettings) { SettingsView() }
        .sheet(isPresented: $splitting) { SplitView(page: page) }
        .alert("Цикл видалено", isPresented: Binding(get: { store.notice != nil }, set: { if !$0 { store.notice = nil } })) {
            Button("Гаразд") {}
        } message: {
            Text(store.notice ?? "")
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        // Кожна дія має і назву, і значок: на Duo система ставить панель збоку й показує самі значки.
        ToolbarItemGroup(placement: .primaryAction) {
            Button(playback.isActive ? "Пауза" : "Грати",
                   systemImage: playback.isActive ? "pause.fill" : "play.fill") { playback.togglePlay() }
                .disabled(playback.unavailableReason != nil)
                .accessibilityHint(playback.unavailableReason ?? "")
            if page.hasClean, page.hasOriginal {
                Button(showingOriginal ? "Чистий аркуш" : "Рукопис",
                       systemImage: showingOriginal ? "music.note.list" : "hand.draw") { showingOriginal.toggle() }
            }
            Button("Поділитися або надрукувати", systemImage: "square.and.arrow.up") {
                share = store.export(page, original: showingOriginal).map(ShareItem.init)
            }
        }
        ToolbarItemGroup(placement: .secondaryAction) {
            Button("Назва, теги, нотатка", systemImage: "pencil") { editing = true }
            if page.sheet != nil, page.hasOriginal {
                Button("Звірити й виправити", systemImage: "checklist") { fixing = true }
                Button("Прочитати фото заново", systemImage: "arrow.clockwise") { recognize() }
                    .disabled(store.working.contains(page.id))
            }
            Button("Об'єднати з наступною", systemImage: "rectangle.stack.badge.plus") { store.merge(page.id) }
                .disabled(!store.book.canMerge(page.id) || busy(page.id) || neighbor(1).map(busy) ?? true)
            Button("Розділити", systemImage: "scissors") { splitting = true }
                .disabled(page.systemCount < 2 || busy(page.id))
            Button("Попередня сторінка", systemImage: "chevron.left") { step(-1) }.disabled(neighbor(-1) == nil)
            Button("Наступна сторінка", systemImage: "chevron.right") { step(1) }.disabled(neighbor(1) == nil)
        }
    }

    @ViewBuilder private var status: some View {
        if store.working.contains(page.id) {
            banner { ProgressView(); Text("Claude читає рукопис. Це може тривати кілька хвилин, не закривай застосунок.") }
        } else if let failure = store.failures[page.id] {
            banner {
                Text(failure)
                Button("Ще раз") { recognize() }.buttonStyle(.borderedProminent)
            }
        } else if !page.hasClean {
            banner {
                Text(store.hasKey ? "Це фото рукопису." : "Щоб отримати чистий аркуш, додай ключ Claude API.")
                Button(store.hasKey ? "Перемалювати на А4" : "Додати ключ") { recognize() }.buttonStyle(.borderedProminent)
            }
        } else if let sheet = page.sheet, !sheet.questions.isEmpty || !sheet.rhythmWarnings().isEmpty {
            banner {
                Text("Місць, які варто звірити: \(sheet.questions.count + sheet.rhythmWarnings().count)")
                Button("Показати") { fixing = true }.buttonStyle(.bordered)
            }
        }
    }

    private func banner<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 12) { content() }
            .font(.callout)
            .padding(12)
            .frame(maxWidth: 560)
            .background(.regularMaterial, in: .rect(cornerRadius: 16))
            .padding()
    }

    private func recognize() {
        guard store.hasKey else {
            showingSettings = true
            return
        }
        Task { await store.recognize(page.id) }
    }

    private func busy(_ id: Page.ID) -> Bool { store.working.contains(id) }

    private func neighbor(_ offset: Int) -> Page.ID? {
        guard let number = store.book.number(of: page.id) else { return nil }
        let index = number - 1 + offset
        return store.book.pages.indices.contains(index) ? store.book.pages[index].id : nil
    }

    private func step(_ offset: Int) {
        if let id = neighbor(offset) { selection = id }
    }
}

/// Вибір рядка, перед яким сторінка розділяється на дві.
private struct SplitView: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let page: Page

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(Array(2...max(2, page.systemCount)), id: \.self) { row in
                        Button("Розділити перед рядком \(row)", systemImage: "scissors") {
                            store.split(page.id, atSystem: row - 1)
                            dismiss()
                        }
                    }
                } footer: {
                    Text("Рядки до вибраного лишаються на цій сторінці, решта переходить на нову сторінку одразу після неї. Треки лишаються тут. Збережений цикл, що перетинає межу, буде видалено.")
                }
            }
            .navigationTitle("Розділити")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Скасувати", systemImage: "xmark") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct PageInfoView: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let page: Page
    @State private var title: String
    @State private var tags: String
    @State private var note: String
    @State private var tempo: String

    init(page: Page) {
        self.page = page
        _title = State(initialValue: page.title)
        _tags = State(initialValue: page.tags.joined(separator: ", "))
        _note = State(initialValue: page.note)
        _tempo = State(initialValue: (page.piece?.tempo).flatMap { $0 > 0 ? String($0) : nil } ?? "")
    }

    /// Порожнє поле — темп не змінюється; інакше ціле в `Playback.tempoRange`.
    private enum TempoInput: Equatable { case unchanged, value(Int), invalid }

    private var tempoInput: TempoInput {
        let text = tempo.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return .unchanged }
        guard let value = Int(text), Playback.tempoRange.contains(value) else { return .invalid }
        return .value(value)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Назва") { TextField("Назва", text: $title, axis: .vertical) }
                Section {
                    TextField("блюз, урок 5", text: $tags)
                } header: {
                    Text("Теги")
                } footer: {
                    Text("Через кому. За ними можна шукати.")
                }
                if page.piece != nil {
                    Section {
                        TextField("не вказано", text: $tempo)
                            .keyboardType(.numberPad)
                            .accessibilityLabel("Темп, чвертей за хвилину")
                    } header: {
                        Text("Темп (♩ =)")
                    } footer: {
                        Text(tempoInput == .invalid
                             ? "Ціле число від \(Playback.tempoRange.lowerBound) до \(Playback.tempoRange.upperBound)."
                             : "Друкується на аркуші, за ним можна шукати. Повторне розпізнавання його не змінить.")
                            .foregroundStyle(tempoInput == .invalid ? .red : .secondary)
                    }
                }
                Section("Нотатка") { TextField("Що повторити, що спитати", text: $note, axis: .vertical).lineLimit(4...) }
            }
            .navigationTitle("Про сторінку")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Скасувати", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Зберегти", systemImage: "checkmark") {
                        let list = tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        let bpm: Int? = if case .value(let value) = tempoInput { value } else { nil }
                        store.edit(page.id, title: title, tags: list, note: note, tempo: bpm)
                        dismiss()
                    }
                    .disabled(tempoInput == .invalid)
                }
            }
        }
    }
}

private struct FixView: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let page: Page
    @State private var correction = ""

    var body: some View {
        let questions = page.sheet?.questions ?? [], warnings = page.sheet?.rhythmWarnings() ?? []
        NavigationStack {
            Form {
                if !questions.isEmpty { Section("Claude вагався") { ForEach(questions, id: \.self) { Text($0) } } }
                if !warnings.isEmpty { Section("Перевірка ритму") { ForEach(warnings, id: \.self) { Text($0) } } }
                Section {
                    TextField("Другий рядок, такт 3: остання нота 5, а не 3", text: $correction, axis: .vertical).lineLimit(3...)
                } header: {
                    Text("Що виправити")
                } footer: {
                    Text(store.hasKey ? "Напиши своїми словами, Claude виправить аркуш." : "Щоб виправляти, додай ключ Claude API в налаштуваннях.")
                }
            }
            .navigationTitle("Звірити")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрити", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Виправити", systemImage: "checkmark") {
                        let text = correction
                        Task { await store.recognize(page.id, correction: text) }
                        dismiss()
                    }
                    .disabled(correction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !store.hasKey || store.working.contains(page.id))
                }
            }
        }
    }
}

struct SettingsView: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var key = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if store.hasKey {
                        LabeledContent("Ключ", value: "збережено")
                        Button("Видалити ключ", role: .destructive) { store.setKey(nil) }
                    } else {
                        SecureField("sk-ant-…", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("Зберегти") {
                            store.setKey(key)
                            key = ""
                        }
                        .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Link("Створити ключ у Claude Console", destination: URL(string: "https://platform.claude.com/settings/keys")!)
                    }
                } header: {
                    Text("Claude API")
                } footer: {
                    Text("З ключем кожна нова сторінка одразу надсилається до Claude й повертається чистим аркушем А4. Кожна сторінка платна, оплата йде з рахунку Claude API, окремого від підписки. Anthropic зберігає такі запити до 30 днів. Ключ лежить у Keychain цього пристрою. Без ключа працює все, крім перемальовування.")
                }
            }
            .navigationTitle("Налаштування")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово", systemImage: "checkmark") { dismiss() } } }
        }
    }
}
