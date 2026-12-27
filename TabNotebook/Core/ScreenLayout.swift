import CoreGraphics
import Foundation

/// Чим малювати примітив у вигляді «Екран»; колір і шрифт вибирає тема.
public enum MarkRole: Equatable, Sendable {
    /// Цифри, дуги, розмір.
    case ink
    /// Штилі, ребра, паузи, крапки.
    case stem
    /// Струни й тактові риски.
    case string
    case number, chord
    /// Темп, пальці, штрихи, вольти, виноска.
    case note
}

public struct StyledMark: Equatable, Sendable {
    public var mark: Mark
    public var role: MarkRole
}

/// Розкладка п'єси на ширину екрана, без полів А4.
///
/// Рядки рукопису тут не зберігаються: такти йдуть підряд, у кожному рядку порівну, і всі однакової ширини,
/// зокрема в неповному останньому рядку. Ноти в такті стоять пропорційно часу. Ритм намальовано під нотоносцем.
/// Друк і експорт беруть `ScoreLayout`.
public struct ScreenLayout: Equatable, Sendable {
    public struct Row: Equatable, Sendable {
        /// Місце рядка на аркуші; `marks` — у координатах рядка.
        public var frame: CGRect
        public var marks: [StyledMark]
    }

    public private(set) var size: CGSize
    public private(set) var rows: [Row] = []
    /// Той самий вид карти, що й для А4: на ній працюють курсор, тап і цикл. Аркуш один, `page` завжди 0.
    public private(set) var map = LayoutMap()
    public private(set) var barsPerRow = 1
    public private(set) var barWidth: CGFloat = 0
    /// Кегль цифр.
    public private(set) var digit: CGFloat = 0

    /// Ширина, від якої в рядку чотири такти, а не два.
    public static let wide: CGFloat = 640
    /// Місце ліворуч під розмір і ручку циклу та праворуч під другу ручку.
    static let left: CGFloat = 36, right: CGFloat = 24, edge: CGFloat = 12
    /// Проміжок між рядками: у ньому стоїть підпис циклу.
    static let spacing: CGFloat = 32

    public static func preferredBars(width: CGFloat) -> Int { width >= wide ? 4 : 2 }

    private struct Bar {
        var system: Int
        var index: Int
        var measure: Measure
        /// x подій від лівої риски такту.
        var xs: [CGFloat]
    }

    /// - Parameter height: якщо задано, цифри меншають, щоб на цю висоту вмістилися два рядки (напівскладений Duo).
    public init(piece: Piece, width: CGFloat, height: CGFloat? = nil, pieceIndex: Int = 0) {
        size = CGSize(width: width, height: 0)
        let measures = piece.systems.enumerated().flatMap { s, system in
            system.measures.enumerated().map { (system: s, index: $0, measure: $1) }
        }
        guard !measures.isEmpty, width > Self.left + Self.right else { return }
        let parts = piece.time.split(separator: "/").compactMap { Double($0) }
        let beats = parts.count == 2 && parts[1] > 0 ? parts[0] * 4 / parts[1] : 4

        var y: CGFloat = 0, largest: CGFloat = 20
        while true {
            // Якщо в найщільнішому такті цифри чи акорди налазять одне на одного, рядки коротшають на всій сторінці.
            var bars: [Bar] = [], chordScale: CGFloat = 1
            for per in stride(from: Self.preferredBars(width: width), through: 1, by: -1) {
                barsPerRow = per
                barWidth = (width - Self.left - Self.right) / CGFloat(per)
                digit = min(largest, max(14, barWidth * 0.086))
                let (w, d) = (barWidth, digit)
                bars = measures.map { Bar(system: $0.system, index: $0.index, measure: $0.measure,
                                          xs: Self.positions($0.measure, beats: beats, width: w, digit: d)) }
                chordScale = Self.chordScale(bars, per: per, width: w, digit: d)
                if chordScale >= 0.75, bars.allSatisfy({ Self.fits($0, width: w, digit: d) }) { break }
            }
            chordScale = max(0.75, chordScale)

            y = 0
            rows = []
            map = LayoutMap()
            for start in stride(from: 0, to: bars.count, by: barsPerRow) {
                let slice = Array(bars[start..<min(start + barsPerRow, bars.count)])
                let carry = start > 0 && bars[start - 1].measure.events.last.map { $0.arc && !$0.isRest } == true
                let row = makeRow(slice, first: start, piece: piece, pieceIndex: pieceIndex, arcIn: carry, chordScale: chordScale, y: y)
                rows.append(row)
                y += row.frame.height + Self.spacing
            }
            // Підставка: дрібнішаємо, поки два сусідні рядки не вмістяться цілими.
            guard let height, largest > 10, zip(rows, rows.dropFirst()).contains(where: { $1.frame.maxY - $0.frame.minY > height }) else { break }
            largest = min(largest, digit) - 1
        }
        if !piece.footnote.isEmpty {
            let available = width - Self.edge * 2
            let size = ScoreLayout.fitted(piece.footnote, size: 13, bold: false, width: available)
            rows.append(Row(frame: CGRect(x: 0, y: y, width: width, height: 20), marks: [
                StyledMark(mark: .text(piece.footnote, CGPoint(x: Self.edge, y: 14), size: size, bold: false, anchor: .start), role: .note),
            ]))
            y += 20 + Self.spacing
        }
        size.height = y
    }

