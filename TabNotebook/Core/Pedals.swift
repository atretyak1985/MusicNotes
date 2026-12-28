import CoreGraphics
import Foundation

/// Що робить натиснута педаль.
public enum PedalAction: String, Codable, CaseIterable, Sendable {
    case playPause, loopStart, toggleLoop, nextScreen, previousScreen, nextPiece, previousPiece

    public var title: String {
        switch self {
        case .playPause: "Грати або пауза"
        case .loopStart: "На початок циклу"
        case .toggleLoop: "Цикл увімкнути чи вимкнути"
        case .nextScreen: "Ноти далі"
        case .previousScreen: "Ноти назад"
        case .nextPiece: "Наступна п'єса"
        case .previousPiece: "Попередня п'єса"
        }
    }
}

public enum PedalSide: String, CaseIterable, Sendable {
    case left, right
    public var title: String { self == .left ? "Ліва педаль" : "Права педаль" }
}

/// Налаштування педалей для гортання нот. Педаль для пристрою — звичайна клавіатура, тож клавіші записано
/// кодами USB HID (`UIKeyboardHIDUsage`): вони не залежать від розкладки. Належить пристрою, а не блокноту.
public struct PedalSetup: Codable, Equatable, Sendable {
    public struct Pedal: Codable, Equatable, Sendable {
        public var action: PedalAction
        public var keys: [Int]

        public init(action: PedalAction, keys: [Int]) {
            self.action = action
            self.keys = keys
        }
    }

    public var left: Pedal
    public var right: Pedal

    /// Клавіші, які педалі надсилають найчастіше. Пробіл сюди не входить: він і без педалі вмикає гру.
    public static let leftKeys = [80, 82, 75], rightKeys = [79, 81, 78, 40]
    public static let space = 44

    public init(left: Pedal = Pedal(action: .loopStart, keys: leftKeys), right: Pedal = Pedal(action: .playPause, keys: rightKeys)) {
        self.left = left
        self.right = right
    }

    /// Рядок для `UserDefaults`; зіпсований або порожній дає звичайні налаштування.
    public init(stored: String) {
        self = (try? JSONDecoder().decode(PedalSetup.self, from: Data(stored.utf8))) ?? PedalSetup()
    }

    public var stored: String { (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "" }

    public subscript(side: PedalSide) -> Pedal {
        get { side == .left ? left : right }
        set { if side == .left { left = newValue } else { right = newValue } }
    }

    public func action(forKey key: Int) -> PedalAction? {
        PedalSide.allCases.map { self[$0] }.first { $0.keys.contains(key) }?.action
    }

    /// Педаль `side` тепер надсилає лише `key`; друга цієї клавіші більше не має. `false` для клавіш, які самі нічого не роблять.
    @discardableResult
    public mutating func learn(_ key: Int, for side: PedalSide) -> Bool {
        guard Self.learnable(key) else { return false }
        left.keys.removeAll { $0 == key }
        right.keys.removeAll { $0 == key }
        self[side].keys = [key]
        return true
    }

    /// Не годяться Escape (закриває вікна), Caps Lock і модифікатори.
    public static func learnable(_ key: Int) -> Bool { key > 3 && key != 41 && key != 57 && !(224...231).contains(key) }

    public func keyNames(_ side: PedalSide) -> String {
        let keys = self[side].keys
        return keys.isEmpty ? "не задано" : keys.map(Self.name).joined(separator: ", ")
    }

    public static func name(ofKey key: Int) -> String {
        switch key {
        case 4...29: String(UnicodeScalar(UInt8(65 + key - 4)))
        case 30...38: "\(key - 29)"
        case 39: "0"
        case 40, 88: "Enter"
        case 42: "Backspace"
        case 43: "Tab"
        case space: "пробіл"
        case 58...69: "F\(key - 57)"
        case 74: "Home"
        case 75: "Page Up"
        case 77: "End"
        case 78: "Page Down"
        case 79: "→"
        case 80: "←"
        case 81: "↓"
        case 82: "↑"
        default: "клавіша \(key)"
        }
    }
}

/// Гортання нот педаллю: на висоту екрана, але рядок, який не вмістився повністю, наступного разу стоїть першим.
public enum ScreenPaging {
    /// Нова верхня межа видимої частини; `nil` — гортати далі нікуди.
    /// - Parameters:
    ///   - rows: рядки зверху вниз; порожньо — гортається майже на всю висоту (рукопис, А4).
    ///   - content: висота всього вмісту.
    public static func top(rows: [ClosedRange<CGFloat>], top: CGFloat, height: CGFloat, content: CGFloat, forward: Bool) -> CGFloat? {
        let last = max(0, content - height)
        let target: CGFloat
        if forward {
            guard top < last - 1 else { return nil }
            let cut = rows.first { $0.upperBound > top + height + 1 && $0.lowerBound > top + 1 }
            target = cut?.lowerBound ?? top + (rows.isEmpty ? height * 0.9 : height)
        } else {
            guard top > 1 else { return nil }
            // Найвищий рядок, з якого до теперішнього верху все вміщається на екран.
            let first = rows.first { $0.lowerBound >= top - height && $0.lowerBound < top - 1 }
            target = first.map { $0 == rows.first ? 0 : $0.lowerBound } ?? top - (rows.isEmpty ? height * 0.9 : height)
        }
        return min(max(0, target), last)
    }
}
