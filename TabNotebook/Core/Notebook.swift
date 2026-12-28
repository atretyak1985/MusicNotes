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
    /// Коли додано до «На навчанні» й до обраних; `nil` — позначки немає. Див. `PageMark`.
    public var learningSince: Date?
    public var favoriteSince: Date?
    /// Коли сторінку відкривали востаннє.
    public var openedAt: Date?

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
        case learningSince, favoriteSince, openedAt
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
        learningSince = try c.decodeIfPresent(Date.self, forKey: .learningSince)
        favoriteSince = try c.decodeIfPresent(Date.self, forKey: .favoriteSince)
        openedAt = try c.decodeIfPresent(Date.self, forKey: .openedAt)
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
    /// Бектреки стартових композицій уже додавалися.
    public var starterTracksAdded = false
    /// Щоденник занять (`PracticeDiary.swift`).
    public var practice: [PracticeEntry] = []

    public init(pages: [Page] = [], scans: [Scan] = [], seeded: Bool = false) {
        self.version = Self.currentVersion
        self.pages = pages
        self.scans = scans
        self.seeded = seeded
    }

    enum CodingKeys: String, CodingKey { case version, pages, scans, seeded, starterTracksAdded, practice }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? Self.currentVersion
        pages = try c.decodeIfPresent([Page].self, forKey: .pages) ?? []
        scans = try c.decodeIfPresent([Scan].self, forKey: .scans) ?? []
        seeded = try c.decodeIfPresent(Bool.self, forKey: .seeded) ?? false
        starterTracksAdded = try c.decodeIfPresent(Bool.self, forKey: .starterTracksAdded) ?? false
        practice = try c.decodeIfPresent([PracticeEntry].self, forKey: .practice) ?? []
    }

    /// Вміст `notebook.json`. Ключі відсортовано, щоб той самий блокнот завжди давав ті самі байти.
    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(self)
    }

    public func scan(_ id: Scan.ID) -> Scan? { scans.first { $0.id == id } }

    /// Прибирає сторінку й фото, на які більше ніхто не посилається. Стартова сторінка потім не повертається: `seeded` лишається.
    public mutating func removePage(_ id: Page.ID) {
        pages.removeAll { $0.id == id }
        dropUnreferencedScans()
    }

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

// MARK: - Об'єднання, розділення й повторне розпізнавання (SC-4, SC-5, SC-21)

/// Дві частини сторінки після «Розділити» і цикли, що перетинали межу.
public struct SplitResult: Equatable, Sendable {
    public var first: Page
    public var second: Page
    public var droppedLoops: [LoopRange]
}

extension Page {
    /// Кількість систем (рядків) п'єси; 0 без розпізнаних нот.
    public var systemCount: Int { piece?.systems.count ?? 0 }

    /// Наскрізний індекс такту `measure` системи `system`. `system == systemCount` дає `barCount`.
    /// Та сама нумерація, що в `Timeline` і `ScoreLayout` (`Piece.barIndex`).
    public func barIndex(system: Int, measure: Int) -> Int {
        piece?.barIndex(system: system, measure: measure) ?? measure
    }

    /// Скани-джерела без повторів у порядку рядків: їх фото й порядок бачить Claude.
    public var scanOrder: [UUID] {
        var seen = Set<UUID>()
        return sources.map(\.scanID).filter { seen.insert($0).inserted }
    }

    /// Ціль повторного розпізнавання: назва з рукопису (або сторінки) і місце п'єси на першому фото.
    public var recognitionTarget: ClaudeProtocol.Target {
        let written = piece?.title.trimmingCharacters(in: .whitespaces) ?? ""
        return ClaudeProtocol.Target(title: written.isEmpty ? title : written,
                                     firstImagePieceIndex: sources.first?.pieceIndex ?? 0,
                                     imageCount: max(1, scanOrder.count))
    }

