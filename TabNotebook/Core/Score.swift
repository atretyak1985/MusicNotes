import Foundation

/// Розпізнана сторінка: одна або кілька п'єс табулатури.
public struct Sheet: Codable, Equatable, Sendable {
    public var pieces: [Piece]
    /// Місця, які варто звірити з рукописом.
    public var questions: [String]

    public init(pieces: [Piece], questions: [String] = []) {
        self.pieces = pieces
        self.questions = questions
    }

    enum CodingKeys: String, CodingKey { case pieces, questions }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pieces = try c.decode([Piece].self, forKey: .pieces)
        questions = try c.decodeIfPresent([String].self, forKey: .questions) ?? []
    }

    public var titles: [String] {
        pieces.map { $0.title.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    public var tempos: [Int] { pieces.map(\.tempo).filter { $0 > 0 } }

    /// Акорди в порядку появи, без повторів.
    public var chords: [String] {
        var seen = Set<String>()
        return pieces.flatMap(\.systems).flatMap(\.measures).flatMap(\.events)
            .map(\.chord)
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    public var hasNotes: Bool {
        pieces.contains { $0.systems.contains { $0.measures.contains { !$0.events.isEmpty } } }
    }
}

/// Звідки темп п'єси (D-7): з розпізнавання чи від користувача. `user` захищає `tempo` від повторного розпізнавання.
public enum TempoSource: String, Codable, Sendable {
    case recognized, user
}

public struct Piece: Codable, Equatable, Sendable {
    public var title: String
    /// 0, якщо темп не вказаний.
    public var tempo: Int
    /// Кодується лише як `user`: розпізнаний темп не додає ключа, тож `ClaudeProtocol.schema` його не знає.
    public var tempoSource: TempoSource
    public var time: String
    public var footnote: String
    public var systems: [System]
    /// Перша вправа фото продовжує вправу з попереднього фото. Лише з відповіді Claude: не кодується.
    public var continuesFromPrevious: Bool
    /// Остання вправа фото обривається й продовжується на наступному. Лише з відповіді Claude: не кодується.
    public var continuesOnNext: Bool

    public init(title: String, tempo: Int = 0, tempoSource: TempoSource = .recognized, time: String = "4/4",
                footnote: String = "", systems: [System],
                continuesFromPrevious: Bool = false, continuesOnNext: Bool = false) {
        self.title = title
        self.tempo = tempo
        self.tempoSource = tempoSource
        self.time = time
        self.footnote = footnote
        self.systems = systems
        self.continuesFromPrevious = continuesFromPrevious
        self.continuesOnNext = continuesOnNext
    }

    enum CodingKeys: String, CodingKey {
        case title, tempo, tempoSource, time, footnote, systems, continuesFromPrevious, continuesOnNext
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        tempo = try c.decodeIfPresent(Int.self, forKey: .tempo) ?? 0
        tempoSource = try c.decodeIfPresent(TempoSource.self, forKey: .tempoSource) ?? .recognized
        time = try c.decodeIfPresent(String.self, forKey: .time) ?? ""
        footnote = try c.decodeIfPresent(String.self, forKey: .footnote) ?? ""
        systems = try c.decode([System].self, forKey: .systems)
        continuesFromPrevious = try c.decodeIfPresent(Bool.self, forKey: .continuesFromPrevious) ?? false
        continuesOnNext = try c.decodeIfPresent(Bool.self, forKey: .continuesOnNext) ?? false
    }

    /// Прапорці продовження пропускаються: вони потрібні лише під час імпорту і не входять у `notebook.json`.
    /// `tempoSource` пишеться лише для `user`, тож закодована розпізнана п'єса має ті самі ключі, що й схема.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(title, forKey: .title)
        try c.encode(tempo, forKey: .tempo)
        if tempoSource == .user { try c.encode(tempoSource, forKey: .tempoSource) }
        try c.encode(time, forKey: .time)
        try c.encode(footnote, forKey: .footnote)
        try c.encode(systems, forKey: .systems)
    }

    /// Лінійний індекс першого такту кожної системи. Порожня система дає 0 тактів, але свій елемент має.
    /// Ця нумерація спільна для `Page.barIndex`, `Timeline` і `ScoreLayout`.
    public var firstBars: [Int] {
        var next = 0
        return systems.map { system in
            defer { next += system.measures.count }
            return next
        }
    }

    /// Наскрізний індекс такту `measure` системи `system`. `system == systems.count` дає загальну кількість тактів.
    public func barIndex(system: Int, measure: Int) -> Int {
        systems.prefix(max(0, system)).reduce(0) { $0 + $1.measures.count } + measure
    }
}

/// Один рядок табулатури.
public struct System: Codable, Equatable, Sendable {
    public var measures: [Measure]
    public init(measures: [Measure]) { self.measures = measures }
}

public struct Measure: Codable, Equatable, Sendable {
    public var repeatStart: Bool
    public var repeatEnd: Bool
    /// Подвійна риска в кінці п'єси.
    public var finalBar: Bool
    /// «1.», «2.» або порожньо.
    public var volta: String
    public var events: [Event]

    public init(_ events: [Event], repeatStart: Bool = false, repeatEnd: Bool = false,
                finalBar: Bool = false, volta: String = "") {
        self.events = events
        self.repeatStart = repeatStart
        self.repeatEnd = repeatEnd
        self.finalBar = finalBar
        self.volta = volta
    }

    enum CodingKeys: String, CodingKey { case repeatStart, repeatEnd, finalBar, volta, events }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        repeatStart = try c.decodeIfPresent(Bool.self, forKey: .repeatStart) ?? false
        repeatEnd = try c.decodeIfPresent(Bool.self, forKey: .repeatEnd) ?? false
        finalBar = try c.decodeIfPresent(Bool.self, forKey: .finalBar) ?? false
        volta = try c.decodeIfPresent(String.self, forKey: .volta) ?? ""
        events = try c.decode([Event].self, forKey: .events)
    }
}

