import Foundation

/// Чи не давати екрану гаснути: сторінку з нотами відкрито, застосунок активний,
/// і грає музика або від останнього дотику минуло менше ніж `limit`.
public struct ScreenAwake: Equatable, Sendable {
    /// Забутий на пюпітрі телефон через стільки часу знову може заснути.
    public static let limit: TimeInterval = 30 * 60

    public private(set) var pageOpen = false
    public private(set) var active = false
    public private(set) var playing = false
    private var lastActivity = Date.distantPast

    public init() {}

    public mutating func setPageOpen(_ value: Bool, at now: Date) {
        guard value != pageOpen else { return }
        pageOpen = value
        lastActivity = now
    }

    public mutating func setActive(_ value: Bool, at now: Date) {
        guard value != active else { return }
        active = value
        lastActivity = now
    }

    /// Після паузи відлік починається з неї, а не з останнього дотику.
    public mutating func setPlaying(_ value: Bool, at now: Date) {
        guard value != playing else { return }
        playing = value
        lastActivity = now
    }

    public mutating func touch(at now: Date) { lastActivity = now }

    public func keepsAwake(at now: Date) -> Bool {
        pageOpen && active && (playing || now.timeIntervalSince(lastActivity) < Self.limit)
    }

    /// Коли відпустити екран, якщо нічого не зміниться; `nil` — такого моменту немає.
    public func deadline(at now: Date) -> Date? {
        keepsAwake(at: now) && !playing ? lastActivity.addingTimeInterval(Self.limit) : nil
    }
}
