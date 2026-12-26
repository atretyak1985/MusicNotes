# Phase 1 — Модель композицій, сховище сканів і міграція v1→v2
Status: In progress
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

- [x] `Tests/CoreTests/MigrationTests.swift` містить `testSC6_` і `testSC7_`, і `swift test --filter MigrationTests` проходить
- [x] `testSC6_`: сторінка v1 з 3 п'єсами дає 3 сторінки v2 з однаковими `tags`/`note` і `sources[0].scanID` = `id` v1; стартова сторінка зберігає `knownChords`, `knownTempos` і `hasClean`; фото без `sheet` дає 1 заглушку з `sources.count == 1`
- [x] `testSC7_`: виконання `ops` без кроку `writeIndex` лишає `notebook.json` байт у байт рівним вихідному (`Data ==`), а повторна міграція дає той самий результат
- [x] `Tests/CoreTests/NotebookFilesTests.swift` містить `testSC3_`: на тимчасовій теці скан зі спільним посиланням лишається після видалення першої сторінки й зникає після видалення другої (`FileManager.fileExists == false`)
- [x] `testSC1_`: `Page.pages(from:)` для `Sheet` з 2 п'єсами повертає 2 сторінки, кожна з `piece.systems` своєї п'єси, а перша має `id` заглушки
- [x] `testSC28_`: `ContentsLayout.pages(titles:starts:)` для блокнота з 3 композиціями після міграції містить 3 рядки назв
- [x] `grep -c "hasOriginal: true" TabNotebook/App/NotebookStore.swift` повертає `0`
- [x] `swift test` проходить повністю (усі наявні 13 тестів + нові)
- [x] `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` закінчується рядком `** BUILD SUCCEEDED **`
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

## Review