public enum NoteValue: String, Codable, CaseIterable, Sendable {
    case whole, half, quarter, eighth, sixteenth

    /// Тривалість у чвертях.
    public var quarters: Double {
        switch self {
        case .whole: 4
        case .half: 2
        case .quarter: 1
        case .eighth: 0.5
        case .sixteenth: 0.25
        }
    }
}

public enum Beam: String, Codable, CaseIterable, Sendable { case none, start, middle, end }
public enum Pick: String, Codable, CaseIterable, Sendable { case none, down, up }

public struct Note: Codable, Equatable, Sendable {
    /// 1 — найтонша струна (верхня лінія), 6 — найтовща (нижня лінія).
    public var string: Int
    public var fret: String
    public init(_ string: Int, _ fret: String) {
        self.string = string
        self.fret = fret
    }
}

/// Нота, акорд або пауза (порожній `notes`).
public struct Event: Codable, Equatable, Sendable {
    public var notes: [Note]
    public var duration: NoteValue
    public var dotted: Bool
    public var beam: Beam
    public var chord: String
    /// Дуга до наступної події.
    public var arc: Bool
    /// Літера над дугою: H, P, sl.
    public var arcLabel: String
    public var finger: String
    public var pick: Pick
    /// Інша позначка під рядком.
    public var mark: String

    public init(_ notes: [Note], _ duration: NoteValue, dotted: Bool = false, beam: Beam = .none,
                chord: String = "", arc: Bool = false, arcLabel: String = "",
                finger: String = "", pick: Pick = .none, mark: String = "") {
        self.notes = notes
        self.duration = duration
        self.dotted = dotted
        self.beam = beam
        self.chord = chord
        self.arc = arc
        self.arcLabel = arcLabel
        self.finger = finger
        self.pick = pick
        self.mark = mark
    }

    enum CodingKeys: String, CodingKey {
        case notes, duration, dotted, beam, chord, arc, arcLabel, finger, pick, mark
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Ноти поза шістьма струнами намалювати неможливо, тож вони відкидаються.
        notes = (try c.decodeIfPresent([Note].self, forKey: .notes) ?? []).filter { (1...6).contains($0.string) }
        duration = try c.decode(NoteValue.self, forKey: .duration)
        dotted = try c.decodeIfPresent(Bool.self, forKey: .dotted) ?? false
        beam = try c.decodeIfPresent(Beam.self, forKey: .beam) ?? .none
        chord = try c.decodeIfPresent(String.self, forKey: .chord) ?? ""
        arc = try c.decodeIfPresent(Bool.self, forKey: .arc) ?? false
        arcLabel = try c.decodeIfPresent(String.self, forKey: .arcLabel) ?? ""
        finger = try c.decodeIfPresent(String.self, forKey: .finger) ?? ""
        pick = try c.decodeIfPresent(Pick.self, forKey: .pick) ?? .none
        mark = try c.decodeIfPresent(String.self, forKey: .mark) ?? ""
    }

    public var isRest: Bool { notes.isEmpty }
    public var quarters: Double { duration.quarters * (dotted ? 1.5 : 1) }
}

/// Такт, у якому тривалості не складаються в розмір.
public struct RhythmIssue: Equatable, Sendable {
    /// Індекс у `sheet.pieces`.
    public var piece: Int
    /// Наскрізний індекс такту в п'єсі, від 0.
    public var bar: Int
    public var message: String
}

extension Sheet {
    /// Такти, у яких сума тривалостей не збігається з розміром. Перший і останній такт п'єси
    /// та такти біля реприз можуть бути неповними, тому їх не чіпаємо.
    public func rhythmIssues() -> [RhythmIssue] {
        var out: [RhythmIssue] = []
        for (p, piece) in pieces.enumerated() {
            let parts = piece.time.split(separator: "/").compactMap { Double($0) }
            guard parts.count == 2, parts[1] > 0 else { continue }
            let expected = parts[0] * 4 / parts[1]
            let total = piece.systems.reduce(0) { $0 + $1.measures.count }
            var index = 0
            for (s, system) in piece.systems.enumerated() {
                for (m, measure) in system.measures.enumerated() {
                    index += 1
                    if index == 1 || index == total || measure.repeatStart || measure.repeatEnd { continue }
                    let sum = measure.events.reduce(0) { $0 + $1.quarters }
                    if abs(sum - expected) > 0.01 {
                        let name = piece.title.isEmpty ? "" : "«\(piece.title)», "
                        out.append(RhythmIssue(piece: p, bar: index - 1,
                                               message: "\(name)рядок \(s + 1), такт \(m + 1): тривалості не складаються в \(piece.time)."))
                    }
                }
            }
        }
        return out
    }

    public func rhythmWarnings() -> [String] { rhythmIssues().map(\.message) }
}
