import Foundation

/// Версія вмісту `notebook.json`.
public enum NotebookFormat: Equatable, Sendable {
    case v1
    case v2
    /// Файл записала новіша версія застосунку; читати й писати його не можна.
    case newer(Int)
}

public struct MigrationResult: Equatable, Sendable {
    public var notebook: Notebook
    /// Операції в безпечному порядку: копія v1 → копії фото → `writeIndex` → видалення старих фото.
    public var ops: [FileOp]
    /// Сторінки, чий `<id>.pdf` Store малює заново перед `writeIndex` (`FileOp.perform(beforeIndex:)`).
    public var rerender: [Page.ID]
}

/// Перехід блокнота v1 (сторінка = фото) на v2 (сторінка = композиція). Чиста функція: файлів не чіпає,
/// лише описує, що з ними зробити (`contracts/notebook-json-v2.md`).
public enum NotebookMigration {
    public static func format(of data: Data) throws -> NotebookFormat {
        struct Probe: Decodable { var version: Int? }
        // Без `version` це v1: його сторінки завжди мають `hasOriginal`, а порожній v1 переходить без змін.
        guard let version = try JSONDecoder().decode(Probe.self, from: data).version,
              version >= Notebook.currentVersion else { return .v1 }
        return version > Notebook.currentVersion ? .newer(version) : .v2
    }

    /// Результат детермінований: ті самі байти v1 дають ті самі `id` нових сторінок, тож повтор після
    /// перерваного переходу перезаписує вже намальовані PDF, а не плодить нові.
    public static func migrate(v1Data: Data) throws -> MigrationResult {
        let old = try JSONDecoder().decode(V1Notebook.self, from: v1Data)
        var pages: [Page] = [], scans: [Scan] = [], rerender: [Page.ID] = []
        var copies: [FileOp] = [], removals: [FileOp] = []

        for v1 in old.pages {
            if v1.hasOriginal {
                scans.append(Scan(id: v1.id, importID: derivedID(v1.id, "import"), importIndex: 0, createdAt: v1.createdAt))
                let jpg = "\(v1.id.uuidString).jpg"
                copies.append(.copy(from: jpg, to: "\(NotebookFiles.scansFolder)/\(jpg)"))
                removals.append(.remove(jpg))
            }
            func sources(_ index: Int, _ systems: Range<Int>?) -> [ScanRef] {
                v1.hasOriginal ? [ScanRef(scanID: v1.id, pieceIndex: index, systems: systems)] : []
            }
            let base = Page(id: v1.id, title: v1.title, titleEdited: v1.titleEdited, createdAt: v1.createdAt,
                            tags: v1.tags, note: v1.note, hasClean: v1.hasClean, questions: v1.sheet?.questions ?? [],
                            knownChords: v1.knownChords, knownTempos: v1.knownTempos)

            guard let sheet = v1.sheet, !sheet.pieces.isEmpty else {
                // Фото без нот → заглушка; стартовий PDF → сторінка без джерел.
                var page = base
                page.sources = sources(0, nil)
                pages.append(page)
                continue
            }
            let count = sheet.pieces.count
            for (index, piece) in sheet.pieces.enumerated() {
                var page = base
                page.piece = piece
                page.sources = sources(index, 0..<piece.systems.count)
                if count > 1 {
                    if index > 0 { page.id = derivedID(v1.id, "page-\(index)") }
                    page.title = Page.title(base: v1.title, edited: v1.titleEdited, piece: piece, index: index, count: count)
                    page.hasClean = true
                    rerender.append(page.id)
                }
                pages.append(page)
            }
        }

        let notebook = Notebook(pages: pages, scans: scans, seeded: old.seeded)
        let ops: [FileOp] = [.copy(from: NotebookFiles.indexName, to: NotebookFiles.backupName, overwrite: false)]
            + copies + [.writeIndex(try notebook.encoded())] + removals
        return MigrationResult(notebook: notebook, ops: ops, rerender: rerender)
    }

    /// Стабільний UUID з `id` і мітки (два FNV-1a по 64 біти; версія 8 — «власна схема» за RFC 9562).
    static func derivedID(_ id: UUID, _ salt: String) -> UUID {
        let bytes = Array("\(id.uuidString)/\(salt)".utf8)
        func fnv(_ seed: UInt64) -> UInt64 {
            bytes.reduce(seed) { ($0 ^ UInt64($1)) &* 0x100000001b3 }
        }
        let high = fnv(0xcbf29ce484222325), low = fnv(0x84222325cbf29ce4 ^ high)
        var b = (0..<8).map { UInt8(truncatingIfNeeded: high >> (56 - 8 * $0)) }
            + (0..<8).map { UInt8(truncatingIfNeeded: low >> (56 - 8 * $0)) }
        b[6] = (b[6] & 0x0F) | 0x80
        b[8] = (b[8] & 0x3F) | 0x80
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7],
                           b[8], b[9], b[10], b[11], b[12], b[13], b[14], b[15]))
    }
}

// MARK: Формат v1

private struct V1Notebook: Decodable {
    var pages: [V1Page]
    var seeded: Bool

    enum CodingKeys: String, CodingKey { case pages, seeded }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pages = try c.decodeIfPresent([V1Page].self, forKey: .pages) ?? []
        seeded = try c.decodeIfPresent(Bool.self, forKey: .seeded) ?? false
    }
}

private struct V1Page: Decodable {
    var id: UUID
    var title: String
    var titleEdited: Bool
    var createdAt: Date
    var tags: [String]
    var note: String
    var hasOriginal: Bool
    var hasClean: Bool
    var sheet: Sheet?
    var knownChords: [String]
    var knownTempos: [Int]

    enum CodingKeys: String, CodingKey {
        case id, title, titleEdited, createdAt, tags, note, hasOriginal, hasClean, sheet, knownChords, knownTempos
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        titleEdited = try c.decodeIfPresent(Bool.self, forKey: .titleEdited) ?? false
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        hasOriginal = try c.decodeIfPresent(Bool.self, forKey: .hasOriginal) ?? false
        hasClean = try c.decodeIfPresent(Bool.self, forKey: .hasClean) ?? false
        sheet = try c.decodeIfPresent(Sheet.self, forKey: .sheet)
        knownChords = try c.decodeIfPresent([String].self, forKey: .knownChords) ?? []
        knownTempos = try c.decodeIfPresent([Int].self, forKey: .knownTempos) ?? []
    }
}
