import CoreGraphics
import Foundation

/// Геометрія курсора, виділення й автоскролу поверх аркуша (D-4).
///
/// Усе в координатах А4 з початком угорі ліворуч, як у `LayoutMap`. Перехід у систему `PDFPage`
/// (початок унизу) — `pdfRect(_:pageHeight:)` і `a4Point(_:pageHeight:)`. Нічого не кешується:
/// overlay перераховує курсор щокадру з поточних `beat`, `Timeline` і `LayoutMap`.
public enum CursorGeometry {
    /// Товщина лінії курсора, pt.
    public static let lineWidth: CGFloat = 2
    /// На скільки курсор виступає над верхньою й під нижньою струною, pt.
    public static let overhang: CGFloat = 6

    // MARK: Курсор

    /// Прямокутник курсора на долі `beat` розгорнутого `timeline`: лінія над подією, що звучить,
    /// від `staffTop − overhang` до `staffBottom + overhang`. Між подіями x іде лінійно за часткою долі
    /// до цифри наступної події того самого рядка, а для останньої події рядка — до правої межі її такту.
    /// У порожньому такті курсор так само йде від лівої межі до правої. `nil` поза п'єсою.
    public static func cursorRect(beat: Double, timeline: Timeline, map: LayoutMap, piece: Int = 0) -> (page: Int, rect: CGRect)? {
        guard beat >= 0, beat < timeline.totalBeats else { return nil }
        if let index = eventIndex(atBeat: beat, in: timeline) {
            let event = timeline.events[index]
            guard let box = map.events[key(event, piece: piece)] else { return nil }
            let fraction = event.beats > 0 ? min(max((beat - event.startBeat) / event.beats, 0), 1) : 0
            let target = nextX(after: index, box: box, timeline: timeline, map: map, piece: piece)
            let x = box.x + (target - box.x) * CGFloat(fraction)
            return (box.page, line(x: x, top: box.staffTop, bottom: box.staffBottom))
        }
        // Порожній такт (або пауза без події): курсор іде через увесь такт.
        guard let bar = timeline.bars.last(where: { $0.startBeat <= beat }), beat < bar.endBeat,
              let box = map.boxes(bar: bar.bar, piece: piece).first else { return nil }
        let fraction = bar.beats > 0 ? CGFloat((beat - bar.startBeat) / bar.beats) : 0
        return (box.page, line(x: box.rect.minX + box.rect.width * fraction, top: box.rect.minY, bottom: box.rect.maxY))
    }

    /// Стовпчик ноти, що звучить на `beat`: x її цифр, а по висоті нотоносець і смуга тривалостей.
    /// Курсор-рамка стоїть на ноті, поки вона звучить. У порожньому такті йде разом із `cursorRect`.
    public static func columnRect(beat: Double, timeline: Timeline, map: LayoutMap, piece: Int = 0) -> (page: Int, rect: CGRect)? {
        guard beat >= 0, beat < timeline.totalBeats else { return nil }
        if let index = eventIndex(atBeat: beat, in: timeline) {
            guard let box = map.events[key(timeline.events[index], piece: piece)] else { return nil }
            return (box.page, CGRect(x: box.x, y: box.staffTop, width: 0, height: box.staffBottom + box.below - box.staffTop))
        }
        guard let line = cursorRect(beat: beat, timeline: timeline, map: map, piece: piece),
              let bar = timeline.bars.last(where: { $0.startBeat <= beat }),
              let box = map.boxes(bar: bar.bar, piece: piece).first else { return nil }
        return (line.page, CGRect(x: line.rect.midX, y: box.rect.minY, width: 0, height: box.rect.height + box.below))
    }

    /// Ділянка циклу: один прямокутник на рядок, нотоносець і смуга тривалостей з невеликим запасом.
    public static func regionRects(_ range: ClosedRange<Int>, map: LayoutMap, piece: Int = 0) -> [(page: Int, rect: CGRect)] {
        var rows: [(page: Int, top: CGFloat, rect: CGRect)] = []
        for box in range.flatMap({ map.boxes(bar: $0, piece: piece) }) {
            // «Екран»: від номерів тактів до ребер; на А4 — лише нотоносець.
            let above = box.rect.height * (box.below > 0 ? 1.0 / 3 : 0.1), under = box.rect.height * 0.09
            let rect = CGRect(x: box.rect.minX, y: box.rect.minY - above, width: box.rect.width,
                              height: box.rect.height + box.below + above + under)
            if let last = rows.last, last.page == box.page, abs(last.top - box.rect.minY) < 0.001 {
                rows[rows.count - 1].rect = last.rect.union(rect)
            } else {
                rows.append((box.page, box.rect.minY, rect))
            }
        }
        return rows.map { ($0.page, $0.rect) }
    }

