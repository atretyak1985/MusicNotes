# Phase 3 — «Об'єднати», «Розділити» й повторне розпізнавання з кількох фото
Status: In progress
**Covers:** SC-4, SC-5, SC-21
**Repo:** `MusicNotes` · **Branch:** `feat/merge-split` · **Depends on:** 2 · **Estimate:** 1d
**Depends on decisions:** D-1, D-2, D-8, D-9, D-10
**Verify:** strict
**Review:** on
**Effort:** high
**Quality:** strict — D-10 (data deletion: scans and audio on merge/split)

## In plain words

Автоматика іноді помилятиметься: склеїть дві різні п'єси або не склеїть одну. Ця фаза додає дві ручні дії: «Об'єднати з наступною» і «Розділити» за вибраним рядком. Обидві працюють миттєво, без звернення до Claude. Збережені цикли й мінуси при цьому лишаються біля своїх тактів. Ще «Прочитати фото заново» і «Звірити й виправити» для п'єси з кількох фото тепер надсилають Claude усі її фото й змінюють лише цю п'єсу.

## Goal

У Core з'являються `Page.merged(with:) -> Page`, `Page.split(atSystem:) -> SplitResult { first, second, droppedLoops: [LoopRange] }` і `Page.applyRecognized(piece:questions:) -> [LoopRange]` (відкинуті цикли). `NotebookStore.merge(_:)` / `split(_:atSystem:)` змінюють блокнот і файли без мережі. `ClaudeProtocol.body(images:target:current:correction:)` формує запит з кількох фото за `contracts/claude-recognition.md`. `NotebookStore.recognize` для розпізнаної сторінки надсилає всі `sources` з `Target`. У меню `PageView` з'являються дві нові дії й вибір рядка для розділення.

## Out of scope

- Без UI списку циклів і бектреків (фази 8–9). Тут лише перенесення даних і попередження.
- Без змін у схемі відповіді й правилах прапорців (фаза 2).
- Без склеювання між імпортами автоматично.
- Без плеєра (фази 4–7).
- Без змін у `Tests/CoreTests/CoreTests.swift`.

## Files to Create / Files to Modify

Create:
- `Tests/CoreTests/MergeSplitTests.swift`
- `Tests/CoreTests/RecognitionRequestTests.swift`

Modify:
- `TabNotebook/Core/Notebook.swift`: `Page.merged(with:)`, `Page.split(atSystem:)`, `Page.applyRecognized(piece:questions:)`, `Page.barIndex(system:measure:)`
- `TabNotebook/Core/Loops.swift`: `LoopRange.shifted(by:)`, `LoopRange.split(at bar:) -> (first: [LoopRange], second: [LoopRange], dropped: [LoopRange])`
- `TabNotebook/Core/ClaudeProtocol.swift`: `Target`, `body(images:target:current:correction:)`, стара `body(jpeg:current:correction:)` стає обгорткою; `pick(_ sheet:, for target:) -> Piece?`
- `TabNotebook/App/Recognizer.swift`: `sheet(images:target:key:current:correction:)`
- `TabNotebook/App/NotebookStore.swift`: `merge(_:)`, `split(_:atSystem:)`, `recognize` (заглушка → Stitcher; розпізнана → Target), `notice: String?` для попереджень
- `TabNotebook/App/PageView.swift`: дії «Об'єднати з наступною» (`rectangle.stack.badge.plus`), «Розділити» (`scissors`) і лист вибору рядка «Розділити перед рядком N»

## Implementation Details

