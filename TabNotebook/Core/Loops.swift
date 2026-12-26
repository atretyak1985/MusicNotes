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