    /// «Об'єднати з наступною»: рядки, джерела, цикли й треки `next` дописуються після своїх.
    /// `id`, назва й інші властивості — від `self`. Сусідні шматки того самого скана зливаються в одне посилання.
    public func merged(with next: Page) -> Page {
        var page = self
        let systemShift = systemCount, barShift = barCount
        if var piece = page.piece, let other = next.piece {
            piece.systems += other.systems
            page.piece = piece
        } else if page.piece == nil {
            page.piece = next.piece
        }
        page.hasClean = hasClean || next.hasClean
        for var ref in next.sources {
            ref.systems = ref.systems.map { ($0.lowerBound + systemShift)..<($0.upperBound + systemShift) }
            if let last = page.sources.last, last.scanID == ref.scanID, last.pieceIndex == ref.pieceIndex,
               let a = last.systems, let b = ref.systems, a.upperBound == b.lowerBound {
                page.sources[page.sources.count - 1].systems = a.lowerBound..<b.upperBound
                page.sources[page.sources.count - 1].continuesOnNext = ref.continuesOnNext
            } else {
                page.sources.append(ref)
            }
        }
        page.loops = loops + next.loops.map { $0.shifted(by: barShift) }
        page.backtracks = backtracks + next.backtracks
        page.activeBacktrackID = activeBacktrackID ?? next.activeBacktrackID
        page.questions = questions + next.questions
        page.tags = tags + next.tags.filter { !tags.contains($0) }
        page.note = [note, next.note].filter { !$0.isEmpty }.joined(separator: "\n")
        page.adoptMarks(of: next)
        return page
    }

    /// «Розділити» перед системою `k` (`1 ≤ k < systemCount`), інакше `nil`. Перша частина зберігає `id`,
    /// треки, питання й нотатку; друга отримує новий `id`, назву «<назва> (2)» і теги.
    /// Скан, що перетинає межу, є в обох частинах з обрізаними діапазонами.
    public func split(atSystem k: Int) -> SplitResult? {
        guard let piece, k >= 1, k < piece.systems.count else { return nil }
        let barK = barIndex(system: k, measure: 0)
        var head = piece, tail = piece
        head.systems = Array(piece.systems[..<k])
        tail.systems = Array(piece.systems[k...])

        var firstSources: [ScanRef] = [], secondSources: [ScanRef] = []
        for ref in sources {
            guard let range = ref.systems else {
                firstSources.append(ref)
                continue
            }
            if range.upperBound <= k {
                firstSources.append(ref)
            } else if range.lowerBound >= k {
                var moved = ref
                moved.systems = (range.lowerBound - k)..<(range.upperBound - k)
                secondSources.append(moved)
            } else {
                var before = ref, after = ref
                before.systems = range.lowerBound..<k
                before.continuesOnNext = false // ця частина закінчується посеред фото
                after.systems = 0..<(range.upperBound - k)
                firstSources.append(before)
                secondSources.append(after)
            }
        }
        let loops = LoopRange.split(self.loops, at: barK)

        var first = self
        first.piece = head
        first.sources = firstSources
        first.loops = loops.first

        var second = Page(title: "\(title) (2)", titleEdited: false, createdAt: createdAt, tags: tags,
                          hasClean: true, piece: tail, sources: secondSources, loops: loops.second)
        second.adoptMarks(of: self)
        return SplitResult(first: first, second: second, droppedLoops: loops.dropped)
    }

    /// Підставляє п'єсу повторного розпізнавання. Діапазони `sources` підганяються під нову кількість систем
    /// (різниця йде в останні джерела), а цикли, що тепер виходять за кінець п'єси, відкидаються й повертаються.
    /// Темп, який ввів користувач (`tempoSource == .user`), лишається, так само як змінена назва (D-7).
    public mutating func applyRecognized(piece: Piece, questions: [String]) -> [LoopRange] {
        var piece = piece
        piece.continuesFromPrevious = false
        piece.continuesOnNext = false
        if let current = self.piece, current.tempoSource == .user {
            piece.tempo = current.tempo
            piece.tempoSource = .user
        }
        apply(piece: piece, questions: questions)
        resizeSources(to: piece.systems.count)
        let bars = barCount
        let dropped = loops.filter { $0.lastBar >= bars }
        loops.removeAll { $0.lastBar >= bars }
        return dropped
    }

    // MARK: Темп (SC-14, SC-15)

