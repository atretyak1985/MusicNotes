import Foundation

/// Розкладає розпізнану сторінку на аркуші А4.
public struct ScoreLayout {
    public static let pageSize = CGSize(width: 595.28, height: 841.89)
    static let margin: CGFloat = 38
    static let gap: CGFloat = 12          // відстань між струнами
    static let staff: CGFloat = 60        // висота шести ліній
    static let digit: CGFloat = 12
    static let minScale: CGFloat = 0.7

    public static func pages(for sheet: Sheet) -> [[Mark]] {
        layout(for: sheet).pages
    }

    /// Аркуші разом з картою: де на них стоїть кожна подія й кожен такт.
    public static func layout(for sheet: Sheet) -> (pages: [[Mark]], map: LayoutMap) {
        let avail = CGSize(width: pageSize.width - margin * 2, height: pageSize.height - margin * 2)
        // Спершу пробуємо вмістити все на одну сторінку, зменшуючи масштаб; якщо не виходить, додаємо сторінку.
        var scale: CGFloat = 1
        var blocks = makeBlocks(sheet, width: avail.width)
        while scale > minScale, height(blocks) * scale > avail.height {
            scale = max(minScale, scale - 0.05)
            blocks = makeBlocks(sheet, width: avail.width / scale)
        }

        var pages: [[Block]] = [[]]
        var used: CGFloat = 0
        for (i, block) in blocks.enumerated() {
            // Заголовок не лишаємо внизу сторінки без першого рядка.
            let need = block.height + (block.keepWithNext && i + 1 < blocks.count ? blocks[i + 1].height : 0)
            if !pages[pages.count - 1].isEmpty, (used + need) * scale > avail.height {
                pages.append([])
                used = 0
            }
            pages[pages.count - 1].append(block)
            used += block.height
        }

        var map = LayoutMap()
        let laid = pages.enumerated().map { number, page in
            // Вільне місце трохи розсуває рядки.
            let free = avail.height / scale - height(page)
            let extra = min(16, max(0, free / CGFloat(max(1, page.count))))
            var y: CGFloat = 0
            var out: [Mark] = []
            for block in page {
                let dy = margin + y * scale
                out += block.marks.map { $0.moved(margin, dy, scale: scale) }
                block.record(into: &map, page: number, dx: margin, dy: dy, scale: scale)
                y += block.height + (block.keepWithNext ? 0 : extra)
            }
            return out
        }
        return (laid, map)
    }

    struct Block {
        var marks: [Mark]
        var height: CGFloat
        var keepWithNext = false
        /// Для рядка нот: x кожної події та межі тактів у координатах блока.
        var events: [(key: EventKey, x: CGFloat)] = []
        var bars: [(piece: Int, bar: Int, minX: CGFloat, maxX: CGFloat)] = []
        /// y верхньої струни в координатах блока.
        var staffTop: CGFloat = 0

        /// Переносить події й такти тим самим зсувом і масштабом, що й `marks`.
        func record(into map: inout LayoutMap, page: Int, dx: CGFloat, dy: CGFloat, scale s: CGFloat) {
            let top = staffTop * s + dy
            let bottom = (staffTop + ScoreLayout.staff) * s + dy
            for (key, x) in events {
                map.events[key] = EventBox(page: page, x: x * s + dx, staffTop: top, staffBottom: bottom)
            }
            for bar in bars {
                let rect = CGRect(x: bar.minX * s + dx, y: top, width: (bar.maxX - bar.minX) * s, height: bottom - top)
                map.bars[bar.bar, default: []].append(BarBox(piece: bar.piece, page: page, rect: rect))
            }
        }
    }

    private static func height(_ blocks: [Block]) -> CGFloat { blocks.reduce(0) { $0 + $1.height } }

