import Foundation

/// Сторінка блокнота. Файли (рукопис і чистий аркуш) лежать поруч і названі за `id`.
public struct Page: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    /// Користувач сам змінив назву, тож розпізнавання її не перезаписує.
    public var titleEdited: Bool
    public var createdAt: Date
    public var tags: [String]
    public var note: String
    public var hasOriginal: Bool
    public var hasClean: Bool
    public var sheet: Sheet?
    /// Для аркушів, доданих готовим PDF, де немає розпізнаних нот.
    public var knownChords: [String]
    public var knownTempos: [Int]

    public init(id: UUID = UUID(), title: String, titleEdited: Bool = false, createdAt: Date = Date(),
                tags: [String] = [], note: String = "", hasOriginal: Bool = false, hasClean: Bool = false,
                sheet: Sheet? = nil, knownChords: [String] = [], knownTempos: [Int] = []) {
        self.id = id
        self.title = title
        self.titleEdited = titleEdited
        self.createdAt = createdAt
        self.tags = tags
        self.note = note
        self.hasOriginal = hasOriginal
        self.hasClean = hasClean
        self.sheet = sheet
        self.knownChords = knownChords
        self.knownTempos = knownTempos
    }

    public var chords: [String] { sheet?.chords ?? knownChords }
    public var tempos: [Int] { sheet?.tempos ?? knownTempos }

    public mutating func apply(_ sheet: Sheet) {
        self.sheet = sheet
        hasClean = true
        if !titleEdited, !sheet.titles.isEmpty { title = sheet.titles.joined(separator: ", ") }
    }

    /// Кожне слово запиту має знайтися в назві, акордах, темпі, тегах або нотатці.
    /// Акорди порівнюються повністю чи від початку: «Am» знаходить Am7, але не Dm.
    public func matches(_ query: String) -> Bool {
        let words = Self.fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return true }
        let text = Self.fold(([title, note] + tags + (sheet?.titles ?? [])).joined(separator: " "))
        let exact = chords.map(Self.fold) + tempos.map(String.init)
        return words.allSatisfy { word in
            text.contains(word) || exact.contains { $0.hasPrefix(word) }
        }
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "’", with: "'")
    }
}

public struct Notebook: Codable, Equatable, Sendable {
    public var pages: [Page]
    /// Стартові аркуші вже додано; після видалення вони не повертаються.
    public var seeded: Bool

    public init(pages: [Page] = [], seeded: Bool = false) {
        self.pages = pages
        self.seeded = seeded
    }

    public func number(of id: Page.ID) -> Int? { pages.firstIndex { $0.id == id }.map { $0 + 1 } }

    /// Сторінки зі своїми номерами у змісті.
    public func search(_ query: String) -> [(number: Int, page: Page)] {
        pages.enumerated().filter { $0.element.matches(query) }.map { (number: $0.offset + 1, page: $0.element) }
    }
}

/// Сторінка змісту на початку спільного PDF.
public enum ContentsLayout {
    static let perPage = 34

    /// `starts` — номер аркуша у файлі, з якого починається кожна сторінка блокнота.
    public static func pages(titles: [String], starts: [Int]) -> [[Mark]] {
        let size = ScoreLayout.pageSize, margin: CGFloat = 50
        let rows = Array(zip(titles, starts))
        return stride(from: 0, to: max(rows.count, 1), by: perPage).map { from in
            var marks: [Mark] = []
            if from == 0 { marks.append(.text("Зміст", CGPoint(x: size.width / 2, y: 70), size: 22, bold: true, anchor: .middle)) }
            for (i, row) in rows[from..<min(from + perPage, rows.count)].enumerated() {
                let y = 108 + CGFloat(i) * 20
                let width = size.width - margin * 2 - 40
                marks.append(.text(row.0, CGPoint(x: margin, y: y),
                                   size: ScoreLayout.fitted(row.0, size: 12, bold: false, width: width), bold: false, anchor: .start))
                marks.append(.text(String(row.1), CGPoint(x: size.width - margin, y: y), size: 12, bold: false, anchor: .end))
                marks.append(.line(CGPoint(x: margin, y: y + 5), CGPoint(x: size.width - margin, y: y + 5), width: 0.25))
            }
            return marks
        }
    }

    public static func pageCount(for count: Int) -> Int { max(1, (count + perPage - 1) / perPage) }
}
