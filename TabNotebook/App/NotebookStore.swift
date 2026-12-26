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

    private let folder: URL
    private var indexURL: URL { folder.appending(path: "notebook.json") }

    init(folder: URL = .documentsDirectory.appending(path: "Notebook")) {
        self.folder = folder
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: indexURL.path) {
                book = try JSONDecoder().decode(Notebook.self, from: Data(contentsOf: indexURL))
            }
        } catch {
            loadError = error.localizedDescription
            return
        }
        if !book.seeded { seed() }
    }

    private func seed() {
        do {
            for item in StarterPages.load() {
                try item.pdf.write(to: cleanURL(item.page.id), options: .atomic)
                book.pages.append(item.page)
            }
            book.seeded = true
            try save()
        } catch {
            alert = "Не вдалося додати стартові аркуші: \(error.localizedDescription)"
        }
    }

    // MARK: Файли

    func originalURL(_ id: Page.ID) -> URL { folder.appending(path: "\(id.uuidString).jpg") }
    func cleanURL(_ id: Page.ID) -> URL { folder.appending(path: "\(id.uuidString).pdf") }

    private func save() throws {
        guard loadError == nil else { return }
        try JSONEncoder().encode(book).write(to: indexURL, options: .atomic)
    }

    private func saveOrAlert() {
        do { try save() } catch { alert = "Не вдалося зберегти блокнот: \(error.localizedDescription)" }
    }

    func document(for page: Page, original: Bool) -> PDFDocument? {
        if page.hasClean, !original { return PDFDocument(url: cleanURL(page.id)) }
        guard page.hasOriginal, let image = UIImage(contentsOfFile: originalURL(page.id).path) else { return nil }
        return PDFDocument(data: PDFRenderer.pdf(image: image))
    }

    // MARK: Сторінки

    func page(_ id: Page.ID?) -> Page? { book.pages.first { $0.id == id } }

    private func update(_ id: Page.ID, _ change: (inout Page) -> Void) {
        guard let index = book.pages.firstIndex(where: { $0.id == id }) else { return }
        change(&book.pages[index])
        saveOrAlert()
    }

    /// Додає фото як нові сторінки. Якщо ключ збережено, одразу перемальовує їх на А4.
    @discardableResult
    func add(_ images: [UIImage]) -> Page.ID? {
        var added: [Page.ID] = []
        do {
            for image in images {
                guard let jpeg = image.notebookJPEG() else { continue }
                let page = Page(title: "Сторінка \(book.pages.count + 1)", hasOriginal: true)
                try jpeg.write(to: originalURL(page.id), options: .atomic)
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

    func delete(_ id: Page.ID) {
        book.pages.removeAll { $0.id == id }
        failures[id] = nil
        do {
            try save()
            try? FileManager.default.removeItem(at: originalURL(id))
            try? FileManager.default.removeItem(at: cleanURL(id))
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

    func recognize(_ id: Page.ID, correction: String? = nil) async {
        guard let page = page(id), page.hasOriginal, !working.contains(id), let key = Keychain.apiKey else { return }
        working.insert(id)
        failures[id] = nil
        // Дає трохи часу завершити, якщо застосунок згорнули.
        let background = UIApplication.shared.beginBackgroundTask()
        defer {
            working.remove(id)
            UIApplication.shared.endBackgroundTask(background)
        }
        do {
            let jpeg = try Data(contentsOf: originalURL(id))
            let sheet = try await Recognizer.sheet(jpeg: jpeg, key: key, current: correction == nil ? nil : page.sheet, correction: correction)
            guard self.page(id) != nil else { return } // видалили, поки чекали
            try PDFRenderer.pdf(sheet: sheet).write(to: cleanURL(id), options: .atomic)
            update(id) { $0.apply(sheet) }
            revision += 1
        } catch {
            failures[id] = error.localizedDescription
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