    // MARK: По горизонталі

    static func digitWidth(_ text: String, digit: CGFloat) -> CGFloat { CGFloat(text.count) * digit * 0.52 }

    private static func halfWidth(_ event: Event, digit: CGFloat) -> CGFloat {
        event.isRest ? digit * 0.4 : (event.notes.map { digitWidth($0.fret, digit: digit) }.max() ?? 0) / 2
    }

    /// Ноти пропорційно часу. Неповний такт (затакт, такт біля репризи) займає лише свою частину.
    private static func positions(_ measure: Measure, beats: Double, width: CGFloat, digit: CGFloat) -> [CGFloat] {
        let left = digit * 0.95 + (measure.repeatStart ? digit * 0.8 : 0)
        let right = digit * 0.3 + (measure.repeatEnd ? digit * 0.6 : 0)
        let total = max(beats, measure.events.reduce(0) { $0 + $1.quarters })
        var at = 0.0
        return measure.events.map { event in
            defer { at += event.quarters }
            return left + CGFloat(at / total) * (width - left - right)
        }
    }

    private static func fits(_ bar: Bar, width: CGFloat, digit: CGFloat) -> Bool {
        let events = bar.measure.events
        for i in events.indices {
            let half = halfWidth(events[i], digit: digit)
            let limit = i + 1 < events.count ? bar.xs[i + 1] - halfWidth(events[i + 1], digit: digit) : width
            if bar.xs[i] + half + 1 > limit { return false }
        }
        return true
    }

    private static func chordWidth(_ chord: String, digit: CGFloat) -> CGFloat {
        ScoreLayout.textWidth(chord, size: digit, bold: false)
    }

    /// Наскільки треба стиснути назви акордів, щоб сусідні в рядку не злиплися (1 — не треба).
    private static func chordScale(_ bars: [Bar], per: Int, width: CGFloat, digit: CGFloat) -> CGFloat {
        var scale: CGFloat = 1
        for start in stride(from: 0, to: bars.count, by: per) {
            let row = bars[start..<min(start + per, bars.count)].enumerated().flatMap { i, bar in
                zip(bar.measure.events, bar.xs).filter { !$0.0.chord.isEmpty }.map { (chord: $0.0.chord, x: CGFloat(i) * width + $0.1) }
            }
            for (i, item) in row.enumerated() {
                let limit = i + 1 < row.count ? row[i + 1].x - 5 : CGFloat(per) * width + right
                scale = min(scale, (limit - item.x) / chordWidth(item.chord, digit: digit))
            }
        }
        return scale
    }

