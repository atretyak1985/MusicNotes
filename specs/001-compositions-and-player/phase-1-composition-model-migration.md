# Phase 1 — Модель композицій, сховище сканів і міграція v1→v2
Status: Pending
**Covers:** SC-1, SC-3, SC-6, SC-7, SC-28
**Repo:** `MusicNotes` · **Branch:** `feat/composition-model` · **Depends on:** — · **Estimate:** 1.5d
**Depends on decisions:** D-1, D-9, D-10
**Verify:** strict
**Review:** on
**Effort:** high
**Quality:** strict — D-10 (migration, data deletion)

## In plain words

Зараз сторінка блокнота — це одне фото, тож кілька вправ з одного фото злипаються в один аркуш. Ця фаза змінює саму основу: сторінка стає однією п'єсою, яка лише посилається на фото, а одне фото можуть ділити кілька сторінок. Наявний блокнот під час першого запуску переходить на новий лад без втрати фото, назв, тегів і нотаток, а старий файл лишається резервною копією. Після фази фото з двома вправами дає дві сторінки, а фото видаляється лише разом з останньою сторінкою, якій воно потрібне.

## Goal

`Page` стає композицією з `piece: Piece?`, `questions`, `sources: [ScanRef]`, `loops`, `backtracks`, `activeBacktrackID` (див. `specs/001-compositions-and-player/data-model.md`). `Notebook` отримує `version = 2` і `scans`. Фото лежать у `scans/<scanId>.jpg`. Блокнот v1 мігрує за `contracts/notebook-json-v2.md` чистою функцією Core з файловими операціями, що виконуються в безпечному порядку. Розпізнаний скан із K п'єсами дає K сторінок (без склеювання між сканами, це фаза 2). Видалення сторінки видаляє скан, коли на нього більше ніхто не посилається.

## Out of scope

- Без змін у `ClaudeProtocol.schema`, `instructions` і `body` (фази 2–3).
- Без склеювання п'єс між сканами й без «Об'єднати»/«Розділити» (фази 2–3).
- Без плеєра, `ScoreLayout`, Timeline чи аудіо (фази 4–7).
- Без UI для циклів, бектреків і темпу. Поля `loops`/`backtracks` лише зберігаються й мігрують порожніми.
- Без змін у `TabNotebook.xcodeproj/project.pbxproj` і `Package.swift`.

## Files to Create / Files to Modify

Create:
- `TabNotebook/Core/Migration.swift`: `NotebookMigration.migrate(v1Data:) throws -> MigrationResult { notebook, ops: [FileOp], rerender: [Page.ID] }` і приватні типи декодування v1.
- `TabNotebook/Core/NotebookFiles.swift`: `FileOp` (`copy(from:to:)`, `writeIndex(Data)`, `remove(String)`), `NotebookFiles(folder:)` з `scanURL(_:)`, `cleanURL(_:)`, `audioURL(_:ext:)`, `perform(_ ops:)`, `removeUnreferencedScans(in:)`, `sweepLegacyJPEGs()`. Лише Foundation.
- `TabNotebook/Core/Loops.swift`: `LoopRange`.
- `TabNotebook/Core/Backtrack.swift`: `Backtrack` (лише поля, без відображення часу).
- `Tests/CoreTests/MigrationTests.swift`, `Tests/CoreTests/NotebookFilesTests.swift`, `Tests/Fixtures/notebook-v1.json`.

Modify:
- `TabNotebook/Core/Notebook.swift`: `Page`, `ScanRef`, `Scan`, `Notebook`; `Page.pages(from sheet:, scan:, replacing:)` → K сторінок.
- `TabNotebook/App/NotebookStore.swift`: init (міграція), `add`, `delete`, `document`, `recognize`, `originalURL` → скани.
- `TabNotebook/App/PDFRenderer.swift`: `pdf(images: [UIImage])` для «Рукопис» з кількох фото.
- `Tests/CoreTests/CoreTests.swift`: лише `testRecognitionKeepsEditedTitle` і `testNotebookRoundTrip` переводяться на новий API, наміри тестів зберігаються.

## Implementation Details

