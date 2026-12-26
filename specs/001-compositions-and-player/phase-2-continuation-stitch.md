# Phase 2 — Прапорці продовження й автосклеювання під час імпорту
Status: Done
**Covers:** SC-1, SC-2
**Repo:** `MusicNotes` · **Branch:** `feat/continuation-stitch` · **Depends on:** 1 · **Estimate:** 1d
**Depends on decisions:** D-1, D-2, D-10
**Verify:** normal
**Review:** on
**Effort:** medium
**Quality:** strict — D-10 (recognition contract change)

## In plain words

Коли п'єса не вміщається на одне фото, зараз вона розпадається на дві сторінки. Після цієї фази Claude для кожної вправи повідомлятиме, чи вона продовжує попередню сторінку і чи продовжується на наступній. Застосунок за цими позначками сам складатиме частини одного імпорту в одну сторінку, а нова вправа на тому самому фото, як і раніше, стане окремою сторінкою. Помилки автоматики виправлятимуться вручну в наступній фазі.

## Goal

`ClaudeProtocol.schema` вимагає в piece `continuesFromPrevious` і `continuesOnNext`, а `instructions` містить правило з `contracts/claude-recognition.md`. `Piece` декодує прапорці з дефолтом `false` і не кодує їх. Чиста `Stitcher.attach(_ sheet:, scan:, placeholder:, previousTail:) -> StitchResult { updatedTail: Page?, newPages: [Page] }` у `TabNotebook/Core/Stitch.swift` дописує першу п'єсу до хвоста попереднього скана того самого `importID`. `NotebookStore.recognize` для заглушки використовує `Stitcher` замість `Page.pages(from:)`.

## Out of scope

- Без змін у `ClaudeProtocol.body` (запит з кількох фото — фаза 3).
- Без «Об'єднати»/«Розділити» (фаза 3).
- Без склеювання між різними імпортами.
- Без змін у `Notebook`/`Page` (модель уже з фази 1), крім виклику `Stitcher` у Store.
- Без змін у `Tests/CoreTests/CoreTests.swift`.

## Files to Create / Files to Modify

Create:
- `TabNotebook/Core/Stitch.swift`
- `Tests/CoreTests/StitchTests.swift`
- `Tests/Fixtures/continued-a.json`, `Tests/Fixtures/continued-b.json`, `Tests/Fixtures/two-pieces.json` (формат `Sheet` з контракту)

Modify:
- `TabNotebook/Core/ClaudeProtocol.swift`: `schema` (дві властивості + `required`), `instructions` (абзац із контракту)
- `TabNotebook/Core/Score.swift`: `Piece` — поля `continuesFromPrevious`, `continuesOnNext` (`decodeIfPresent ?? false`), власний `encode(to:)`, що їх пропускає
- `TabNotebook/App/NotebookStore.swift`: `recognize(_:)` для заглушки → `Stitcher.attach`, хвіст = остання сторінка, чиї `sources` закінчуються сканом з `importIndex - 1` того самого `importID`

## Implementation Details

- Правило склеювання (README, пункт 6): перша п'єса скана (`pieceIndex == 0`) дописується до хвоста, якщо хвіст існує, його останній `ScanRef` — скан `importIndex - 1` того самого `importID`, і (`first.continuesFromPrevious` або (`tail.lastPieceContinuesOnNext` і `first.title` порожня)). Щоб знати `continuesOnNext` хвоста після збереження, `Stitcher` зберігає його в `ScanRef` як `continuesOnNext: Bool` (адитивне поле з дефолтом `false`; додати в `ScanRef` у `Notebook.swift` з `decodeIfPresent`).
- Дописування: `tail.piece.systems += first.systems`, `tail.sources.append(ScanRef(scanID, pieceIndex: 0, systems: oldCount..<newCount, continuesOnNext: …))`, `tail.questions += sheet.questions`. Назва береться з першої частини. Решта п'єс скана стає новими сторінками через `Page.pages(from:)`, і перша нова сторінка (якщо перша п'єса не дописалася) успадковує `id` заглушки. Якщо дописалися всі п'єси, заглушка видаляється, а `selection` переходить на хвіст: `recognize` повертає `Page.ID?` нової сторінки для `selection`, і `RootView` не змінюється, бо Store сам замінює `selection` через `@Observable` властивість `redirect: [Page.ID: Page.ID]`, яку читає `RootView.swift:19` через `store.page(_:)`.
- `store.page(_ id:)` повертає `page(redirect[id] ?? id)`, тож відкрита заглушка показує хвіст без змін у `RootView`.
- Після збереження прапорці в `piece` скидаються в `false` (вони не кодуються).
- PDF хвоста перемальовується (`PDFRenderer.pdf(sheet:)`), `revision += 1`.
- Тести мають SC у назвах: `testSC1_twoPiecesOnOneScanStaySeparate` (`two-pieces.json` → 2 сторінки), `testSC2_continuedPieceIsStitched` (`continued-a` + `continued-b` → хвіст із системами обох у порядку + 1 нова сторінка), `testSC2_noStitchAcrossImports`, `testSC2_noStitchWhenPreviousScanFailed`, `testSchemaRequiresContinuationFlags`, `testOldFixturesDecodeWithFalseFlags`.

