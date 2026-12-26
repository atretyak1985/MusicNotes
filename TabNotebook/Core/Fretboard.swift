import Foundation

/// Що звучить для однієї ноти табулатури.
public enum Pitch: Equatable, Sendable {
    /// Нота з висотою `midi` і гучністю `velocity` (0…1).
    case note(midi: Int, velocity: Float)
    /// Глуха нота (`x`) — короткий шумовий імпульс без висоти.
    case muted
}

/// Стандартний стрій EADGBE і розбір ладу з табулатури.
public enum Fretboard {
    /// MIDI-номери відкритих струн 1…6 (E4, B3, G3, D3, A2, E2).
    public static let openMIDI: [Int] = [64, 59, 55, 50, 45, 40]
    public static let fretRange: ClosedRange<Int> = 0...24
    /// Гучність ладу в дужках, наприклад `"(5)"` — примарна нота.
    public static let ghostVelocity: Float = 0.5

    /// MIDI відкритої струни або `nil` поза 1…6.
    public static func openMIDI(string: Int) -> Int? {
        (1...openMIDI.count).contains(string) ? openMIDI[string - 1] : nil
    }

    /// Висота ноти на струні `string` (1…6) для рядка ладу `fret` з `Note.fret`.
    /// `nil` означає, що подія мовчить.
    public static func pitch(string: Int, fret: String) -> Pitch? {
        guard let open = openMIDI(string: string) else { return nil }
        var text = fret.trimmingCharacters(in: .whitespaces)
        if text == "x" || text == "X" { return .muted }
        var velocity: Float = 1
        if text.count >= 3, text.hasPrefix("("), text.hasSuffix(")") {
            text = String(text.dropFirst().dropLast())
            velocity = ghostVelocity
        }
        let digits = text.prefix(while: { $0.isASCII && $0.isNumber })
        guard !digits.isEmpty, let value = Int(digits), fretRange.contains(value) else { return nil }
        return .note(midi: open + value, velocity: velocity)
    }

    /// Частота рівномірно темперованого строю, A4 = MIDI 69 = 440 Гц.
    public static func frequency(midi: Int) -> Double {
        440 * pow(2, Double(midi - 69) / 12)
    }
}
