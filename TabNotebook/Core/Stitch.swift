import Foundation

/// Результат склеювання одного розпізнаного скана.
public struct StitchResult: Equatable, Sendable {
    /// Хвіст попереднього скана з дописаною першою п'єсою, або `nil`, якщо склеювання не було.
    public var updatedTail: Page?
    /// Сторінки, що стають на місце заглушки. Порожньо, якщо весь скан дописався до хвоста.
    public var newPages: [Page]

    public init(updatedTail: Page?, newPages: [Page]) {
        self.updatedTail = updatedTail
        self.newPages = newPages
    }
}

/// Складає частини однієї вправи з послідовних фото одного імпорту в одну композицію.
public enum Stitcher {
    /// Остання сторінка, чиї `sources` закінчуються сканом з `importIndex - 1` того самого імпорту.
    /// Може бути й заглушкою (попередній скан не розпізнано) — тоді `attach` нічого не склеює.
    public static func previousTail(for scan: Scan, in book: Notebook) -> Page? {
        guard scan.importIndex > 0,
              let previous = book.scans.first(where: { $0.importID == scan.importID && $0.importIndex == scan.importIndex - 1 })
        else { return nil }
        return book.pages.last { $0.sources.last?.scanID == previous.id }
    }

    /// Перша п'єса скана дописується до `previousTail`, якщо хвіст розпізнано й вона продовжує його
    /// (`continuesFromPrevious` або хвіст обривається, а п'єса без назви). Решта п'єс стає новими сторінками,
    /// і перша з них бере `id` заглушки. Прапорці продовження в збережених п'єсах скидаються.
    /// Виклик має передати хвіст від `previousTail(for:in:)`: саме там перевіряється імпорт і порядок сканів.
    public static func attach(_ sheet: Sheet, scan: Scan, placeholder: Page, previousTail: Page?) -> StitchResult {
        let pieces = sheet.pieces
        guard let first = pieces.first,
              var tail = previousTail, var tailPiece = tail.piece, let link = tail.sources.last,
              first.continuesFromPrevious || (link.continuesOnNext && first.title.trimmingCharacters(in: .whitespaces).isEmpty)
        else {
            return StitchResult(updatedTail: nil, newPages: pages(pieces, from: 0, questions: sheet.questions, scan: scan.id, placeholder: placeholder))
        }

        let old = tailPiece.systems.count
        tailPiece.systems += first.systems
        tail.piece = tailPiece // назва, темп і розмір — з першої частини
        tail.sources.append(ScanRef(scanID: scan.id, pieceIndex: 0, systems: old..<tailPiece.systems.count,
                                    continuesOnNext: pieces.count == 1 && first.continuesOnNext))
        tail.questions += sheet.questions
        tail.hasClean = true
        let rest = Array(pieces.dropFirst())
        return StitchResult(updatedTail: tail, newPages: pages(rest, from: 1, questions: sheet.questions, scan: scan.id, placeholder: placeholder))
    }

    /// `pieces` — п'єси скана, починаючи з `offset`-ї. Порожній скан без склеювання лишає заглушку з питаннями.
    private static func pages(_ pieces: [Piece], from offset: Int, questions: [String], scan: UUID, placeholder: Page) -> [Page] {
        if pieces.isEmpty, offset > 0 { return [] }
        let clean = pieces.map { piece -> Piece in
            var piece = piece
            piece.continuesFromPrevious = false
            piece.continuesOnNext = false
            return piece
        }
        var result = Page.pages(from: Sheet(pieces: clean, questions: questions), scan: scan, replacing: placeholder)
        guard !pieces.isEmpty else { return result }
        for index in result.indices {
            result[index].sources[0].pieceIndex += offset
        }
        // Обриватися на наступному фото може лише остання вправа скана.
        result[result.count - 1].sources[0].continuesOnNext = pieces[pieces.count - 1].continuesOnNext
        return result
    }
}
