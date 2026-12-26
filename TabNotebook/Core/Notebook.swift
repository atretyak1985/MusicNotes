import Foundation

/// Посилання композиції на скан-джерело.
public struct ScanRef: Codable, Equatable, Sendable {
    public var scanID: UUID
    /// Індекс п'єси в розпізнаному `Sheet.pieces` цього скана (0 для заглушки).
    public var pieceIndex: Int
    /// Системи композиції, що прийшли з цього скана. `nil`, поки скан не розпізнано.
    public var systems: Range<Int>?
    /// П'єса обривається на цьому скані й продовжується на наступному (з відповіді Claude). За цим `Stitcher`
    /// вирішує, чи дописати до неї безіменну першу п'єсу наступного скана.
    public var continuesOnNext: Bool

    public init(scanID: UUID, pieceIndex: Int = 0, systems: Range<Int>? = nil, continuesOnNext: Bool = false) {
        self.scanID = scanID
        self.pieceIndex = pieceIndex
        self.systems = systems
        self.continuesOnNext = continuesOnNext
    }

    enum CodingKeys: String, CodingKey { case scanID, pieceIndex, systems, continuesOnNext }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        scanID = try c.decode(UUID.self, forKey: .scanID)
        pieceIndex = try c.decodeIfPresent(Int.self, forKey: .pieceIndex) ?? 0
        systems = try c.decodeIfPresent(Range<Int>.self, forKey: .systems)
        continuesOnNext = try c.decodeIfPresent(Bool.self, forKey: .continuesOnNext) ?? false
    }

    /// `continuesOnNext` пишеться лише коли `true`, тож решта `notebook.json` лишається байт-у-байт такою, як була.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(scanID, forKey: .scanID)
        try c.encode(pieceIndex, forKey: .pieceIndex)
        try c.encodeIfPresent(systems, forKey: .systems)
        if continuesOnNext { try c.encode(true, forKey: .continuesOnNext) }
    }
}

/// Фото рукопису. Файл — `scans/<id>.jpg`; одне фото можуть ділити кілька сторінок.
public struct Scan: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    /// Пакет імпорту (одне сканування чи один вибір фото).
    public var importID: UUID
    /// Порядок фото в пакеті.
    public var importIndex: Int
    public var createdAt: Date

    public init(id: UUID = UUID(), importID: UUID, importIndex: Int, createdAt: Date = Date()) {
        self.id = id
        self.importID = importID
        self.importIndex = importIndex
        self.createdAt = createdAt
    }
}

