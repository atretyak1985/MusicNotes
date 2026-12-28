import Foundation

/// Скільки й у якому темпі грали одну композицію за один день. День — місцевий, «2026-12-28»: так він не з'їжджає
/// після зміни часового поясу.
public struct PracticeEntry: Codable, Equatable, Sendable {
    public var page: Page.ID
    public var day: String
    public var seconds: Int
    /// Найвищий темп (♩ за хвилину), у якому цикл або п'єсу зіграно від початку до кінця.
    public var bestTempo: Int?

    public init(page: Page.ID, day: String, seconds: Int, bestTempo: Int? = nil) {
        self.page = page
        self.day = day
        self.seconds = seconds
        self.bestTempo = bestTempo
    }
}

/// Календарні дні щоденника.
public enum PracticeDay {
    private static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    public static func key(_ date: Date, zone: TimeZone = .current) -> String {
        let c = calendar(zone).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Полудень цього дня, щоб перехід на літній час не зсував дату; `nil` для зіпсованого запису.
    public static func date(_ key: String, zone: TimeZone = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard key.count == 10, parts.count == 3 else { return nil }
        let date = calendar(zone).date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
        return date.flatMap { self.key($0, zone: zone) == key ? $0 : nil }
    }

    /// Скільки днів минуло від `key` до дня `now`.
    public static func daysAgo(_ key: String, now: Date, zone: TimeZone = .current) -> Int? {
        guard let from = date(key, zone: zone), let to = date(self.key(now, zone: zone), zone: zone) else { return nil }
        return calendar(zone).dateComponents([.day], from: calendar(zone).startOfDay(for: from), to: calendar(zone).startOfDay(for: to)).day
    }

    /// Останні `count` днів, сьогодні в кінці.
    public static func last(_ count: Int, now: Date, zone: TimeZone = .current) -> [String] {
        let noon = date(key(now, zone: zone), zone: zone) ?? now
        return (0..<count).reversed().compactMap { calendar(zone).date(byAdding: .day, value: -$0, to: noon) }.map { key($0, zone: zone) }
    }
}

/// Рядок щоденника для однієї композиції.
public struct PracticeSummary: Equatable, Sendable, Identifiable {
    public var page: Page
    public var seconds: Int
    public var bestTempo: Int?
    /// `nil` — у щоденнику її ще немає.
    public var lastDay: String?
    public var id: Page.ID { page.id }

    /// Найкращий темп у відсотках від темпу аркуша.
    public var bestPercent: Int? {
        guard let bestTempo, let piece = page.piece else { return nil }
        return Int((Double(bestTempo) * 100 / Double(Playback.effectiveTempo(piece: piece))).rounded())
    }
}

extension Notebook {
    /// Після стількох днів без гри композиція потрапляє в «Давно не грали».
    public static let staleAfterDays = 14

    /// Дописує зігране за день. Нічого не зіграно й темпу немає — нічого не міняється.
    public mutating func practiced(_ page: Page.ID, seconds: Int, tempo: Int? = nil, day: String) {
        guard seconds > 0 || tempo != nil else { return }
        if let index = practice.firstIndex(where: { $0.page == page && $0.day == day }) {
            practice[index].seconds += max(0, seconds)
            practice[index].bestTempo = Self.best(practice[index].bestTempo, tempo)
        } else {
            practice.append(PracticeEntry(page: page, day: day, seconds: max(0, seconds), bestTempo: tempo))
        }
    }

    public func practicedSeconds(on day: String) -> Int { practice.reduce(0) { $0 + ($1.day == day ? $1.seconds : 0) } }

    /// Композиції зі щоденника, останні зіграні першими. Видалені сторінки лишаються тільки в денних сумах.
    public func practiceSummaries() -> [PracticeSummary] {
        let byPage = Dictionary(grouping: practice, by: \.page)
        return pages.compactMap { page in byPage[page.id].map { Self.summary(page, $0) } }
            .sorted { ($0.lastDay ?? "", $0.seconds) > ($1.lastDay ?? "", $1.seconds) }
    }

    /// «Давно не грали»: понад `staleAfterDays` днів тому; спершу «На навчанні», далі від найдавнішої. Композиція, яку вчать
    /// довше за цей строк, але якої в щоденнику немає, теж тут; решту без записів не згадуємо.
    public func stalePieces(now: Date, zone: TimeZone = .current) -> [PracticeSummary] {
        let played = practiceSummaries().filter { item in
            item.lastDay.flatMap { PracticeDay.daysAgo($0, now: now, zone: zone) }.map { $0 > Self.staleAfterDays } ?? false
        }
        let known = Set(practice.map(\.page))
        let never = pages.filter { page in
            guard !known.contains(page.id), page.piece != nil, let since = page.learningSince else { return false }
            return PracticeDay.daysAgo(PracticeDay.key(since, zone: zone), now: now, zone: zone).map { $0 > Self.staleAfterDays } ?? false
        }.map { Self.summary($0, []) }
        return (never + played).sorted { a, b in
            let learnA = a.page.learningSince != nil, learnB = b.page.learningSince != nil
            return learnA == learnB ? (a.lastDay ?? "") < (b.lastDay ?? "") : learnA
        }
    }

    private static func summary(_ page: Page, _ entries: [PracticeEntry]) -> PracticeSummary {
        PracticeSummary(page: page, seconds: entries.reduce(0) { $0 + $1.seconds },
                        bestTempo: entries.compactMap(\.bestTempo).max(), lastDay: entries.map(\.day).max())
    }

    /// Записи сторінки `old` переходять до `new` («Об'єднати з наступною»); однакові дні додаються.
    mutating func movePractice(from old: Page.ID, to new: Page.ID) {
        let moved = practice.filter { $0.page == old }
        practice.removeAll { $0.page == old }
        for entry in moved { practiced(new, seconds: entry.seconds, tempo: entry.bestTempo, day: entry.day) }
    }

    /// Записи іншого блокнота. `ids` — тутешні `id` його сторінок. За той самий день лишається більше значення,
    /// тож повторний імпорт того самого файлу нічого не подвоює.
    mutating func mergePractice(_ other: [PracticeEntry], ids: [Page.ID: Page.ID]) {
        for var entry in other {
            entry.page = ids[entry.page] ?? entry.page
            if let index = practice.firstIndex(where: { $0.page == entry.page && $0.day == entry.day }) {
                practice[index].seconds = max(practice[index].seconds, entry.seconds)
                practice[index].bestTempo = Self.best(practice[index].bestTempo, entry.bestTempo)
            } else {
                practice.append(entry)
            }
        }
    }

    /// Записи з чужого файлу: без неможливих днів, тривалостей і темпів, по одному на сторінку й день.
    mutating func cleanPractice() {
        let raw = practice
        practice = []
        for entry in raw where entry.seconds >= 0 && PracticeDay.date(entry.day) != nil {
            let tempo = entry.bestTempo.flatMap { (1...1_000).contains($0) ? $0 : nil }
            mergePractice([PracticeEntry(page: entry.page, day: entry.day, seconds: min(entry.seconds, 86_400), bestTempo: tempo)], ids: [:])
        }
    }

    private static func best(_ a: Int?, _ b: Int?) -> Int? { [a, b].compactMap { $0 }.max() }
}