- `Page` зберігає `init(id:title:titleEdited:createdAt:tags:note:hasClean:piece:questions:sources:knownChords:knownTempos:)`. Виклик зі `StarterPages.swift:33` має компілюватися без змін. Обчислювані поля: `hasOriginal = !sources.isEmpty`, `sheet: Sheet? { piece.map { Sheet(pieces: [$0], questions: questions) } }`, `chords`, `tempos`, `barCount`. Завдяки цьому `PageView.swift:49,59,82,169` не змінюються.
- `Page.apply(piece:questions:)` замінює `apply(_ sheet:)`: `title = piece.title`, якщо `!titleEdited` і назва непорожня.
- `Page.pages(from sheet:, scan:, replacing placeholder:) -> [Page]`: K п'єс → K сторінок. Перша сторінка бере `id`, теги й нотатку заглушки, решта отримують нові `UUID`. Кожна сторінка має `sources = [ScanRef(scanID, pieceIndex: i, systems: 0..<n)]`.
- Декодування `Notebook`: немає `version` і є `pages[*].sheet`/`hasOriginal` → `NotebookStore` викликає `NotebookMigration`. `version > 2` → `loadError`.
- Міграція йде таблицею з контракту (N == 1, N > 1 з `titleEdited` і без, без `sheet`, стартові PDF). Порядок `ops`: copy `notebook.json` → `notebook.v1.json` (лише якщо копії немає) → copy jpg → `scans/` → (Store рендерить `rerender` PDF через `PDFRenderer.pdf(sheet:)`) → `writeIndex` (атомарно) → remove старі jpg.
- `NotebookStore.init`: якщо v2 прочитано, викликає `NotebookFiles.sweepLegacyJPEGs()` (видаляє `<id>.jpg` у корені, лише коли існує `scans/<id>.jpg`).
- `add(_ images:)`: на кожне фото створює один `Scan` (спільний `importID`, `importIndex` = позиція) + заглушку `Page(title: "Сторінка N", sources: [ScanRef(scan, 0, nil)])`. Після розпізнавання `recognize` замінює заглушку на `Page.pages(from:...)` у тому самому місці змісту.
- `delete(id)`: прибирає сторінку, потім `removeUnreferencedScans` видаляє `Scan` + файл без посилань, а потім `<id>.pdf` і `audio/<bt>.<ext>` її треків.
- `document(for:original:)`: якщо `original`, повертає PDF з усіх `sources` у порядку (`PDFRenderer.pdf(images:)`).
- Тести мають ідентифікатори SC у назвах, наприклад `testSC6_migratesThreeKindsOfPages`, `testSC7_interruptedMigrationLeavesV1Intact`, `testSC3_sharedScanDeletedWithLastPage`, `testSC1_twoPiecesGiveTwoPages`, `testSC28_bookContentsListsEveryComposition` (зміст рахується через `ContentsLayout` за титулами сторінок).

## Copy-paste Agent Prompt

```
Repo: MusicNotes, work on your run branch.
Spec (read first): specs/001-compositions-and-player/spec.md — SC-1, SC-3, SC-6, SC-7, SC-28; specs/001-compositions-and-player/README.md (Decisions, Architecture decisions 1–4, 14).
Contracts: specs/001-compositions-and-player/contracts/notebook-json-v2.md, specs/001-compositions-and-player/data-model.md.
Read first for conventions: TabNotebook/Core/Notebook.swift, TabNotebook/Core/Score.swift, TabNotebook/App/NotebookStore.swift, TabNotebook/App/StarterPages.swift, Tests/CoreTests/CoreTests.swift.

Tasks:
1. Write the tests first, named with the SC id they prove (testSC6_…, testSC7_…, testSC3_…, testSC1_…, testSC28_…), plus the fixture Tests/Fixtures/notebook-v1.json with: a page with 3 pieces + tags + note, a page with 1 piece and titleEdited, a page with hasOriginal and no sheet, a starter page (hasClean, knownChords, no original).
2. Add LoopRange (Core/Loops.swift) and Backtrack (Core/Backtrack.swift) with the fields from data-model.md.
3. Rework Page/Notebook/ScanRef/Scan in Core/Notebook.swift as described in Implementation Details; keep the StarterPages init call compiling unchanged.
4. Implement Core/NotebookFiles.swift (FileOp + executor, Foundation only) and Core/Migration.swift exactly per the contract table and op order.
5. Wire NotebookStore: migration on init, Scan + placeholder in add, K pages after recognize, ref-counted delete, multi-photo original PDF; add PDFRenderer.pdf(images:).
6. Update only testRecognitionKeepsEditedTitle and testNotebookRoundTrip in CoreTests.swift to the new API, keeping their intent.

Verify (from the repo root):
swift test
xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build

TICK CONTRACT: at start flip `Status:` to `In progress` in specs/001-compositions-and-player/phase-1-composition-model-migration.md. The moment a task's verification passes, tick every Acceptance Criteria checkbox it satisfies in that doc, one edit per task, never batched. Do not tick or perform [LAND]/[MANUAL] items. When the last executable checkbox is ticked, fill `## Completion Report`: what shipped, commits, verification output, deviations, Blocked calls, Delegation cost, What would have made this cheaper, Decisions not in the doc (`- <what> — <file>:<line>`).

