import Foundation

/// Файлова операція над текою блокнота. Шляхи відносні до теки.
public enum FileOp: Equatable, Sendable {
    /// Копіює файл, створюючи теки на шляху. Якщо `overwrite == false` і копія вже є, нічого не робить.
    /// Якщо джерела немає, теж нічого не робить: фото, якого не було у v1, не з'явиться й після переходу.
    case copy(from: String, to: String, overwrite: Bool = true)
    /// Атомарно записує `notebook.json`.
    case writeIndex(Data)
    /// Видаляє файл, якщо він є.
    case remove(String)
}

/// Розкладка теки блокнота (`contracts/notebook-json-v2.md`) і виконання файлових операцій.
public struct NotebookFiles: Sendable {
    public let folder: URL

    public init(folder: URL) { self.folder = folder }

    public static let indexName = "notebook.json"
    public static let backupName = "notebook.v1.json"
    static let scansFolder = "scans"
    static let audioFolder = "audio"

    public var indexURL: URL { url(Self.indexName) }
    public var scansURL: URL { url(Self.scansFolder) }

    public func scanURL(_ id: UUID) -> URL { scansURL.appendingPathComponent("\(id.uuidString).jpg") }
    public func cleanURL(_ id: UUID) -> URL { url("\(id.uuidString).pdf") }
    public var audioFolderURL: URL { url(Self.audioFolder) }
    public func audioURL(_ id: UUID, ext: String) -> URL { audioFolderURL.appendingPathComponent("\(id.uuidString).\(ext)") }
    public func audioURL(_ track: Backtrack) -> URL { audioURL(track.id, ext: track.fileExtension) }

    func url(_ relative: String) -> URL { folder.appendingPathComponent(relative) }

    /// Записує фото скана, створюючи `scans/`, якщо її ще немає.
    public func writeScan(_ data: Data, id: UUID) throws {
        try FileManager.default.createDirectory(at: scansURL, withIntermediateDirectories: true)
        try data.write(to: scanURL(id), options: .atomic)
    }

    /// Виконує операції по черзі. `beforeIndex` викликається один раз, безпосередньо перед `writeIndex`
    /// (Store малює там нові PDF). Якщо щось кидає помилку, решта операцій не виконується.
    public func perform(_ ops: [FileOp], beforeIndex: () throws -> Void = {}) throws {
        let manager = FileManager.default
        var preparedIndex = false
        for op in ops {
            switch op {
            case let .copy(from, to, overwrite):
                let source = url(from), target = url(to)
                guard manager.fileExists(atPath: source.path) else { continue }
                if manager.fileExists(atPath: target.path) {
                    guard overwrite else { continue }
                    try manager.removeItem(at: target)
                }
                try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try manager.copyItem(at: source, to: target)
            case let .writeIndex(data):
                if !preparedIndex {
                    preparedIndex = true
                    try beforeIndex()
                }
                try data.write(to: indexURL, options: .atomic)
            case let .remove(path):
                let target = url(path)
                if manager.fileExists(atPath: target.path) { try manager.removeItem(at: target) }
            }
        }
    }

    /// Видаляє з `scans/` фото, яких немає в `notebook.scans`. Викликати після збереження індексу:
    /// тоді збій посередині лишає щонайбільше зайвий файл, а не посилання на відсутній.
    public func removeUnreferencedScans(in notebook: Notebook) throws {
        let owned = Set(notebook.scans.map(\.id))
        for file in try uuidFiles(in: scansURL, ext: "jpg") where !owned.contains(file.id) {
            try FileManager.default.removeItem(at: scansURL.appendingPathComponent(file.name))
        }
    }

    // MARK: Аудіо бектреків (D-9, SC-23)

    /// Копіює вибраний файл у `audio/<id>.<ext>`, створюючи теку. Наявна копія замінюється.
    public func copyAudio(from source: URL, for track: Backtrack) throws {
        let manager = FileManager.default
        let target = audioURL(track)
        try manager.createDirectory(at: audioFolderURL, withIntermediateDirectories: true)
        if manager.fileExists(atPath: target.path) { try manager.removeItem(at: target) }
        try manager.copyItem(at: source, to: target)
    }

    /// Видаляє файл треку, якщо на нього більше не посилається жодна сторінка `notebook`.
    /// Викликати після збереження індексу, з якого трек уже прибрано.
    public func removeAudio(_ track: Backtrack, unusedIn notebook: Notebook) throws {
        let target = audioURL(track)
        let used = notebook.pages.lazy.flatMap(\.backtracks).contains { audioURL($0) == target }
        if !used, FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
    }

    /// Трек сторінки з тим самим вмістом, що й файл `source`. Назви не порівнюються.
    public func duplicate(of source: URL, in page: Page) -> Backtrack? {
        page.backtracks.first { FileManager.default.contentsEqual(atPath: audioURL($0).path, andPath: source.path) }
    }

    /// Імена файлів `audio/<UUID>.<ext>` без власника в `notebook.json`, за абеткою. Інші імена не враховуються.
    public func unreferencedAudio(in notebook: Notebook) throws -> [String] {
        let owned = Set(notebook.pages.flatMap(\.backtracks).map { audioURL($0).lastPathComponent })
        guard FileManager.default.fileExists(atPath: audioFolderURL.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: audioFolderURL.path).filter { name in
            let stem = (name as NSString).deletingPathExtension
            return UUID(uuidString: stem) != nil && !owned.contains(name)
        }.sorted()
    }

    /// Видаляє аудіо без власника. Викликати після збереження індексу, як і `removeUnreferencedScans`.
    public func removeUnreferencedAudio(in notebook: Notebook) throws {
        for name in try unreferencedAudio(in: notebook) {
            try FileManager.default.removeItem(at: audioFolderURL.appendingPathComponent(name))
        }
    }

    /// Прибирає `<id>.jpg` у корені теки, що лишилися після перерваного кроку 5 міграції,
    /// але лише ті, чия копія вже є в `scans/`.
    public func sweepLegacyJPEGs() throws {
        for file in try uuidFiles(in: folder, ext: "jpg") where FileManager.default.fileExists(atPath: scanURL(file.id).path) {
            try FileManager.default.removeItem(at: url(file.name))
        }
    }

    /// Файли `<UUID>.<ext>` у теці; інші імена не чіпаємо.
    private func uuidFiles(in directory: URL, ext: String) throws -> [(id: UUID, name: String)] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: directory.path).compactMap { name in
            guard name.hasSuffix(".\(ext)"), let id = UUID(uuidString: String(name.dropLast(ext.count + 1))) else { return nil }
            return (id, name)
        }
    }
}
