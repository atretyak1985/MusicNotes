# Phase 8 — Збережений темп і збережені цикли
Status: Pending
**Covers:** SC-14, SC-15, SC-16, SC-20, SC-21
**Repo:** `MusicNotes` · **Branch:** `feat/tempo-loops` · **Depends on:** 3, 7 · **Estimate:** 1d
**Depends on decisions:** D-7, D-8, D-10
**Verify:** normal
**Review:** on
**Effort:** medium
**Quality:** strict — D-10

## In plain words

Темп, який розпізнав Claude, буває хибним або його взагалі немає. Після цієї фази темп можна виправити в інформації про сторінку або просто в плеєрі: кнопками плюс-мінус чи тапаючи пальцем у такт. Виправлений темп друкується на аркуші, знаходиться пошуком і не зникає після повторного розпізнавання. Якщо темпу немає, плеєр грає в темпі 80 і пропонує вказати справжній. Виділений цикл тепер можна зберегти з назвою, швидко вибрати зі списку, перейменувати чи видалити, і він переживає перезапуск застосунку.

## Goal

- Core: `Piece.tempoSource` (`recognized` | `user`; кодується лише як `user`), `Page.setTempo(_:)`, `Page.applyRecognized` зберігає `tempo` при `user`, `Playback.needsTempoPrompt(piece:)`, CRUD циклів на `Page` (`addLoop`, `renameLoop`, `removeLoop`).
- App: `NotebookStore.setTempo(_:bpm:)` з перемальовуванням PDF і `revision += 1`, `saveLoop`/`renameLoop`/`deleteLoop`. Поле темпу в `PageInfoView`, ±1/±5 і тап-темп у `TransportBar`, пропозиція «Вказати темп», меню «Цикли» і «Зберегти цикл».

## Out of scope