    private static func makeBlocks(_ sheet: Sheet, width: CGFloat) -> [Block] {
        var blocks: [Block] = []
        for (p, piece) in sheet.pieces.enumerated() {
            if !piece.title.isEmpty {
                let top: CGFloat = p == 0 ? 0 : 14
                let size = fitted(piece.title, size: sheet.pieces.count == 1 ? 22 : 17, bold: true, width: width)
                blocks.append(Block(
                    marks: [.text(piece.title, CGPoint(x: width / 2, y: top + size), size: size, bold: true, anchor: .middle)],
                    height: top + size + 12, keepWithNext: true))
            }
            // Індекси в `piece.systems` до відкидання порожніх: на них посилаються `EventKey` і лінійні номери тактів.
            let firstBars = BarNumbering.firstBars(of: piece)
            let indexed = piece.systems.enumerated().filter { !$0.element.measures.isEmpty }
            let systems = indexed.map(\.element)
            let weights = systems.map { $0.measures.reduce(0) { $0 + weight($1) } }
            let widest = weights.max() ?? 1
            for (i, system) in systems.enumerated() {
                // Короткий рядок не розтягуємо на всю ширину.
                let share = weights[i] / widest
                let w = share < 0.6 ? max(width * share, min(width, 130)) : width
                let carry = i > 0 && lastEvent(systems[i - 1])?.arc == true
                let source = indexed[i].offset
                let origin = SystemLayout.Origin(piece: p, system: source, firstBar: firstBars[source])
                blocks.append(SystemLayout(system: system, width: w, first: i == 0, piece: piece, arcIn: carry, origin: origin).block())
            }
            if !piece.footnote.isEmpty {
                let size = fitted(piece.footnote, size: 10, bold: false, width: width)
                blocks.append(Block(marks: [.text(piece.footnote, CGPoint(x: 0, y: 10), size: size, bold: false, anchor: .start)],
                                    height: 18))
            }
        }
        return blocks
    }

    private static func lastEvent(_ system: System) -> Event? { system.measures.last?.events.last }

    static func textWidth(_ text: String, size: CGFloat, bold: Bool) -> CGFloat {
        CGFloat(text.count) * size * (bold ? 0.62 : 0.56)
    }

    static func fitted(_ text: String, size: CGFloat, bold: Bool, width: CGFloat) -> CGFloat {
        min(size, size * width / max(1, textWidth(text, size: size, bold: bold)))
    }

    static func weight(_ event: Event) -> CGFloat {
        let base: CGFloat
        switch event.duration {
        case .whole: base = 2.6
        case .half: base = 2
        case .quarter: base = 1.4
        case .eighth: base = 1
        case .sixteenth: base = 0.8
        }
        // Довга назва акорду потребує місця навіть над короткою нотою.
        return max(base * (event.dotted ? 1.2 : 1), CGFloat(event.chord.count) * 0.36)
    }

    static func weight(_ measure: Measure) -> CGFloat {
        max(1.6, measure.events.reduce(0) { $0 + weight($1) }) + 0.5
    }
}

/// Один рядок. Координата y = 0 — верхня струна; потім усе зсувається вниз на висоту, яку займає верх.
private struct SystemLayout {
    let system: System
    let width: CGFloat
    let first: Bool
    let piece: Piece
    let arcIn: Bool
    let origin: Origin

    /// Звідки рядок у п'єсі: для ключів подій і лінійних номерів тактів.
    struct Origin {
        var piece: Int
        /// Індекс у `piece.systems` до відкидання порожніх систем.
        var system: Int
        /// Лінійний індекс першого такту рядка.
        var firstBar: Int
    }

    private let gap = ScoreLayout.gap
    private let staff = ScoreLayout.staff
    private let digit = ScoreLayout.digit

    private struct Placed {
        var event: Event
        var x: CGFloat
        var measure: Int
        /// Індекс події в такті.
        var slot: Int
        var topY: CGFloat { CGFloat((event.notes.map(\.string).min() ?? 3) - 1) * ScoreLayout.gap }
        var bottomY: CGFloat { CGFloat((event.notes.map(\.string).max() ?? 4) - 1) * ScoreLayout.gap }
        var circled: Bool { !event.isRest && (event.duration == .half || event.duration == .whole) }
        var hasStem: Bool { !event.isRest && event.duration != .whole }
    }

