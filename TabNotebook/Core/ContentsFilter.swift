import Foundation

/// Швидкий фільтр змісту: тег або акорд, що трапляється в блокноті.
public enum ContentsFilter: Hashable, Sendable {
    case tag(String), chord(String)

    public var label: String {
        switch self {
        case let .tag(tag): "#\(tag)"
        case let .chord(chord): chord
        }
    }
}

extension Page {
    /// На відміну від пошуку, порівнює повністю: «G» не показує G7.
    public func matches(_ filter: ContentsFilter) -> Bool {
        switch filter {
        case let .tag(tag): tags.contains { Self.fold($0) == Self.fold(tag) }
        case let .chord(chord): chords.contains(chord)
        }
    }

    /// Скільки місць варто звірити: питання Claude і такти, де не складається ритм.
    public var checkCount: Int { questions.count + (sheet?.rhythmIssues().count ?? 0) }
}

extension Notebook {
    /// Спершу теги, тоді акорди; у кожній групі — від найчастіших, однакові за частотою в порядку появи.
    public func filters(limit: Int = 12) -> [ContentsFilter] {
        func ranked(_ values: [[String]]) -> [String] {
            var order: [String] = [], count: [String: Int] = [:]
            for value in values.flatMap({ $0 }) {
                if count[value] == nil { order.append(value) }
                count[value, default: 0] += 1
            }
            return order.enumerated().sorted { a, b in
                (count[b.element]!, a.offset) < (count[a.element]!, b.offset)
            }.map(\.element)
        }
        let all = ranked(pages.map(\.tags)).map(ContentsFilter.tag) + ranked(pages.map(\.chords)).map(ContentsFilter.chord)
        return Array(all.prefix(limit))
    }
}

public enum Plural {
    /// Українська форма для числа: 1 місце, 2 місця, 5 місць, 11 місць, 21 місце.
    public static func form(_ n: Int, one: String, few: String, many: String) -> String {
        let tens = abs(n) % 100, units = abs(n) % 10
        if (11...14).contains(tens) { return many }
        switch units {
        case 1: return one
        case 2...4: return few
        default: return many
        }
    }

    /// «Звірити 2 місця».
    public static func check(_ n: Int) -> String {
        "Звірити \(n) \(form(n, one: "місце", few: "місця", many: "місць"))"
    }
}
