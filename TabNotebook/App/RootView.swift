import PhotosUI
import SwiftUI

struct RootView: View {
    @Environment(NotebookStore.self) private var store
    @State private var selection: Page.ID?
    /// Розкритий Duo й iPad: поки сторінку відкрито, зміст сховано й ноти мають усю ширину.
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var portrait = false
    /// Сторінка, про видалення якої питаємо: зі змісту (свайп, довге натискання) або з меню «…» на самій сторінці.
    @State private var deleting: Page?
    @State private var keeper = ScreenKeeper()
    /// Відкривається зі змісту й зі сторінки; сторінка тоді ставить гру на паузу.
    @State private var showingTuner = false
    @Environment(\.scenePhase) private var phase
    @AppStorage(AppearanceChoice.key) private var appearance = AppearanceChoice.system

    var body: some View {
        notebook
            .environment(keeper)
            .background(WindowTouches { keeper.touched() })
            .background(WindowAppearance(style: appearance.style))
            .onChange(of: store.page(selection) != nil || showingTuner, initial: true) { keeper.setPageOpen($1) }
            .onChange(of: phase, initial: true) { keeper.setActive($1 == .active) }
            .onDisappear { keeper.setPageOpen(false) }
    }

    @ViewBuilder private var notebook: some View {
        @Bindable var store = store
        if let error = store.loadError {
            ContentUnavailableView("Блокнот не відкривається", systemImage: "exclamationmark.triangle",
                                   description: Text("Дані на місці, я їх не змінював. \(error)"))
        } else {
            // На зовнішньому екрані Duo і звичайному iPhone це один стовпчик, на розкритому — зміст поруч зі сторінкою.
            NavigationSplitView(columnVisibility: $columns) {
                ContentsView(selection: $selection, deleting: $deleting, showingTuner: $showingTuner)
                    .modifier(PadContentsWidth())
            } detail: {
                NavigationStack {
                    if let page = store.page(selection) {
                        PageView(page: page, selection: $selection, columns: $columns, deleting: $deleting, showingTuner: $showingTuner).id(page.id)
                    } else {
                        ContentUnavailableView {
                            Label("Вибери сторінку зі змісту", systemImage: "music.note.list")
                        } actions: {
                            // Після повороту в портрет система ховає зміст, і без кнопки екран лишався б порожнім.
                            // Значення чергуються: система ховає колонку, не завжди оновлюючи прив'язку.
                            if columns == .detailOnly || portrait {
                                Button("Відкрити зміст") { columns = columns == .all ? .doubleColumn : .all }
                                    .buttonStyle(.borderedProminent)
                            }
                        }
                        .background(Color.ground)
                    }
                }
            }
            // Весь екран, а не колонка сторінки: та висока й тоді, коли зміст стоїть поруч.
            .onGeometryChange(for: Bool.self) { $0.size.height > $0.size.width } action: { portrait = $0 }
            .onChange(of: selection) { old, new in
                if new == nil { columns = .all } else if old == nil { columns = .detailOnly }
                store.opened(new)
            }
            .confirmationDialog("Видалити «\(deleting?.title ?? "")»?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { page in
                Button("Видалити", role: .destructive) {
                    if selection == page.id { selection = nil }
                    store.delete(page.id)
                }
            } message: { _ in
                Text("Ноти, фото рукопису, цикли й треки цієї сторінки зникнуть назавжди.")
            }
            .sheet(isPresented: Binding(get: { !store.awaitingConsent.isEmpty }, set: { _ in })) {
                ConsentView { store.answerConsent($0) }
            }
            .sheet(isPresented: $showingTuner) { TunerView() }
            .alert("Помилка", isPresented: Binding(get: { store.alert != nil }, set: { if !$0 { store.alert = nil } })) {
                Button("Гаразд") {}
            } message: {
                Text(store.alert ?? "")
            }
            #if DEBUG
            .onAppear { // для знімків екрана: -openPage 3
                let number = UserDefaults.standard.integer(forKey: "openPage")
                guard number > 0, number <= store.book.pages.count else { return }
                selection = store.book.pages[number - 1].id
                columns = .detailOnly
            }
            #endif
        }
    }
}

/// На iPad системна ширина змісту обрізає довгі назви, а місця досить. На Duo лишається системна.
private struct PadContentsWidth: ViewModifier {
    func body(content: Content) -> some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            content.navigationSplitViewColumnWidth(min: 320, ideal: 390, max: 440)
        } else {
            content
        }
    }
}

struct ContentsView: View {
    @Environment(NotebookStore.self) private var store
    @Binding var selection: Page.ID?
    @Binding var deleting: Page?
    @Binding var showingTuner: Bool
    @State private var query = ""
    @State private var filter: ContentsFilter?
    @State private var scanning = false
    @State private var choosingPhotos = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var showingSettings = false
    @State private var showingPractice = false
    @State private var share: ShareItem?
    @AppStorage("showsLearning") private var showsLearning = true
    @AppStorage("showsFavorites") private var showsFavorites = true

