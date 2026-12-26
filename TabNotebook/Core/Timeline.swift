import Foundation

/// Розмір такту з `Piece.time`: скільки клацань у такті і скільки чвертей у кожному.
/// `"6/8"` → 6 клацань по 0.5 чверті, `"3/4"` → 3 по 1. Порожній або нерозібраний рядок → 4/4.
public struct Meter: Equatable, Sendable {
    public var clicks: Int
    /// Тривалість одного клацання в чвертях.
    public var clickBeats: Double

    public init(clicks: Int, clickBeats: Double) {
        self.clicks = clicks
        self.clickBeats = clickBeats
    }

    public init(_ time: String) {
        let parts = time.split(separator: "/").map { Int($0.trimmingCharacters(in: .whitespaces)) }
        if parts.count == 2, let top = parts[0], let bottom = parts[1], top > 0, bottom > 0 {
            self.init(clicks: top, clickBeats: 4 / Double(bottom))
        } else {
            self.init(clicks: 4, clickBeats: 1)
        }
    }

    /// Довжина повного такту в чвертях.
    public var barBeats: Double { Double(clicks) * clickBeats }
}

/// Подія в порядку гри. Час — у чвертях від початку програвання.
public struct TimedEvent: Equatable, Sendable {
    /// Лінійний індекс такту: наскрізний номер у `piece.systems` у вихідному порядку.
    public var bar: Int
    /// Індекс у `piece.systems` до відкидання порожніх систем.
    public var system: Int
    public var measure: Int
    public var event: Int
    public var startBeat: Double
    public var beats: Double
    /// Порожньо для паузи.
    public var notes: [Note]

    public var endBeat: Double { startBeat + beats }
}

/// Такт у порядку гри. Такт під репризою з'являється стільки разів, скільки звучить.
public struct TimedBar: Equatable, Sendable {
    public var bar: Int
    public var startBeat: Double
    public var beats: Double

    public var endBeat: Double { startBeat + beats }
}

/// Розгорнутий порядок гри п'єси: репризи й вольти «1.»/«2.» розкриті в лінійну послідовність.
public struct Timeline: Equatable, Sendable {
    public let meter: Meter
    public let events: [TimedEvent]
    public let bars: [TimedBar]

    public var totalBeats: Double { bars.last?.endBeat ?? 0 }

    /// Повний прохід за знаками репризи.
    public init(piece: Piece) {
        let source = Self.linearBars(piece)
        self.init(meter: Meter(piece.time), source: source, order: Self.playOrder(source.map(\.measure)))
    }

    /// Прямий прохід тактів `firstBar...lastBar` (лінійні індекси) без повторів. Межі обрізаються до наявних тактів.
    public static func loop(piece: Piece, firstBar: Int, lastBar: Int) -> Timeline {
        let source = linearBars(piece)
        let meter = Meter(piece.time)
        guard !source.isEmpty else { return Timeline(meter: meter, source: source, order: []) }
        let a = min(max(0, min(firstBar, lastBar)), source.count - 1)
        let b = min(max(0, max(firstBar, lastBar)), source.count - 1)
        return Timeline(meter: meter, source: source, order: Array(a...b))
    }

    /// Подія, що звучить на долі `beat`; `nil` поза п'єсою або в порожньому такті.
    public func event(atBeat beat: Double) -> TimedEvent? {
        // Остання подія з startBeat <= beat (бінарний пошук: події впорядковані за часом).
        var low = 0, high = events.count
        while low < high {
            let mid = (low + high) / 2
            if events[mid].startBeat <= beat { low = mid + 1 } else { high = mid }
        }
        guard low > 0 else { return nil }
        let candidate = events[low - 1]
        return beat < candidate.endBeat ? candidate : nil
    }

    // MARK: Побудова

    private struct SourceBar {
        var system: Int
        var index: Int
        var measure: Measure
    }

    private init(meter: Meter, source: [SourceBar], order: [Int]) {
        var events: [TimedEvent] = []
        var bars: [TimedBar] = []
        var beat = 0.0
        for bar in order {
            let item = source[bar]
            var at = beat
            for (e, event) in item.measure.events.enumerated() {
                events.append(TimedEvent(bar: bar, system: item.system, measure: item.index, event: e,
                                         startBeat: at, beats: event.quarters, notes: event.notes))
                at += event.quarters
            }
            // Порожній такт займає повний розмір.
            let length = item.measure.events.isEmpty ? meter.barBeats : at - beat
            bars.append(TimedBar(bar: bar, startBeat: beat, beats: length))
            beat += length
        }
        self.meter = meter
        self.events = events
        self.bars = bars
    }

    /// Такти в лінійному порядку разом з вихідними координатами: позиція в масиві — лінійний індекс (`BarNumbering`).
    private static func linearBars(_ piece: Piece) -> [SourceBar] {
        piece.systems.enumerated().flatMap { s, system in
            system.measures.enumerated().map { SourceBar(system: s, index: $0, measure: $1) }
        }
    }

    /// Порядок гри за репризами. `repeatStart` запам'ятовує початок (до першого знака — такт 0);
    /// після завершеної репризи початком стає такт за нею. `repeatEnd` на першому проході повертає
    /// до початку, на другому веде далі; на другому проході такти з вольтою «1.» пропускаються.
    static func playOrder(_ measures: [Measure]) -> [Int] {
        var order: [Int] = []
        var start = 0
        var secondPass = false
        var i = 0
        while i < measures.count {
            let measure = measures[i]
            if measure.repeatStart, !(secondPass && i == start) {
                start = i
                secondPass = false
            }
            if secondPass, isFirstVolta(measure) {
                i += 1
                continue
            }
            order.append(i)
            if measure.repeatEnd {
                if secondPass {
                    secondPass = false
                    start = i + 1
                } else {
                    secondPass = true
                    i = start
                    continue
                }
            } else if secondPass, !measure.volta.isEmpty, !isFirstVolta(measure) {
                // Друга вольта закриває репризу без власного знака кінця.
                secondPass = false
                start = i + 1
            }
            i += 1
        }
        return order
    }

    private static func isFirstVolta(_ measure: Measure) -> Bool {
        measure.volta.trimmingCharacters(in: .whitespaces).hasPrefix("1")
    }
}

/// Лінійний індекс такту — наскрізний номер через `piece.systems` у вихідному порядку, разом з порожніми
/// системами (вони дають 0 тактів). Внутрішній помічник модуля, а не API `Piece`/`Page`, щоб не конфліктувати
/// з гілкою A; фаза 8 замінить його спільним `Page.barIndex`.
enum BarNumbering {
    /// Лінійний індекс першого такту кожної системи `piece.systems`.
    static func firstBars(of piece: Piece) -> [Int] {
        var next = 0
        return piece.systems.map { system in
            defer { next += system.measures.count }
            return next
        }
    }
}
