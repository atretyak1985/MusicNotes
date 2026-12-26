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

    /// Системи композиції з першого скана-джерела. Без джерел чи діапазону — уся п'єса.
    private static func firstRange(of page: Page, piece: Piece) -> Range<Int> {
        let all = 0..<piece.systems.count
        guard let range = page.sources.first?.systems else { return all }
        return range.clamped(to: all)
    }

    /// Частина композиції з першого скана: її бачить Claude, коли виправляє повторне читання цього фото.
    /// Для несклеєної композиції — увесь `page.sheet`.
    public static func firstPart(of page: Page) -> Sheet? {
        guard var piece = page.piece else { return nil }
        piece.systems = Array(piece.systems[firstRange(of: page, piece: piece)])
        return Sheet(pieces: [piece], questions: page.questions)
    }

    /// Повторне читання першого скана композиції замінює лише його системи. Частини, дописані з наступних
    /// сканів, лишаються, а їхні діапазони в `sources` зсуваються на різницю в кількості систем.
    /// Назва, темп і розмір — з нової п'єси; прапорці продовження скидаються.
    public static func reread(_ page: Page, piece: Piece, questions: [String]) -> Page {
        var page = page
        var piece = piece
        piece.continuesFromPrevious = false
        piece.continuesOnNext = false
        let count = piece.systems.count
        let range = page.piece.map { firstRange(of: page, piece: $0) } ?? 0..<0
        if let old = page.piece {
            piece.systems = Array(old.systems[..<range.lowerBound]) + piece.systems + Array(old.systems[range.upperBound...])
        }
        let delta = count - range.count
        page.apply(piece: piece, questions: questions)
        for index in page.sources.indices {
            if index == 0 {
                page.sources[0].systems = range.lowerBound..<(range.lowerBound + count)
            } else if let systems = page.sources[index].systems, systems.lowerBound >= range.upperBound {
                page.sources[index].systems = (systems.lowerBound + delta)..<(systems.upperBound + delta)
            }
        }
        return page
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
