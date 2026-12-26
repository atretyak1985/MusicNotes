# Phase 8 — Збережений темп і збережені цикли
Status: Done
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

- [x] `Tests/CoreTests/TempoLoopsTests.swift` містить `testSC14_`, `testSC15_`, `testSC16_`, `testSC20_`, `testSC21_`, і `swift test --filter TempoLoopsTests` проходить
- [x] `testSC14_userTempoSurvivesReRecognition`: після `setTempo(80)` і `applyRecognized` з відповіддю `tempo: 120` маємо `piece.tempo == 80`
- [x] `testSC14_tempoSourceEncodedOnlyForUser`: JSON `Piece(title:systems:)` не містить `"tempoSource"`, а після `setTempo` містить `"tempoSource":"user"`
- [x] `testSC16_missingTempoPromptsAndPlaysAt80`: для `tempo == 0` `needsTempoPrompt == true` і `effectiveTempo == 80`
- [x] `testSC20_loopsRoundTripThroughNotebookJSON`: цикл «соло» 2…4 після encode/decode `Notebook` дорівнює вихідному
- [x] `testTimelineBarNumberingMatchesPageBarIndex`: для `repeats.json` і фікстури з порожньою системою лінійні індекси збігаються для кожного такту
- [x] `swift test` проходить повністю, зокрема наявний `testRequestBody`
- [x] `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` закінчується рядком `** BUILD SUCCEEDED **`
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
  - id: Playback.clampedTempo
    evidence: TabNotebook/Core/PlaybackRenderer.swift:37
  - id: Page.tempos
    evidence: TabNotebook/Core/Notebook.swift:132
  - id: NotebookStore.page(_:)
    evidence: TabNotebook/App/NotebookStore.swift:103
  - id: NotebookStore.commit
    evidence: TabNotebook/App/NotebookStore.swift:314
  - id: 'PageView onChange(of: page.piece) -> playback.load'
    evidence: TabNotebook/App/PageView.swift:50
drift: []
checked_callers:
  - TabNotebook/App/RootView.swift:145
  - Tests/CoreTests/CoreTests.swift:65
  - Tests/CoreTests/CoreTests.swift:68
  - Tests/CoreTests/CoreTests.swift:74
  - Tests/CoreTests/CoreTests.swift:103
  - Tests/CoreTests/CoreTests.swift:105
  - Tests/CoreTests/CoreTests.swift:108
  - Tests/CoreTests/CoreTests.swift:135
source: daemon
written_at: "2026-12-26T19:11:16Z"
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

```yaml
kind: posterior
written_at: 2026-12-26T19:20:00Z
areas: [TabNotebook/Core, TabNotebook/App, TabNotebook/App/Playback, Tests/CoreTests]
files: [TabNotebook/Core/Score.swift, TabNotebook/Core/Notebook.swift, TabNotebook/Core/PlaybackRenderer.swift, TabNotebook/Core/Timeline.swift, TabNotebook/Core/ScoreLayout.swift, TabNotebook/App/NotebookStore.swift, TabNotebook/App/PageView.swift, TabNotebook/App/Playback/TransportBar.swift, TabNotebook/App/Playback/PlaybackController.swift, TabNotebook/App/Playback/LoopsMenu.swift, Tests/CoreTests/TempoLoopsTests.swift]
size_band: M
duration_band: 90m-4h
outcome: done
risks: ["a tempo change re-runs PlaybackController.load, which stops playback instead of rebuilding from the current beat", "the BarNumbering helper is also used by ScoreLayout, not only by Timeline", "the new LoopsMenu.swift must be picked up by the synchronized Xcode group without touching project.pbxproj"]
confidence: 0.75
```

## Decisions

- **D-19** (auto: merge) — autopilot merged change request https://github.com/atretyak1985/MusicNotes/pull/15 — verify, review, test-first and CI green → merged at 67652c6bad6a76b9180085109846f887b6dd12fe

## Completion Report