- Merge: `systems = a.systems + b.systems`; `sources = a.sources + b.sources`, де `systems`-діапазони `b` зсунуті на `a.systemCount`; `loops = a.loops + b.loops.map { $0.shifted(by: a.barCount) }`; `backtracks = a + b`; `activeBacktrackID = a.active ?? b.active`; `questions = a + b`; `tags` — об'єднання без повторів; `note` — `a.note` + "\n" + `b.note`, якщо обидві непорожні. Назва береться з `a`. `b` видаляється разом зі своїм `<id>.pdf`, а скани `b` лишаються, бо на них тепер посилається `a`.
- Split за системою `k` (1 ≤ k < systemCount): `first.systems = [0, k)`, `second.systems = [k, n)`. Межа в тактах `barK = barIndex(system: k, measure: 0)`. Цикли повністю `< barK` переходять у first, повністю `≥ barK` — у second зі зсувом `-barK`, а ті, що перетинають межу, потрапляють у `droppedLoops`. Треки й `activeBacktrackID` лишаються в first. `sources` розподіляються за `systems`-діапазонами: ScanRef, що перетинає межу, з'являється в обох частинах з обрізаними діапазонами. `second` отримує новий `UUID`, назву `"<назва> (2)"` і `titleEdited = false`. Обидва PDF перемальовуються.
- Store: `notice = "Цикл «<назва>» охоплював межу розділення й видалений."` на кожен відкинутий цикл, показується `alert`-ом у `PageView`. Після мутації скани без посилань видаляються (`NotebookFiles.removeUnreferencedScans`).
- `applyRecognized`: замінює `piece`/`questions`. Якщо `piece.tempoSource == .user` (поле з'являється у фазі 8; поки його немає, використовується `tempo` з відповіді) — перевірку додає фаза 8. Відкидає цикли з `lastBar >= barCount` і повертає їх.
- `body(images:target:...)`: image-блоки в порядку `sources`, далі текст із контракту. `pick`: 1 п'єса → вона; більше → збіг назви (`Page.fold`), інакше перша; 0 → `Failure.noTabs`.
- Тести мають SC у назвах: `testSC4_mergeConcatenatesSystemsAndSources`, `testSC4_splitAtSystemK`, `testSC4_mergeThenSplitRoundTrip`, `testSC21_mergeShiftsLoops`, `testSC21_splitDropsCrossingLoop`, `testSC5_bodyCarriesAllImagesInOrder`, `testSC5_pickMatchesTargetTitle`, `testSC5_reRecognitionTouchesOnlyTargetPage`. Окремий тест перевіряє, що після merge/split на тимчасовій теці немає файлів-сиріт у `scans/`.

## Copy-paste Agent Prompt

```
Repo: MusicNotes, work on your run branch.
Spec (read first): specs/001-compositions-and-player/spec.md — SC-4, SC-5, SC-21; specs/001-compositions-and-player/README.md (Decisions D-1, D-2, D-8, D-9; Architecture decision 7).
Contracts: specs/001-compositions-and-player/contracts/claude-recognition.md, specs/001-compositions-and-player/data-model.md (Page state transitions).
Read first for conventions: TabNotebook/Core/Notebook.swift, TabNotebook/Core/Loops.swift, TabNotebook/Core/Stitch.swift, TabNotebook/Core/ClaudeProtocol.swift, TabNotebook/App/NotebookStore.swift, TabNotebook/App/PageView.swift.

Tasks:
1. Write Tests/CoreTests/MergeSplitTests.swift and RecognitionRequestTests.swift first; name tests with the SC id they prove (testSC4_…, testSC5_…, testSC21_…).
2. Core: LoopRange.shifted/split, Page.merged/split/applyRecognized/barIndex per Implementation Details.
3. ClaudeProtocol: Target, body(images:target:current:correction:), keep body(jpeg:current:correction:) as a wrapper so testRequestBody stays unchanged and green; add pick(_:for:).
4. Recognizer + NotebookStore: merge, split, multi-image re-recognition with Target, notice for dropped loops, unreferenced-scan cleanup.
5. PageView: the two menu actions (label + systemImage, as the existing toolbar does) and the split-row picker; disable merge on the last page and split on pages with < 2 systems.

Verify (from the repo root):
swift test
xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build

TICK CONTRACT: at start flip `Status:` to `In progress` in specs/001-compositions-and-player/phase-3-merge-split-rerecognize.md. The moment a task's verification passes, tick every Acceptance Criteria checkbox it satisfies in that doc, one edit per task, never batched. Do not tick or perform [LAND]/[MANUAL] items. When the last executable checkbox is ticked, fill `## Completion Report`: what shipped, commits, verification output, deviations, Blocked calls, Delegation cost, What would have made this cheaper, Decisions not in the doc (`- <what> — <file>:<line>`).

Report back: the commit list, the `swift test` summary line, the xcodebuild result line.
```

## Dependencies

- Фаза 2: `Stitcher`, `ScanRef.systems/continuesOnNext`, `redirect`.

## Acceptance Criteria

- [x] `Tests/CoreTests/MergeSplitTests.swift` містить `testSC4_` і `testSC21_`, і `swift test --filter MergeSplitTests` проходить
- [x] `testSC4_splitAtSystemK`: сторінка з 5 системами при k = 2 дає частини з 2 і 3 системами, а `merged` повертає 5 систем у вихідному порядку (`==` масивів)
- [x] `testSC21_splitDropsCrossingLoop`: цикл через межу є в `droppedLoops`, цикл у другій частині має `firstBar`/`lastBar`, зменшені на `barK`
- [x] `Tests/CoreTests/RecognitionRequestTests.swift` містить `testSC5_`: тіло для 2 фото має 2 image-блоки в порядку `sources` і текст із назвою цільової п'єси
- [x] `testSC5_reRecognitionTouchesOnlyTargetPage`: інша сторінка, що посилається на той самий скан, лишається `==` до і після
- [x] Тест без сиріт: після merge і split на тимчасовій теці кількість файлів у `scans/` дорівнює кількості `Notebook.scans`
- [x] `swift test` проходить повністю, зокрема наявний `testRequestBody`
- [x] `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` закінчується рядком `** BUILD SUCCEEDED **`
- [x] [MANUAL] Кроки B.4 і B.5 з `quickstart.md` (SC-4, SC-5) пройдено на симуляторі iPhone 18 Pro
- [x] [LAND] PR фази злито в main

## Risks

- Blast radius: 3 callers in TabNotebook/App, Tests/CoreTests — Tests/CoreTests/CoreTests.swift:128, TabNotebook/App/RootView.swift:19, :124 (sources: rg; serena not connected in this session)
- Великий запит із кількома фото може впертися в `Failure.tooLong` (`ClaudeProtocol.swift:111`). Текст помилки лишається тим самим, а користувач може розділити сторінку.
- Перерахунок `systems`-діапазонів у `sources` при split — найімовірніше місце помилки. Тому є тест на круговий шлях merge→split.

## Notes

- Перевірку `tempoSource` в `applyRecognized` додає фаза 8, коли з'являється поле.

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
verdict: PASS
complete: true
scope_left: []
findings: []
resolves: []
ids:
  - id: Page.fold
    evidence: TabNotebook/Core/Notebook.swift:188 (internal; ClaudeProtocol is in the same Core module)
  - id: NotebookFiles.removeUnreferencedScans
    evidence: TabNotebook/Core/NotebookFiles.swift:71
  - id: Notebook.dropUnreferencedScans
    evidence: TabNotebook/Core/Notebook.swift:232
  - id: Stitcher.previousTail
    evidence: TabNotebook/Core/Stitch.swift:20
drift: []
checked_callers:
  - Tests/CoreTests/CoreTests.swift:130
  - TabNotebook/App/RootView.swift:19
  - TabNotebook/App/RootView.swift:124
source: daemon
written_at: "2026-12-26T17:14:21Z"
```

## Forecast

```yaml
kind: prior
written_at: 2026-12-26T16:30:00Z
areas: [TabNotebook/Core, TabNotebook/App, Tests/CoreTests]
files: [TabNotebook/Core/Notebook.swift, TabNotebook/Core/Loops.swift, TabNotebook/Core/ClaudeProtocol.swift, TabNotebook/App/Recognizer.swift, TabNotebook/App/NotebookStore.swift, TabNotebook/App/PageView.swift, Tests/CoreTests/MergeSplitTests.swift, Tests/CoreTests/RecognitionRequestTests.swift]
size_band: L
duration_band: 90m-4h
outcome: done
risks: ["ScanRef ranges wrong after split", "multi-image request too long"]
confidence: 0.65
```

```yaml
kind: posterior
written_at: 2026-12-26T17:15:00Z
areas: [TabNotebook/Core, TabNotebook/App, Tests/CoreTests]
files: [TabNotebook/Core/Notebook.swift, TabNotebook/Core/Loops.swift, TabNotebook/Core/ClaudeProtocol.swift, TabNotebook/App/Recognizer.swift, TabNotebook/App/NotebookStore.swift, TabNotebook/App/PageView.swift, Tests/CoreTests/MergeSplitTests.swift, Tests/CoreTests/RecognitionRequestTests.swift]
size_band: L
duration_band: 90m-4h
outcome: done
risks: ["ScanRef ranges wrong after split", "re-recognized piece with a different system count leaves stale ScanRef ranges", "NotebookStore is UIKit-bound, so merge/split/re-recognition must also exist as Notebook-level Core functions to be testable by swift test", "same scan referenced twice after split→merge would send a duplicate image"]
confidence: 0.7
```

## Decisions

- **D-17** (auto: merge) — autopilot merged change request https://github.com/atretyak1985/MusicNotes/pull/8 — verify, review, test-first and CI green → merged at ec39320f097e173edd0a736970a0298a8583461d

## Completion Report

**Status:** every executable criterion is done. `[MANUAL]` (quickstart B.4/B.5 on the iPhone 18 Pro simulator) and `[LAND]` are left for the operator.

**What shipped**
- Core, `TabNotebook/Core/Loops.swift`: `LoopRange.shifted(by:)` and `LoopRange.split(_:at:) -> (first, second, dropped)`.
- Core, `TabNotebook/Core/Notebook.swift`:
  - `Page`: `systemCount`, `barIndex(system:measure:)`, `merged(with:)`, `split(atSystem:) -> SplitResult?` (`first`, `second`, `droppedLoops`) and `applyRecognized(piece:questions:) -> [LoopRange]`.
  - `Page.scanOrder` (unique scans in row order) and `Page.recognitionTarget`.
  - `Notebook`: `canMerge`, `merge`, `split(_:atSystem:)` and `reRecognize(_:sheet:target:)`. Each returns what changed (`PageEdit`: pages to rerender, removed pages, dropped loops, dropped scans), so the store logic can be tested without UIKit.
- Core, `TabNotebook/Core/ClaudeProtocol.swift`:
  - `Target`.
  - `body(images:target:current:correction:)`: image blocks in `sources` order, then one text block that follows the contract wording.
  - `body(jpeg:current:correction:)` is now a wrapper that produces the same prompt as before.
  - `pick(_:for:)`: one piece → that piece; more → the title match (`Page.fold`), otherwise the first; none → `nil`, which becomes `Failure.noTabs` in `reRecognize`.
- App, `TabNotebook/App/Recognizer.swift`: `sheet(images:target:key:current:correction:)`. The single-photo `sheet(jpeg:…)` is now a wrapper.
- App, `TabNotebook/App/NotebookStore.swift`:
  - `notice`.
  - `merge(_:)` and `split(_:atSystem:)` make no network call. Both go through `commit`: render PDFs → save the index → delete the removed page's PDF → `removeUnreferencedScans`. A failed save restores the previous notebook and PDFs.
  - `recognize`: a placeholder still takes the single-photo + `Stitcher` path. A recognized page sends all of its scans with its `Target`, and only that page changes.
- App, `TabNotebook/App/PageView.swift`:
  - New menu actions «Об'єднати з наступною» (`rectangle.stack.badge.plus`) and «Розділити» (`scissors`).
  - New `SplitView` sheet with one «Розділити перед рядком N» button per row.
  - A «Увага» alert shows `store.notice`.
  - Merge is disabled on the last page, when either page is unrecognized, or while either page is being recognized. Split is disabled when the page has fewer than 2 systems, or while it is being recognized.
- Tests:
  - `Tests/CoreTests/MergeSplitTests.swift` (12 tests): `testSC4_mergeConcatenatesSystemsAndSources`, `testSC4_splitAtSystemK`, `testSC4_mergeThenSplitRoundTrip`, `testSC21_mergeShiftsLoops`, `testSC21_splitDropsCrossingLoop`, plus orphan-scan, boundary and refusal tests.
  - `Tests/CoreTests/RecognitionRequestTests.swift` (8 tests): `testSC5_bodyCarriesAllImagesInOrder`, `testSC5_pickMatchesTargetTitle`, `testSC5_reRecognitionTouchesOnlyTargetPage`, the correction body, the wrapper prompt, target counting, the `noTabs` throw, and resizing of `applyRecognized` sources and loops.

**Commits**
- `ef41998` feat(core): merge, split and multi-image re-recognition of compositions
- `087d26e` feat(app): merge and split actions, multi-image re-recognition
- This document is not in either commit. The phase-guard hook blocks `git add` on it, so it is left uncommitted for the daemon's end-of-run commit.

**Verification**
- `swift test` → `Executed 99 tests, with 0 failures (0 unexpected)`. This includes the existing `CoreTests.testRequestBody`, which passed unchanged.
- `swift test --filter "MergeSplitTests|RecognitionRequestTests|testRequestBody"` → 21 tests, 0 failures.
- `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` → `** BUILD SUCCEEDED **`, with no warnings in the touched files. The untracked `build/` folder that xcodebuild created was deleted afterwards.

**IDs satisfied:** SC-4, SC-5, SC-21. D-1: compositions keep their `sources` and the shared scan registry. D-2: re-recognition uses `Target`, and the response schema is unchanged. D-8: loops are moved by linear bar index. D-9: on merge the tracks are combined, on split they stay in the first part, and no audio file is deleted. D-10: deletion is strict — scan files are removed only after the index is saved, and only when unreferenced, and an orphan-scan test covers it.

**Deviations**
- `Page.split(atSystem:)` returns `SplitResult?` instead of `SplitResult`. It returns `nil` when `k` is outside `1..<systemCount` or the page has no piece, so a bad index cannot crash the app.
- `LoopRange.split(at:)` is a static `LoopRange.split(_ loops:, at:)`, because it works on an array of loops, not a single one.
- The Notebook-level `merge`, `split`, `reRecognize` and `PageEdit` are additions. Without them the store logic would only exist in the UIKit-bound `NotebookStore`, which `swift test` cannot exercise.
- `Stitcher.reread` and `Stitcher.firstPart` are no longer called by the store, because a recognized page now always sends all of its scans. They stay in Core with their existing tests.

**Where reality diverged:** size and duration matched the forecast. The risk that actually needed work was the posterior's second one: when a multi-photo re-read returns a different number of systems, the `ScanRef` ranges become stale. `applyRecognized` now resizes the ranges.

**Known limitation:** merging two pieces from the same scan (different `pieceIndex`) gives a page whose target is only the first piece on that photo. Re-reading it would return only that piece. This case is not handled.

**Blocked calls:** two, both from the phase-guard hook and both on this document. It refused a `python3` write, so all edits were made with the Edit tool instead. It also refused `git add`, so the daemon commits the document.

**Delegation cost:** none. No subagents were used.

**What would have made this cheaper:** the doc could have said up front that the store is UIKit-only, so "re-recognition touches only the target page" and "no orphans" must be proved through Core-level Notebook functions.

**Decisions not in the doc**
- Merge joins adjacent ScanRefs that have the same scan and `pieceIndex` and contiguous ranges into one ref, so split→merge restores the original `sources` and no image is sent twice — TabNotebook/Core/Notebook.swift:321
- Merged `hasClean` = either page's `hasClean`; a missing piece on `self` takes `next.piece` — TabNotebook/Core/Notebook.swift:317
- Merged note joins only the non-empty notes with "\n" — TabNotebook/Core/Notebook.swift:333
- Split keeps `questions`, `note`, `knownChords`/`knownTempos`, `titleEdited` and `createdAt` in the first part; the second part gets a copy of `tags`, the original `createdAt`, `hasClean = true`, and an unchanged piece title/tempo/time — TabNotebook/Core/Notebook.swift:375
- A ScanRef that crosses the split boundary has `continuesOnNext` cleared on its first-part copy — TabNotebook/Core/Notebook.swift:362
- A ScanRef with `systems == nil` goes to the first part on split — TabNotebook/Core/Notebook.swift:349
- `applyRecognized` resizes source ranges: each source keeps its count, any growth goes to the last source, and any shrink is taken from the end (empty ranges allowed) — TabNotebook/Core/Notebook.swift:401
- Merge requires both pages to be recognized (`piece != nil`); this excludes placeholders and ready-PDF pages — TabNotebook/Core/Notebook.swift:428
- Target title is the handwritten `piece.title`, falling back to the page title; `imageCount` counts unique scans — TabNotebook/Core/Notebook.swift:301
- One-photo variant of the Target prompt, because the contract wording ("послідовні сторінки… продовжується на наступних") assumes ≥ 2 photos — TabNotebook/Core/ClaudeProtocol.swift:96
- Ukrainian plural for the photo count ("послідовні сторінки" for 2–4, "послідовних сторінок" otherwise) — TabNotebook/Core/ClaudeProtocol.swift:106
- With a target, the correction prompt says «Поверни всю вправу» instead of «сторінку» — TabNotebook/Core/ClaudeProtocol.swift:133
- The re-recognition notice text for loops beyond the new end: «Цикл «X» виходив за кінець п'єси після повторного розпізнавання й видалений.» — TabNotebook/App/NotebookStore.swift:245
- Merge/split are refused while either page is being recognized, so an in-flight response cannot land on a page that no longer exists — TabNotebook/App/NotebookStore.swift:262
- Redirects that pointed at the removed page now point at the merged page — TabNotebook/App/NotebookStore.swift:266
- A failed index save rolls back the notebook and re-renders or deletes the PDFs it touched — TabNotebook/App/NotebookStore.swift:292
- Several dropped loops are shown in one alert, one line each — TabNotebook/App/NotebookStore.swift:312
- The merge button is also disabled when the next page is unrecognized or busy — TabNotebook/App/PageView.swift:72
- The split sheet lists rows 2…systemCount (row N → system index N−1) — TabNotebook/App/PageView.swift:141