    var body: some View {
        let shelves = query.isEmpty && filter == nil
            ? PageMark.allCases.map { (mark: $0, items: store.book.shelf($0)) }.filter { !$0.items.isEmpty } : []
        let results = store.book.search(query).filter { item in filter.map(item.page.matches) ?? true }
        List(selection: $selection) {
            // Системний великий заголовок у бічній панелі Duo не з'являється, тож назва — перший рядок списку.
            Text(Theme.appName)
                .font(Theme.title(40, relativeTo: .largeTitle))
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 4, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.ground)
                .selectionDisabled()
            if !store.book.pages.isEmpty { filters }
            ForEach(shelves, id: \.mark) { shelf in
                let shown = shelf.mark == .learning ? $showsLearning : $showsFavorites
                ShelfHeader(title: shelf.mark.title, count: shelf.items.count, shown: shown)
                if shown.wrappedValue {
                    // Та сама сторінка є й у повному змісті, тож рядок має власний id, а вибір іде за tag.
                    ForEach(shelf.items.map { ShelfItem(mark: shelf.mark, number: $0.number, page: $0.page) }) { item in
                        row(item.number, item.page, shelf: item.mark).tag(item.page.id)
                    }
                }
            }
            if !shelves.isEmpty { ShelfHeader(title: "Зміст", count: results.count) }
            ForEach(results, id: \.page.id) { item in
                row(item.number, item.page).moveDisabled(!query.isEmpty || filter != nil)
            }
            .onMove { store.move(from: $0, to: $1) }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.ground)
        .overlay {
            if store.book.pages.isEmpty {
                ContentUnavailableView("Блокнот порожній", systemImage: "book.closed", description: Text("Натисни «Додати», щоб відсканувати першу сторінку."))
            } else if results.isEmpty {
                ContentUnavailableView("Нічого не знайдено", systemImage: "magnifyingglass",
                                       description: Text("Спробуй назву, акорд або темп, наприклад «Am 60»."))
            }
        }
        .navigationTitle(Theme.appName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
        .searchable(text: $query, prompt: "Назва, акорд, темп")
        .autocorrectionDisabled()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if DocumentScanner.isSupported {
                        Button("Сканувати", systemImage: "doc.viewfinder") { scanning = true }
                    }
                    Button("Вибрати фото", systemImage: "photo.on.rectangle") { choosingPhotos = true }
                } label: {
                    Label("Додати", systemImage: "plus")
                }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Заняття", systemImage: "chart.bar") { showingPractice = true }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Тюнер", systemImage: "tuningfork") { showingTuner = true }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Налаштування", systemImage: "gearshape") { showingSettings = true }
            }
            ToolbarItemGroup(placement: .secondaryAction) {
                Button("Весь блокнот у PDF", systemImage: "square.and.arrow.up") {
                    share = store.exportBook().map(ShareItem.init)
                }
                .disabled(store.book.pages.isEmpty)
            }
        }
        .fullScreenCover(isPresented: $scanning) {
            DocumentScanner { images in
                scanning = false
                add(images)
            } onFailure: { error in
                scanning = false
                store.alert = error.localizedDescription
            }
            .ignoresSafeArea()
        }
        .photosPicker(isPresented: $choosingPhotos, selection: $photos, matching: .images)
        .onChange(of: photos) { _, items in
            guard !items.isEmpty else { return }
            photos = []
            Task {
                var images: [UIImage] = []
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { images.append(image) }
                }
                // Вікно вибору ще закривається; якщо відкрити сторінку зараз, система губить її назву.
                try? await Task.sleep(for: .milliseconds(700))
                if images.count < items.count { store.alert = "Не всі фото вдалося відкрити: \(images.count) з \(items.count)." }
                add(images)
            }
        }
        .sheet(isPresented: $showingSettings) { SettingsView() }
        .sheet(isPresented: $showingPractice) { PracticeView { selection = $0 } }
        .sheet(item: $share) { ShareSheet(url: $0.url) }
    }

    private func row(_ number: Int, _ page: Page, shelf: PageMark? = nil) -> some View {
        ContentsRow(number: number, page: page, working: store.working.contains(page.id), shelf: shelf)
            .swipeActions(edge: .leading) {
                MarkButtons(page: page, short: true)
            }
            .swipeActions {
                Button("Видалити", systemImage: "trash") { deleting = page }.tint(.red)
            }
            .contextMenu {
                MarkButtons(page: page)
                Divider()
                Button("Видалити", systemImage: "trash", role: .destructive) { deleting = page }.tint(.red)
            }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(selection == page.id ? Color.loopFill : Color.ground)
    }

    /// Теги й акорди, що є саме в цьому блокноті.
    private var filters: some View {
        let options = store.book.filters()
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                Button("Усі") { filter = nil }
                    .buttonStyle(ChipStyle(selected: filter == nil))
                    .accessibilityAddTraits(filter == nil ? .isSelected : [])
                ForEach(options, id: \.self) { option in
                    Button(option.label) { filter = filter == option ? nil : option }
                        .buttonStyle(ChipStyle(selected: filter == option))
                        .accessibilityAddTraits(filter == option ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        .scrollIndicators(.hidden)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.ground)
        .selectionDisabled()
        .onChange(of: options) { _, options in
            if let filter, !options.contains(filter) { self.filter = nil }
        }
    }

    private func add(_ images: [UIImage]) {
        if let first = store.add(images) {
            query = ""
            filter = nil
            selection = first
        }
    }
}

