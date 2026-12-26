# Phase 3 — «Об'єднати», «Розділити» й повторне розпізнавання з кількох фото
Status: Pending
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

- [ ] `Tests/CoreTests/MergeSplitTests.swift` містить `testSC4_` і `testSC21_`, і `swift test --filter MergeSplitTests` проходить
- [ ] `testSC4_splitAtSystemK`: сторінка з 5 системами при k = 2 дає частини з 2 і 3 системами, а `merged` повертає 5 систем у вихідному порядку (`==` масивів)
- [ ] `testSC21_splitDropsCrossingLoop`: цикл через межу є в `droppedLoops`, цикл у другій частині має `firstBar`/`lastBar`, зменшені на `barK`
- [ ] `Tests/CoreTests/RecognitionRequestTests.swift` містить `testSC5_`: тіло для 2 фото має 2 image-блоки в порядку `sources` і текст із назвою цільової п'єси
- [ ] `testSC5_reRecognitionTouchesOnlyTargetPage`: інша сторінка, що посилається на той самий скан, лишається `==` до і після
- [ ] Тест без сиріт: після merge і split на тимчасовій теці кількість файлів у `scans/` дорівнює кількості `Notebook.scans`
- [ ] `swift test` проходить повністю, зокрема наявний `testRequestBody`
- [ ] `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` закінчується рядком `** BUILD SUCCEEDED **`
- [ ] [MANUAL] Кроки B.4 і B.5 з `quickstart.md` (SC-4, SC-5) пройдено на симуляторі iPhone 18 Pro
- [ ] [LAND] PR фази злито в main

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

## Completion Report
