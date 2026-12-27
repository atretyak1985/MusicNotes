import Foundation

/// Бектрек стартової композиції (`StarterTracks.json`), уже вирівняний з нотами.
public struct StarterTrack: Codable, Equatable, Sendable {
    /// Назва композиції, як у `StarterSheets.json`.
    public var title: String
    /// Ім'я файлу у збірці застосунку.
    public var file: String
    public var bpm: Double
    public var offsetSeconds: Double

    public init(title: String, file: String, bpm: Double, offsetSeconds: Double) {
        self.title = title
        self.file = file
        self.bpm = bpm
        self.offsetSeconds = offsetSeconds
    }
}

extension Page {
    /// Як показати трек. Єдиний стартовий запис сторінки підписано «Гітара», поруч із «Ноти» (збережена назва не міняється).
    /// Коли записів кілька, лишаються їхні назви, щоб два треки не звалися однаково.
    public func label(of track: Backtrack) -> String {
        track.name == Notebook.starterTrackName && backtracks.count == 1 ? "Гітара" : track.name
    }
}

extension Notebook {
    /// Назва, з якою стартові треки записано в блокнот.
    static let starterTrackName = "Без гітари"

    /// Один раз додає бектреки стартовим композиціям, у яких ще немає треку. Видалений потім трек не повертається.
    /// - Returns: додані треки й імена файлів, які треба скопіювати до запису індексу.
    public mutating func applyStarterTracks(_ tracks: [StarterTrack]) -> [(track: Backtrack, file: String)] {
        guard !starterTracksAdded, !tracks.isEmpty else { return [] }
        starterTracksAdded = true
        var added: [(track: Backtrack, file: String)] = []
        for index in pages.indices where pages[index].backtracks.isEmpty && pages[index].sources.isEmpty {
            guard let starter = tracks.first(where: { $0.title == pages[index].piece?.title }) else { continue }
            let track = Backtrack(name: Self.starterTrackName, fileExtension: (starter.file as NSString).pathExtension.lowercased(),
                                  offsetSeconds: starter.offsetSeconds, bpm: starter.bpm)
            pages[index].addBacktrack(track)
            added.append((track, starter.file))
        }
        return added
    }
}