## Copy-paste Agent Prompt

```
Repo: MusicNotes, work on your run branch.
Spec (read first): specs/001-compositions-and-player/spec.md — SC-1, SC-2; specs/001-compositions-and-player/README.md (Decisions D-1, D-2; Architecture decisions 5–6).
Contract: specs/001-compositions-and-player/contracts/claude-recognition.md.
Read first for conventions: TabNotebook/Core/ClaudeProtocol.swift, TabNotebook/Core/Score.swift, TabNotebook/Core/Notebook.swift, TabNotebook/App/NotebookStore.swift, Tests/CoreTests/CoreTests.swift (testRequestBody: every encoded Piece key must appear in the schema).

Tasks:
1. Add the three fixtures and Tests/CoreTests/StitchTests.swift first; name tests with the SC id they prove (testSC1_…, testSC2_…).
2. Piece: add the two flags (decode default false; custom encode(to:) that omits them so testRequestBody stays green).
3. ClaudeProtocol: add both properties to the piece schema and to `required`; append the paragraph from the contract to `instructions` verbatim.
4. Implement Core/Stitch.swift per Implementation Details; add `continuesOnNext` to ScanRef (additive decode).
5. NotebookStore.recognize: placeholder path uses Stitcher; add `redirect` and make `page(_:)` follow it; re-render the tail PDF.

Verify (from the repo root):
swift test
xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build

TICK CONTRACT: at start flip `Status:` to `In progress` in specs/001-compositions-and-player/phase-2-continuation-stitch.md. The moment a task's verification passes, tick every Acceptance Criteria checkbox it satisfies in that doc, one edit per task, never batched. Do not tick or perform [LAND]/[MANUAL] items. When the last executable checkbox is ticked, fill `## Completion Report`: what shipped, commits, verification output, deviations, Blocked calls, Delegation cost, What would have made this cheaper, Decisions not in the doc (`- <what> — <file>:<line>`).

Report back: the commit list, the `swift test` summary line, the xcodebuild result line.
```

## Dependencies

- Фаза 1: `Page.sources`, `Scan.importID/importIndex`, `Page.pages(from:)`.

## Acceptance Criteria

- [x] `Tests/CoreTests/StitchTests.swift` містить `testSC1_` і `testSC2_`, і `swift test --filter StitchTests` проходить
- [x] `testSC2_continuedPieceIsStitched`: хвіст має `piece.systems.count` = сума систем обох частин, `sources.count == 2`, назва — з `continued-a.json`
- [x] `testSC2_noStitchAcrossImports`: ті самі фікстури з різним `importID` дають 2 окремі сторінки
- [x] `testSchemaRequiresContinuationFlags`: `required` схеми piece містить `"continuesFromPrevious"` і `"continuesOnNext"`
- [x] `grep -c "continuesFromPrevious" TabNotebook/Core/ClaudeProtocol.swift` повертає щонайменше `2` (схема + інструкція)
- [x] `swift test` проходить повністю, зокрема наявний `testRequestBody`
- [x] `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` закінчується рядком `** BUILD SUCCEEDED **`
- [x] [MANUAL] Кроки B.1 і B.3 з `quickstart.md` (SC-1, SC-2) пройдено з ключем Claude API на реальних фото
- [x] [LAND] PR фази злито в main

## Risks

- Blast radius: 11 callers in TabNotebook/App, Tests/CoreTests — TabNotebook/App/Recognizer.swift:16, TabNotebook/App/RootView.swift:132, TabNotebook/App/PageView.swift:104, :189, Tests/CoreTests/CoreTests.swift:65, :68, :74, :103, :128, :132, :135 (sources: rg; serena not connected in this session)
- `testRequestBody` (`CoreTests.swift:127-137`) падає, якщо `Piece` закодує новий ключ, якого немає в схемі. Тому прапорці не кодуються.
- Хибне склеювання на реальних рукописах — точність не перевірено (`research.md` → Not verified). Ручне виправлення є у фазі 3.

## Notes

- Вартість запиту не змінюється: два булеві поля у відповіді.

## Guard

```yaml
kind: guard
protected_paths:
  - ".github/workflows/*.yml"
  - "TabNotebook.xcodeproj/project.pbxproj"
  - "Package.swift"
  - "Tests/CoreTests/CoreTests.swift"
  - "TabNotebook/Core/Migration.swift"
  - "TabNotebook/Core/ScoreLayout.swift"
