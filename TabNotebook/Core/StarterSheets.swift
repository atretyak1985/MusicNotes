import Foundation

/// Стартові аркуші з нотами (`StarterSheets.json`): елемент — аркуш, на якому може бути кілька композицій.
extension Notebook {
    /// Дає ноти стартовим сторінкам, що були лише готовим PDF, і ділить спільні аркуші: одна композиція — одна сторінка.
    /// Перша композиція лишає `id` сторінки, теги, нотатка й дата переходять до кожної. Повторний виклик нічого не змінює.
    /// Сторінки з власною назвою, нотами чи фото не чіпаємо; сторінку з бектреками не ділимо.
    /// - Returns: сторінки, чий PDF треба намалювати з нот до запису індексу.
    public mutating func applyStarterNotes(_ sheets: [Sheet]) -> [Page] {
        var changed: [Page] = []
        pages = pages.flatMap { old -> [Page] in
            guard let pieces = Self.starterPieces(for: old, in: sheets) else { return [old] }
            let parts = pieces.enumerated().map { index, piece in
                var page = old
                if index > 0 { page.id = UUID() }
                page.title = piece.title
                page.piece = piece
                page.knownChords = []
                page.knownTempos = []
                return page
            }
            changed += parts
            return parts
        }
        return changed
    }

    private static func starterPieces(for page: Page, in sheets: [Sheet]) -> [Piece]? {
        guard page.hasClean, page.piece == nil, page.sources.isEmpty, !page.titleEdited else { return nil }
        if let piece = sheets.lazy.flatMap(\.pieces).first(where: { $0.title == page.title }) { return [piece] }
        guard page.backtracks.isEmpty else { return nil }
        return sheets.first { $0.pieces.count > 1 && $0.titles.joined(separator: ", ") == page.title }?.pieces
    }
}