    // MARK: Рядок

    private struct Placed {
        var event: Event
        var key: EventKey
        var x: CGFloat
        var bar: Int
        var bottomString: Int { event.notes.map(\.string).max() ?? 0 }
    }

    private mutating func makeRow(_ bars: [Bar], first: Int, piece: Piece, pieceIndex: Int, arcIn: Bool,
                                  chordScale: CGFloat, y: CGFloat) -> Row {
        var marks: [StyledMark] = []
        func add(_ role: MarkRole, _ new: Mark...) { marks += new.map { StyledMark(mark: $0, role: role) } }
        let gap = digit * 0.9, staff = gap * 5
        let lineLeft = Self.edge, lineRight = Self.left + CGFloat(bars.count) * barWidth
        let placed = bars.enumerated().flatMap { b, bar in
            bar.measure.events.enumerated().map { e, event in
                Placed(event: event, key: EventKey(piece: pieceIndex, system: bar.system, measure: bar.index, event: e),
                       x: Self.left + CGFloat(b) * barWidth + bar.xs[e], bar: b)
            }
        }

        // Над нотоносцем, згори вниз: темп, вольти, акорди, номери тактів.
        var top: CGFloat = 0
        if first == 0, piece.tempo > 0 {
            let base = top + 18
            add(.note, .path(ScoreGlyphs.noteHead(CGPoint(x: Self.left + 4, y: base - 3)), width: nil),
                .line(CGPoint(x: Self.left + 7.2, y: base - 4), CGPoint(x: Self.left + 7.2, y: base - 18), width: 1.2),
                .text("= \(piece.tempo)", CGPoint(x: Self.left + 14, y: base), size: 15, bold: false, anchor: .start))
            top += 26
        }
        if bars.contains(where: { !$0.measure.volta.isEmpty }) {
            for (b, bar) in bars.enumerated() where !bar.measure.volta.isEmpty {
                let a = Self.left + CGFloat(b) * barWidth + 2, z = a + barWidth - 4
                add(.note, .path([.move(CGPoint(x: a, y: top + 14)), .line(CGPoint(x: a, y: top + 1)), .line(CGPoint(x: z, y: top + 1))]
                                 + (bar.measure.repeatEnd ? [.line(CGPoint(x: z, y: top + 14))] : []), width: 1),
                    .text(bar.measure.volta, CGPoint(x: a + 6, y: top + 15), size: 13, bold: true, anchor: .start))
            }
            top += 20
        }
        if placed.contains(where: { !$0.event.chord.isEmpty }) {
            let size = digit * chordScale
            for item in placed where !item.event.chord.isEmpty {
                add(.chord, .text(item.event.chord, CGPoint(x: item.x - digit * 0.27, y: top + digit * 0.8), size: size, bold: false, anchor: .start))
            }
            top += digit * 1.35
        }
        // Базова лінія номера на 0.6 кегля вище верхньої струни, акорду — на 1.95.
        let numberSize = max(11, digit * 0.78), staffTop = top + digit * 1.4
        for b in bars.indices {
            add(.number, .text("\(first + b + 1)", CGPoint(x: Self.left + CGFloat(b) * barWidth + 2, y: staffTop - digit * 0.6),
                               size: numberSize, bold: true, anchor: .start))
        }
        func stringY(_ string: Int) -> CGFloat { staffTop + CGFloat(string - 1) * gap }

        // Цифри й розриви струн під ними.
        var cuts = [[(CGFloat, CGFloat)]](repeating: [], count: 6)
        for item in placed {
            for note in item.event.notes {
                let half = Self.digitWidth(note.fret, digit: digit) / 2 + 2
                cuts[note.string - 1].append((item.x - half, item.x + half))
                add(.ink, .text(note.fret, CGPoint(x: item.x, y: stringY(note.string) + digit * 0.35), size: digit, bold: true, anchor: .middle))
            }
        }

        // Дуги під цифрами, зокрема через межу рядка.
        var lowest = staffTop + staff + digit * 0.36
        func arc(from a: CGFloat, to b: CGFloat, string: Int, label: String) {
            let y0 = stringY(string) + digit * 0.45, depth = min(digit * 0.4, 3 + (b - a) / 14)
            add(.ink, .path([.move(CGPoint(x: a, y: y0)),
                             .curve(CGPoint(x: a + (b - a) * 0.25, y: y0 + depth), CGPoint(x: a + (b - a) * 0.75, y: y0 + depth), CGPoint(x: b, y: y0))],
                            width: 1.3))
            lowest = max(lowest, y0 + depth)
            guard !label.isEmpty else { return }
            let size = max(11, digit * 0.68), base = y0 + depth * 0.75 + size * 0.9
            let half = ScoreLayout.textWidth(label, size: size, bold: true) / 2 + 1
            for i in 0..<6 where (base - size * 0.8...base + 1).contains(stringY(i + 1)) {
                cuts[i].append(((a + b) / 2 - half, (a + b) / 2 + half))
            }
            add(.ink, .text(label, CGPoint(x: (a + b) / 2, y: base), size: size, bold: true, anchor: .middle))
            lowest = max(lowest, base + 1)
        }
        if arcIn, let to = placed.first, !to.event.isRest { arc(from: Self.left + 1, to: to.x, string: to.bottomString, label: "") }
        for (i, item) in placed.enumerated() where item.event.arc && !item.event.isRest {
            let next = i + 1 < placed.count ? placed[i + 1] : nil
            arc(from: item.x, to: next?.x ?? lineRight - 2, string: max(item.bottomString, next?.bottomString ?? 0), label: item.event.arcLabel)
        }

        // Струни й риски.
        for i in 0..<6 {
            var x = lineLeft
            for cut in cuts[i].sorted(by: { $0.0 < $1.0 }) {
                if cut.0 > x { add(.string, .line(CGPoint(x: x, y: stringY(i + 1)), CGPoint(x: cut.0, y: stringY(i + 1)), width: 1)) }
                x = max(x, cut.1)
            }
            if lineRight > x { add(.string, .line(CGPoint(x: x, y: stringY(i + 1)), CGPoint(x: lineRight, y: stringY(i + 1)), width: 1)) }
        }
        func thin(_ x: CGFloat) { add(.string, .line(CGPoint(x: x, y: staffTop - 0.5), CGPoint(x: x, y: staffTop + staff + 0.5), width: 1.2)) }
        func thick(_ x: CGFloat) { add(.stem, .fill(CGRect(x: x, y: staffTop - 0.5, width: 3.5, height: staff + 1), white: false)) }
        func dots(_ x: CGFloat) {
            for k in [1.5, 3.5] as [CGFloat] { add(.stem, .ellipse(CGRect(x: x - 2, y: staffTop + k * gap - 2, width: 4, height: 4))) }
        }
        thin(lineLeft)
        for (b, bar) in bars.enumerated() {
            let a = Self.left + CGFloat(b) * barWidth, z = a + barWidth
            if bar.measure.repeatStart { thick(a); thin(a + 6); dots(a + 11) }
            if bar.measure.repeatEnd { thick(z - 3.5); thin(z - 6); dots(z - 11) }
            else if bar.measure.finalBar { thick(z - 3.5); thin(z - 6) }
            else if !(b + 1 < bars.count && bars[b + 1].measure.repeatStart) { thin(z) }
        }
        if first == 0 {
            let time = piece.time.split(separator: "/").map(String.init)
            if time.count == 2 {
                let size = gap * 2.1, x = (Self.edge + Self.left) / 2
                add(.ink, .text(time[0], CGPoint(x: x, y: staffTop + gap * 2.25), size: size, bold: true, anchor: .middle),
                    .text(time[1], CGPoint(x: x, y: staffTop + gap * 4.25), size: size, bold: true, anchor: .middle))
            }
        }

        // Смуга тривалостей.
        let bandTop = max(staffTop + staff + digit, lowest + digit * 0.3), bandHeight = digit * 1.5, bandBottom = bandTop + bandHeight
        marks += Self.rhythm(placed, time: piece.time, top: bandTop, height: bandHeight, digit: digit)

        // Позначки під смугою.
        var bottom = bandBottom
        func under(_ make: (Placed) -> [Mark]) {
            let new = placed.flatMap(make)
            guard !new.isEmpty else { return }
            marks += new.map { StyledMark(mark: $0.moved(0, bottom + 15, scale: 1), role: .note) }
            bottom += 18
        }
        under { p in
            switch p.event.pick {
            case .none: return []
            case .down:
                return [.path([.move(CGPoint(x: p.x - 4.5, y: 0)), .line(CGPoint(x: p.x - 4.5, y: -8)),
                               .line(CGPoint(x: p.x + 4.5, y: -8)), .line(CGPoint(x: p.x + 4.5, y: 0))], width: 1.5)]
            case .up:
                return [.path([.move(CGPoint(x: p.x - 4, y: -9)), .line(CGPoint(x: p.x, y: 0)), .line(CGPoint(x: p.x + 4, y: -9))], width: 1.4)]
            }
        }
        under { $0.event.finger.isEmpty ? [] : [.text($0.event.finger, CGPoint(x: $0.x, y: 0), size: 13, bold: false, anchor: .middle)] }
        under { $0.event.mark.isEmpty ? [] : [.text($0.event.mark, CGPoint(x: $0.x, y: 0), size: 13, bold: false, anchor: .middle)] }

        // Карта в координатах аркуша.
        let below = bandBottom - staffTop - staff
        for item in placed {
            map.events[item.key] = EventBox(page: 0, x: item.x, staffTop: y + staffTop, staffBottom: y + staffTop + staff, below: below)
        }
        for b in bars.indices {
            let x = Self.left + CGFloat(b) * barWidth
            map.bars[first + b, default: []].append(BarBox(
                piece: pieceIndex, page: 0, rect: CGRect(x: x, y: y + staffTop, width: barWidth, height: staff), below: below,
                outer: CGRect(x: x, y: y, width: barWidth, height: bottom)))
        }
        return Row(frame: CGRect(x: 0, y: y, width: size.width, height: bottom), marks: marks)
    }

