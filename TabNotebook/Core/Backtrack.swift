import Foundation

/// Бектрек композиції (D-9). Файл лежить у `audio/<id>.<fileExtension>` і належить одній сторінці.
public struct Backtrack: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    /// За замовчуванням — ім'я файлу без розширення.
    public var name: String
    /// `mp3`, `m4a`, `wav` або `aac`.
    public var fileExtension: String
    /// Секунда треку, з якої починається такт 1.
    public var offsetSeconds: Double
    /// Темп треку в чвертях за хвилину.
    public var bpm: Double

    public init(id: UUID = UUID(), name: String, fileExtension: String, offsetSeconds: Double = 0, bpm: Double) {
        self.id = id
        self.name = name
        self.fileExtension = fileExtension
        self.offsetSeconds = offsetSeconds
        self.bpm = bpm
    }
}
