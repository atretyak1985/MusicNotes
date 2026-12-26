import Foundation

/// Збережений цикл композиції (D-8). Такти лічаться від 0 наскрізно через усі системи п'єси:
/// `0 ≤ firstBar ≤ lastBar < Page.barCount`.
public struct LoopRange: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    /// Непорожня після обрізання пробілів.
    public var name: String
    public var firstBar: Int
    public var lastBar: Int

    public init(id: UUID = UUID(), name: String, firstBar: Int, lastBar: Int) {
        self.id = id
        self.name = name
        self.firstBar = firstBar
        self.lastBar = lastBar
    }
}

extension LoopRange {
    /// Той самий цикл, зсунутий на `delta` тактів (для об'єднання й розділення сторінок).
    public func shifted(by delta: Int) -> LoopRange {
        LoopRange(id: id, name: name, firstBar: firstBar + delta, lastBar: lastBar + delta)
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
