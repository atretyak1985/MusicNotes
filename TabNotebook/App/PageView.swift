import PDFKit
import SwiftUI

/// Як показано сторінку.
private enum SheetMode: String, CaseIterable, Identifiable {
    case screen = "Екран", a4 = "А4", original = "Рукопис"
    var id: Self { self }
    var icon: String {
        switch self {
        case .screen: "music.note.list"
        case .a4: "doc.text"
        case .original: "hand.draw"
        }
    }
}

struct PageView: View {
    @Environment(NotebookStore.self) private var store
    @Environment(ScreenKeeper.self) private var keeper
    @Environment(\.colorScheme) private var colorScheme
    let page: Page
    @Binding var selection: Page.ID?
    @Binding var columns: NavigationSplitViewVisibility
    /// Підтвердження показує `RootView`, спільне зі змістом.
    @Binding var deleting: Page?
    @Binding var showingTuner: Bool
    /// Вибір у меню вигляду; `nil` — перший доступний.
    @State private var chosenMode: SheetMode?
    @State private var document: PDFDocument?
    /// Карта показаного А4 для курсора й циклу; `nil`, коли показано рукопис.
    @State private var layoutMap: LayoutMap?
    @State private var loaded = false
    @State private var share: ShareItem?
    /// Панель відкрито кнопкою темпу. Нова сторінка завжди починає без неї.
    @State private var openedControls = false
    /// На підставці панель є одразу; шеврон ховає її, поки телефон не складуть знову.
    @State private var hidOnStand = false
    @State private var editing = false
    @State private var checking = false
    @State private var showingSettings = false
    @State private var splitting = false
    @State private var halfFolded = false
    @State private var frame = Frame()
    /// Транспорт живе стільки, скільки відкрита сторінка: тимчасовий темп не зберігається.
    @State private var playback = PlaybackController()
    @State private var turner = ScreenTurner()
    @State private var recorder = PracticeRecorder()
    @Environment(\.scenePhase) private var phase
    @AppStorage(PedalSettings.key) private var pedals = ""

    private struct LoadKey: Equatable { var mode: SheetMode; var clean: Bool; var revision: Int }
    private struct Frame: Equatable { var size = CGSize.zero; var fullWidth: CGFloat = 0; var bottom: CGFloat = 0; var windowBottom: CGFloat = 0; var windowRight: CGFloat = 0 }

    private var modes: [SheetMode] {
        (page.hasClean && page.piece != nil ? [.screen] : []) + (page.hasClean ? [.a4] : []) + (page.hasOriginal ? [.original] : [])
    }
    private var mode: SheetMode { chosenMode.flatMap { modes.contains($0) ? $0 : nil } ?? modes.first ?? .original }

    /// Duo стоїть на столі: петля поперек екрана, ноти на верхній половині, керування на нижній.
    private var stand: Bool { halfFolded && frame.windowBottom > frame.windowRight }
    private var showingControls: Bool { stand ? !hidOnStand : openedControls }
    /// Чи вміщаються «Попередня» і «Наступна» в системну панель (на Duo вона буває збоку, і тоді важить висота); інакше вони в «…».
    private var roomy: Bool { sideBar ? frame.windowBottom >= 600 : frame.size.width >= (Self.pad ? 560 : 440) }
    /// Чи стоїть «Поділитися» в панелі. Якщо кнопок забагато, система ховає останні у власне меню, а з ними й бурштинову крапку.
    private var sharesInBar: Bool { sideBar || (Self.pad ? frame.size.width >= 480 : !roomy || frame.size.width >= 500) }
    private var sideBar: Bool { frame.fullWidth - frame.size.width > 40 }
    /// У вікні iPad частину панелі займають кнопки вікна.
    private static let pad = UIDevice.current.userInterfaceIdiom == .pad