/// Сторінка блокнота — одна композиція. Чистий аркуш лежить у `<id>.pdf`, фото — у сканах із `sources`.
public struct Page: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    /// Користувач сам змінив назву, тож розпізнавання її не перезаписує.
    public var titleEdited: Bool
    public var createdAt: Date
    public var tags: [String]
    public var note: String
    public var hasClean: Bool
    /// `nil` для заглушки, фото без розпізнавання чи готового PDF.
    public var piece: Piece?
    /// Місця цієї п'єси, які варто звірити з рукописом.
    public var questions: [String]
    /// Скани-джерела в порядку рядків. Порожньо для стартових PDF.
    public var sources: [ScanRef]
    /// Для аркушів, доданих готовим PDF, де немає розпізнаних нот.
    public var knownChords: [String]
    public var knownTempos: [Int]
    public var loops: [LoopRange]
    public var backtracks: [Backtrack]
    /// `nil` — «Без треку».
    public var activeBacktrackID: UUID?

    public init(id: UUID = UUID(), title: String, titleEdited: Bool = false, createdAt: Date = Date(),
                tags: [String] = [], note: String = "", hasClean: Bool = false,
                piece: Piece? = nil, questions: [String] = [], sources: [ScanRef] = [],
                knownChords: [String] = [], knownTempos: [Int] = [],
                loops: [LoopRange] = [], backtracks: [Backtrack] = [], activeBacktrackID: UUID? = nil) {
        self.id = id
        self.title = title
        self.titleEdited = titleEdited
        self.createdAt = createdAt
        self.tags = tags
        self.note = note
        self.hasClean = hasClean
        self.piece = piece
        self.questions = questions
        self.sources = sources
        self.knownChords = knownChords
        self.knownTempos = knownTempos
        self.loops = loops
        self.backtracks = backtracks
        self.activeBacktrackID = activeBacktrackID
    }

    enum CodingKeys: String, CodingKey {
        case id, title, titleEdited, createdAt, tags, note, hasClean, piece, questions, sources
        case knownChords, knownTempos, loops, backtracks, activeBacktrackID
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        titleEdited = try c.decodeIfPresent(Bool.self, forKey: .titleEdited) ?? false
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        hasClean = try c.decodeIfPresent(Bool.self, forKey: .hasClean) ?? false
        piece = try c.decodeIfPresent(Piece.self, forKey: .piece)
        questions = try c.decodeIfPresent([String].self, forKey: .questions) ?? []
        sources = try c.decodeIfPresent([ScanRef].self, forKey: .sources) ?? []
        knownChords = try c.decodeIfPresent([String].self, forKey: .knownChords) ?? []
        knownTempos = try c.decodeIfPresent([Int].self, forKey: .knownTempos) ?? []
        loops = try c.decodeIfPresent([LoopRange].self, forKey: .loops) ?? []
        backtracks = try c.decodeIfPresent([Backtrack].self, forKey: .backtracks) ?? []
        activeBacktrackID = try c.decodeIfPresent(UUID.self, forKey: .activeBacktrackID)
    }

    public var hasOriginal: Bool { !sources.isEmpty }
    /// Одна п'єса у вигляді аркуша: на ньому працюють `ScoreLayout`, перевірка ритму й PDF.
    public var sheet: Sheet? { piece.map { Sheet(pieces: [$0], questions: questions) } }
    public var chords: [String] { sheet?.chords ?? knownChords }
    public var tempos: [Int] { sheet?.tempos ?? knownTempos }
    /// Кількість тактів у всіх системах п'єси.
    public var barCount: Int { piece?.systems.reduce(0) { $0 + $1.measures.count } ?? 0 }

    public mutating func apply(piece: Piece, questions: [String]) {
        self.piece = piece
        self.questions = questions
        hasClean = true
        let name = piece.title.trimmingCharacters(in: .whitespaces)
        if !titleEdited, !name.isEmpty { title = name }
    }

    /// Назва `index`-ї з `count > 1` композицій, що походять з однієї сторінки чи скана з назвою `base`.
    static func title(base: String, edited: Bool, piece: Piece, index: Int, count: Int) -> String {
        let name = piece.title.trimmingCharacters(in: .whitespaces)
        if edited { return "\(base) · \(name.isEmpty ? String(index + 1) : name)" }
        return name.isEmpty ? "\(base) (\(index + 1)/\(count))" : name
    }

    /// Розпізнаний скан з K п'єсами замінює заглушку K сторінками. Перша бере `id`, теги й нотатку заглушки,
    /// щоб відкрита сторінка не загубилась; решта отримують нові `id`.
    public static func pages(from sheet: Sheet, scan: UUID, replacing placeholder: Page) -> [Page] {
        guard !sheet.pieces.isEmpty else {
            var page = placeholder
            page.questions = sheet.questions
            return [page]
        }
        let count = sheet.pieces.count
        return sheet.pieces.enumerated().map { index, piece in
            var page = index == 0 ? placeholder
                : Page(title: placeholder.title, titleEdited: placeholder.titleEdited, createdAt: placeholder.createdAt)
            page.sources = [ScanRef(scanID: scan, pieceIndex: index, systems: 0..<piece.systems.count)]
            if count > 1 {
                page.title = title(base: placeholder.title, edited: placeholder.titleEdited, piece: piece, index: index, count: count)
                page.piece = piece
                page.questions = sheet.questions
                page.hasClean = true
            } else {
                page.apply(piece: piece, questions: sheet.questions)
            }
            return page
        }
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
    public static let currentVersion = 2

    public var version: Int
    public var pages: [Page]
    /// Реєстр фото, на які посилаються `pages[*].sources`.
    public var scans: [Scan]
    /// Стартові аркуші вже додано; після видалення вони не повертаються.
    public var seeded: Bool

    public init(pages: [Page] = [], scans: [Scan] = [], seeded: Bool = false) {
        self.version = Self.currentVersion
        self.pages = pages
        self.scans = scans
        self.seeded = seeded
    }

    enum CodingKeys: String, CodingKey { case version, pages, scans, seeded }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? Self.currentVersion
        pages = try c.decodeIfPresent([Page].self, forKey: .pages) ?? []
        scans = try c.decodeIfPresent([Scan].self, forKey: .scans) ?? []
        seeded = try c.decodeIfPresent(Bool.self, forKey: .seeded) ?? false
    }

    /// Вміст `notebook.json`. Ключі відсортовано, щоб той самий блокнот завжди давав ті самі байти.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(self)
    }

    public func scan(_ id: Scan.ID) -> Scan? { scans.first { $0.id == id } }

    /// Прибирає з реєстру скани, на які не посилається жодна сторінка. Файли видаляє `NotebookFiles`.
    @discardableResult
    public mutating func dropUnreferencedScans() -> [Scan] {
        let used = Set(pages.flatMap(\.sources).map(\.scanID))
        let dropped = scans.filter { !used.contains($0.id) }
        scans.removeAll { !used.contains($0.id) }
        return dropped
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
