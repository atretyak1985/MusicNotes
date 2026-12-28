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
    /// Попередження після ручної правки чи повторного розпізнавання (відкинуті цикли). Показує `PageView`.
    var notice: String?
    private(set) var working: Set<Page.ID> = []
    private(set) var failures: [Page.ID: String] = [:]
    private(set) var hasKey = Keychain.apiKey != nil
    /// Згода надсилати фото до Anthropic. Лише на цьому пристрої; після перевстановлення питаємо знову.
    private(set) var consented = UserDefaults.standard.bool(forKey: "claudeConsent")
    /// Сторінки, чиє розпізнавання чекає на відповідь у `ConsentView`.
    private(set) var awaitingConsent: [Page.ID] = []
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
                    // Аудіо без власника після збою між копією й записом індексу (SC-23, інваріант 3).
                    try? files.removeUnreferencedAudio(in: book)
                case .newer:
                    loadError = "Блокнот створено новішою версією застосунку."
                    return
                }
            }
        } catch {
            loadError = error.localizedDescription
            return
        }
        if book.seeded { applyStarterNotes() } else { seed() }
        applyStarterTracks()
    }

    /// Блокноти, створені до появи нот у стартових аркушах. Збій до запису індексу нічого не втрачає:
    /// наступний запуск намалює ті самі PDF ще раз.
    private func applyStarterNotes() {
        var edited = book
        let changed = edited.applyStarterNotes(StarterPages.sheets())
        guard !changed.isEmpty else { return }
        do {
            try render(changed)
            try edited.encoded().write(to: files.indexURL, options: .atomic)
            book = edited
        } catch {
            alert = "Не вдалося оновити стартові аркуші: \(error.localizedDescription)"
        }
    }

    /// Копії без запису індексу прибере `removeUnreferencedAudio` під час наступного запуску, і спроба повториться.
    private func applyStarterTracks() {
        guard book.seeded else { return }
        var edited = book
        let added = edited.applyStarterTracks(StarterPages.tracks())
        guard edited != book else { return }
        do {
            for (track, file) in added {
                guard let source = StarterPages.trackURL(file) else { continue }
                try files.copyAudio(from: source, for: track)
            }
            try edited.encoded().write(to: files.indexURL, options: .atomic)
            book = edited
        } catch {
            alert = "Не вдалося додати бектреки: \(error.localizedDescription)"
        }
    }

    private func render(_ pages: [Page]) throws {
        for page in pages {
            guard let sheet = page.sheet else { continue }
            try PDFRenderer.pdf(sheet: sheet).write(to: files.cleanURL(page.id), options: .atomic)
        }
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
            let starters = StarterPages.load()
            try render(starters)
            book.pages += starters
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

    /// `tempo == nil` лишає темп як є; інше значення, відмінне від поточного, іде через `setTempo` (перемальовує PDF).
    func edit(_ id: Page.ID, title: String, tags: [String], note: String, tempo: Int? = nil) {
        update(id) { page in
            let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty, title != page.title {
                page.title = title
                page.titleEdited = true
            }
            page.tags = tags
            page.note = note
        }
        if let tempo, let current = page(id)?.piece?.tempo, Playback.clampedTempo(tempo) != current {
            setTempo(id, bpm: tempo)
        }
    }

    // MARK: Перенесення між пристроями

    /// Увесь блокнот одним файлом для AirDrop, «Файлів» чи месенджера.
    func exportArchive() async throws -> URL {
        let book = book, files = files
        let date = Date.now.formatted(.iso8601.year().month().day())
        let url = URL.temporaryDirectory.appending(path: "\(Theme.appName) \(date).\(NotebookTransfer.fileExtension)")
        try await Task.detached { try NotebookTransfer.export(book, from: files, to: url) }.value
        return url
    }

    func openArchive(_ url: URL) async throws -> ImportedNotebook {
        try await Task.detached {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            return try NotebookTransfer.open(url)
        }.value
    }

    /// `replacing` ставить блокнот з файлу замість тутешнього, інакше його сторінки додаються в кінець.
    /// Файли → індекс → прибирання зайвого, тож збій посередині лишає тутешній блокнот робочим.
    /// - Returns: скільки сторінок додано.
    @discardableResult
    func importArchive(_ imported: ImportedNotebook, replacing: Bool) throws -> Int {
        guard loadError == nil else { return 0 }
        var edited = replacing ? imported.notebook : book
        let added = replacing ? (pages: edited.pages, scans: edited.scans) : edited.merge(imported.notebook)
        edited.seeded = true
        try NotebookTransfer.copyFiles(of: added.pages, scans: added.scans, from: imported.files, to: files)
        try render(added.pages.filter { $0.hasClean && !FileManager.default.fileExists(atPath: files.cleanURL($0.id).path) })
        try edited.encoded().write(to: files.indexURL, options: .atomic)
        let kept = Set(edited.pages.map(\.id)), old = book.pages
        book = edited
        failures = [:]
        redirect = [:]
        revision += 1
        if replacing {
            for page in old where !kept.contains(page.id) { try? FileManager.default.removeItem(at: files.cleanURL(page.id)) }
            try? files.removeUnreferencedScans(in: book)
            try? files.removeUnreferencedAudio(in: book)
        }
        discard(imported)
        return added.pages.count
    }

    /// Видаляє тимчасову теку розпакованого файлу.
    func discard(_ imported: ImportedNotebook) { try? FileManager.default.removeItem(at: imported.files.folder) }

    /// «Усе правильно»: питання Claude звірено з рукописом, тож воно більше не показується.
    func settleQuestion(_ id: Page.ID, _ question: String) {
        update(id) { page in
            if let index = page.questions.firstIndex(of: question) { page.questions.remove(at: index) }
        }
    }

    // MARK: Темп і цикли

    /// Темп від користувача (D-7): друкується на аркуші, тож PDF перемальовується, а `revision` росте.
    /// Повторне розпізнавання цей темп не змінює. Той самий темп, уже позначений `user`, нічого не робить.
    func setTempo(_ id: Page.ID, bpm: Int) {
        guard let index = book.pages.firstIndex(where: { $0.id == id }), let piece = book.pages[index].piece else { return }
        guard piece.tempo != Playback.clampedTempo(bpm) || piece.tempoSource != .user else { return }
        var edited = book
        edited.pages[index].setTempo(bpm)
        commit(edited, PageEdit(rerender: [id], removed: [], droppedLoops: [], droppedScans: []), failure: "Не вдалося змінити темп")
    }

    /// Зберігає виділені такти циклом з назвою (D-8). `nil`, якщо назва порожня чи такти поза п'єсою.
    @discardableResult
    func saveLoop(_ id: Page.ID, name: String, bars: ClosedRange<Int>, ramp: TempoRamp? = nil) -> LoopRange? {
        var saved: LoopRange?
        update(id) { saved = $0.addLoop(name: name, firstBar: bars.lowerBound, lastBar: bars.upperBound, ramp: ramp) }
        return saved
    }

    func renameLoop(_ id: Page.ID, loop: LoopRange.ID, to name: String) {
        update(id) { $0.renameLoop(loop, to: name) }
    }

    func setRamp(_ id: Page.ID, loop: LoopRange.ID, _ ramp: TempoRamp) {
        update(id) { $0.setRamp(ramp, loop: loop) }
    }

    func deleteLoop(_ id: Page.ID, loop: LoopRange.ID) {
        update(id) { $0.removeLoop(loop) }
    }

    // MARK: Бектреки (D-9, D-11)

    enum TrackImport {
        case added(Backtrack), duplicate(Backtrack), failed
    }

    /// Файл треку для програвача.
    func audioURL(_ track: Backtrack) -> URL { files.audioURL(track) }

    /// Копіює вибраний у «Файлах» трек у `audio/<id>.<ext>` і додає його до сторінки: назва — ім'я файлу
    /// без розширення, темп — темп композиції, початок нот не задано. Перший трек стає активним.
    /// Якщо індекс не записався, копія видаляється, щоб не лишити файл без власника.
    /// Файл, який на сторінці вже є, не додається, поки не викликати з `again`.
    func importBacktrack(_ id: Page.ID, url: URL, again: Bool = false) -> TrackImport {
        guard loadError == nil, let index = book.pages.firstIndex(where: { $0.id == id }) else { return .failed }
        let ext = url.pathExtension.lowercased()
        guard Backtrack.fileExtensions.contains(ext) else {
            alert = "Цей формат не підтримується. Підходять файли mp3, m4a, wav і aac."
            return .failed
        }
        let bpm = book.pages[index].piece.map(Playback.effectiveTempo(piece:)) ?? Playback.defaultTempo
        let name = url.deletingPathExtension().lastPathComponent
        let track = Backtrack(name: name.isEmpty ? "Трек" : name, fileExtension: ext, offsetSeconds: 0, bpm: Double(bpm))
        // Файл з «Файлів» доступний лише між start/stop, інакше копіювання падає з помилкою доступу.
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        if !again, let same = files.duplicate(of: url, in: book.pages[index]) { return .duplicate(same) }
        do {
            try files.copyAudio(from: url, for: track)
        } catch {
            alert = "Не вдалося додати трек: \(error.localizedDescription)"
            return .failed
        }
        let previous = book
        book.pages[index].addBacktrack(track)
        do {
            try save()
        } catch {
            book = previous
            try? files.removeAudio(track, unusedIn: book)
            alert = "Не вдалося зберегти трек: \(error.localizedDescription)"
            return .failed
        }
        return .added(track)
    }

    /// Прибирає трек зі сторінки, а після запису індексу — його файл. Активний трек скидає вибір на «Без треку».
    func deleteBacktrack(_ id: Page.ID, track: Backtrack.ID) {
        guard loadError == nil, let index = book.pages.firstIndex(where: { $0.id == id }) else { return }
        let previous = book
        guard let removed = book.pages[index].removeBacktrack(track) else { return }
        do {
            try save()
        } catch {
            book = previous
            alert = "Не вдалося видалити трек: \(error.localizedDescription)"
            return
        }
        try? files.removeAudio(removed, unusedIn: book)
    }

    /// `nil` — «Без треку».
    func setActiveBacktrack(_ id: Page.ID, track: Backtrack.ID?) {
        update(id) { $0.setActiveBacktrack(track) }
    }

    func renameBacktrack(_ id: Page.ID, track: Backtrack.ID, to name: String) {
        update(id) { $0.renameBacktrack(track, to: name) }
    }

    /// Зберігає вирівнювання з `TrackStartView`.
    func alignBacktrack(_ id: Page.ID, to track: Backtrack) {
        update(id) { $0.align(track.id, bpm: track.bpm, offset: track.offsetSeconds, startIsSet: track.startIsSet) }
    }

    func setPlaysIntro(_ id: Page.ID, track: Backtrack.ID, _ value: Bool) {
        update(id) { $0.setPlaysIntro(track, value) }
    }

    func toggle(_ mark: PageMark, _ id: Page.ID) {
        update(id) { $0.set(mark, !$0.has(mark)) }
    }

    /// Для порядку в «На навчанні» й «Обрані». Невдалий запис тут не варто показувати: ноти не змінилися.
    func opened(_ id: Page.ID?) {
        guard let id = page(id)?.id, let index = book.pages.firstIndex(where: { $0.id == id }) else { return }
        book.pages[index].openedAt = Date()
        try? save()
    }

    /// Дописує зігране у щоденник. Невдалий запис не показуємо: посеред гри це лише заважало б, а час збережеться з наступним.
    func practiced(_ id: Page.ID, seconds: Int, tempo: Int?) {
        guard loadError == nil, let id = page(id)?.id else { return }
        book.practiced(id, seconds: seconds, tempo: tempo, day: PracticeDay.key(.now))
        try? save()
    }

    func move(from source: IndexSet, to destination: Int) {
        book.pages.move(fromOffsets: source, toOffset: destination)
        saveOrAlert()
    }

    /// Видаляє сторінку, її чистий аркуш і треки, а фото — лише коли на нього більше ніхто не посилається.
    func delete(_ id: Page.ID) {
        // Без прочитаного блокнота кожен скан здавався б зайвим.
        guard loadError == nil, let id = page(id)?.id else { return }
        let previous = book
        book.removePage(id)
        do {
            try save()
        } catch {
            book = previous
            alert = "Не вдалося видалити сторінку: \(error.localizedDescription)"
            return
        }
        redirect = redirect.filter { $0.value != id }
        failures[id] = nil
        // Файли — після запису індексу: збій лишить зайвий файл, а не посилання на відсутній.
        try? files.removeUnreferencedScans(in: book)
        try? FileManager.default.removeItem(at: files.cleanURL(id))
        try? files.removeUnreferencedAudio(in: book)
    }

    // MARK: Розпізнавання

    func setKey(_ key: String?) {
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines)
        if !Keychain.save(trimmed) { alert = "Не вдалося зберегти ключ." }
        hasKey = Keychain.apiKey != nil
    }

    func setConsent(_ allowed: Bool) {
        consented = allowed
        UserDefaults.standard.set(allowed, forKey: "claudeConsent")
    }

    /// Відповідь на `ConsentView`: після «Дозволити» розпізнає сторінки, що чекали, після «Не зараз» лишає їх фотографіями.
    func answerConsent(_ allowed: Bool) {
        setConsent(allowed)
        let ids = awaitingConsent
        awaitingConsent = []
        if allowed { Task { for id in ids { await recognize(id) } } }
    }

    /// Єдине місце, звідки фото йде до Claude: без згоди лише запам'ятовує сторінку й нічого не надсилає.
    /// Повертає сторінку, яку тепер показувати замість `id`: хвіст, якщо весь скан заглушки до нього дописався.
    @discardableResult
    func recognize(_ id: Page.ID, correction: String? = nil) async -> Page.ID? {
        let id = redirect[id] ?? id
        guard let page = page(id), let source = page.sources.first, !working.contains(id), let key = Keychain.apiKey else { return nil }
        guard consented else {
            if !awaitingConsent.contains(id) { awaitingConsent.append(id) }
            return nil
        }
        working.insert(id)
        failures[id] = nil
        // Дає трохи часу завершити, якщо застосунок згорнули.
        let background = UIApplication.shared.beginBackgroundTask()
        defer {
            working.remove(id)
            UIApplication.shared.endBackgroundTask(background)
        }
        do {
            let sheet: Sheet
            let target = page.recognitionTarget
            if page.piece == nil {
                // Заглушка: перше читання одного фото, далі як під час імпорту.
                sheet = try await Recognizer.sheet(jpeg: try Data(contentsOf: files.scanURL(source.scanID)), key: key)
            } else {
                // Розпізнана композиція: усі її фото в порядку рядків і ціль, щоб Claude переписав лише її.
                let images = try page.scanOrder.map { try Data(contentsOf: files.scanURL($0)) }
                sheet = try await Recognizer.sheet(images: images, target: target, key: key,
                                                   current: correction == nil ? nil : page.sheet, correction: correction)
            }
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
                // Повторне читання композиції з усіх її фото змінює лише її, навіть якщо ці фото ділять інші сторінки.
                var edited = book
                let dropped = try edited.reRecognize(id, sheet: sheet, target: target)
                if let clean = edited.pages[index].sheet { try PDFRenderer.pdf(sheet: clean).write(to: files.cleanURL(id), options: .atomic) }
                book = edited
                saveOrAlert()
                announce(dropped) { "Цикл «\($0)» виходив за кінець п'єси після повторного розпізнавання й видалений." }
            }
            revision += 1
            return id
        } catch {
            failures[id] = error.localizedDescription
            return nil
        }
    }

    // MARK: Об'єднати й розділити

    /// «Об'єднати з наступною»: миттєво, без Claude. Скани другої сторінки переходять до першої, її PDF видаляється.
    func merge(_ id: Page.ID) {
        guard let next = book.pages.firstIndex(where: { $0.id == id }).map({ $0 + 1 }), book.pages.indices.contains(next) else { return }
        let nextID = book.pages[next].id
        // Розпізнавання, що вже йде, записало б результат у сторінку, якої більше немає.
        guard !working.contains(id), !working.contains(nextID) else { return }
        var edited = book
        guard let change = edited.merge(id) else { return }
        guard commit(edited, change, failure: "Не вдалося об'єднати сторінки") else { return }
        redirect = redirect.mapValues { $0 == nextID ? id : $0 }
        failures[nextID] = nil
    }

    /// «Розділити» перед рядком `system + 1`: друга частина стає наступною сторінкою змісту.
    func split(_ id: Page.ID, atSystem system: Int) {
        guard !working.contains(id) else { return }
        var edited = book
        guard let change = edited.split(id, atSystem: system) else { return }
        guard commit(edited, change, failure: "Не вдалося розділити сторінку") else { return }
        announce(change.droppedLoops) { "Цикл «\($0)» охоплював межу розділення й видалений." }
    }

    /// Малює нові PDF, записує індекс, а вже потім прибирає файли зниклих сторінок і скани без посилань.
    /// Якщо запис не вдався, блокнот і PDF повертаються до попереднього стану.
    @discardableResult
    private func commit(_ edited: Notebook, _ change: PageEdit, failure: String) -> Bool {
        guard loadError == nil else { return false }
        let previous = book
        do {
            for id in change.rerender {
                guard let sheet = edited.pages.first(where: { $0.id == id })?.sheet else { continue }
                try PDFRenderer.pdf(sheet: sheet).write(to: files.cleanURL(id), options: .atomic)
            }
            book = edited
            try save()
        } catch {
            book = previous
            for id in change.rerender {
                if let sheet = previous.pages.first(where: { $0.id == id })?.sheet {
                    try? PDFRenderer.pdf(sheet: sheet).write(to: files.cleanURL(id), options: .atomic)
                } else {
                    try? FileManager.default.removeItem(at: files.cleanURL(id))
                }
            }
            alert = "\(failure): \(error.localizedDescription)"
            return false
        }
        for id in change.removed { try? FileManager.default.removeItem(at: files.cleanURL(id)) }
        try? files.removeUnreferencedScans(in: book)
        // Об'єднання й розділення переносять треки, а не видаляють; перевірка лише ловить сиріт (SC-23).
        try? files.removeUnreferencedAudio(in: book)
        revision += 1
        return true
    }

    /// Одне попередження на кожен відкинутий цикл.
    private func announce(_ loops: [LoopRange], _ message: (String) -> String) {
        guard !loops.isEmpty else { return }
        notice = loops.map { message($0.name) }.joined(separator: "\n")
    }

    // MARK: Експорт

    func export(_ page: Page, original: Bool) -> URL? {
        guard let data = document(for: page, original: original)?.dataRepresentation() else { return nil }
        return write(data, name: page.title)
    }

    func exportBook() -> URL? {
        let items = book.pages.compactMap { page in document(for: page, original: false).map { (title: page.title, document: $0) } }
        return PDFRenderer.book(items).flatMap { write($0, name: Theme.appName) }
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