    // MARK: Ритм

    /// Штилі рівно під цифрами, ребро внизу, друге ребро над ним лише під шістнадцятими.
    /// Половинна — коротший штиль унизу, ціла — без штиля.
    private static func rhythm(_ placed: [Placed], time: String, top: CGFloat, height: CGFloat, digit: CGFloat) -> [StyledMark] {
        var out: [Mark] = []
        let bottom = top + height, beam = digit * 0.26, step = digit * 0.44
        for item in placed {
            if item.event.isRest {
                out += rest(item.event.duration, x: item.x, top: top, height: height)
            } else if item.event.duration != .whole {
                let from = item.event.duration == .half ? top + height * 0.45 : top
                out.append(.line(CGPoint(x: item.x, y: from), CGPoint(x: item.x, y: bottom), width: 1.4))
            }
            if item.event.dotted { out.append(.ellipse(CGRect(x: item.x + 5, y: bottom - height * 0.45, width: 3.6, height: 3.6))) }
        }
        for group in halfBarGroups(beamGroups(placed.map { ($0.event, $0.bar) }), placed: placed, time: time) {
            guard group.count > 1, let a = group.first, let b = group.last else {
                for i in group {
                    for f in 0..<(placed[i].event.duration == .sixteenth ? 2 : 1) {
                        out.append(flag(CGPoint(x: placed[i].x, y: bottom - CGFloat(f) * step)))
                    }
                }
                continue
            }
            out.append(.fill(CGRect(x: placed[a].x - 0.7, y: bottom - beam, width: placed[b].x - placed[a].x + 1.4, height: beam), white: false))
            for (k, i) in group.enumerated() where placed[i].event.duration == .sixteenth {
                let next = k + 1 < group.count ? group[k + 1] : nil, previous = k > 0 ? group[k - 1] : nil
                let y = bottom - beam - step * 0.95
                if let next, placed[next].event.duration == .sixteenth {
                    out.append(.fill(CGRect(x: placed[i].x - 0.7, y: y, width: placed[next].x - placed[i].x + 1.4, height: beam), white: false))
                } else if previous.map({ placed[$0].event.duration != .sixteenth }) ?? true {
                    // Самотня шістнадцята в групі: короткий обрубок у бік сусідньої ноти.
                    out.append(.fill(CGRect(x: previous == nil ? placed[i].x : placed[i].x - 7, y: y, width: 7, height: beam), white: false))
                }
            }
        }
        return out.map { StyledMark(mark: $0, role: .stem) }
    }