    /// Темп від користувача: обрізається до `Playback.tempoRange` і позначається `user`, тож повторне розпізнавання
    /// його не змінить. `false` без розпізнаної п'єси.
    @discardableResult
    public mutating func setTempo(_ bpm: Int) -> Bool {
        guard var piece else { return false }
        piece.tempo = Playback.clampedTempo(bpm)
        piece.tempoSource = .user
        self.piece = piece
        return true
    }

    // MARK: Збережені цикли (SC-20)

    /// Додає цикл тактів `firstBar...lastBar` (межі можна передати в будь-якому порядку). `nil`, якщо назва порожня
    /// після обрізання пробілів або такти виходять за `0..<barCount`.
    @discardableResult
    public mutating func addLoop(name: String, firstBar: Int, lastBar: Int, ramp: TempoRamp? = nil) -> LoopRange? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let first = min(firstBar, lastBar), last = max(firstBar, lastBar)
        guard !name.isEmpty, first >= 0, last < barCount else { return nil }
        let loop = LoopRange(name: name, firstBar: first, lastBar: last, ramp: ramp)
        loops.append(loop)
        return loop
    }

    /// Нова назва циклу `id`. `false`, якщо назва порожня після обрізання чи циклу немає.
    @discardableResult
    public mutating func renameLoop(_ id: LoopRange.ID, to name: String) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = loops.firstIndex(where: { $0.id == id }) else { return false }
        loops[index].name = name
        return true
    }

    /// Запам'ятовує налаштування розгону циклу.
    @discardableResult
    public mutating func setRamp(_ ramp: TempoRamp, loop id: LoopRange.ID) -> Bool {
        guard let index = loops.firstIndex(where: { $0.id == id }) else { return false }
        loops[index].ramp = ramp
        return true
    }

    @discardableResult
    public mutating func removeLoop(_ id: LoopRange.ID) -> Bool {
        guard let index = loops.firstIndex(where: { $0.id == id }) else { return false }
        loops.remove(at: index)
        return true
    }

    // MARK: Бектреки (D-9, SC-22, SC-24)

    /// Активний трек або `nil` («Без треку»).
    public var activeBacktrack: Backtrack? {
        activeBacktrackID.flatMap { id in backtracks.first { $0.id == id } }
    }

    /// Дописує трек у кінець списку. Перший трек сторінки стає активним.
    public mutating func addBacktrack(_ track: Backtrack) {
        backtracks.append(track)
        if backtracks.count == 1 { activeBacktrackID = track.id }
    }

    /// Прибирає трек і повертає його, щоб викликач видалив файл. Активний трек скидає вибір на «Без треку».
    @discardableResult
    public mutating func removeBacktrack(_ id: Backtrack.ID) -> Backtrack? {
        guard let index = backtracks.firstIndex(where: { $0.id == id }) else { return nil }
        if activeBacktrackID == id { activeBacktrackID = nil }
        return backtracks.remove(at: index)
    }

    /// `nil` — «Без треку». `false`, якщо такого треку на сторінці немає.
    @discardableResult
    public mutating func setActiveBacktrack(_ id: Backtrack.ID?) -> Bool {
        guard id == nil || backtracks.contains(where: { $0.id == id }) else { return false }
        activeBacktrackID = id
        return true
    }

    /// Нова назва треку. `false`, якщо назва порожня після обрізання чи треку немає.
    @discardableResult
    public mutating func renameBacktrack(_ id: Backtrack.ID, to name: String) -> Bool {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = backtracks.firstIndex(where: { $0.id == id }) else { return false }
        backtracks[index].name = name
        return true
    }

    /// Вирівнювання (D-11): темп треку (обрізається до `Backtrack.bpmRange`) і секунда такту 1.
    /// `startIsSet: false` — змінено лише темп, а початок нот ще не вибрано.
    /// `false`, якщо треку немає або значення непридатні.
    @discardableResult
    public mutating func align(_ id: Backtrack.ID, bpm: Double, offset: Double, startIsSet: Bool = true) -> Bool {
        guard bpm > 0, bpm.isFinite, offset.isFinite,
              let index = backtracks.firstIndex(where: { $0.id == id }) else { return false }
        backtracks[index].bpm = Backtrack.clampedBPM(bpm)
        backtracks[index].offsetSeconds = offset
        backtracks[index].startIsSet = startIsSet
        return true
    }

    /// Грати вступ запису чи починати одразу з такту 1.
    @discardableResult
    public mutating func setPlaysIntro(_ id: Backtrack.ID, _ value: Bool) -> Bool {
        guard let index = backtracks.firstIndex(where: { $0.id == id }) else { return false }
        backtracks[index].playsIntro = value
        return true
    }

    /// Зберігає кількість систем кожного джерела, а різницю додає останньому чи забирає з кінця.
    private mutating func resizeSources(to total: Int) {
        guard !sources.isEmpty, sources.allSatisfy({ $0.systems != nil }) else { return }
        var counts = sources.map { $0.systems!.count }
        var excess = counts.reduce(0, +) - total
        if excess < 0 {
            counts[counts.count - 1] -= excess
        } else {
            for index in counts.indices.reversed() where excess > 0 {
                let cut = min(counts[index], excess)
                counts[index] -= cut
                excess -= cut
            }
        }
        var start = 0
        for index in sources.indices {
            sources[index].systems = start..<(start + counts[index])
            start += counts[index]
        }
    }
}

