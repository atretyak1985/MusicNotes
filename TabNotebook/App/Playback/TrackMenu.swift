import SwiftUI
import UniformTypeIdentifiers

/// Меню бектреків сторінки (D-9, SC-22): «Без треку», треки сторінки, «Додати трек…», а для активного треку —
/// «Вирівняти…», «Перейменувати» й «Видалити» (з підтвердженням: файл зникає назавжди, SC-23).
struct TrackMenu: View {
    @Environment(NotebookStore.self) private var store
    let page: Page
    let playback: PlaybackController
    @State private var importing = false
    @State private var aligning: Backtrack?
    @State private var renaming: Backtrack?
    @State private var deleting: Backtrack?
    @State private var newName = ""

    /// Що пропускає «Файли»; розширення перевіряє `NotebookStore.importBacktrack`.
    static let contentTypes: [UTType] = [.mp3, .mpeg4Audio, .wav, .aiff, .audio]

    var body: some View {
        Menu {
            Button {
                store.setActiveBacktrack(page.id, track: nil)
            } label: {
                Label("Без треку", systemImage: page.activeBacktrackID == nil ? "checkmark" : "speaker.slash")
            }
            ForEach(page.backtracks) { track in
                Button {
                    store.setActiveBacktrack(page.id, track: track.id)
                } label: {
                    Label(track.name, systemImage: page.activeBacktrackID == track.id ? "checkmark" : "waveform")
                }
            }
            Divider()
            Button("Додати трек…", systemImage: "plus") { importing = true }
            if let active = page.activeBacktrack {
                Section(active.name) {
                    Button("Вирівняти…", systemImage: "metronome") {
                        playback.pause()
                        aligning = active
                    }
                    Button("Перейменувати", systemImage: "pencil") {
                        newName = active.name
                        renaming = active
                    }
                    Button("Видалити", systemImage: "trash", role: .destructive) { deleting = active }
                }
            }
        } label: {
            Label(page.activeBacktrack?.name ?? "Без треку", systemImage: "waveform")
                .lineLimit(1)
        }
        .accessibilityLabel("Бектрек")
        .accessibilityValue(page.activeBacktrack?.name ?? "Без треку")
        .fileImporter(isPresented: $importing, allowedContentTypes: Self.contentTypes) { result in
            switch result {
            case let .success(url): store.importBacktrack(page.id, url: url)
            case let .failure(error): store.alert = "Не вдалося відкрити файл: \(error.localizedDescription)"
            }
        }
        .sheet(item: $aligning) { track in
            BacktrackAlignView(page: page, track: track)
        }
        .alert("Перейменувати трек", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Назва", text: $newName)
            Button("Скасувати", role: .cancel) {}
            Button("Зберегти") {
                if let track = renaming { store.renameBacktrack(page.id, track: track.id, to: newName) }
            }
            .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .confirmationDialog("Видалити трек «\(deleting?.name ?? "")»?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { track in
            Button("Видалити", role: .destructive) { store.deleteBacktrack(page.id, track: track.id) }
        } message: { _ in
            Text("Аудіофайл треку зникне з блокнота назавжди.")
        }
    }
}
