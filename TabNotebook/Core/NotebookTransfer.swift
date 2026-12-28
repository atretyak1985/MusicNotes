import AppleArchive
import Foundation
import struct System.FilePath
import struct System.FilePermissions

/// Блокнот, розпакований з файлу перенесення у тимчасову теку.
public struct ImportedNotebook: Sendable {
    public let notebook: Notebook
    public let files: NotebookFiles
}

/// Перенесення блокнота між пристроями одним файлом: стиснутий архів з `notebook.json`, PDF, фото й бектреками.
/// Ключ Claude API в архів не потрапляє: він лежить у Keychain.
public enum NotebookTransfer {
    public static let fileExtension = "tabnotebook"

    public enum Failure: Error, Equatable, LocalizedError {
        case unreadable, newer, cannotWrite

        public var errorDescription: String? {
            switch self {
            case .unreadable: "Це не файл блокнота або він пошкоджений."
            case .newer: "Файл створено новішою версією застосунку. Онови застосунок на цьому пристрої."
            case .cannotWrite: "Не вдалося записати файл блокнота."
            }
        }
    }

    public static func export(_ notebook: Notebook, from files: NotebookFiles, to target: URL) throws {
        let staging = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: staging) }
        let copy = NotebookFiles(folder: staging)
        try copyFiles(of: notebook.pages, scans: notebook.scans, from: files, to: copy)
        try notebook.encoded().write(to: copy.indexURL)
        try? FileManager.default.removeItem(at: target)
        guard let file = ArchiveByteStream.fileStream(path: FilePath(target.path), mode: .writeOnly, options: [.create, .truncate],
                                                      permissions: FilePermissions(rawValue: 0o644)) else { throw Failure.cannotWrite }
        defer { try? file.close() }
        guard let packed = ArchiveByteStream.compressionStream(using: .lzfse, writingTo: file) else { throw Failure.cannotWrite }
        defer { try? packed.close() }
        guard let encoder = ArchiveStream.encodeStream(writingTo: packed),
              let keys = ArchiveHeader.FieldKeySet("TYP,PAT,DAT") else { throw Failure.cannotWrite }
        defer { try? encoder.close() }
        try encoder.writeDirectoryContents(archiveFrom: FilePath(staging.path), keySet: keys)
    }

    /// Розпаковує файл у тимчасову теку. Коли блокнот уже скопійовано, теку видаляє той, хто викликав.
    public static func open(_ source: URL) throws -> ImportedNotebook {
        let folder = try temporaryFolder()
        do {
            try unpack(source, to: folder)
            let files = NotebookFiles(folder: folder)
            guard isRegularFile(files.indexURL) else { throw Failure.unreadable }
            let data = try Data(contentsOf: files.indexURL)
            switch try NotebookMigration.format(of: data) {
            case .v2: return ImportedNotebook(notebook: cleaned(try JSONDecoder().decode(Notebook.self, from: data)), files: files)
            case .newer: throw Failure.newer
            case .v1: throw Failure.unreadable
            }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error as? Failure ?? .unreadable
        }
    }

    /// Копіює PDF, фото й треки сторінок. Чого в джерелі немає, пропускає.
    public static func copyFiles(of pages: [Page], scans: [Scan], from source: NotebookFiles, to target: NotebookFiles) throws {
        let pairs = pages.map { (source.cleanURL($0.id), target.cleanURL($0.id)) }
            + scans.map { (source.scanURL($0.id), target.scanURL($0.id)) }
            + pages.flatMap(\.backtracks).map { (source.audioURL($0), target.audioURL($0)) }
        let manager = FileManager.default
        for (from, to) in pairs where isRegularFile(from) {
            try manager.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            if manager.fileExists(atPath: to.path) { try manager.removeItem(at: to) }
            try manager.copyItem(at: from, to: to)
        }
    }

    /// Файл міг прийти звідки завгодно: сторінки з повторним `id` і треки з чужим розширенням відкидаємо
    /// (розширення стає частиною шляху).
    static func cleaned(_ notebook: Notebook) -> Notebook {
        var notebook = notebook, seen = Set<Page.ID>()
        notebook.pages = notebook.pages.filter { seen.insert($0.id).inserted }.map { page in
            var page = page
            page.backtracks.removeAll { !Backtrack.fileExtensions.contains($0.fileExtension) }
            return page
        }
        notebook.cleanPractice()
        return notebook
    }

    private static func unpack(_ source: URL, to folder: URL) throws {
        guard let file = ArchiveByteStream.fileStream(path: FilePath(source.path), mode: .readOnly, options: [],
                                                      permissions: FilePermissions(rawValue: 0o644)) else { throw Failure.unreadable }
        defer { try? file.close() }
        guard let unpacked = ArchiveByteStream.decompressionStream(readingFrom: file) else { throw Failure.unreadable }
        defer { try? unpacked.close() }
        guard let decoder = ArchiveStream.decodeStream(readingFrom: unpacked) else { throw Failure.unreadable }
        defer { try? decoder.close() }
        guard let extractor = ArchiveStream.extractStream(extractingTo: FilePath(folder.path),
                                                          flags: [.ignoreOperationNotPermitted]) else { throw Failure.unreadable }
        defer { try? extractor.close() }
        _ = try ArchiveStream.process(readingFrom: decoder, writingTo: extractor)
    }

    private static func isRegularFile(_ url: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType) == .typeRegular
    }

    private static func temporaryFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("transfer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

extension Notebook {
    /// Додає сторінки іншого блокнота в кінець. Сторінка з тим самим `id` або така сама за вмістом
    /// (наприклад, стартовий аркуш з другого телефону) не дублюється: лишається тутешня й отримує позначки тієї.
    /// - Returns: додані сторінки й скани, чиї файли треба скопіювати до запису індексу.
    public mutating func merge(_ other: Notebook) -> (pages: [Page], scans: [Scan]) {
        var added: [Page] = [], ids: [Page.ID: Page.ID] = [:]
        for page in other.pages {
            if let index = pages.firstIndex(where: { $0.id == page.id || $0.hasSameContent(as: page) }) {
                pages[index].adoptMarks(of: page)
                ids[page.id] = pages[index].id
            } else {
                added.append(page)
            }
        }
        let needed = Set(added.flatMap(\.sources).map(\.scanID)), known = Set(scans.map(\.id))
        let newScans = other.scans.filter { needed.contains($0.id) && !known.contains($0.id) }
        pages += added
        scans += newScans
        mergePractice(other.practice, ids: ids)
        return (added, newScans)
    }
}

private extension Page {
    func hasSameContent(as other: Page) -> Bool {
        var other = other.withoutTrackIDs.withoutMarks
        other.id = id
        other.createdAt = createdAt
        return withoutTrackIDs.withoutMarks == other
    }

    /// `id` треків випадкові, тож той самий стартовий трек на двох телефонах має різні.
    /// «Грати вступ» — звичка, а не вміст: через неї сторінка не дублюється.
    var withoutTrackIDs: Page {
        var page = self
        let blank = UUID(uuid: UUID_NULL)
        page.activeBacktrackID = activeBacktrack.map { _ in blank }
        for index in page.backtracks.indices {
            page.backtracks[index].id = blank
            page.backtracks[index].playsIntro = true
        }
        return page
    }
}
