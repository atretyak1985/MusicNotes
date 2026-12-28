import SwiftUI
import UniformTypeIdentifiers

/// З чим відкривається програвач кожної сторінки. На самій сторінці це можна змінити, не чіпаючи налаштувань.
enum PlayerDefaults {
    static let metronome = "playerMetronome"
    static let countIn = "playerCountIn"

    @MainActor static func apply(to playback: PlaybackController) {
        playback.metronome = UserDefaults.standard.bool(forKey: metronome)
        playback.countIn = UserDefaults.standard.bool(forKey: countIn)
    }
}

struct SettingsView: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(PlayerDefaults.metronome) private var metronome = false
    @AppStorage(PlayerDefaults.countIn) private var countIn = false
    @AppStorage(AppearanceChoice.key) private var appearance = AppearanceChoice.system
    @State private var key = ""
    @State private var share: ShareItem?
    @State private var busy = false
    @State private var choosingFile = false
    @State private var imported: ImportedNotebook?
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Picker("Тема", selection: $appearance) {
                    ForEach(AppearanceChoice.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                claude
                transfer
                Section("Програвач") {
                    Toggle("Метроном", isOn: $metronome)
                    Toggle("Відлік перед стартом", isOn: $countIn)
                }
                PedalSettings()
                Section("Про блокнот") {
                    LabeledContent("Композицій", value: "\(store.book.pages.count)")
                    LabeledContent("Версія", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                    Link("Політика приватності", destination: Links.privacy)
                    Link("Підтримка", destination: Links.support)
                }
            }
            .navigationTitle("Налаштування")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово", systemImage: "checkmark") { dismiss() } } }
            .sheet(item: $share) { ShareSheet(url: $0.url) }
            .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.data]) { open($0) }
            .confirmationDialog("Імпортувати блокнот?", isPresented: Binding(get: { imported != nil }, set: { if !$0 { imported = nil } }),
                                titleVisibility: .visible, presenting: imported) { notebook in
                Button("Додати до мого блокнота") { finish(notebook, replacing: false) }
                Button("Замінити мій блокнот", role: .destructive) { finish(notebook, replacing: true) }
                Button("Скасувати", role: .cancel) { store.discard(notebook) }
            } message: { notebook in
                Text("У файлі композицій: \(notebook.notebook.pages.count). Заміна назавжди видалить усе, що є в блокноті на цьому пристрої.")
            }
            .alert("Перенесення", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("Гаразд") {}
            } message: {
                Text(message ?? "")
            }
        }
    }

    private var claude: some View {
        Section {
            if store.hasKey {
                LabeledContent("Ключ", value: "збережено")
                Button("Видалити ключ", role: .destructive) { store.setKey(nil) }
                if store.consented {
                    LabeledContent("Надсилання фото", value: "дозволено")
                    Button("Відкликати згоду", role: .destructive) { store.setConsent(false) }
                }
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
            Text("З ключем і твоєю згодою кожна нова сторінка надсилається до Claude (Anthropic) і повертається чистим аркушем А4. Кожна сторінка платна, оплата йде з рахунку Claude API, окремого від підписки. Anthropic зберігає такі запити до 30 днів. Ключ лежить у Keychain цього пристрою. Без ключа працює все, крім перемальовування.")
        }
    }

    private var transfer: some View {
        Section {
            Button("Експортувати блокнот", systemImage: "square.and.arrow.up") { export() }
                .disabled(store.book.pages.isEmpty)
            Button("Імпортувати блокнот", systemImage: "square.and.arrow.down") { choosingFile = true }
                .disabled(!store.working.isEmpty)
            if busy { ProgressView() }
        } header: {
            Text("Перенесення між пристроями")
        } footer: {
            Text("Експорт збирає в один файл усі композиції, фото, цикли й бектреки. Надішли його на інший пристрій, наприклад через AirDrop, збережи у «Файлах» і вибери там «Імпортувати блокнот». Ключ Claude API у файл не потрапляє.")
        }
        .disabled(busy)
    }

    private func export() {
        run { share = ShareItem(url: try await store.exportArchive()) }
    }

    private func open(_ result: Result<URL, Error>) {
        run { imported = try await store.openArchive(result.get()) }
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        busy = true
        Task {
            do { try await work() } catch { message = error.localizedDescription }
            busy = false
        }
    }

    private func finish(_ notebook: ImportedNotebook, replacing: Bool) {
        imported = nil
        do {
            let count = try store.importArchive(notebook, replacing: replacing)
            let skipped = notebook.notebook.pages.count - count
            message = "Додано композицій: \(count)." + (skipped > 0 ? " Пропущено, бо вже є: \(skipped)." : "")
        } catch {
            store.discard(notebook)
            message = error.localizedDescription
        }
    }
}
