# Phase 2 — Прапорці продовження й автосклеювання під час імпорту
Status: Pending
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

- [ ] `Tests/CoreTests/StitchTests.swift` містить `testSC1_` і `testSC2_`, і `swift test --filter StitchTests` проходить
- [ ] `testSC2_continuedPieceIsStitched`: хвіст має `piece.systems.count` = сума систем обох частин, `sources.count == 2`, назва — з `continued-a.json`
- [ ] `testSC2_noStitchAcrossImports`: ті самі фікстури з різним `importID` дають 2 окремі сторінки
- [ ] `testSchemaRequiresContinuationFlags`: `required` схеми piece містить `"continuesFromPrevious"` і `"continuesOnNext"`
- [ ] `grep -c "continuesFromPrevious" TabNotebook/Core/ClaudeProtocol.swift` повертає щонайменше `2` (схема + інструкція)
- [ ] `swift test` проходить повністю, зокрема наявний `testRequestBody`
- [ ] `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` закінчується рядком `** BUILD SUCCEEDED **`
- [ ] [MANUAL] Кроки B.1 і B.3 з `quickstart.md` (SC-1, SC-2) пройдено з ключем Claude API на реальних фото
- [ ] [LAND] PR фази злито в main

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

## Completion Report