- Без бектреків (фаза 9).
- Без зміни темпу всередині п'єси (Non-goals у `spec.md`).
- Без змін у `ClaudeProtocol.schema` (`tempoSource` не з'являється в схемі).
- Без змін у логіці merge/split циклів (вона з фази 3). Тут лише показ попереджень.
- Без змін у `Tests/CoreTests/CoreTests.swift`.

## Files to Create / Files to Modify

Create:
- `TabNotebook/App/Playback/LoopsMenu.swift`: меню збережених циклів (вибрати, перейменувати, видалити) + лист «Зберегти цикл» з полем назви
- `Tests/CoreTests/TempoLoopsTests.swift`

Modify:
- `TabNotebook/Core/Score.swift`: `TempoSource`, `Piece.tempoSource` (`decodeIfPresent ?? .recognized`), `encode(to:)` пише `tempoSource` лише для `.user`
- `TabNotebook/Core/Notebook.swift`: `Page.setTempo(_:)`, `applyRecognized` (перевірка `tempoSource`), `addLoop`/`renameLoop`/`removeLoop`
- `TabNotebook/Core/PlaybackRenderer.swift`: `Playback.needsTempoPrompt(piece:)`
- `TabNotebook/App/NotebookStore.swift`: `setTempo`, `saveLoop`, `renameLoop`, `deleteLoop`; `edit(_:title:tags:note:)` приймає `tempo: Int?`
- `TabNotebook/App/PageView.swift`: поле «Темп (♩ =)» у `PageInfoView`, `alert` для `store.notice`
- `TabNotebook/App/Playback/TransportBar.swift`: −5, −1, +1, +5 (межі 20…300), «Тап» (`TapTempo`, скидання після 2 с без тапів), «Вказати темп», `LoopsMenu`, «Зберегти цикл» (активна лише з виділенням)

## Implementation Details

- `testRequestBody` (`CoreTests.swift:127-137`) вимагає, щоб кожен закодований ключ `Piece(title:systems:)` був у схемі. Тому `tempoSource` за замовчуванням не кодується. Схема лишається без змін.
- `setTempo(bpm)`: `piece.tempo = bpm`, `piece.tempoSource = .user`. Store перемальовує `<id>.pdf` (`PDFRenderer.pdf(sheet:)`, друкується «♩ = bpm») і збільшує `revision`. Пошук `Page.matches` бачить нове значення через `tempos`.
- Тап-темп у транспорті: `TapTempo.bpm(taps:)` округлюється до цілого → `store.setTempo`. Якщо гра йде, `PlaybackController` перебудовує розклад від поточної долі.
- `needsTempoPrompt`: `piece.tempo == 0`. `TransportBar` показує «♩ = 80 (не вказано)» і кнопку «Вказати темп», що відкриває `PageInfoView`.
- Зберегти цикл: назва непорожня після trim, межі — `controller.selection`. Вибір у меню ставить `controller.selection = firstBar...lastBar`.
- Нумерація тактів: лінійний індекс `Page.barIndex` (фаза 3) має збігатися з нумерацією `Timeline` (фаза 4). Якщо в `Timeline` є приватний помічник, він замінюється викликом спільного `Page`/`Piece` API, а тест це фіксує.
- Попередження з `store.notice` (фаза 3 — розділення, повторне розпізнавання) показуються `alert`-ом «Цикл видалено» з текстом.
- Тести мають SC у назвах: `testSC14_userTempoSurvivesReRecognition`, `testSC14_userTempoIsSearchable` (`Notebook.search("80")`), `testSC14_tempoSourceEncodedOnlyForUser`, `testSC15_tapTempoSetsRoundedBpm`, `testSC16_missingTempoPromptsAndPlaysAt80`, `testSC20_loopsRoundTripThroughNotebookJSON`, `testSC21_reRecognitionDropsOutOfRangeLoops`, `testTimelineBarNumberingMatchesPageBarIndex`.

## Copy-paste Agent Prompt

```
Repo: MusicNotes, work on your run branch.
Spec (read first): specs/001-compositions-and-player/spec.md — SC-14, SC-15, SC-16, SC-20, SC-21; specs/001-compositions-and-player/README.md (Decisions D-7, D-8; Architecture decision 13).
Data model: specs/001-compositions-and-player/data-model.md (Piece.tempoSource, LoopRange).
Read first for conventions: TabNotebook/Core/Score.swift, TabNotebook/Core/Notebook.swift, TabNotebook/Core/TapTempo.swift, TabNotebook/App/NotebookStore.swift, TabNotebook/App/PageView.swift, TabNotebook/App/Playback/TransportBar.swift, Tests/CoreTests/CoreTests.swift (testRequestBody constraint).

Tasks:
1. Write Tests/CoreTests/TempoLoopsTests.swift first; name tests with the SC id they prove (testSC14_…, testSC15_…, testSC16_…, testSC20_…, testSC21_…).
2. Core: TempoSource + encode rule, Page.setTempo, applyRecognized keeps user tempo, loop CRUD, needsTempoPrompt; unify bar numbering with Timeline.
3. Store: setTempo (re-render PDF, revision), loop CRUD, tempo in edit().
4. UI: tempo field in PageInfoView, ±/tap/prompt in TransportBar, LoopsMenu + "Зберегти цикл", notice alert.

Verify (from the repo root):
swift test
xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build

TICK CONTRACT: at start flip `Status:` to `In progress` in specs/001-compositions-and-player/phase-8-tempo-saved-loops.md. The moment a task's verification passes, tick every Acceptance Criteria checkbox it satisfies in that doc, one edit per task, never batched. Do not tick or perform [LAND]/[MANUAL] items. When the last executable checkbox is ticked, fill `## Completion Report`: what shipped, commits, verification output, deviations, Blocked calls, Delegation cost, What would have made this cheaper, Decisions not in the doc (`- <what> — <file>:<line>`).

Report back: the commit list, the `swift test` summary line, the xcodebuild result line.
```

## Dependencies

- Фаза 3: `applyRecognized`, `barIndex`, `notice`. Фаза 7: `selection`, `TransportBar`, `PlaybackController`.

## Acceptance Criteria

- [ ] `Tests/CoreTests/TempoLoopsTests.swift` містить `testSC14_`, `testSC15_`, `testSC16_`, `testSC20_`, `testSC21_`, і `swift test --filter TempoLoopsTests` проходить
- [ ] `testSC14_userTempoSurvivesReRecognition`: після `setTempo(80)` і `applyRecognized` з відповіддю `tempo: 120` маємо `piece.tempo == 80`
- [ ] `testSC14_tempoSourceEncodedOnlyForUser`: JSON `Piece(title:systems:)` не містить `"tempoSource"`, а після `setTempo` містить `"tempoSource":"user"`
- [ ] `testSC16_missingTempoPromptsAndPlaysAt80`: для `tempo == 0` `needsTempoPrompt == true` і `effectiveTempo == 80`
- [ ] `testSC20_loopsRoundTripThroughNotebookJSON`: цикл «соло» 2…4 після encode/decode `Notebook` дорівнює вихідному
- [ ] `testTimelineBarNumberingMatchesPageBarIndex`: для `repeats.json` і фікстури з порожньою системою лінійні індекси збігаються для кожного такту
- [ ] `swift test` проходить повністю, зокрема наявний `testRequestBody`
- [ ] `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` закінчується рядком `** BUILD SUCCEEDED **`
- [ ] [MANUAL] Розділ D з `quickstart.md` (SC-14, SC-15, SC-16, SC-20, SC-21) пройдено на симуляторі iPhone 18 Pro
- [ ] [LAND] PR фази злито в main

## Risks

- Blast radius: 8 callers in TabNotebook/App, Tests/CoreTests — TabNotebook/App/RootView.swift:145, Tests/CoreTests/CoreTests.swift:65, :68, :74, :103, :105, :108, :135 (sources: rg; serena not connected in this session)
- Кодування `tempoSource` за замовчуванням ламає `testRequestBody`. Тому кодується лише `user`.
- Конфлікти в `TransportBar.swift` і `PageView.swift` зі змінами фаз 3 і 7: фаза стартує після злиття обох.

## Notes

- Межі темпу 20…300 обрано як розумний діапазон для гітарних вправ. Поле в `PageInfoView` приймає лише цілі.

## Guard

```yaml
kind: guard
protected_paths:
  - ".github/workflows/*.yml"
  - "TabNotebook.xcodeproj/project.pbxproj"
  - "Package.swift"
  - "Tests/CoreTests/CoreTests.swift"
  - "TabNotebook/Core/ClaudeProtocol.swift"
  - "TabNotebook/Core/Migration.swift"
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
areas: [TabNotebook/Core, TabNotebook/App, TabNotebook/App/Playback, Tests/CoreTests]
files: [TabNotebook/Core/Score.swift, TabNotebook/Core/Notebook.swift, TabNotebook/Core/PlaybackRenderer.swift, TabNotebook/Core/Timeline.swift, TabNotebook/App/NotebookStore.swift, TabNotebook/App/PageView.swift, TabNotebook/App/Playback/TransportBar.swift, TabNotebook/App/Playback/LoopsMenu.swift, Tests/CoreTests/TempoLoopsTests.swift]
size_band: M
duration_band: 90m-4h
outcome: done
risks: ["tempoSource encoding breaks testRequestBody", "bar numbering mismatch"]
confidence: 0.7
```

## Completion Report
