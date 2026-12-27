import PDFKit
import SwiftUI

/// «Звірити»: фото рукопису й чистий аркуш поруч, під ними одне питання за раз.
/// Такт позначено лише для зауважень про ритм: у питаннях Claude немає номера такту, тож місце не вигадується.
struct CheckView: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var heightClass
    let pageID: Page.ID
    @State private var index = 0
    /// Відповіді за текстом питання; усі разом ідуть Claude одним виправленням.
    @State private var answers: [String: String] = [:]
    @State private var photo: PDFDocument?
    /// Питаємо згоду тут, щоб після «Не зараз» написані відповіді лишилися.
    @State private var askingConsent = false
    @FocusState private var typing: Bool

    private enum Item: Equatable {
        case question(String), rhythm(RhythmIssue)

        var text: String {
            switch self {
            case let .question(text): text
            case let .rhythm(issue): issue.message
            }
        }
    }

    /// Низький екран (складений Duo чи iPhone боком): аркушам лишаємо читабельну висоту, а питання гортається під ними.
    private var low: Bool { heightClass == .compact }

    /// Ключ власного зауваження, коли питань немає.
    private static let own = ""

    var body: some View {
        NavigationStack {
            if let page = store.page(pageID), let piece = page.piece {
                let items = page.questions.map(Item.question) + (page.sheet?.rhythmIssues() ?? []).map(Item.rhythm)
                let current = items.isEmpty ? nil : items[min(index, items.count - 1)]
                let answer = card(current).frame(maxWidth: 640).padding(16).frame(maxWidth: .infinity)
                Group {
                    if low {
                        ScrollView {
                            VStack(spacing: 0) {
                                if !typing { sheets(piece, current: current).frame(height: 240) }
                                answer
                            }
                        }
                    } else {
                        VStack(spacing: 0) {
                            if !typing { sheets(piece, current: current) }
                            ScrollView { answer }
                                .scrollBounceBehavior(.basedOnSize)
                                .frame(maxHeight: typing ? .infinity : 250)
                        }
                    }
                }
                .background(Color.ground)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar(page, count: items.count) }
                .sheet(isPresented: $askingConsent) {
                    ConsentView { allowed in
                        askingConsent = false
                        store.setConsent(allowed)
                        if allowed { send(page.id) }
                    }
                }
                .task { photo = page.hasOriginal ? store.document(for: page, original: true) : nil }
            }
        }
    }

    private func sheets(_ piece: Piece, current: Item?) -> some View {
        GeometryReader { area in
            let sideBySide = low || (area.size.width >= 700 && area.size.width > area.size.height)
            let layout = sideBySide ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 12))
            layout {
                if let photo {
                    pane("Рукопис") { PDFPreview(document: photo) }
                }
                pane("Чистий аркуш") { SheetView(title: "", piece: piece, marked: bar(current)) }
            }
            .padding(.horizontal, 16)
        }
    }

    private func bar(_ item: Item?) -> Int? {
        if case let .rhythm(issue) = item { issue.bar } else { nil }
    }

    private func pane(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.muted)
            content().clipShape(.rect(cornerRadius: 14))
        }
    }

    @ViewBuilder private func card(_ item: Item?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(item?.text ?? "Питань немає").font(Theme.title(24)).foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 6) {
                Text(item == nil ? "Що виправити" : "Напиши, як має бути").font(.subheadline.weight(.semibold)).foregroundStyle(Color.muted)
                TextField("Другий рядок, такт 3: остання нота 5, а не 3", text: answer(item), axis: .vertical)
                    .lineLimit(1...4)
                    .focused($typing)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                    .background(Color.control, in: .rect(cornerRadius: 14))
                    .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Color.hairline) }
            }
            if case let .question(text) = item {
                Button("Усе правильно", systemImage: "checkmark") {
                    answers[text] = nil
                    typing = false
                    store.settleQuestion(pageID, text)
                }
                .buttonStyle(ChipStyle())
            } else if item != nil {
                Text("Зауваження зникне, коли ритм у такті складеться.").font(.subheadline).foregroundStyle(Color.muted)
            }
            if !store.hasKey {
                Text("Щоб Claude виправив аркуш, додай ключ Claude API в налаштуваннях.").font(.subheadline).foregroundStyle(Color.muted)
            }
        }
    }

    private func answer(_ item: Item?) -> Binding<String> {
        let key = item?.text ?? Self.own
        return Binding(get: { answers[key] ?? "" }, set: { answers[key] = $0 })
    }

    @ToolbarContentBuilder private func toolbar(_ page: Page, count: Int) -> some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button("Закрити", systemImage: "xmark") { dismiss() } }
        ToolbarItem(placement: .principal) {
            VStack(spacing: 0) {
                Text("Звірити").font(.headline)
                if count > 0 {
                    Text("\(min(index, count - 1) + 1) з \(count)").font(.footnote).monospacedDigit().foregroundStyle(Color.muted)
                }
            }
            .accessibilityElement(children: .combine)
        }
        if count > 1 {
            ToolbarItemGroup(placement: .primaryAction) {
                let shown = min(index, count - 1)
                Button("Попереднє", systemImage: "chevron.left") { index = shown - 1 }.disabled(shown == 0)
                Button("Наступне", systemImage: "chevron.right") { index = shown + 1 }.disabled(shown == count - 1)
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("Виправити", systemImage: "checkmark") {
                if store.consented { send(page.id) } else { askingConsent = true }
            }
            .disabled(correction.isEmpty || !store.hasKey || !page.hasOriginal || store.working.contains(page.id))
        }
    }

    private func send(_ id: Page.ID) {
        Task { await store.recognize(id, correction: correction) }
        dismiss()
    }

    private var correction: String {
        answers.sorted { $0.key < $1.key }.compactMap { question, answer in
            let answer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !answer.isEmpty else { return nil }
            return question == Self.own ? answer : "\(question)\nВідповідь: \(answer)"
        }.joined(separator: "\n\n")
    }
}