stop_if:
  - out-of-scope change
  - protected path
  - access or login error
  - criterion impossible
```

## Review

```yaml
kind: review
round: 1
verdict: FAIL
complete: true
scope_left: []
findings:
  - id: R1-1
    type: correctness
    file: TabNotebook/App/NotebookStore.swift
    line: 236
    criterion: SC-2 — continued piece is stitched (stitched result must survive normal page actions)
    test_caught: false
    evidence: re-read branch uses page.sources.first only and page.apply(piece:) replaces the whole stitched piece; sources[1].systems (2..<5) left pointing past piece.systems.count
    note: 'stitch continued-a + continued-b, then call recognize(tail.id) with a response for scan A only: tail.piece.systems.count drops from 5 to 2 while sources.count stays 2'
resolves: []
ids:
  - id: Stitcher.attach(_:scan:placeholder:previousTail:)
    evidence: TabNotebook/Core/Stitch.swift:31
  - id: Stitcher.previousTail(for:in:)
    evidence: TabNotebook/Core/Stitch.swift:20
  - id: ScanRef.continuesOnNext
    evidence: TabNotebook/Core/Notebook.swift:12
  - id: NotebookStore.redirect
    evidence: TabNotebook/App/NotebookStore.swift:18
  - id: Notebook.scan(_:)
    evidence: TabNotebook/Core/Notebook.swift:228
  - id: Page.pages(from:scan:replacing:)
    evidence: TabNotebook/Core/Notebook.swift:153
drift: []
checked_callers:
  - TabNotebook/App/Recognizer.swift:16
  - TabNotebook/App/RootView.swift:132
  - TabNotebook/App/RootView.swift:19
  - TabNotebook/App/RootView.swift:124
  - TabNotebook/App/PageView.swift:104
  - TabNotebook/App/PageView.swift:153
  - TabNotebook/App/PageView.swift:189
source: daemon
written_at: "2026-12-26T16:38:02Z"
```

```yaml
kind: review
round: 2
verdict: PASS
complete: true
scope_left: []
findings: []
resolves:
  - R1-1
ids:
  - id: Stitcher.reread(_:piece:questions:)
    evidence: TabNotebook/Core/Stitch.swift:69
  - id: Stitcher.firstPart(of:)
    evidence: TabNotebook/Core/Stitch.swift:60
  - id: Page.apply(piece:questions:)
    evidence: TabNotebook/Core/Notebook.swift:136
drift: []
checked_callers:
  - TabNotebook/App/NotebookStore.swift:202
  - TabNotebook/App/NotebookStore.swift:236