```yaml
kind: review
round: 1
verdict: PASS
complete: true
scope_left: []
findings: []
resolves: []
ids:
  - id: NotebookMigration.migrate(v1Data:)
    evidence: TabNotebook/Core/Migration.swift:32
  - id: FileOp.copy/writeIndex/remove
    evidence: TabNotebook/Core/NotebookFiles.swift:4
  - id: Page.pages(from:scan:replacing:)
    evidence: TabNotebook/Core/Notebook.swift:128
  - id: Notebook.dropUnreferencedScans
    evidence: TabNotebook/Core/Notebook.swift:208
  - id: NotebookFiles.removeUnreferencedScans(in:)
    evidence: TabNotebook/Core/NotebookFiles.swift:71
  - id: NotebookFiles.sweepLegacyJPEGs
    evidence: TabNotebook/Core/NotebookFiles.swift:80
  - id: PDFRenderer.pdf(images:)
    evidence: TabNotebook/App/PDFRenderer.swift:19
  - id: Sheet.init(pieces:questions:)
    evidence: TabNotebook/Core/Score.swift:9
drift: []
checked_callers:
  - TabNotebook/App/PageView.swift:36
  - TabNotebook/App/PageView.swift:49
  - TabNotebook/App/PageView.swift:54
  - TabNotebook/App/PageView.swift:59
  - TabNotebook/App/PageView.swift:82
  - TabNotebook/App/PageView.swift:104
  - TabNotebook/App/PageView.swift:169
  - TabNotebook/App/PageView.swift:189
  - TabNotebook/App/RootView.swift:19
  - TabNotebook/App/RootView.swift:87
  - TabNotebook/App/RootView.swift:124
  - TabNotebook/App/RootView.swift:132
  - TabNotebook/App/StarterPages.swift:33
source: daemon
written_at: "2026-12-26T15:04:24Z"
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

```yaml
kind: posterior
written_at: 2026-12-26T14:58:00Z
areas: [TabNotebook/Core, TabNotebook/App, Tests/CoreTests, Tests/Fixtures]
files: [TabNotebook/Core/Notebook.swift, TabNotebook/Core/Migration.swift, TabNotebook/Core/NotebookFiles.swift, TabNotebook/Core/Loops.swift, TabNotebook/Core/Backtrack.swift, TabNotebook/App/NotebookStore.swift, TabNotebook/App/PDFRenderer.swift, Tests/CoreTests/MigrationTests.swift, Tests/CoreTests/NotebookFilesTests.swift, Tests/CoreTests/CoreTests.swift, Tests/Fixtures/notebook-v1.json]
size_band: L
duration_band: 90m-4h
outcome: done
risks: ["migration op order loses photos", "placeholder id not kept after recognition", "repeated migration is not deterministic unless derived page/import UUIDs are stable", "re-recognition of one of K pages sharing a scan has no target piece until phase 3", "a missing v1 jpg must not make the migration fail on every launch"]
confidence: 0.7
```

## Decisions

- **D-15** (auto: merge) — autopilot merged change request https://github.com/atretyak1985/MusicNotes/pull/3 — verify, review, test-first and CI green → merged at 2c9873123f4be807781d6a7bc217eb1fabeeeca1

## Completion Report

**What shipped.** Each `Page` is now one composition. It holds `piece`, `questions`, `sources: [ScanRef]`, `loops`, `backtracks` and `activeBacktrackID`. `hasOriginal`, `sheet`, `chords`, `tempos` and `barCount` are computed. `Notebook` has `version = 2` and `scans: [Scan]`. Photos live in `scans/<scanId>.jpg`.

`NotebookMigration` (Core) is a pure, deterministic function. It returns the v2 notebook, the file ops and the list of pages to re-render. The ops follow the contract order: backup `notebook.v1.json` only if none exists → copy photos to `scans/` → re-render PDFs (`perform(beforeIndex:)`) → atomic `writeIndex` → remove old jpgs.

`NotebookFiles` (Foundation only) runs the ops and owns the folder layout. It also handles scan cleanup (`removeUnreferencedScans`) and removes root jpgs left by an interrupted migration (`sweepLegacyJPEGs`).

`NotebookStore` changes:
- `init` migrates a v1 notebook, sweeps legacy jpgs after reading a v2 one, and sets `loadError` when `version > 2`.
- `add` creates one `Scan` plus one placeholder per photo; photos from one pick share an `importID`.
- `recognize` replaces the placeholder with K pages at the same place in the contents, and the first page keeps the placeholder's `id`.
- `delete` removes a scan and its file only when no page references it any more, plus the page's `<id>.pdf` and backtrack audio files.
- `document(original:)` renders all sources through the new `PDFRenderer.pdf(images:)`.

`LoopRange` and `Backtrack` hold their fields only; they are stored and migrate empty.

**Commits** (branch `swarm/phase-122101`):
- `dee1255` feat(core): composition pages, scan registry and v1→v2 migration
- `45fcd0a` feat(app): store photos as shared scans and migrate notebooks on launch
- `267a46e` fix(core): treat notebook.json with version below 2 as v1 (from the review's non-blocking note)

**Files.** Created: `TabNotebook/Core/{Migration,NotebookFiles,Loops,Backtrack}.swift`, `Tests/CoreTests/{MigrationTests,NotebookFilesTests}.swift`, `Tests/Fixtures/notebook-v1.json`. Modified: `TabNotebook/Core/Notebook.swift`, `TabNotebook/App/NotebookStore.swift`, `TabNotebook/App/PDFRenderer.swift`, `Tests/CoreTests/CoreTests.swift` (only `testRecognitionKeepsEditedTitle` and `testNotebookRoundTrip`).

**Verification output:**
- `swift test` → `Executed 25 tests, with 0 failures (0 unexpected)`: 13 existing, 6 in `MigrationTests` and 6 in `NotebookFilesTests`.
- `swift test --filter MigrationTests` → `Executed 6 tests, with 0 failures` (before the `version < 2` assertion was added to `testFormatDetection`; the full run after it is green).
- `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` → `** BUILD SUCCEEDED **`, run both before and after the last commit.
- `grep -c "hasOriginal: true" TabNotebook/App/NotebookStore.swift` → `0`.
- Independent review (`core:code-reviewer`, round 1): `VERDICT: PASS`, no findings. Its one non-blocking note is fixed in `267a46e`.

**IDs satisfied:** SC-1 (`testSC1_twoPiecesGiveTwoPages`), SC-3 (`testSC3_sharedScanDeletedWithLastPage`), SC-6 (`testSC6_migratesThreeKindsOfPages`, `testSC6_fileOpsKeepPhotosUntilIndexIsWritten`, `testSC6_migratedFolderKeepsEveryFile`), SC-7 (`testSC7_interruptedMigrationLeavesV1Intact`), SC-28 (`testSC28_bookContentsListsEveryComposition`). D-1: composition plus a separate scan store. D-9: `backtracks` is an array with `activeBacktrackID`. D-10: strict verification, with a review run.

**Deviations:**
- `FileOp.copy` has a third associated value, `overwrite: Bool = true`. The backup op uses `overwrite: false`, so "copy only if no backup exists" stays a pure description, and `.copy(from:to:)` still builds as written in the doc.
- `removeUnreferencedScans(in:)` is split in two:
  - `Notebook.dropUnreferencedScans()` removes registry entries (pure).
  - `NotebookFiles.removeUnreferencedScans(in:)` deletes unowned files in `scans/`.

  The Store saves the index between the two, so a crash leaves an extra file rather than a page pointing at a missing photo.
- `NotebookMigration.format(of:)` is an extra public API that the Store uses to tell v1, v2 and newer files apart.
- `SC-1` and `SC-28` live in `NotebookFilesTests` and `MigrationTests`; no new tests were added to `CoreTests.swift`.

**Blocked calls:** the `phase-guard` hook refused two Bash commands on this phase doc: a python edit of `Status`/Forecast, and a `git add` that included it. The doc was edited with the Edit tool instead. It is not in my commits; the daemon commits it at the end of the run.

**Delegation cost:** one `core:code-reviewer` run in the foreground (20 tool uses, about 3.3 min).

**What would have made this cheaper:** a note in the phase prompt that the phase doc can only be changed through Edit and is committed by the daemon, not with `git add`.

**Where reality diverged:** little. The work matched the forecast in size and files. The only extra was the review-driven `version < 2` fix and the extra `format(of:)` API.

**Not done by me:** `[MANUAL]` quickstart section A on the simulator, and `[LAND]` merge.

**Decisions not in the doc**
- A `notebook.json` with no `version` key (or `version < 2`) is treated as v1, even when it has no pages with `sheet`/`hasOriginal`; an empty v1 notebook migrates to an empty v2 one — TabNotebook/Core/Migration.swift:26
- New page and import UUIDs in the migration are derived deterministically from the v1 `id` (FNV-1a, UUID version 8), so a repeated migration gives an identical result and overwrites, rather than orphans, PDFs it already rendered — TabNotebook/Core/Migration.swift:64
- `Scan.importID` in the migration is derived per v1 page, and `Scan.createdAt` is the v1 page's `createdAt` — TabNotebook/Core/Migration.swift:39
- `knownChords`/`knownTempos`, `createdAt` and `questions` are copied to every page split from a v1 page (the contract names only tags, note and questions) — TabNotebook/Core/Migration.swift:48
- N == 1 and placeholder pages keep v1 `hasClean` as is; split pages (N > 1) get `hasClean = true` because they are re-rendered — TabNotebook/Core/Migration.swift:48
- A v1 `sheet` with zero pieces migrates like `sheet == nil` (placeholder if `hasOriginal`), keeping its `questions` and `hasClean` — TabNotebook/Core/Migration.swift:51
- A v1 page with `sheet` but no `hasOriginal` (never written by v1) gives N pages with empty `sources` — TabNotebook/Core/Migration.swift:62
- `copy` with a missing source is skipped instead of failing, so a v1 photo that was already missing does not block the migration on every launch — TabNotebook/Core/NotebookFiles.swift:49
- `notebook.json` is encoded with `.sortedKeys` (still JSONEncoder defaults otherwise), so the same notebook always gives the same bytes — TabNotebook/Core/Notebook.swift:201
- Step 5 of the migration (removing old jpgs) is best-effort (`try?`) in the Store; leftovers are swept on the next v2 launch — TabNotebook/App/NotebookStore.swift:61
- `sweepLegacyJPEGs()` failing on a v2 launch is ignored rather than surfaced — TabNotebook/App/NotebookStore.swift:32
- Only files named `<UUID>.jpg` are touched by the scan and legacy sweeps; other names are left alone, and files are removed by their real on-disk name — TabNotebook/Core/NotebookFiles.swift:87
- `Page.pages(from:)` with K > 1 titles uses the migration rule: an untitled piece becomes `"<placeholder title> (i/K)"`, and an edited placeholder title becomes `"<title> · <piece or i>"` — TabNotebook/Core/Notebook.swift:122
- Pages 2…K after recognition keep the placeholder's `titleEdited` and `createdAt` but get empty tags/note; `questions` is copied to all K — TabNotebook/Core/Notebook.swift:139
- A recognition result with zero pieces keeps the placeholder (setting only `questions`) and renders no PDF — TabNotebook/Core/Notebook.swift:131
- `importIndex` counts only photos that encoded successfully (contiguous), not their raw position in the picker — TabNotebook/App/NotebookStore.swift:116
- Re-recognising an already recognised page (phase 3 adds a target piece): use the only returned piece, or `pieces[sources[0].pieceIndex]` when Claude returns several, else the first; zero pieces sets the failure "Claude не знайшов нот на фото." — TabNotebook/App/NotebookStore.swift:203
- Re-recognition updates `sources[0].systems` to the new piece's system count — TabNotebook/App/NotebookStore.swift:212
- `delete` does nothing while `loadError` is set, because with an unread notebook every scan would look unreferenced — TabNotebook/App/NotebookStore.swift:154
- The manuscript PDF removes duplicate scan IDs and skips missing or zero-size images; it returns `nil` when no image loads — TabNotebook/App/NotebookStore.swift:91