Report back: the commit list, the `swift test` summary line, the xcodebuild result line, and any deviation from the contract.
```

## Dependencies

- Немає попередніх фаз. Фази 2, 3, 8 і 9 будуються на цій моделі.

## Acceptance Criteria

- [ ] `Tests/CoreTests/MigrationTests.swift` містить `testSC6_` і `testSC7_`, і `swift test --filter MigrationTests` проходить
- [ ] `testSC6_`: сторінка v1 з 3 п'єсами дає 3 сторінки v2 з однаковими `tags`/`note` і `sources[0].scanID` = `id` v1; стартова сторінка зберігає `knownChords`, `knownTempos` і `hasClean`; фото без `sheet` дає 1 заглушку з `sources.count == 1`
- [ ] `testSC7_`: виконання `ops` без кроку `writeIndex` лишає `notebook.json` байт у байт рівним вихідному (`Data ==`), а повторна міграція дає той самий результат
- [ ] `Tests/CoreTests/NotebookFilesTests.swift` містить `testSC3_`: на тимчасовій теці скан зі спільним посиланням лишається після видалення першої сторінки й зникає після видалення другої (`FileManager.fileExists == false`)
- [ ] `testSC1_`: `Page.pages(from:)` для `Sheet` з 2 п'єсами повертає 2 сторінки, кожна з `piece.systems` своєї п'єси, а перша має `id` заглушки
- [ ] `testSC28_`: `ContentsLayout.pages(titles:starts:)` для блокнота з 3 композиціями після міграції містить 3 рядки назв
- [ ] `grep -c "hasOriginal: true" TabNotebook/App/NotebookStore.swift` повертає `0`
- [ ] `swift test` проходить повністю (усі наявні 13 тестів + нові)
- [ ] `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` закінчується рядком `** BUILD SUCCEEDED **`
- [x] [MANUAL] Розділ A (`quickstart.md`, SC-6, SC-7) пройдено на симуляторі iPhone 18 Pro з блокнотом, створеним збіркою з `main`
- [x] [LAND] PR фази злито в main

## Risks

- Blast radius: 13 callers in TabNotebook/App — TabNotebook/App/PageView.swift:36, :49, :54, :59, :82, :104, :169, :189; TabNotebook/App/RootView.swift:19, :87, :124, :132; TabNotebook/App/StarterPages.swift:33 (sources: rg; serena not connected in this session)
- Втрата фото, якщо порядок операцій порушено: старі jpg видаляються лише після атомарного запису v2, і це перевіряє `testSC7_`.
- Сторінка-заглушка має зберегти `id` після розпізнавання, інакше `selection` у `RootView.swift:20` втрачає відкриту сторінку.
- `Page.sheet` тепер обчислюване. Код, що присвоював `page.sheet = …`, має перейти на `apply(piece:questions:)`.

## Notes

- `research.md` стверджує, що нові файли треба вручну додавати в pbxproj, але проєкт використовує `PBXFileSystemSynchronizedRootGroup` (`project.pbxproj:16`), тож нічого додавати не треба.
- Зміни в `Tests/CoreTests/CoreTests.swift` дозволені лише для двох названих тестів, бо їхній API (`Page(title:sheet:)`, `apply(_ sheet:)`) зникає. Інші тести не чіпати.

## Guard

```yaml
kind: guard
protected_paths:
  - ".github/workflows/*.yml"
  - "TabNotebook.xcodeproj/project.pbxproj"
  - "Package.swift"
  - "TabNotebook/Core/ClaudeProtocol.swift"
  - "TabNotebook/Core/ScoreLayout.swift"
  - "Tests/Fixtures/sample.json"
  - "Tests/Fixtures/g-blues.json"
  - "Tests/Fixtures/all-marks.json"
stop_if:
  - out-of-scope change
  - protected path
  - access or login error
  - criterion impossible
  - a v1 field from contracts/notebook-json-v2.md cannot be mapped without losing data
```

## Forecast

```yaml
kind: prior
written_at: 2026-12-26T16:30:00Z
areas: [TabNotebook/Core, TabNotebook/App, Tests/CoreTests]
files: [TabNotebook/Core/Notebook.swift, TabNotebook/Core/Migration.swift, TabNotebook/Core/NotebookFiles.swift, TabNotebook/Core/Loops.swift, TabNotebook/Core/Backtrack.swift, TabNotebook/App/NotebookStore.swift, TabNotebook/App/PDFRenderer.swift, Tests/CoreTests/MigrationTests.swift, Tests/CoreTests/NotebookFilesTests.swift, Tests/CoreTests/CoreTests.swift, Tests/Fixtures/notebook-v1.json]
size_band: L
duration_band: 90m-4h
outcome: done
risks: ["migration op order loses photos", "placeholder id not kept after recognition"]
confidence: 0.65
```

## Decisions

- **D-15** (auto: merge) — autopilot merged change request https://github.com/atretyak1985/MusicNotes/pull/3 — verify, review, test-first and CI green → merged at 2c9873123f4be807781d6a7bc217eb1fabeeeca1

## Completion Report
