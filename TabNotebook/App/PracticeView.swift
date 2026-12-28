import SwiftUI

/// «Заняття»: скільки пограно сьогодні й за тиждень, темп кожної п'єси і що давно не повторювалося.
struct PracticeView: View {
    @Environment(NotebookStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let open: (Page.ID) -> Void

    var body: some View {
        let now = Date.now
        let stale = store.book.stalePieces(now: now), staleIDs = Set(stale.map(\.id))
        let recent = store.book.practiceSummaries().filter { !staleIDs.contains($0.id) }
        NavigationStack {
            Form {
                Section { week(now) } header: { Text("Сьогодні") } footer: {
                    Text("Рахується час, поки застосунок грає. Щоденник лежить лише на цьому пристрої й переноситься разом із блокнотом.")
                }
                if !stale.isEmpty {
                    Section("Давно не грали") { ForEach(stale) { row($0, now) } }
                }
                if !recent.isEmpty {
                    Section("П'єси") { ForEach(recent) { row($0, now) } }
                }
            }
            .navigationTitle("Заняття")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово", systemImage: "checkmark") { dismiss() } } }
        }
    }

    private func week(_ now: Date) -> some View {
        let days = PracticeDay.last(7, now: now).map { (day: $0, seconds: store.book.practicedSeconds(on: $0)) }
        let most = max(1, days.map(\.seconds).max() ?? 1)
        return VStack(alignment: .leading, spacing: 14) {
            Text(Self.duration(days.last?.seconds ?? 0)).font(Theme.title(40, relativeTo: .largeTitle)).foregroundStyle(Color.ink)
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(days, id: \.day) { item in
                    let today = item.day == days.last?.day
                    VStack(spacing: 4) {
                        if item.seconds > 0 {
                            Text(item.seconds < 60 ? "<1" : "\(item.seconds / 60)").monospacedDigit().foregroundStyle(today ? Color.ink : .muted)
                        }
                        RoundedRectangle(cornerRadius: 4)
                            .fill(item.seconds == 0 ? Color.hairline : today ? .rust : .line)
                            .frame(height: item.seconds == 0 ? 3 : max(6, 84 * CGFloat(item.seconds) / CGFloat(most)))
                        Text(Self.weekday(item.day)).foregroundStyle(today ? Color.ink : .muted)
                    }
                    .font(.caption.weight(today ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Self.when(item.day, now))
                    .accessibilityValue(Self.duration(item.seconds))
                }
            }
            .frame(height: 124, alignment: .bottom)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Хвилин за останні 7 днів")
        }
        .padding(.vertical, 6)
    }

    private func row(_ item: PracticeSummary, _ now: Date) -> some View {
        Button {
            dismiss()
            open(item.id)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.page.title).font(Theme.name(20)).foregroundStyle(Color.ink).lineLimit(1)
                        if item.page.has(.learning) {
                            Image(systemName: PageMark.learning.icon).font(.footnote).foregroundStyle(Color.rust).accessibilityLabel(PageMark.learning.title)
                        }
                    }
                    Text(item.lastDay.map { "\(Self.when($0, now)) · усього \(Self.duration(item.seconds))" } ?? "У щоденнику ще немає")
                        .font(.subheadline).foregroundStyle(Color.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                if let tempo = item.bestTempo {
                    VStack(alignment: .trailing, spacing: 2) {
                        if let percent = item.bestPercent { Text("\(percent) %").font(Theme.name(20)).foregroundStyle(Color.ink) }
                        Text("♩ = \(tempo)").font(.subheadline).foregroundStyle(Color.muted)
                    }
                    .monospacedDigit()
                    .fixedSize()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Найвищий темп \(tempo), \(item.bestPercent ?? 100) %")
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Відкриває ноти")
    }

    static func duration(_ seconds: Int) -> String {
        let minutes = seconds / 60
        if seconds > 0, minutes == 0 { return "< 1 хв" }
        return minutes < 60 ? "\(minutes) хв" : minutes % 60 == 0 ? "\(minutes / 60) год" : "\(minutes / 60) год \(minutes % 60) хв"
    }

    private static let locale = Locale(identifier: "uk")

    private static func weekday(_ day: String) -> String {
        PracticeDay.date(day)?.formatted(.dateTime.weekday(.short).locale(locale)) ?? ""
    }

    static func when(_ day: String, _ now: Date) -> String {
        switch PracticeDay.daysAgo(day, now: now) {
        case 0: "Сьогодні"
        case 1: "Учора"
        default: PracticeDay.date(day)?.formatted(.dateTime.day().month(.wide).locale(locale)) ?? day
        }
    }
}
