import PhotosUI
import SwiftUI

struct RootView: View {
    @Environment(NotebookStore.self) private var store
    @State private var selection: Page.ID?

    var body: some View {
        @Bindable var store = store
        if let error = store.loadError {
            ContentUnavailableView("Блокнот не відкривається", systemImage: "exclamationmark.triangle",
                                   description: Text("Дані на місці, я їх не змінював. \(error)"))
        } else {
            // На зовнішньому екрані Duo і звичайному iPhone це один стовпчик, на розкритому — зміст поруч зі сторінкою.
            NavigationSplitView {
                ContentsView(selection: $selection)
            } detail: {
                NavigationStack {
                    if let page = store.page(selection) {
                        PageView(page: page, selection: $selection).id(page.id)
                    } else {
                        ContentUnavailableView("Вибери сторінку зі змісту", systemImage: "music.note.list")
                    }
                }
            }
            .alert("Помилка", isPresented: Binding(get: { store.alert != nil }, set: { if !$0 { store.alert = nil } })) {
                Button("Гаразд") {}
            } message: {
                Text(store.alert ?? "")
            }
            #if DEBUG
            .onAppear { // для знімків екрана: -openPage 3
                let number = UserDefaults.standard.integer(forKey: "openPage")
                if number > 0, number <= store.book.pages.count { selection = store.book.pages[number - 1].id }
            }
            #endif
        }
    }
}

struct ContentsView: View {
    @Environment(NotebookStore.self) private var store
    @Binding var selection: Page.ID?
    @State private var query = ""
    @State private var scanning = false
    @State private var choosingPhotos = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var showingSettings = false
    @State private var share: ShareItem?
    @State private var deleting: Page?

    var body: some View {
        let results = store.book.search(query)
        List(selection: $selection) {
            ForEach(results, id: \.page.id) { item in
                ContentsRow(number: item.number, page: item.page, working: store.working.contains(item.page.id))
                    .swipeActions {
                        Button("Видалити", systemImage: "trash") { deleting = item.page }.tint(.red)
                    }
                    .moveDisabled(!query.isEmpty)
            }
            .onMove { store.move(from: $0, to: $1) }
        }
        .overlay {
            if store.book.pages.isEmpty {
                ContentUnavailableView("Блокнот порожній", systemImage: "book.closed", description: Text("Натисни «Додати», щоб відсканувати першу сторінку."))
            } else if results.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .navigationTitle("Зміст")
        .searchable(text: $query, prompt: "Назва, акорд, темп, тег")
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
        .sheet(item: $share) { ShareSheet(url: $0.url) }
        .confirmationDialog("Видалити «\(deleting?.title ?? "")»?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { page in
            Button("Видалити", role: .destructive) {
                if selection == page.id { selection = nil }
                store.delete(page.id)
            }
        } message: { _ in
            Text("Рукопис і чистий аркуш зникнуть назавжди.")
        }
    }

    private func add(_ images: [UIImage]) {
        if let first = store.add(images) {
            query = ""
            selection = first
        }
    }
}

private struct ContentsRow: View {
    let number: Int
    let page: Page
    let working: Bool

    private var details: String {
        (page.tempos.map { "♩ = \($0)" } + [page.chords.prefix(6).joined(separator: " ")] + page.tags.map { "#\($0)" })
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)").font(.callout.monospacedDigit()).foregroundStyle(.secondary).frame(minWidth: 24, alignment: .trailing)
            VStack(alignment: .leading, spacing: 2) {
                Text(page.title)
                if !details.isEmpty { Text(details).font(.caption).foregroundStyle(.secondary) }
                if !page.hasClean, !working { Text("Лише рукопис").font(.caption).foregroundStyle(.orange) }
            }
            Spacer(minLength: 0)
            if working { ProgressView() }
        }
        .accessibilityElement(children: .combine)
    }
}