source: daemon
written_at: "2026-12-26T16:42:32Z"
```

## Forecast

```yaml
kind: prior
written_at: 2026-12-26T16:30:00Z
areas: [TabNotebook/Core, TabNotebook/App, Tests/CoreTests]
files: [TabNotebook/Core/Stitch.swift, TabNotebook/Core/ClaudeProtocol.swift, TabNotebook/Core/Score.swift, TabNotebook/Core/Notebook.swift, TabNotebook/App/NotebookStore.swift, Tests/CoreTests/StitchTests.swift, Tests/Fixtures/continued-a.json, Tests/Fixtures/continued-b.json, Tests/Fixtures/two-pieces.json]
size_band: M
duration_band: 30-90m
outcome: done
risks: ["encoded flags break testRequestBody", "placeholder redirect loses selection"]
confidence: 0.7
```

```yaml
kind: posterior
written_at: 2026-12-26T16:40:00Z
areas: [TabNotebook/Core, TabNotebook/App, Tests/CoreTests, Tests/Fixtures]
files: [TabNotebook/Core/Stitch.swift, TabNotebook/Core/ClaudeProtocol.swift, TabNotebook/Core/Score.swift, TabNotebook/Core/Notebook.swift, TabNotebook/App/NotebookStore.swift, Tests/CoreTests/StitchTests.swift, Tests/Fixtures/continued-a.json, Tests/Fixtures/continued-b.json, Tests/Fixtures/two-pieces.json]
size_band: M
duration_band: 30-90m
outcome: done
risks: ["encoded flags break testRequestBody", "ScanRef.continuesOnNext changes notebook.json bytes unless encoded only when true", "pieceIndex of non-stitched rest pages must be offset by 1", "a bare Page cannot reveal its import, so the tail lookup lives in a pure Stitcher.previousTail(for:in:)"]
confidence: 0.75
```

## Decisions

- **D-16** (auto: merge) — autopilot merged change request https://github.com/atretyak1985/MusicNotes/pull/6 — verify, review, test-first and CI green → merged at 44e2bcda5d2449a8bb3af5c5d0dd29fe6219afec

## Completion Report

**Status:** every executable criterion is ticked. [MANUAL] B.1/B.3 with real photos and [LAND] are left for the operator.

**What shipped (SC-1, SC-2; D-1, D-2; D-10 strict)**
- `TabNotebook/Core/Score.swift`: `Piece.continuesFromPrevious` and `Piece.continuesOnNext` decode with `decodeIfPresent ?? false`. A custom `encode(to:)` writes only the five original keys, so `testRequestBody` stays green and `notebook.json` never stores the flags.
- `TabNotebook/Core/ClaudeProtocol.swift`: the piece schema has both boolean properties and lists them in `required`. `instructions` carries the contract paragraph verbatim; a test checks the full text.
- `TabNotebook/Core/Notebook.swift`: added `ScanRef.continuesOnNext: Bool`. It is additive: decoded with `decodeIfPresent ?? false` and encoded only when `true`.
- `TabNotebook/Core/Stitch.swift` (new): `StitchResult { updatedTail, newPages }` and `Stitcher.attach(_:scan:placeholder:previousTail:)`, which follows README item 6. It also adds a pure `Stitcher.previousTail(for:in:)`: the last page whose `sources` end with the scan at `importIndex - 1` of the same `importID`.
- `TabNotebook/App/NotebookStore.swift`: for a placeholder, `recognize` now calls `Stitcher` and re-renders the PDFs of both the new pages and the tail, then does `revision += 1`. When the whole scan is appended, it removes the placeholder and records `redirect[placeholder] = tail`. `page(_:)` follows `redirect`, so `RootView` is unchanged. `recognize` is now `@discardableResult … -> Page.ID?` and returns the page to show.
- Tests: `Tests/CoreTests/StitchTests.swift` (14 tests) and the fixtures `continued-a.json`, `continued-b.json`, `two-pieces.json`.

**Review round 1 fix (R1-1)**
- The finding was correct: re-reading a stitched tail replaced the whole piece with scan A's piece. `piece.systems` dropped from 5 to 2, while `sources[1].systems` (2..<5) still pointed past the end.
- `TabNotebook/Core/Stitch.swift`: new pure `Stitcher.reread(_:piece:questions:)`. It splices the re-read piece into `sources[0].systems` only, keeps the systems appended from later scans, and shifts their ranges by the change in system count. The new pure `Stitcher.firstPart(of:)` returns only the first scan's part of the piece.
- `TabNotebook/App/NotebookStore.swift`: the re-read branch now calls `Stitcher.reread` and re-renders the PDF from the whole merged page. A correction sends Claude `Stitcher.firstPart(of:)` instead of the whole stitched sheet, because the photo shows scan A only. Otherwise Claude would return B's systems too and they would end up duplicated.
- New tests: `testSC2_rereadOfFirstScanKeepsStitchedPart` (the review's scenario, with scan A now read as 3 systems → 6 systems, ranges `[0..<3, 3..<6]`), `testSC2_rereadWithSameSystemsKeepsTail`, `testSC2_firstPartOfStitchedPageIsFirstScanOnly`, `testRereadOfSingleScanPageReplacesWholePiece` (non-stitched pages behave as before).
- I re-checked the criteria this finding touches: `testSC2_continuedPieceIsStitched`, the full `swift test` run and the xcodebuild run. They still hold, so they stay ticked.

**Commits:** `ecb8cd3` feat(core): continuation flags in recognition contract and Stitcher · `f1410a7` feat(app): stitch continued pieces when a placeholder is recognized · `0b4702d` fix(core): re-reading a stitched page replaces only its first scan's systems. The daemon commits the phase-doc edits, because the phase-guard hook blocks `git add` of this doc from Bash.

**Verification** (after the R1-1 fix)
- `swift test --filter StitchTests` → `Executed 14 tests, with 0 failures (0 unexpected)`
- `swift test` → `Executed 79 tests, with 0 failures (0 unexpected) in 0.169 (0.173) seconds`. `testRequestBody` passed.
- `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` → `** BUILD SUCCEEDED **`
- `grep -c "continuesFromPrevious" TabNotebook/Core/ClaudeProtocol.swift` → `3`

**Deviations**
- The signature has the documented 4 parameters, but `attach` cannot tell a tail's import from a bare `Page`. The import and order check therefore lives in `Stitcher.previousTail(for:in:)`, which the Store and the tests both use. `attach` itself checks only "tail is recognised" (`piece != nil`) and the flag rule.
- `testSC2_noStitchAcrossImports`: `continued-b.json` has two pieces, as the contract requires. Across imports the result is therefore 3 pages, and parts A and B are on **2 separate pages**. The test asserts exactly that and also checks the total of 3.
- `testOldFixturesDecodeWithFalseFlags` uses `sample`, `all-marks`, `blues-shuffle` and `repeats`. `g-blues.json`, which the contract names, does not exist in `Tests/Fixtures`.
- Extra tests beyond the doc: `testSC2_wholeScanStitchedRemovesPlaceholder`, `testSC2_untitledFirstPieceJoinsTailThatContinues`, `testSC2_tailIsLastPageOfPreviousScan`, `testScanRefDecodesWithoutContinuationFlag`, plus the four R1-1 re-read tests.
- The R1-1 fix touches the re-read branch of `NotebookStore.recognize`, not only its placeholder path. That was needed so a stitched result survives a re-read.
- `NotebookStore.delete` resolves `redirect` and drops redirect entries that point at the deleted page. This is a small change outside `recognize`, needed so that deleting through a redirected id works.

**Decisions not in the doc**
- `ScanRef.continuesOnNext` is encoded only when `true`, and `systems` stays `encodeIfPresent` as the synthesized coder did, so existing `notebook.json` bytes are unchanged — TabNotebook/Core/Notebook.swift:37
- `ScanRef.pieceIndex` now decodes with a default of `0` (the synthesized decoder required it) — TabNotebook/Core/Notebook.swift:26
- After a stitch, the tail's new `ScanRef.continuesOnNext` is set only when the appended piece is the scan's only piece — TabNotebook/Core/Stitch.swift:44
- `sheet.questions` is appended to the tail and also copied to the rest pages, as `Page.pages(from:)` already does — TabNotebook/Core/Stitch.swift:45
- Rest pages get `pieceIndex` offset by 1 so it matches the real index in the scan — TabNotebook/Core/Stitch.swift:103
- Only the scan's last page records `continuesOnNext` from its piece — TabNotebook/Core/Stitch.swift:106
- A fully stitched scan with zero remaining pieces returns `newPages = []`. An unstitched empty scan keeps the placeholder with the questions (existing behaviour) — TabNotebook/Core/Stitch.swift:93
- If a placeholder's scan is missing from the registry, the Store falls back to `Page.pages(from:)` — TabNotebook/App/NotebookStore.swift:211
- `recognize` resolves `redirect` first, so re-reading via a stale selection targets the tail — TabNotebook/App/NotebookStore.swift:189
- `redirect` is in memory only and not persisted — TabNotebook/App/NotebookStore.swift:221
- Re-read: a missing `sources[0].systems`, or one out of bounds, falls back to (or is clamped to) the whole piece — TabNotebook/Core/Stitch.swift:52
- Re-read of a stitched page: questions are replaced by the new response's questions, as `Page.apply` does. Questions from later scans are not kept, because the page does not record which scan they came from — TabNotebook/Core/Stitch.swift:80
- Re-read: `ScanRef.continuesOnNext` is kept as it was, and the re-read piece's flags are reset to `false` — TabNotebook/Core/Stitch.swift:73
- Re-read: only ranges of later sources that start at or after the first source's old end are shifted — TabNotebook/Core/Stitch.swift:84
- A correction prompt sends Claude only the first scan's part of a stitched page — TabNotebook/App/NotebookStore.swift:202
- `delete` drops redirect entries that point at the deleted page — TabNotebook/App/NotebookStore.swift:161

**Blocked calls:** the phase-guard hook rejected one Python write and one `git add` on this phase doc. I switched to the Edit tool and left the doc for the daemon to commit.
**Delegation cost:** none; no subagents were used.
**What would have made this cheaper:** a `Stitcher` signature in the doc that carries the previous scan (or the notebook), plus a note that the doc may only be edited through the Edit tool.

**Where reality diverged:** the work matched the forecast in size and files. One addition was the pure `previousTail(for:in:)` helper, which a forecast risk had already predicted. The other came from review round 1: re-reading an already stitched page was a path the forecast did not foresee, so it took two more pure helpers (`reread`, `firstPart`).
