import CoreGraphics
import Foundation

/// Збережений цикл композиції (D-8). Такти лічаться від 0 наскрізно через усі системи п'єси:
/// `0 ≤ firstBar ≤ lastBar < Page.barCount`.
public struct LoopRange: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    /// Непорожня після обрізання пробілів.
    public var name: String
    public var firstBar: Int
    public var lastBar: Int
    /// Як востаннє розганяли цей цикл; `nil` — ще не розганяли.
    public var ramp: TempoRamp?

    public init(id: UUID = UUID(), name: String, firstBar: Int, lastBar: Int, ramp: TempoRamp? = nil) {
        self.id = id
        self.name = name
        self.firstBar = firstBar
        self.lastBar = lastBar
        self.ramp = ramp
    }
}

extension LoopRange {
    /// Той самий цикл, зсунутий на `delta` тактів (для об'єднання й розділення сторінок).
    public func shifted(by delta: Int) -> LoopRange {
        LoopRange(id: id, name: name, firstBar: firstBar + delta, lastBar: lastBar + delta, ramp: ramp)
    }

    /// Розкладає цикли за межею `bar` (перший такт другої частини): цілком до межі — у `first`,
    /// цілком після — у `second` зі зсувом `-bar`, а ті, що її перетинають, — у `dropped`. Порядок зберігається.
    public static func split(_ loops: [LoopRange], at bar: Int)
        -> (first: [LoopRange], second: [LoopRange], dropped: [LoopRange]) {
        var first: [LoopRange] = [], second: [LoopRange] = [], dropped: [LoopRange] = []
        for loop in loops {
            if loop.lastBar < bar {
                first.append(loop)
            } else if loop.firstBar >= bar {
                second.append(loop.shifted(by: -bar))
            } else {
                dropped.append(loop)
            }
        }
        return (first, second, dropped)
    }
}

/// Край циклу, який тягнуть пальцем.
public enum LoopEdge: Sendable { case start, end }

extension LoopRange {
    /// Край, зсунутий на `delta` тактів (VoiceOver): не виходить за п'єсу й не перетинає другий край.
    public static func moved(_ edge: LoopEdge, of range: ClosedRange<Int>, by delta: Int, barCount: Int) -> ClosedRange<Int> {
        switch edge {
        case .start: return min(max(0, range.lowerBound + delta), range.upperBound)...range.upperBound
        case .end: return range.lowerBound...max(min(barCount - 1, range.upperBound + delta), range.lowerBound)
        }
    }
}

extension LayoutMap {
    /// Діапазон після того, як край `edge` притягнули в `point`: край прилипає до найближчої межі такту
    /// в найближчому рядку. Краї не перетинаються: у циклі завжди лишається щонайменше один такт.
    public func moving(_ edge: LoopEdge, of range: ClosedRange<Int>, to point: CGPoint, page: Int, piece: Int = 0) -> ClosedRange<Int> {
        let boxes = bars.flatMap { bar, boxes in boxes.filter { $0.page == page && $0.piece == piece }.map { (bar: bar, box: $0) } }
        func distance(_ box: BarBox) -> CGFloat {
            max(box.rect.minY - point.y, 0, point.y - (box.rect.maxY + box.below))
        }
        guard let nearest = boxes.min(by: { distance($0.box) < distance($1.box) }) else { return range }
        let row = boxes.filter { abs($0.box.rect.minY - nearest.box.rect.minY) < 0.001 }
        switch edge {
        case .start:
            guard let hit = row.min(by: { abs($0.box.rect.minX - point.x) < abs($1.box.rect.minX - point.x) }) else { return range }
            return min(hit.bar, range.upperBound)...range.upperBound
        case .end:
            guard let hit = row.min(by: { abs($0.box.rect.maxX - point.x) < abs($1.box.rect.maxX - point.x) }) else { return range }
            return range.lowerBound...max(hit.bar, range.lowerBound)
        }
    }
}