    func block() -> ScoreLayout.Block {
        var back: [Mark] = [], front: [Mark] = []
        var top: CGFloat = 0           // найвища зайнята точка (від'ємна)
        var bottom: CGFloat = staff

        for i in 0..<6 {
            let y = CGFloat(i) * gap
            back.append(.line(CGPoint(x: 0, y: y), CGPoint(x: width, y: y), width: 0.6))
        }
        for (i, letter) in ["T", "A", "B"].enumerated() {
            front.append(.text(letter, CGPoint(x: 13, y: 20 + CGFloat(i) * 14), size: 14, bold: true, anchor: .middle))
        }
        var lead: CGFloat = 26
        let time = piece.time.split(separator: "/").map(String.init)
        if first, time.count == 2 {
            front.append(.text(time[0], CGPoint(x: 34, y: 28), size: 18, bold: true, anchor: .middle))
            front.append(.text(time[1], CGPoint(x: 34, y: 45), size: 18, bold: true, anchor: .middle))
            lead = 46
        }

        // Розміщення по горизонталі.
        let total = system.measures.reduce(0) { $0 + ScoreLayout.weight($1) }
        let unit = (width - lead) / max(total, 1)
        var placed: [Placed] = []
        var bounds: [(CGFloat, CGFloat)] = []
        var x = lead
        bars(&back, at: 0, start: false, end: false, final: false)
        for (m, measure) in system.measures.enumerated() {
            let end = x + ScoreLayout.weight(measure) * unit
            bounds.append((x, end))
            let left = x + (measure.repeatStart ? 16 : 6)
            let right = end - (measure.repeatEnd ? 10 : 2)
            let sum = max(measure.events.reduce(0) { $0 + ScoreLayout.weight($1) }, 0.1)
            let step = (right - left) / sum
            var ex = left
            for (e, event) in measure.events.enumerated() {
                placed.append(Placed(event: event, x: ex + min(ScoreLayout.weight(event) * step / 2, 14), measure: m, slot: e))
                ex += ScoreLayout.weight(event) * step
            }
            if measure.repeatStart { bars(&back, at: m == 0 ? lead : x, start: true, end: false, final: false) }
            let nextStarts = m + 1 < system.measures.count && system.measures[m + 1].repeatStart
            if !(nextStarts && !measure.repeatEnd && !measure.finalBar) {
                bars(&back, at: end, start: false, end: measure.repeatEnd, final: measure.finalBar)
            }
            x = end
        }

        // Штилі, ребра, прапорці.
        var stemTop = [CGFloat?](repeating: nil, count: placed.count)
        for group in beamGroups(placed) {
            let y = min((group.map { placed[$0].topY }.min() ?? 0) - 28, 14)
            for i in group { stemTop[i] = y }
            if group.count > 1, let a = group.first, let b = group.last {
                back.append(.fill(CGRect(x: placed[a].x - 0.5, y: y, width: placed[b].x - placed[a].x + 1, height: 3.6), white: false))
                for (k, i) in group.enumerated() where placed[i].event.duration == .sixteenth {
                    let next = k + 1 < group.count ? group[k + 1] : nil
                    let previous = k > 0 ? group[k - 1] : nil
                    if let next, placed[next].event.duration == .sixteenth {
                        back.append(.fill(CGRect(x: placed[i].x, y: y + 6, width: placed[next].x - placed[i].x, height: 3.6), white: false))
                    } else if previous.map({ placed[$0].event.duration != .sixteenth }) ?? true {
                        back.append(.fill(CGRect(x: previous == nil ? placed[i].x : placed[i].x - 7, y: y + 6, width: 7, height: 3.6), white: false))
                    }
                }
            } else if let i = group.first {
                let flags = placed[i].event.duration == .sixteenth ? 2 : 1
                for f in 0..<flags { back.append(flag(CGPoint(x: placed[i].x, y: y + CGFloat(f) * 6))) }
            }
        }
        for (i, item) in placed.enumerated() where item.hasStem {
            let y = stemTop[i] ?? (item.topY - 30)
            stemTop[i] = y
            back.append(.line(CGPoint(x: item.x, y: y), CGPoint(x: item.x, y: item.topY), width: 1))
            top = min(top, y)
        }

        // Цифри, паузи, крапки.
        for item in placed {
            if item.event.isRest {
                front += rest(item.event.duration, at: CGPoint(x: item.x, y: staff / 2))
                if item.event.dotted { front.append(.ellipse(CGRect(x: item.x + 8, y: staff / 2 - 5, width: 2.6, height: 2.6))) }
                continue
            }
            let widest = item.event.notes.map { ScoreLayout.textWidth($0.fret, size: digit, bold: true) }.max() ?? 8
            if item.circled {
                let half = max(widest / 2 + 3, 7.5)
                let box = CGRect(x: item.x - half, y: item.topY - 7.5, width: half * 2, height: item.bottomY - item.topY + 15)
                if item.event.notes.count == 1 { front.append(.fill(box.insetBy(dx: 2, dy: 2), white: true)) }
                front.append(.frame(box, radius: 7.5, width: 0.9))
                top = min(top, box.minY)
                bottom = max(bottom, box.maxY)
            }
            for note in item.event.notes {
                let y = CGFloat(note.string - 1) * gap
                let w = ScoreLayout.textWidth(note.fret, size: digit, bold: true)
                front.append(.fill(CGRect(x: item.x - w / 2 - 0.5, y: y - 5, width: w + 1, height: 10), white: true))
                front.append(.text(note.fret, CGPoint(x: item.x, y: y + 4.3), size: digit, bold: true, anchor: .middle))
                top = min(top, y - 6)
                bottom = max(bottom, y + 6)
            }
            if item.event.dotted {
                let dx = max(widest / 2 + 3, 7.5) + 2.5
                front.append(.ellipse(CGRect(x: item.x + dx, y: item.topY - 6, width: 2.8, height: 2.8)))
            }
        }

        // Дуги під нотами, продовження через кінець рядка.
        if arcIn, let to = placed.first, !to.event.isRest {
            bottom = max(bottom, arc(&front, from: lead - 4, to: to.x, y: to.bottomY, label: ""))
        }
        for (i, item) in placed.enumerated() where item.event.arc && !item.event.isRest {
            let target = i + 1 < placed.count ? placed[i + 1] : nil
            let y = max(item.bottomY, target.map { $0.event.isRest ? 0 : $0.bottomY } ?? 0)
            bottom = max(bottom, arc(&front, from: item.x, to: target?.x ?? width - 2, y: y, label: item.event.arcLabel))
        }

        // Рядки під нотоносцем.
        func under(_ make: (Placed) -> [Mark]) {
            let marks = placed.flatMap(make)
            guard !marks.isEmpty else { return }
            front += marks.map { $0.moved(0, bottom + 12, scale: 1) }
            bottom += 14
        }
        under { p in
            switch p.event.pick {
            case .none: return []
            case .down:
                return [.path([.move(CGPoint(x: p.x - 4, y: 0)), .line(CGPoint(x: p.x - 4, y: -7)),
                               .line(CGPoint(x: p.x + 4, y: -7)), .line(CGPoint(x: p.x + 4, y: 0))], width: 1.3)]
            case .up:
                return [.path([.move(CGPoint(x: p.x - 3.5, y: -8)), .line(CGPoint(x: p.x, y: 0)),
                               .line(CGPoint(x: p.x + 3.5, y: -8))], width: 1.1)]
            }
        }
        under { p in p.event.finger.isEmpty ? [] : [.text(p.event.finger, CGPoint(x: p.x, y: 0), size: 9.5, bold: false, anchor: .middle)] }
        under { p in p.event.mark.isEmpty ? [] : [.text(p.event.mark, CGPoint(x: p.x, y: 0), size: 10, bold: false, anchor: .middle)] }

        // Акорди, вольти, темп.
        let chords = placed.filter { !$0.event.chord.isEmpty }
        if !chords.isEmpty {
            for p in chords {
                front.append(.text(p.event.chord, CGPoint(x: p.x - 4, y: top - 6), size: 14, bold: true, anchor: .start))
            }
            top -= 20
        }
        if system.measures.contains(where: { !$0.volta.isEmpty }) {
            for (m, measure) in system.measures.enumerated() where !measure.volta.isEmpty {
                let (a, b) = bounds[m]
                let y = top - 16
                front.append(.path([.move(CGPoint(x: a + 2, y: y + 12)), .line(CGPoint(x: a + 2, y: y)), .line(CGPoint(x: b - 2, y: y))]
                                   + (measure.repeatEnd ? [.line(CGPoint(x: b - 2, y: y + 12))] : []), width: 0.9))
                front.append(.text(measure.volta, CGPoint(x: a + 7, y: y + 12), size: 10.5, bold: true, anchor: .start))
            }
            top -= 18
        }
        if first, piece.tempo > 0 {
            let y = top - 6
            front.append(.path(noteHead(CGPoint(x: 30, y: y - 2)), width: nil))
            front.append(.line(CGPoint(x: 33.2, y: y - 3), CGPoint(x: 33.2, y: y - 17), width: 1))
            front.append(.text("= \(piece.tempo)", CGPoint(x: 39, y: y), size: 11.5, bold: false, anchor: .start))
            top -= 24
        }

        let up = -top + 4
        // Зсув на `up` змінює лише y, тож x подій і тактів лишаються як є, а верхня струна опиняється на `up`.
        return ScoreLayout.Block(
            marks: (back + front).map { $0.moved(0, up, scale: 1) }, height: up + bottom + 12,
            events: placed.map { (EventKey(piece: origin.piece, system: origin.system, measure: $0.measure, event: $0.slot), $0.x) },
            bars: bounds.enumerated().map { (origin.piece, origin.firstBar + $0.offset, $0.element.0, $0.element.1) },
            staffTop: up)
    }

