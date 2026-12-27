import SwiftUI
import UniformTypeIdentifiers

/// Треки сторінки (D-9, SC-22, SC-23): вибір активного, додавання, вирівнювання, перейменування й видалення.
/// Видалити можна кожен трек, а не лише активний. Однакові назви розрізняє порядковий номер.
struct TracksView: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let pageID: Page.ID
    let playback: PlaybackController
    @State private var importing = false
    @State private var aligning: Backtrack?
    @State private var renaming: Backtrack?
    @State private var deleting: Backtrack?
    /// Файл, який уже є на сторінці: чекає на «Додати ще раз».
    @State private var duplicate: Duplicate?
    @State private var newName = ""

    private struct Duplicate {
        let url: URL
        let same: Backtrack
    }

    /// Що пропускає «Файли»; розширення перевіряє `NotebookStore.importBacktrack`.
    static let contentTypes: [UTType] = [.mp3, .mpeg4Audio, .wav, .aiff, .audio]

    var body: some View {
        NavigationStack {
            List {
                if let page = store.page(pageID) {
                    Section {
                        choice("Ноти", detail: "Без запису, грають лише ноти з аркуша", on: page.activeBacktrackID == nil) {
                            store.setActiveBacktrack(page.id, track: nil)
                        }
                        ForEach(Array(page.backtracks.enumerated()), id: \.element.id) { index, track in
                            row(track, number: index + 1, page: page)
                        }
                    }
                    Section { Button("Додати трек…", systemImage: "plus") { importing = true } }
                }
            }
            .navigationTitle("Треки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово", systemImage: "checkmark") { dismiss() } } }
            .fileImporter(isPresented: $importing, allowedContentTypes: Self.contentTypes, onCompletion: add)
            #if DEBUG
            .onAppear { // для перевірки дублів без вікна «Файли»: -importTrack <шлях>
                if let path = UserDefaults.standard.string(forKey: "importTrack") { add(.success(URL(filePath: path))) }
            }
            #endif
            .sheet(item: $aligning) { track in
                if let page = store.page(pageID) { BacktrackAlignView(page: page, track: track) }
            }
            .alert("Перейменувати трек", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Назва", text: $newName)
                Button("Скасувати", role: .cancel) {}
                Button("Зберегти") {
                    if let track = renaming { store.renameBacktrack(pageID, track: track.id, to: newName) }
                }
                .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .alert("Видалити трек «\(deleting.map(label) ?? "")»?",
                   isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { track in
                Button("Скасувати", role: .cancel) {}
                Button("Видалити", role: .destructive) { store.deleteBacktrack(pageID, track: track.id) }
            } message: { track in
                Text("\(number(of: track).map { "Це № \($0) у списку. " } ?? "")Аудіофайл зникне з блокнота назавжди. Ноти й цикли лишаться.")
            }
            .alert("Такий трек уже є на цій сторінці", isPresented: Binding(get: { duplicate != nil }, set: { if !$0 { duplicate = nil } }),
                   presenting: duplicate) { found in
                Button("Скасувати", role: .cancel) {}
                Button("Додати ще раз") { store.importBacktrack(pageID, url: found.url, again: true) }
            } message: { found in
                Text("Той самий запис: «\(label(found.same))»\(number(of: found.same).map { ", № \($0) у списку" } ?? "").")
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func add(_ result: Result<URL, any Error>) {
        switch result {
        case let .success(url): duplicate = store.importBacktrack(pageID, url: url).map { Duplicate(url: url, same: $0) }
        case let .failure(error): store.alert = "Не вдалося відкрити файл: \(error.localizedDescription)"
        }
    }

    private func label(_ track: Backtrack) -> String { store.page(pageID)?.label(of: track) ?? track.name }

    private func number(of track: Backtrack) -> Int? {
        store.page(pageID)?.backtracks.firstIndex { $0.id == track.id }.map { $0 + 1 }
    }

    private func row(_ track: Backtrack, number: Int, page: Page) -> some View {
        HStack(spacing: 4) {
            choice(label(track), detail: "№ \(number) · темп \(Int(track.bpm.rounded()))", on: page.activeBacktrackID == track.id) {
                store.setActiveBacktrack(page.id, track: track.id)
            }
            Menu {
                Button("Вирівняти…", systemImage: "metronome") {
                    playback.pause()
                    aligning = track
                }
                Button("Перейменувати", systemImage: "pencil") {
                    newName = label(track)
                    renaming = track
                }
            } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(.rect)
            }
            .accessibilityLabel("Дії з треком \(label(track)), номер \(number)")
            Button { deleting = track } label: {
                Image(systemName: "trash").foregroundStyle(.red).frame(width: 44, height: 44).contentShape(.rect)
            }
            .accessibilityLabel("Видалити трек \(label(track)), номер \(number)")
        }
        .buttonStyle(.borderless)
        .swipeActions(allowsFullSwipe: false) {
            // Без ролі destructive: рядок зникає лише після підтвердження.
            Button("Видалити", systemImage: "trash") { deleting = track }.tint(.red)
        }
    }

    private func choice(_ title: String, detail: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Color.rust : .muted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Color.ink).lineLimit(1)
                    Text(detail).font(.subheadline).foregroundStyle(Color.muted)
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