private struct ShelfItem: Identifiable {
    let mark: PageMark
    let number: Int
    let page: Page
    var id: String { "\(mark.rawValue)-\(page.id)" }
}

/// Заголовок розділу змісту. Без `shown` розділ не згортається.
private struct ShelfHeader: View {
    let title: String
    let count: Int
    var shown: Binding<Bool>?

    var body: some View {
        Group {
            if let shown {
                Button { withAnimation { shown.wrappedValue.toggle() } } label: {
                    HStack {
                        label
                        Spacer()
                        if !shown.wrappedValue { Text("\(count)").monospacedDigit() }
                        Image(systemName: "chevron.right").rotationEffect(.degrees(shown.wrappedValue ? 90 : 0)).accessibilityHidden(true)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title)
                .accessibilityValue("\(shown.wrappedValue ? "розгорнуто" : "згорнуто"), \(count)")
            } else {
                label
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Color.muted)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .accessibilityAddTraits(.isHeader)
        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.ground)
        .selectionDisabled()
    }

    private var label: some View { Text(title) }
}

/// «На навчанні» й «Обрані» для свайпу, довгого натискання й меню «…» сторінки.
struct MarkButtons: View {
    @Environment(NotebookStore.self) private var store
    let page: Page
    /// Під свайпом місця на повний напис немає.
    var short = false

    var body: some View {
        ForEach(PageMark.allCases, id: \.self) { mark in
            let on = page.has(mark)
            Button { store.toggle(mark, page.id) } label: {
                Label(short ? mark.shortAction(on: on) : mark.action(on: on),
                      systemImage: on ? mark.iconOff : mark.icon)
            }
            .tint(short && mark == .favorite ? Color(uiColor: Theme.dot) : .rust)
        }
    }
}

extension PageMark {
    var icon: String { self == .learning ? "graduationcap.fill" : "star.fill" }
    func shortAction(on: Bool) -> String { self == .learning ? (on ? "Не вчу" : "Вчу") : (on ? "Не обране" : "Обране") }
    var iconOff: String { self == .learning ? "graduationcap" : "star.slash" }
}

/// Рядок змісту лежить на струні: тонка лінія, номер, назва, лінія до темпу праворуч.
private struct ContentsRow: View {
    let number: Int
    let page: Page
    let working: Bool
    /// Розділ, у якому стоїть рядок: його власну позначку не повторюємо.
    var shelf: PageMark?

    private var marks: [PageMark] { PageMark.allCases.filter { page.has($0) && $0 != shelf } }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 7) {
                string.frame(width: 10)
                Text("\(number)").font(Theme.title(23)).monospacedDigit().foregroundStyle(Color.rust).fixedSize().frame(minWidth: 22)
                string.frame(width: 8)
                Text(page.title).font(Theme.name(23)).foregroundStyle(Color.ink).lineLimit(1).layoutPriority(1)
                string.frame(minWidth: 12)
                if working { ProgressView() }
                if let tempo = page.tempos.first {
                    Text("\(tempo)").font(Theme.name(18)).monospacedDigit().foregroundStyle(Color.ink).fixedSize()
                        .accessibilityLabel("Темп \(tempo)")
                }
            }
            if !marks.isEmpty || !page.chords.isEmpty || !page.tags.isEmpty || page.checkCount > 0 || !page.hasClean {
                HStack(spacing: 10) {
                    if !marks.isEmpty {
                        HStack(spacing: 5) {
                            ForEach(marks, id: \.self) { mark in
                                Image(systemName: mark.icon).font(.footnote).foregroundStyle(Color.rust).accessibilityLabel(mark.title)
                            }
                        }
                    }
                    let details = (page.chords.prefix(6) + page.tags.map { "#\($0)" }).joined(separator: " ")
                    if !details.isEmpty { Text(details).lineLimit(1).foregroundStyle(Color.muted) }
                    if page.checkCount > 0 { CheckBadge(count: page.checkCount) }
                    if !page.hasClean, !working { Text("Лише рукопис").foregroundStyle(Color.muted) }
                }
                .font(.subheadline)
                .padding(.leading, 61)
            }
        }
        .padding(.trailing, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    /// Струни товщають донизу, як на гітарі, по шість рядків.
    private var string: some View {
        Rectangle().fill(Color.line).frame(height: 1 + CGFloat((number - 1) % 6) * 0.35).accessibilityHidden(true)
    }
}