    private func bars(_ out: inout [Mark], at x: CGFloat, start: Bool, end: Bool, final: Bool) {
        func thin(_ x: CGFloat) { out.append(.line(CGPoint(x: x, y: -0.3), CGPoint(x: x, y: staff + 0.3), width: 0.9)) }
        func thick(_ x: CGFloat) { out.append(.fill(CGRect(x: x, y: -0.3, width: 3, height: staff + 0.6), white: false)) }
        func dots(_ x: CGFloat) {
            for y in [1.5, 3.5] { out.append(.ellipse(CGRect(x: x - 1.6, y: CGFloat(y) * gap - 1.6, width: 3.2, height: 3.2))) }
        }
        if start { thick(x); thin(x + 5.5); dots(x + 9.5) }
        if end { thick(x - 3); thin(x - 5.5); dots(x - 9.5) }
        if final && !end { thick(x - 3); thin(x - 5.5) }
        if !start && !end && !final { thin(x) }
    }

    /// Групи нот із прапорцями: з'єднані ребром або поодинокі.
    private func beamGroups(_ placed: [Placed]) -> [[Int]] {
        var groups: [[Int]] = []
        var open: [Int] = []
        func flush() { if !open.isEmpty { groups.append(open); open = [] } }
        for (i, item) in placed.enumerated() {
            let beamable = !item.event.isRest && (item.event.duration == .eighth || item.event.duration == .sixteenth)
            if let last = open.last, placed[last].measure != item.measure || !beamable { flush() }
            guard beamable else { continue }
            switch item.event.beam {
            case .none: flush(); groups.append([i])
            case .start: flush(); open = [i]
            case .middle: open.append(i)
            case .end: open.append(i); flush()
            }
        }
        flush()
        return groups
    }

