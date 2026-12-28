import CoreGraphics
import Foundation

/// Подія у вихідних координатах сторінки нот.
public struct EventKey: Hashable, Sendable {
    /// Індекс у `sheet.pieces`.
    public var piece: Int
    /// Індекс у `piece.systems` до відкидання порожніх систем.
    public var system: Int
    public var measure: Int
    public var event: Int

    public init(piece: Int = 0, system: Int, measure: Int, event: Int) {
        self.piece = piece
        self.system = system
        self.measure = measure
        self.event = event
    }
}

/// Де стоїть подія: номер аркуша (від 0), x її цифр і межі нотоносця. Координати А4, початок угорі ліворуч, як у `Mark`.
public struct EventBox: Equatable, Sendable {
    public var page: Int
    public var x: CGFloat
    public var staffTop: CGFloat
    public var staffBottom: CGFloat
    /// Висота смуги тривалостей під нотоносцем («Екран»); на А4 — 0.
    public var below: CGFloat = 0
}

/// Прямокутник такту на нотоносці: від лівої до правої риски, від верхньої до нижньої струни.
public struct BarBox: Equatable, Sendable {
    /// Індекс у `sheet.pieces`: лінійні номери тактів рахуються в межах п'єси.
    public var piece: Int
    public var page: Int
    public var rect: CGRect
    /// Висота смуги тривалостей під нотоносцем («Екран»); на А4 — 0.
    public var below: CGFloat = 0
    /// Уся висота рядка разом з акордами й позначками під ним.
    public var outer: CGRect?
}

/// Відповідність між п'єсою й розкладеним аркушем: для курсора, тапу по такту й виділення циклу.
public struct LayoutMap: Equatable, Sendable {
    public var events: [EventKey: EventBox] = [:]
    /// Лінійний індекс такту → його прямокутники (кілька, якщо на аркуші кілька п'єс з тим самим номером такту).
    public var bars: [Int: [BarBox]] = [:]

    public init(events: [EventKey: EventBox] = [:], bars: [Int: [BarBox]] = [:]) {
        self.events = events
        self.bars = bars
    }

    /// Прямокутники такту `bar` п'єси `piece`.
    public func boxes(bar: Int, piece: Int = 0) -> [BarBox] {
        (bars[bar] ?? []).filter { $0.piece == piece }
    }

    /// Такт під точкою (тап). Зона влучання — нотоносець, половина його висоти згори й знизу та смуга тривалостей.
    public func bar(at point: CGPoint, page: Int) -> Int? {
        hit(at: point, page: page)?.bar
    }

    /// П'єса й такт під точкою.
    public func hit(at point: CGPoint, page: Int) -> (piece: Int, bar: Int)? {
        // Зони сусідніх рядків можуть торкатися: тоді ближчий рядок.
        func distance(_ box: BarBox) -> CGFloat { max(box.rect.minY - point.y, 0, point.y - box.rect.maxY - box.below) }
        return all(on: page).filter { _, box in
            let r = box.rect, margin = r.height / 2
            return CGRect(x: r.minX, y: r.minY - margin, width: r.width, height: r.height + margin + max(margin, box.below)).contains(point)
        }.min { distance($0.box) < distance($1.box) }.map { ($0.box.piece, $0.bar) }
    }

    /// Впорядкований діапазон тактів між двома точками перетягування, зокрема через межу рядка чи сторінки.
    /// Кожен кінець прилипає до найближчого такту на своєму аркуші. Якщо кінці потрапили в різні п'єси,
    /// діапазон обрізається межею п'єси, з якої почалося перетягування.
    public func bars(from start: (page: Int, point: CGPoint), to end: (page: Int, point: CGPoint)) -> ClosedRange<Int>? {
        guard let a = nearest(start.point, page: start.page), let b = nearest(end.point, page: end.page) else { return nil }
        if a.piece == b.piece { return min(a.bar, b.bar)...max(a.bar, b.bar) }
        if b.piece > a.piece {
            let last = bars.filter { $0.value.contains { $0.piece == a.piece } }.keys.max() ?? a.bar
            return a.bar...last
        }
        return 0...a.bar
    }

    private func all(on page: Int) -> [(bar: Int, box: BarBox)] {
        bars.flatMap { bar, boxes in boxes.filter { $0.page == page }.map { (bar, $0) } }
            .sorted { ($0.box.rect.minY, $0.box.rect.minX) < ($1.box.rect.minY, $1.box.rect.minX) }
    }

    private func nearest(_ point: CGPoint, page: Int) -> (piece: Int, bar: Int)? {
        func distance(_ r: CGRect) -> CGFloat {
            let dx = max(r.minX - point.x, 0, point.x - r.maxX)
            let dy = max(r.minY - point.y, 0, point.y - r.maxY)
            return dx * dx + dy * dy
        }
        return all(on: page).min { distance($0.box.rect) < distance($1.box.rect) }.map { ($0.box.piece, $0.bar) }
    }
}