    /// У розмірі 4/4 з'єднані групи однієї половини такту зливаються: вісімки йдуть по чотири.
    /// Групи з шістнадцятими лишаються по одній долі, щоб долю було видно. Інші розміри — як у нотах.
    private static func halfBarGroups(_ groups: [[Int]], placed: [Placed], time: String) -> [[Int]] {
        guard time == "4/4" else { return groups }
        var starts: [Double] = [], at = 0.0
        for (i, item) in placed.enumerated() {
            if i > 0, placed[i - 1].bar != item.bar { at = 0 }
            starts.append(at)
            at += item.event.quarters
        }
        func plain(_ group: [Int]) -> Bool { group.allSatisfy { placed[$0].event.duration == .eighth } }
        var out: [[Int]] = []
        for group in groups {
            if let last = out.last, last.count > 1, group.count > 1, let end = last.last, let first = group.first, first == end + 1,
               placed[end].bar == placed[first].bar, Int(starts[last[0]] / 2) == Int(starts[first] / 2),
               plain(last), plain(group) {
                out[out.count - 1] += group
            } else {
                out.append(group)
            }
        }
        return out
    }

    /// Прапорець від низу штиля вгору праворуч: дзеркало звичайного.
    private static func flag(_ p: CGPoint) -> Mark {
        .path([.move(p),
               .curve(CGPoint(x: p.x + 1, y: p.y - 5), CGPoint(x: p.x + 9, y: p.y - 7), CGPoint(x: p.x + 6, y: p.y - 14)),
               .curve(CGPoint(x: p.x + 7, y: p.y - 8), CGPoint(x: p.x + 2, y: p.y - 7), CGPoint(x: p.x, y: p.y - 5)),
               .close], width: nil)
    }