    // MARK: Рядок і автоскрол

    /// Рядок такту `bar`: об'єднання всіх `BarBox` тієї самої системи (той самий аркуш і та сама верхня струна).
    public static func lineRect(bar: Int, map: LayoutMap, piece: Int = 0) -> (page: Int, rect: CGRect)? {
        guard let box = map.boxes(bar: bar, piece: piece).first else { return nil }
        let row = map.bars.values.joined().filter {
            $0.page == box.page && abs($0.rect.minY - box.rect.minY) < 0.001
        }
        return (box.page, row.reduce(box.rect) { $0.union($1.rect) })
    }

    /// Рядок, у якому стоїть доля `beat`.
    public static func lineRect(beat: Double, timeline: Timeline, map: LayoutMap, piece: Int = 0) -> (page: Int, rect: CGRect)? {
        guard let bar = timeline.bars.last(where: { $0.startBeat <= beat }), beat < bar.endBeat else { return nil }
        return lineRect(bar: bar.bar, map: map, piece: piece)
    }

    /// Чи треба прокрутити аркуш: рядок не повністю лежить у видимій області.
    /// Порожня видима область (view ще не розкладено) прокрутки не вимагає.
    public static func needsScroll(line: CGRect, visible: CGRect) -> Bool {
        guard !visible.isEmpty, !line.isEmpty else { return false }
        return !visible.insetBy(dx: -0.5, dy: -0.5).contains(line)
    }

    /// Чи видно рядок на всю висоту. Ширина не важить: збільшений аркуш А4 ширший за екран.
    public static func showsRow(_ line: CGRect, visible: CGRect) -> Bool {
        guard !visible.isEmpty, !line.isEmpty else { return true }
        return line.minY >= visible.minY - 0.5 && line.maxY <= visible.maxY + 0.5
    }

    // MARK: Такти

    /// Доля першої події такту `bar` (лінійний індекс) у розгорнутому порядку: перше входження,
    /// якщо такт звучить кілька разів через репризу. `nil`, якщо такт не звучить.
    public static func seekBeat(forBar bar: Int, timeline: Timeline) -> Double? {
        timeline.bars.first { $0.bar == bar }?.startBeat
    }

    /// Доля ноти чи паузи такту `bar`, найближчої до `x` (тап по аркушу). Такт під репризою звучить кілька разів:
    /// береться той прохід, у якому стоїть доля `near`, або найближчий до нього. Без `x` і в порожньому такті — початок такту.
    public static func seekBeat(x: CGFloat?, bar: Int, near: Double, timeline: Timeline, map: LayoutMap?, piece: Int = 0) -> Double? {
        // Новий прохід починається там, де порядок гри повертається назад.
        let turns = zip(timeline.bars, timeline.bars.dropFirst()).filter { $1.bar <= $0.bar }.map { $1.startBeat }
        func pass(_ beat: Double) -> Int { turns.filter { $0 <= beat }.count }
        let current = pass(near)
        func closest(_ beats: [Double]) -> Double? {
            beats.min { (abs(pass($0) - current), abs($0 - near)) < (abs(pass($1) - current), abs($1 - near)) }
        }
        let events = timeline.events.filter { $0.bar == bar }
        if let x, let map {
            let boxes = events.compactMap { event in map.events[key(event, piece: piece)].map { (event: event.event, distance: abs($0.x - x)) } }
            if let hit = boxes.min(by: { $0.distance < $1.distance }) {
                return closest(events.filter { $0.event == hit.event }.map(\.startBeat))
            }
        }
        return closest(timeline.bars.filter { $0.bar == bar }.map(\.startBeat))
    }

    /// Прямокутники підсвічування виділення: кожен `BarBox` діапазону цілком, у порядку тактів.
    public static func selectionRects(_ range: ClosedRange<Int>, map: LayoutMap, piece: Int = 0) -> [(page: Int, rect: CGRect)] {
        range.flatMap { map.boxes(bar: $0, piece: piece) }.map { ($0.page, $0.rect) }
    }

    /// Та сама позиція в іншому розгорнутому порядку: такт під `beat` у `source` → перше входження цього такту
    /// в `target` плюс зсув усередині такту. Якщо такту в `target` немає, — початок `target`.
    public static func mapBeat(_ beat: Double, from source: Timeline, to target: Timeline) -> Double {
        guard let bar = source.bars.last(where: { $0.startBeat <= beat }),
              let start = seekBeat(forBar: bar.bar, timeline: target) else { return 0 }
        return start + min(max(0, beat - bar.startBeat), bar.beats)
    }