/// Що змінила ручна правка блокнота: які PDF перемалювати, які сторінки зникли, які цикли й скани відкинуто.
public struct PageEdit: Equatable, Sendable {
    public var rerender: [Page.ID]
    public var removed: [Page.ID]
    public var droppedLoops: [LoopRange]
    /// Скани без посилань, прибрані з реєстру. Їхні файли видаляє `NotebookFiles.removeUnreferencedScans`.
    public var droppedScans: [Scan]
}

extension Notebook {
    /// Сторінку можна об'єднати з наступною, якщо обидві розпізнано.
    public func canMerge(_ id: Page.ID) -> Bool {
        guard let index = pages.firstIndex(where: { $0.id == id }), pages.indices.contains(index + 1) else { return false }
        return pages[index].piece != nil && pages[index + 1].piece != nil
    }

    /// «Об'єднати з наступною» без мережі. `nil`, якщо об'єднувати нема з чим.
    public mutating func merge(_ id: Page.ID) -> PageEdit? {
        guard canMerge(id), let index = pages.firstIndex(where: { $0.id == id }) else { return nil }
        let next = pages[index + 1]
        pages[index] = pages[index].merged(with: next)
        pages.remove(at: index + 1)
        movePractice(from: next.id, to: id)
        return PageEdit(rerender: [id], removed: [next.id], droppedLoops: [], droppedScans: dropUnreferencedScans())
    }

    /// «Розділити» перед системою `k` без мережі; друга частина стає одразу після першої.
    public mutating func split(_ id: Page.ID, atSystem k: Int) -> PageEdit? {
        guard let index = pages.firstIndex(where: { $0.id == id }), let result = pages[index].split(atSystem: k) else { return nil }
        pages[index] = result.first
        pages.insert(result.second, at: index + 1)
        return PageEdit(rerender: [result.first.id, result.second.id], removed: [], droppedLoops: result.droppedLoops,
                        droppedScans: dropUnreferencedScans())
    }

    /// Повторне розпізнавання композиції з усіх її фото: змінює лише сторінку `id`, навіть якщо ці фото
    /// ділять інші сторінки. Повертає відкинуті цикли. Без жодної п'єси у відповіді кидає `Failure.noTabs`.
    @discardableResult
    public mutating func reRecognize(_ id: Page.ID, sheet: Sheet, target: ClaudeProtocol.Target) throws -> [LoopRange] {
        guard let index = pages.firstIndex(where: { $0.id == id }) else { return [] }
        guard let piece = ClaudeProtocol.pick(sheet, for: target) else {
            throw ClaudeProtocol.Failure.noTabs(sheet.questions.joined(separator: " "))
        }
        return pages[index].applyRecognized(piece: piece, questions: sheet.questions)
    }
}