    private static func rest(_ value: NoteValue, x: CGFloat, top: CGFloat, height: CGFloat) -> [Mark] {
        let center = CGPoint(x: x, y: top + height / 2)
        switch value {
        case .whole, .half: // брусок під рискою або на ній
            return [.line(CGPoint(x: x - 8, y: center.y), CGPoint(x: x + 8, y: center.y), width: 1.2),
                    .fill(CGRect(x: x - 5, y: value == .whole ? center.y : center.y - 5, width: 10, height: 5), white: false)]
        default:
            let scale = height / 26
            return ScoreGlyphs.rest(value, at: .zero).compactMap { mark in
                if case .fill(_, white: true) = mark { return nil } // струн під паузою немає, витирати нічого
                return mark.moved(center.x, center.y, scale: scale)
            }
        }
    }
}

/// Групи нот із прапорцями: з'єднані ребром або поодинокі. Індекси — у `events`; ребро не переходить через риску.
func beamGroups(_ events: [(event: Event, bar: Int)]) -> [[Int]] {
    var groups: [[Int]] = []
    var open: [Int] = []
    func flush() { if !open.isEmpty { groups.append(open); open = [] } }
    for (i, item) in events.enumerated() {
        let beamable = !item.event.isRest && (item.event.duration == .eighth || item.event.duration == .sixteenth)
        if let last = open.last, events[last].bar != item.bar || !beamable { flush() }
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