    private func arc(_ out: inout [Mark], from a: CGFloat, to b: CGFloat, y: CGFloat, label: String) -> CGFloat {
        let y0 = y + 8
        let depth = min(9, 3 + (b - a) / 12)
        out.append(.path([.move(CGPoint(x: a, y: y0)),
                          .curve(CGPoint(x: a + (b - a) * 0.25, y: y0 + depth), CGPoint(x: a + (b - a) * 0.75, y: y0 + depth), CGPoint(x: b, y: y0))],
                         width: 0.9))
        guard !label.isEmpty else { return y0 + depth }
        let base = y0 + depth + 8
        let w = ScoreLayout.textWidth(label, size: 9.5, bold: true)
        out.append(.fill(CGRect(x: (a + b) / 2 - w / 2, y: base - 7.5, width: w, height: 8.5), white: true))
        out.append(.text(label, CGPoint(x: (a + b) / 2, y: base), size: 9.5, bold: true, anchor: .middle))
        return base + 2
    }

    private func flag(_ p: CGPoint) -> Mark {
        .path([.move(p),
               .curve(CGPoint(x: p.x + 1, y: p.y + 6), CGPoint(x: p.x + 9, y: p.y + 8), CGPoint(x: p.x + 5, y: p.y + 17)),
               .curve(CGPoint(x: p.x + 7, y: p.y + 10), CGPoint(x: p.x + 2, y: p.y + 8), CGPoint(x: p.x, y: p.y + 6)),
               .close], width: nil)
    }