**What shipped** (SC-14, SC-15, SC-16, SC-20, SC-21; D-7, D-8, D-10)
- Core: `TempoSource` (`recognized` | `user`) and `Piece.tempoSource`. It decodes with `decodeIfPresent ?? .recognized`, and `encode(to:)` writes it only for `.user`, so `ClaudeProtocol.schema` and `testRequestBody` stay unchanged. Also: `Page.setTempo(_:)`; `applyRecognized` keeps a user tempo; `Page.addLoop`/`renameLoop`/`removeLoop`; and new `Playback` helpers `needsTempoPrompt(piece:)`, `tempoRange` (20…300), `clampedTempo`, `steppedTempo(_:by:)` and `tapTempo(taps:)` (`TapTempo.bpm` rounded and clamped).
- Bar numbering is unified. The private `BarNumbering` helper in `Timeline.swift` is gone, and every caller now uses the shared `Piece.firstBars` / `Piece.barIndex(system:measure:)`: `Page.barIndex` delegates to it, and `ScoreLayout` uses `piece.firstBars`. `testTimelineBarNumberingMatchesPageBarIndex` pins this down for `repeats.json` and for an inline piece with an empty system.
- Store: `setTempo(_:bpm:)` goes through `commit`, which re-renders `<id>.pdf`, saves and bumps `revision` (and rolls back if the write fails). Also `saveLoop`/`renameLoop`/`deleteLoop`, and `edit(_:title:tags:note:tempo:)`.
- Playback: on a tempo-only change, `PlaybackController.load(sheet:)` no longer stops. If playing, it rebuilds the schedule from the current beat, inside the selection loop too.
- UI: a «Темп (♩ =)» field in `PageInfoView` (whole numbers 20…300; Save is disabled for invalid input). `TransportBar` gains −5/−1/+1/+5, a «Тап» button (window of the last 8 taps, resets after 2 s without taps), and «Вказати темп» next to «♩ = 80 (не вказано)», which opens `PageInfoView`. It also gains the `LoopsMenu` (choose / rename / delete) and «Зберегти цикл», which is enabled only while there is a selection and opens `SaveLoopSheet`. The `store.notice` alert is now titled «Цикл видалено».

**Commits**
- `8d48db6` feat(core): user tempo source, loop CRUD and shared bar numbering
- `67bc389` feat(playback): tempo field, ±/tap tempo, tempo prompt and saved loops menu
- This phase doc is left for the daemon's end-of-run commit, because the `phase-guard` hook refuses `git add` of the doc from Bash.

**Verification**
- `swift test --filter TempoLoopsTests`: `Executed 12 tests, with 0 failures`
- `swift test`: `Executed 133 tests, with 0 failures (0 unexpected)`, including `testRequestBody`
- `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build`: `** BUILD SUCCEEDED **`. I deleted the `build/` output afterwards so it would not be committed. `project.pbxproj` is untouched: the synchronized root group picks up `LoopsMenu.swift`.

**Deviations**
- `PlaybackController.swift` and `ScoreLayout.swift` were modified although the Files list does not name them. `PlaybackController` needed it because the doc requires rebuilding the schedule from the current beat on a tempo change, and without the change `load` would stop playback. `ScoreLayout` was the second caller of the removed `BarNumbering`.
- Extra tests beyond the named ones: `testSC14_recognizedTempoIsReplacedByReRecognition`, `testSC14_setTempoClampsAndNeedsPiece`, `testSC15_tempoStepsStayInRange`, `testSC20_loopCRUD`.
- Not done (`[MANUAL]`/`[LAND]`, not mine): the quickstart section D check on the simulator, and the PR merge.

**Blocked calls**: the `phase-guard` hook refused a Bash write and a `git add` of this doc. I edited it with the Edit tool and left the commit to the daemon.
**Delegation cost**: none (no subagents).
**What would have made this cheaper**: saying in the doc that `BarNumbering` is also used by `ScoreLayout`, and that the tempo change flows through `PageView.onChange(of: page.piece)` → `load`, which stops playback.

**Decisions not in the doc**
- `Page.setTempo` clamps to 20…300 and returns `false` when the page has no piece — TabNotebook/Core/Notebook.swift:406
- `addLoop` accepts the bounds in either order and rejects bars outside `0..<barCount` — TabNotebook/Core/Notebook.swift:419
- The tempo range lives in Core as `Playback.tempoRange` — TabNotebook/Core/PlaybackRenderer.swift:34
- An empty tempo field in `PageInfoView` means "leave the tempo unchanged" (there is no way to clear back to 0) — TabNotebook/App/PageView.swift:192
- `edit` only marks the tempo as `user` when the value differs from the current one — TabNotebook/App/NotebookStore.swift:152
- `setTempo` does nothing when the same tempo is already `user` (no PDF re-render on repeated taps) — TabNotebook/App/NotebookStore.swift:163
- A piece that differs only in tempo/tempoSource counts as "same piece" in `PlaybackController.load` — TabNotebook/App/Playback/PlaybackController.swift:93
- Tap tempo uses only the last 8 taps — TabNotebook/App/Playback/TransportBar.swift:157
- The tap reset is checked on the next tap, and the tap counter on the button also clears after 2 s — TabNotebook/App/Playback/TransportBar.swift:166, :173
- The notice alert keeps a single title, «Цикл видалено», for both split and re-recognition drops — TabNotebook/App/PageView.swift:57

**Where reality diverged**: this was close to the forecast. The two risks I named in the posterior both came true and were handled: playback restarting on a tempo change, and `BarNumbering` also being used by `ScoreLayout`.
