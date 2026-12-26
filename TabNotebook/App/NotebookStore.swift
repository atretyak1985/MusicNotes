import Observation
import PDFKit
import UIKit

@MainActor
@Observable
final class NotebookStore {
    private(set) var book = Notebook()
    /// Блокнот не вдалося прочитати. Поки це так, нічого не записуємо, щоб не затерти дані.
    private(set) var loadError: String?
    var alert: String?
    private(set) var working: Set<Page.ID> = []
    private(set) var failures: [Page.ID: String] = [:]
    private(set) var hasKey = Keychain.apiKey != nil
    /// Змінюється, коли оновлюється чистий аркуш, щоб екран перечитав файл.
    private(set) var revision = 0
    /// Заглушки, чий скан повністю дописався до хвоста попереднього скана: відкрита заглушка показує хвіст.
    private(set) var redirect: [Page.ID: Page.ID] = [:]

    private let files: NotebookFiles

    init(folder: URL = .documentsDirectory.appending(path: "Notebook")) {
        files = NotebookFiles(folder: folder)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: files.indexURL.path) {
                let data = try Data(contentsOf: files.indexURL)
                switch try NotebookMigration.format(of: data) {
                case .v1:
                    try migrate(data)
                case .v2:
                    book = try JSONDecoder().decode(Notebook.self, from: data)
                    // Хвости перерваного кроку 5 міграції; якщо не вийде, спробуємо наступного разу.
                    try? files.sweepLegacyJPEGs()
                case .newer:
                    loadError = "Блокнот створено новішою версією застосунку."
                    return
                }
            }
        } catch {
            loadError = error.localizedDescription
            return
        }
        if !book.seeded { seed() }
    }

    /// Перехід з v1: копія `notebook.v1.json` → фото в `scans/` → нові PDF → атомарний запис v2 → видалення старих фото.
    /// Збій до запису v2 лишає `notebook.json` v1 недоторканим, і наступний запуск повторює все спочатку.
    private func migrate(_ data: Data) throws {
        let result = try NotebookMigration.migrate(v1Data: data)
        let afterIndex = result.ops.firstIndex { op in
            if case .writeIndex = op { return true }
            return false
        }.map { $0 + 1 } ?? result.ops.count
        try files.perform(Array(result.ops[..<afterIndex])) {
            for page in result.notebook.pages where result.rerender.contains(page.id) {
                guard let sheet = page.sheet else { continue }
                try PDFRenderer.pdf(sheet: sheet).write(to: files.cleanURL(page.id), options: .atomic)
            }
        }
        book = result.notebook
        // Крок 5 не критичний: зайві фото в корені прибере `sweepLegacyJPEGs()` під час наступного запуску.
        try? files.perform(Array(result.ops[afterIndex...]))
    }

    private func seed() {
        do {
            for item in StarterPages.load() {
                try item.pdf.write(to: files.cleanURL(item.page.id), options: .atomic)
                book.pages.append(item.page)
            }
            book.seeded = true
            try save()
        } catch {
            alert = "Не вдалося додати стартові аркуші: \(error.localizedDescription)"
        }
    }

    // MARK: Файли

    private func save() throws {
        guard loadError == nil else { return }
        try book.encoded().write(to: files.indexURL, options: .atomic)
    }

    private func saveOrAlert() {
        do { try save() } catch { alert = "Не вдалося зберегти блокнот: \(error.localizedDescription)" }
    }

    func document(for page: Page, original: Bool) -> PDFDocument? {
        if page.hasClean, !original { return PDFDocument(url: files.cleanURL(page.id)) }
        var seen = Set<Scan.ID>()
        let images = page.sources.map(\.scanID).filter { seen.insert($0).inserted }
            .compactMap { UIImage(contentsOfFile: files.scanURL($0).path) }
        guard !images.isEmpty else { return nil }
        return PDFDocument(data: PDFRenderer.pdf(images: images))
    }

    // MARK: Сторінки

    func page(_ id: Page.ID?) -> Page? {
        let target = id.map { redirect[$0] ?? $0 }
        return book.pages.first { $0.id == target }
    }

    private func update(_ id: Page.ID, _ change: (inout Page) -> Void) {
        guard let index = book.pages.firstIndex(where: { $0.id == id }) else { return }
        change(&book.pages[index])
        saveOrAlert()
    }

    /// Додає фото одним пакетом: на кожне фото скан і сторінку-заглушку. Якщо ключ збережено,
    /// одразу перемальовує їх на А4; скан з K п'єсами стає K сторінками.
    @discardableResult
    func add(_ images: [UIImage]) -> Page.ID? {
        var added: [Page.ID] = []
        let importID = UUID()
        do {
            for image in images {
                guard let jpeg = image.notebookJPEG() else { continue }
                let scan = Scan(importID: importID, importIndex: added.count)
                try files.writeScan(jpeg, id: scan.id)
                book.scans.append(scan)
                let page = Page(title: "Сторінка \(book.pages.count + 1)", sources: [ScanRef(scanID: scan.id, pieceIndex: 0, systems: nil)])
                book.pages.append(page)
                added.append(page.id)
            }
            try save()
        } catch {
            alert = "Не вдалося зберегти фото: \(error.localizedDescription)"
        }
        if hasKey, !added.isEmpty {
            let ids = added
            Task { for id in ids { await recognize(id) } }
        }
        return added.first
    }

    func edit(_ id: Page.ID, title: String, tags: [String], note: String) {
        update(id) { page in
            let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty, title != page.title {
                page.title = title
                page.titleEdited = true
            }
            page.tags = tags
            page.note = note
        }
    }

    func move(from source: IndexSet, to destination: Int) {
        book.pages.move(fromOffsets: source, toOffset: destination)
        saveOrAlert()
    }

    /// Видаляє сторінку, її чистий аркуш і треки, а фото — лише коли на нього більше ніхто не посилається.
    func delete(_ id: Page.ID) {
        // Без прочитаного блокнота кожен скан здавався б зайвим.
        guard loadError == nil, let page = page(id) else { return }
        let id = page.id
        redirect = redirect.filter { $0.value != id }
        book.pages.removeAll { $0.id == id }
        book.dropUnreferencedScans()
        failures[id] = nil
        do {
            try save()
            // Файли — після запису індексу: збій лишить зайвий файл, а не посилання на відсутній.
            try? files.removeUnreferencedScans(in: book)
            try? FileManager.default.removeItem(at: files.cleanURL(id))
            for track in page.backtracks {
                try? FileManager.default.removeItem(at: files.audioURL(track.id, ext: track.fileExtension))
            }
        } catch {
            alert = "Не вдалося видалити сторінку: \(error.localizedDescription)"
        }
    }

    // MARK: Розпізнавання

    func setKey(_ key: String?) {
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        if !Keychain.save(trimmed) { alert = "Не вдалося зберегти ключ." }
        hasKey = Keychain.apiKey != nil
    }

    /// Повертає сторінку, яку тепер показувати замість `id`: хвіст, якщо весь скан заглушки до нього дописався.
    @discardableResult
    func recognize(_ id: Page.ID, correction: String? = nil) async -> Page.ID? {
        let id = redirect[id] ?? id
        guard let page = page(id), let source = page.sources.first, !working.contains(id), let key = Keychain.apiKey else { return nil }
        working.insert(id)
        failures[id] = nil
        // Дає трохи часу завершити, якщо застосунок згорнули.
        let background = UIApplication.shared.beginBackgroundTask()
        defer {
            working.remove(id)
            UIApplication.shared.endBackgroundTask(background)
        }
        do {
            let jpeg = try Data(contentsOf: files.scanURL(source.scanID))
            // Фото — лише перший скан, тож і виправляємо лише його частину склеєної композиції.
            let sheet = try await Recognizer.sheet(jpeg: jpeg, key: key, current: correction == nil ? nil : Stitcher.firstPart(of: page), correction: correction)
            guard let current = self.page(id), let index = book.pages.firstIndex(where: { $0.id == id }) else { return nil } // видалили, поки чекали
            if current.piece == nil {
                // Заглушка стає K композиціями на тому самому місці змісту; перша зберігає її id. Перша п'єса,
                // що продовжує попередній скан того самого імпорту, дописується до його останньої композиції.
                let result: StitchResult
                if let scan = book.scan(source.scanID) {
                    result = Stitcher.attach(sheet, scan: scan, placeholder: current, previousTail: Stitcher.previousTail(for: scan, in: book))
                } else {
                    result = StitchResult(updatedTail: nil, newPages: Page.pages(from: sheet, scan: source.scanID, replacing: current))
                }
                for page in result.newPages + [result.updatedTail].compactMap({ $0 }) {
                    if let clean = page.sheet { try PDFRenderer.pdf(sheet: clean).write(to: files.cleanURL(page.id), options: .atomic) }
                }
                book.pages.replaceSubrange(index...index, with: result.newPages)
                var shown = id
                if let tail = result.updatedTail, let at = book.pages.firstIndex(where: { $0.id == tail.id }) {
                    book.pages[at] = tail
                    if result.newPages.isEmpty {
                        redirect[id] = tail.id
                        shown = tail.id
                    }
                }
                saveOrAlert()
                revision += 1
                return shown
            } else {
                // Повторне читання вже розпізнаної композиції: беремо її п'єсу з відповіді. Склеєна композиція
                // міняє лише частину з першого скана, дописане з наступних фото лишається.
                let target = sheet.pieces.count > 1 && sheet.pieces.indices.contains(source.pieceIndex) ? source.pieceIndex : 0
                guard sheet.pieces.indices.contains(target) else {
                    failures[id] = "Claude не знайшов нот на фото."
                    return nil
                }
                let reread = Stitcher.reread(current, piece: sheet.pieces[target], questions: sheet.questions)
                if let clean = reread.sheet { try PDFRenderer.pdf(sheet: clean).write(to: files.cleanURL(id), options: .atomic) }
                update(id) { $0 = reread }
            }
            revision += 1
            return id
        } catch {
            failures[id] = error.localizedDescription
            return nil
        }
    }

    // MARK: Експорт

    func export(_ page: Page, original: Bool) -> URL? {
        guard let data = document(for: page, original: original)?.dataRepresentation() else { return nil }
        return write(data, name: page.title)
    }

    func exportBook() -> URL? {
        let items = book.pages.compactMap { page in document(for: page, original: false).map { (title: page.title, document: $0) } }
        return PDFRenderer.book(items).flatMap { write($0, name: "Мої ноти") }
    }

    private func write(_ data: Data, name: String) -> URL? {
        let safe = String(name.map { "/:\\".contains($0) ? "-" : $0 }.prefix(80))
        let url = URL.temporaryDirectory.appending(path: "\(safe).pdf")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            alert = "Не вдалося підготувати PDF: \(error.localizedDescription)"
            return nil
        }
    }
}