    /// Доля всередині кола довжиною `total` для долі `beat`, що росте без кінця під час гри циклу.
    public static func loopBeat(_ beat: Double, total: Double) -> Double {
        guard total > 0, beat > 0 else { return 0 }
        return beat.truncatingRemainder(dividingBy: total)
    }

    // MARK: Координати PDFPage

    /// А4 (початок угорі) → система `PDFPage` (початок унизу): `y' = pageHeight − y − h`. Перетворення симетричне.
    public static func pdfRect(_ rect: CGRect, pageHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: pageHeight - rect.minY - rect.height, width: rect.width, height: rect.height)
    }

    /// Точка в системі `PDFPage` → А4: `y' = pageHeight − y`.
    public static func a4Point(_ point: CGPoint, pageHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: pageHeight - point.y)
    }

    // MARK: Private

    private static func key(_ event: TimedEvent, piece: Int) -> EventKey {
        EventKey(piece: piece, system: event.system, measure: event.measure, event: event.event)
    }

    private static func line(x: CGFloat, top: CGFloat, bottom: CGFloat) -> CGRect {
        CGRect(x: x - lineWidth / 2, y: top - overhang, width: lineWidth, height: bottom - top + overhang * 2)
    }

    /// Індекс події, що звучить на `beat` (остання з `startBeat <= beat`, якщо доля ще не вийшла за її кінець).
    private static func eventIndex(atBeat beat: Double, in timeline: Timeline) -> Int? {
        var low = 0, high = timeline.events.count
        while low < high {
            let mid = (low + high) / 2
            if timeline.events[mid].startBeat <= beat { low = mid + 1 } else { high = mid }
        }
        guard low > 0, beat < timeline.events[low - 1].endBeat else { return nil }
        return low - 1
    }

    /// Куди рухається курсор до кінця події `index`: цифра наступної події, якщо вона одразу за цією на тому
    /// самому рядку правіше; інакше права межа такту події (кінець рядка, стрибок репризи, пауза далі).
    private static func nextX(after index: Int, box: EventBox, timeline: Timeline, map: LayoutMap, piece: Int) -> CGFloat {
        let event = timeline.events[index]
        if index + 1 < timeline.events.count {
            let next = timeline.events[index + 1]
            if abs(next.startBeat - event.endBeat) < 1e-9, let nextBox = map.events[key(next, piece: piece)],
               nextBox.page == box.page, nextBox.staffTop == box.staffTop, nextBox.x > box.x {
                return nextBox.x
            }
        }
        let barEnd = map.boxes(bar: event.bar, piece: piece).first { $0.page == box.page }?.rect.maxX ?? box.x
        return max(barEnd, box.x)
    }
}

extension PlaybackSchedule {
    /// Розклад одного кола циклу для `PlaybackRenderer(loop: true)`: `timeline` — зазвичай `Timeline.loop`.
    ///
    /// Рендерер повторює тіло з кадру 0 кожного кола, тож щоб продовжити цикл з долі `startBeat` (пауза → гра,
    /// тап по такту), коло повертається: події від `startBeat` ідуть першими, події до неї — у кінці кола.
    /// Довжина кола завжди повна (`offset(timeline.totalBeats)`), стик без зазору. Відлік — лише перед першим колом.
    public static func loop(timeline: Timeline, tempo: Int, speed: Double = 1, sampleRate: Double = 48_000,
                            countIn: Bool = false, startBeat: Double = 0) -> PlaybackSchedule {
        let whole = make(timeline: timeline, tempo: tempo, speed: speed, sampleRate: sampleRate, countIn: countIn)
        let lap = whole.lengthFrames
        guard lap > 0 else { return whole }
        let start = min(max(0, startBeat), timeline.totalBeats)
        let shift = Int((start * whole.framesPerBeat).rounded()) % lap
        let body = whole.countInFrames
        func rotated(_ frame: Int) -> Int {
            let f = frame - body - shift
            return body + (f < 0 ? f + lap : f)
        }
        let notes = whole.notes.map { note -> ScheduledNote in
            var moved = note
            moved.frame = rotated(note.frame)
            moved.endFrame = moved.frame + (note.endFrame - note.frame)
            return moved
        }.sorted { ($0.frame, $0.event) < ($1.frame, $1.event) }
        let clicks = whole.clicks.map { ScheduledClick(frame: rotated($0.frame), accent: $0.accent) }
            .sorted { $0.frame < $1.frame }
        return PlaybackSchedule(notes: notes, clicks: clicks, countInClicks: whole.countInClicks,
                                countInFrames: whole.countInFrames, lengthFrames: lap,
                                sampleRate: whole.sampleRate, framesPerBeat: whole.framesPerBeat)
    }
}
