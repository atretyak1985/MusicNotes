import SwiftUI

enum Links {
    static let privacy = URL(string: "https://github.com/atretyak1985/MusicNotes/blob/main/PRIVACY.md")!
    static let support = URL(string: "https://github.com/atretyak1985/MusicNotes/blob/main/SUPPORT.md")!
}

/// Згода перед першим надсиланням фото до Anthropic. Без «Дозволити» запит не йде: це перевіряє `NotebookStore.recognize`.
struct ConsentView: View {
    let answer: (Bool) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Надіслати фото до Claude?").font(Theme.title(30)).foregroundStyle(Color.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("Чистий аркуш із рукопису робить Claude, модель штучного інтелекту компанії Anthropic. Для цього фото має покинути твій пристрій.")
                row("photo", "Що надсилається", "Фото сторінки. Коли просиш виправити аркуш, ще й твої виправлення та вже розпізнані ноти з назвою.")
                row("building.2", "Кому", "Лише компанії Anthropic, на api.anthropic.com. Розробник застосунку цих даних не отримує.")
                row("key", "Чиїм ключем", "Твоїм ключем Claude API. Оплата й правила зберігання даних — за умовами твого рахунку в Anthropic.")
                row("arrow.uturn.backward", "Як передумати", "Згоду можна відкликати в налаштуваннях. Без неї працює все, крім перемальовування.")
                Link("Політика приватності", destination: Links.privacy).foregroundStyle(Color.rust).frame(minHeight: 44)
            }
            .foregroundStyle(Color.ink)
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(Color.ground)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 12) {
                Button { answer(false) } label: { Text("Не зараз").frame(maxWidth: .infinity, minHeight: 34) }
                    .buttonStyle(.bordered)
                Button { answer(true) } label: { Text("Дозволити").frame(maxWidth: .infinity, minHeight: 34) }
                    .buttonStyle(.borderedProminent)
            }
            .fontWeight(.semibold)
            .frame(maxWidth: 560)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(Color.ground)
        }
        .interactiveDismissDisabled()
    }

    private func row(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Image(systemName: symbol).foregroundStyle(Color.rust).frame(width: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.semibold)
                Text(text).foregroundStyle(Color.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