    private func noteHead(_ c: CGPoint) -> [PathStep] {
        [.move(CGPoint(x: c.x - 3.6, y: c.y + 1.2)),
         .curve(CGPoint(x: c.x - 3.4, y: c.y - 2.6), CGPoint(x: c.x + 3.2, y: c.y - 4), CGPoint(x: c.x + 3.6, y: c.y - 1.2)),
         .curve(CGPoint(x: c.x + 3.4, y: c.y + 2.6), CGPoint(x: c.x - 3.2, y: c.y + 4), CGPoint(x: c.x - 3.6, y: c.y + 1.2)),
         .close]
    }

    private func rest(_ value: NoteValue, at c: CGPoint) -> [Mark] {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: c.x + x, y: c.y + y) }
        switch value {
        case .whole: // висить під другою лінією
            return [.fill(CGRect(x: c.x - 5, y: c.y - gap / 2, width: 10, height: 5), white: false)]
        case .half:  // лежить на лінії
            return [.fill(CGRect(x: c.x - 5, y: c.y + gap / 2 - 5, width: 10, height: 5), white: false)]
        case .quarter:
            return [.fill(CGRect(x: c.x - 5, y: c.y - 12, width: 10, height: 24), white: true),
                    .path([.move(p(-2.5, -11)), .line(p(3, -4)),
                           .curve(p(-0.5, -1), p(-0.5, 1), p(3.5, 5)),
                           .curve(p(-1.5, 3), p(-3.5, 6), p(0.5, 11)),
                           .curve(p(-6, 7), p(-4, 1.5), p(0.5, 3)),
                           .line(p(-3.2, -2)),
                           .curve(p(0, -5), p(0, -7), p(-2.5, -11)), .close], width: nil)]
        case .eighth, .sixteenth:
            var marks: [Mark] = [.fill(CGRect(x: c.x - 4.5, y: c.y - 8, width: 9, height: 17), white: true),
                                 .line(p(4, -6), p(0, 8), width: 1.1)]
            for k in 0..<(value == .eighth ? 1 : 2) {
                let dy = CGFloat(k) * 5, dx = -CGFloat(k) * 1.4
                marks.append(.ellipse(CGRect(x: c.x - 4.5 + dx, y: c.y - 7.5 + dy, width: 3.8, height: 3.8)))
                marks.append(.path([.move(p(-3 + dx, -4 + dy)), .curve(p(-1 + dx, -3 + dy), p(2 + dx, -3.5 + dy), p(4 + dx, -6 + dy))], width: 1.1))
            }
            return marks
        }
    }
}
