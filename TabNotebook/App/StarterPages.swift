import Foundation

/// Стартові аркуші з нотами. Додаються один раз, під час першого запуску: одна композиція — одна сторінка.
enum StarterPages {
    /// Порожньо, якщо `StarterSheets.json` немає у збірці (у репозиторій він не входить).
    static func sheets() -> [Sheet] {
        guard let url = Bundle.main.url(forResource: "StarterSheets", withExtension: "json"),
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
        sheets().flatMap(\.pieces).map { Page(title: $0.title, hasClean: true, piece: $0) }
    }
}