    /// Ноти, панель керування й системна панель; окремо від `body`, бо одним виразом компілятор його не подужує.
    private var screen: some View {
        VStack(spacing: 0) {
            notes
                .overlay(alignment: .bottom) {
                    if !showingControls { IntroCountdown(playback: playback) } // у панелі час до нот стоїть біля такту
                }
            status
            if showingControls {
                TransportPanel(page: page, playback: playback, stand: stand,
                               limit: stand ? max(0, frame.bottom - frame.windowBottom / 2) : frame.size.height * 0.56, specifyTempo: { editing = true }) {
                    toggleControls()
                }
                .transition(.move(edge: .bottom))
            }
        }
        .onGeometryChange(for: Frame.self) { proxy in
            let global = proxy.frame(in: .global)
            let insets = proxy.safeAreaInsets
            return Frame(size: proxy.size, fullWidth: proxy.size.width + insets.leading + insets.trailing, bottom: global.maxY, 
                         windowBottom: global.maxY + insets.bottom, windowRight: global.maxX + insets.trailing)
        } action: { frame = $0 }
        .background(mode == .screen ? Color.sheet : .ground)
        .background(KeyCatcher(onKey: press))
        .navigationTitle(page.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(removing: .title) // назва стоїть над нотами й прокручується разом з ними
        .modifier(HalfFoldedReader(isHalfFolded: $halfFolded))
        .onChange(of: stand) { hidOnStand = false }
        .task(id: LoadKey(mode: mode, clean: page.hasClean, revision: store.revision)) {
            guard mode != .screen else { return }
            document = store.document(for: page, original: mode == .original)
            // Та сама розкладка, з якої `PDFRenderer` зробив чистий аркуш.
            layoutMap = mode == .a4 ? page.sheet.map { ScoreLayout.layout(for: $0).map } : nil
            loaded = true
        }
        .toolbar { toolbar }
    }

    var body: some View {
        screen
        .onChange(of: page.piece, initial: true) { playback.load(sheet: page.sheet) }
        .onChange(of: page.activeBacktrack, initial: true) {
            playback.setTrack(page.activeBacktrack, url: page.activeBacktrack.map(store.audioURL))
        }
        .onAppear {
            PlayerDefaults.apply(to: playback)
            recorder.save = { [store, id = page.id] in store.practiced(id, seconds: $0, tempo: $1) }
            playback.onPass = { [recorder] in recorder.passed(at: $0) }
        }
        .onChange(of: playback.isActive) {
            keeper.setPlaying($1)
            recorder.setPlaying($1)
        }
        .onChange(of: showingTuner) { if $1 { playback.pause() } }
        .onChange(of: phase) { if $1 == .background { recorder.flush() } }
        .onDisappear {
            playback.stop()
            recorder.setPlaying(false)
            keeper.setPlaying(false)
        }
        .sheet(item: $share) { ShareSheet(url: $0.url) }
        .sheet(isPresented: $editing) { PageInfoView(page: page) }
        .fullScreenCover(isPresented: $checking) { CheckView(pageID: page.id) }
        .sheet(isPresented: $showingSettings) { SettingsView() }
        .sheet(isPresented: $splitting) { SplitView(page: page) }
        .alert("Цикл видалено", isPresented: Binding(get: { store.notice != nil }, set: { if !$0 { store.notice = nil } })) {
            Button("Гаразд") {}
        } message: {
            Text(store.notice ?? "")
        }
        .alert("Звук не грає", isPresented: Binding(get: { playback.failure != nil }, set: { if !$0 { playback.failure = nil } })) {
            Button("Гаразд") {}
        } message: {
            Text(playback.failure ?? "")
        }
        #if DEBUG
        .onAppear { // для знімків екрана: -mode А4, -controls YES, -check YES, -bars 5-6
            // Лише перша сторінка після запуску: інакше панель зі знімка відкривалась би на кожній наступній.
            guard !Self.usedLaunchArguments else { return }
            Self.usedLaunchArguments = true
            let defaults = UserDefaults.standard
            chosenMode = defaults.string(forKey: "mode").flatMap(SheetMode.init)
            if defaults.bool(forKey: "controls") { openedControls = true }
            if defaults.bool(forKey: "check") { checking = true }
            let bars = (defaults.string(forKey: "bars") ?? "").split(separator: "-").compactMap { Int($0) }
            if bars.count == 2, bars[0] > 0, bars[0] <= bars[1] { playback.selection = bars[0] - 1...bars[1] - 1 }
        }
        #endif
    }

    @ViewBuilder private var notes: some View {
        if mode == .screen, let piece = page.piece {
            SheetView(title: page.title, piece: piece, playback: playback, loops: page.loops, twoRows: stand && showingControls, turner: turner)
                .ignoresSafeArea(edges: showingControls ? [] : .bottom)
        } else if let document {
            PDFPreview(document: document, playback: layoutMap == nil ? nil : playback, map: layoutMap, loops: page.loops, turner: turner)
                .ignoresSafeArea(edges: showingControls ? [] : .bottom)
        } else if loaded {
            ContentUnavailableView("Файл сторінки не знайдено", systemImage: "doc.questionmark")
        } else {
            Color.ground
        }
    }

    #if DEBUG
    private static var usedLaunchArguments = false
    #endif

    private func toggleControls() {
        withAnimation(.snappy) {
            if stand { hidOnStand.toggle() } else { openedControls.toggle() }
        }
    }

    /// Клавіша педалі: `false`, якщо вона нічого не означає.
    private func press(_ key: Int) -> Bool {
        guard let action = PedalSetup(stored: pedals).action(forKey: key) else { return false }
        keeper.touched()
        switch action {
        case .playPause: playback.togglePlay()
        case .loopStart: playback.restart()
        case .toggleLoop: playback.toggleLoop(saved: page.loops, barCount: page.barCount)
        case .nextScreen: turner.turn(forward: true)
        case .previousScreen: turner.turn(forward: false)
        case .nextPiece: step(1)
        case .previousPiece: step(-1)
        }
        return true
    }

    // MARK: Системна панель

    /// Усі кнопки сторінки — в одній системній панелі: на розкритому Duo вона збоку, у портреті зверху.
    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button { playback.togglePlay() } label: {
                // Виділена кнопка завжди фарбує символ у білий, а на світлому тлі темної теми його погано видно.
                Label { Text(playback.isActive ? "Пауза" : "Грати") } icon: {
                    Image(uiImage: Theme.playIcon(playing: playback.isActive, dark: colorScheme == .dark))
                }
            }
                .buttonStyle(.borderedProminent)
                .tint(.rust)
                // Якщо пробіл надсилає педаль, діє те, що вибрано для неї.
                .keyboardShortcut(PedalSetup(stored: pedals).action(forKey: PedalSetup.space) == nil ? KeyboardShortcut(.space, modifiers: []) : nil)
                .disabled(playback.unavailableReason != nil)
                .accessibilityHint(playback.unavailableReason ?? "")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button(action: toggleControls) {
                // Напис система не ставить у бічну панель Duo, а зображення ставить.
                Image(uiImage: Theme.number(playback.tempo))
            }
            .accessibilityLabel("Темп \(playback.tempo), керування")
            .accessibilityHint(showingControls ? "Згортає керування" : "Відкриває керування під нотами")
            if !modes.isEmpty {
                Menu {
                    Picker("Вигляд", selection: Binding(get: { mode }, set: { chosenMode = $0 })) {
                        ForEach(modes) { Label($0.rawValue, systemImage: $0.icon).tag($0) }
                    }
                } label: {
                    Label("Вигляд", systemImage: mode.icon)
                }
                .accessibilityValue(mode.rawValue)
            }
        }
        if roomy { ToolbarItemGroup(placement: .primaryAction) { neighbors } }
        ToolbarItemGroup(placement: .primaryAction) {
            if sharesInBar { shareButton }
            Menu {
                more
            } label: {
                if page.checkCount > 0 {
                    // Накладену крапку панель відкидає, тож значок намальовано разом із нею.
                    Label { Text("Ще") } icon: { Image(uiImage: Theme.moreWithDot(dark: colorScheme == .dark)) }
                } else {
                    Label("Ще", systemImage: "ellipsis")
                }
            }
            .accessibilityValue(page.checkCount > 0 ? Plural.check(page.checkCount) : "")
        }
    }

    private var shareButton: some View {
        Button("Поділитися або надрукувати", systemImage: "square.and.arrow.up") {
            share = store.export(page, original: mode == .original).map(ShareItem.init)
        }
    }

    @ViewBuilder private var neighbors: some View {
        Button("Попередня сторінка", systemImage: "chevron.left") { step(-1) }.disabled(neighbor(-1) == nil)
        Button("Наступна сторінка", systemImage: "chevron.right") { step(1) }.disabled(neighbor(1) == nil)
    }

    @ViewBuilder private var more: some View {
        if page.checkCount > 0 {
            Section {
                Button { checking = true } label: {
                    Label { Text(Plural.check(page.checkCount)) } icon: { Image(uiImage: Theme.checkIcon) }
                }
            }
        }
        Section { MarkButtons(page: page) }
        if !roomy { Section { neighbors } }
        if !sharesInBar { shareButton }
        Button("Тюнер", systemImage: "tuningfork") { showingTuner = true }
        Button("Назва, теги, нотатка", systemImage: "pencil") { editing = true }
        if page.sheet != nil, page.hasOriginal {
            if page.checkCount == 0 { Button("Виправити ноти", systemImage: "checklist") { checking = true } }
            Button("Прочитати фото заново", systemImage: "arrow.clockwise") { recognize() }.disabled(busy(page.id))
        }
        Button("Об'єднати з наступною", systemImage: "rectangle.stack.badge.plus") { store.merge(page.id) }
            .disabled(!store.book.canMerge(page.id) || busy(page.id) || neighbor(1).map(busy) ?? true)
        Button("Розділити", systemImage: "scissors") { splitting = true }
            .disabled(page.systemCount < 2 || busy(page.id))
        Section {
            Button("Видалити", systemImage: "trash", role: .destructive) { deleting = page }.tint(.red)
        }
    }

    /// Смуга під аркушем лише тоді, коли Claude працює, помилився або чистого аркуша ще немає.
    @ViewBuilder private var status: some View {
        if busy(page.id) {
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
        }
    }

    private func banner<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 12) { content() }
            .font(.callout)
            .padding(12)
            .frame(maxWidth: 560)
            .background(Color.control, in: .rect(cornerRadius: 16))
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
