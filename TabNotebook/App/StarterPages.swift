import Foundation

/// Аркуші, що додаються один раз, під час першого запуску: одна композиція — одна сторінка.
enum StarterPages {
    /// Порожньо, якщо `StarterSheets.json` немає у збірці: у репозиторій і в Release він не входить.
    static func sheets() -> [Sheet] { read("StarterSheets") }

    private static func read(_ name: String) -> [Sheet] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([Sheet].self, from: data)) ?? []
    }

    /// Треки, чиї файли є у збірці. У репозиторій вони не входять, тож список може бути порожній.
    static func tracks() -> [StarterTrack] {
        guard let url = Bundle.main.url(forResource: "StarterTracks", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        let tracks = (try? JSONDecoder().decode([StarterTrack].self, from: data)) ?? []
        return tracks.filter { trackURL($0.file) != nil }
    }

    static func trackURL(_ file: String) -> URL? { Bundle.main.url(forResource: file, withExtension: nil) }

    static func load() -> [Page] {
        // Народні мелодії для нового користувача (`ExamplePieces.json`), якщо власних стартових аркушів немає.
        let own = sheets()
        return (own.isEmpty ? read("ExamplePieces") : own).flatMap(\.pieces).map { Page(title: $0.title, hasClean: true, piece: $0) }
    }
}
