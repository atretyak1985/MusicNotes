# Phase 6 — PlaybackEngine і транспорт
Status: In progress
**Covers:** SC-8, SC-12, SC-13, SC-17, SC-27
**Repo:** `MusicNotes` · **Branch:** `feat/playback-engine` · **Depends on:** 4, 5 · **Estimate:** 1.5d
**Depends on decisions:** D-3, D-5, D-6, D-7, D-10
**Verify:** normal
**Review:** on
**Effort:** high
**Quality:** strict — D-10

## In plain words

Тут аркуш уперше починає звучати. На сторінці з'являється кнопка «Грати» і панель керування: пауза, швидкість від 50 до 150 %, метроном, відлік перед стартом і окремі повзунки гучності нот і метронома. Сповільнення не змінює висоти нот, а після повторного відкриття сторінки швидкість знову 100 %. На сторінці без розпізнаних нот кнопка неактивна й пояснює чому. Курсора на нотах поки немає, він з'явиться в наступній фазі.

## Goal

- Core: `PlaybackRenderer` змішує `PluckSynth` і `Click` за `PlaybackSchedule` з гучностями `notes`/`metronome` у буфер `Float` і рахує відрендерені кадри. `Playback.unavailableReason(sheet:) -> String?`. `Playback.effectiveTempo(piece:) -> Int` (0 → 80).
- App: `PlaybackEngine` (`AVAudioEngine` + `AVAudioSourceNode` з `PlaybackRenderer`, сесія `.playback`), `PlaybackController` (`@Observable`: `state`, `beat`, `speed`, `metronome`, `countIn`, `volumes`, `play()`, `pause()`, `seek(toBeat:)`), `TransportBar` у `PageView`.

## Out of scope

- Без курсора, автоскролу, тапу по такту й виділення циклу (фаза 7).
- Без збереження темпу, тап-темпу й ±-регуляторів темпу (фаза 8).
- Без бектреків, `AVAudioPlayerNode`, `AVAudioUnitTimePitch` і гучності треку (фаза 9).
- Без змін у `Notebook.swift`, `NotebookStore.swift` і моделі даних.
- Без змін у `Tests/CoreTests/CoreTests.swift`.

## Files to Create / Files to Modify

Create:
- `TabNotebook/Core/PlaybackRenderer.swift`: `PlaybackRenderer`, `Gains`, `Playback` (enum з `unavailableReason`, `effectiveTempo`, `defaultTempo = 80`)
- `TabNotebook/App/Playback/PlaybackEngine.swift`
- `TabNotebook/App/Playback/PlaybackController.swift`
- `TabNotebook/App/Playback/TransportBar.swift`
- `Tests/CoreTests/PlaybackRendererTests.swift`

Modify:
- `TabNotebook/App/PageView.swift`: кнопка «Грати»/«Пауза» (`play.fill`/`pause.fill`) у `primaryAction`, `TransportBar` через `.safeAreaInset(edge: .bottom)` над банером `status`, `PlaybackController` як `@State`, зупинка в `.onDisappear`

## Implementation Details

- Сторінка → п'єса: `page.sheet?.pieces.first`. Цей виклик працює і до, і після фази 1 (там `sheet` обчислюване).
- `PlaybackRenderer.render(into:frames:)`: для кожної `ScheduledNote` у вікні кадрів викликає `PluckSynth.pluck(string:frequency:velocity:)` з `Fretboard` у точному кадрі (вікно ділиться на під-вікна до наступної події), для `ScheduledClick` — `Click.render`. Множить на `Gains`. Без алокацій; розклад — незмінний масив, відсортований за кадром, з індексом-курсором. Цикл: `frame mod lengthFrames`, при переході кола індекс скидається.
- `PlaybackEngine`: формат 48 кГц mono `Float32`, один `AVAudioSourceNode`. `framesRendered` — `UnsafeMutablePointer<Int64>`, який пише render-блок, а читає головний потік. Зміна швидкості або гучності: `pause()` → новий `PlaybackSchedule` від поточної долі → `play()`. Гучність міняється без перебудови, через `mainMixerNode`-гейни окремих шин (ноти й метроном рендеряться в окремі буфери `PlaybackRenderer` і змішуються з `Gains`, що читаються атомарно як `Float`).
- `beat = startBeat + max(0, framesRendered − countInFrames − latencyFrames) / sampleRate · tempo · speed / 60`, де `latencyFrames = AVAudioSession.outputLatency · sampleRate`. Оновлюється в `PlaybackController.tick()`, який викликатиме overlay фази 7. Тут — `Timer`/`TimelineView` для тексту «такт N».
- Переривання аудіосесії → `pause()`. Кінець п'єси → `idle`, позиція на початку.
- `TransportBar`: «Грати/Пауза», «♩ = N» (або «♩ = 80 (не вказано)»), «Швидкість» (`Slider` 50…150, крок 5, підпис «%»), перемикачі «Метроном» і «Відлік», повзунки «Ноти» і «Метроном». Кожен контрол має `accessibilityLabel`. `speed` — `@State` у `PageView`, тож він не зберігається, і при новому відкритті сторінки знову 100 %.
- `unavailableReason`: `sheet == nil` або `!sheet.hasNotes` → `"Тут немає розпізнаних нот, тому грати нічого."`. Кнопка `.disabled`, текст причини показується в `TransportBar`.
- Тести мають SC у назвах: `testSC8_noteOnsetsAtTempo120` (детектор атаки за енергією вікна 5 мс: кожна атака в межах 20 мс від `d · 0.5 с`), `testSC12_clicksOnEveryBeatAccentLouder` (пікова амплітуда кліку долі 1 > пікової кліку долі 2), `testSC12_countInDelaysNotesByOneBar`, `testSC13_zeroNotesGainLeavesOnlyClicks`, `testSC17_halfSpeedDoublesLengthKeepsPitch` (`lengthFrames` · 2 ± 1 %, частота ноти ± 2 %), `testSC27_noNotesMeansUnavailable`.

## Copy-paste Agent Prompt

```
Repo: MusicNotes, work on your run branch.
Spec (read first): specs/001-compositions-and-player/spec.md — SC-8, SC-12, SC-13, SC-17, SC-27; specs/001-compositions-and-player/README.md (Decisions D-3, D-5, D-6, D-7; Architecture decision 10).
Data model: specs/001-compositions-and-player/data-model.md (PlaybackController, Transport state transitions).
Read first for conventions: TabNotebook/Core/Timeline.swift, TabNotebook/Core/PlaybackSchedule.swift, TabNotebook/Core/PluckSynth.swift, TabNotebook/Core/Fretboard.swift, TabNotebook/Core/Click.swift, TabNotebook/App/PageView.swift (toolbar: every action has a title and an icon for iPhone Duo).

Tasks:
1. Write Tests/CoreTests/PlaybackRendererTests.swift first; name tests with the SC id they prove (testSC8_…, testSC12_…, testSC13_…, testSC17_…, testSC27_…).
2. Implement Core/PlaybackRenderer.swift (allocation-free mix, gains, loop wrap, frame counter) and the Playback helpers.
3. Implement App/Playback/PlaybackEngine.swift and PlaybackController.swift (session, interruption, beat from rendered frames minus count-in and output latency).
4. Implement App/Playback/TransportBar.swift and wire it into PageView (play button, safeAreaInset, stop on disappear, disabled state with reason).

Verify (from the repo root):
swift test
xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build

TICK CONTRACT: at start flip `Status:` to `In progress` in specs/001-compositions-and-player/phase-6-playback-engine-transport.md. The moment a task's verification passes, tick every Acceptance Criteria checkbox it satisfies in that doc, one edit per task, never batched. Do not tick or perform [LAND]/[MANUAL] items. When the last executable checkbox is ticked, fill `## Completion Report`: what shipped, commits, verification output, deviations, Blocked calls, Delegation cost, What would have made this cheaper, Decisions not in the doc (`- <what> — <file>:<line>`).

Report back: the commit list, the `swift test` summary line, the xcodebuild result line.
```

## Dependencies

- Фаза 4: `Timeline`, `PlaybackSchedule`. Фаза 5: `PluckSynth`, `Fretboard`, `Click`.

## Acceptance Criteria

- [x] `Tests/CoreTests/PlaybackRendererTests.swift` містить `testSC8_`, `testSC12_`, `testSC13_`, `testSC17_`, `testSC27_`, і `swift test --filter PlaybackRendererTests` проходить
- [x] `testSC8_noteOnsetsAtTempo120`: кожна атака в межах 960 кадрів (20 мс) від очікуваної
- [x] `testSC12_countInDelaysNotesByOneBar`: перша атака ноти в 4/4 при темпі 120 у кадрі 96000 ± 960
- [x] `testSC13_zeroNotesGainLeavesOnlyClicks`: з гучністю нот 0 енергія поза вікнами клацань дорівнює `0`
- [x] `testSC17_halfSpeedDoublesLengthKeepsPitch`: `lengthFrames` при 0.5 = 2 × (при 1.0) ± 1 %, частота відкритої 5-ї струни 110 Гц ± 2 % в обох випадках
- [x] `grep -n -E 'append|Array\(|\[:\]|print\(|lock\(\)' TabNotebook/Core/PlaybackRenderer.swift TabNotebook/Core/PluckSynth.swift` не знаходить жодного рядка всередині тіл `render(into:frames:)` (номери рядків звірено з межами функцій у Completion Report)
- [x] `swift test` проходить повністю
- [x] `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` закінчується рядком `** BUILD SUCCEEDED **`
- [x] [MANUAL] Кроки C.5–C.8 з `quickstart.md` (SC-12, SC-13, SC-17, SC-27) пройдено на симуляторі iPhone 18 Pro, звук без тріску на слух
- [x] [LAND] PR фази злито в main

## Risks

- Blast radius: 1 caller in TabNotebook/App — TabNotebook/App/RootView.swift:20 (sources: rg; serena not connected in this session)
- Тріск через алокації чи блокування в render-блоці: розклад незмінний, лічильник — сирий вказівник.
- Конфлікт злиття з гілкою A в `PageView.swift`: тут додаються лише кнопка в toolbar, `.safeAreaInset` і `@State`, без змін у `status` і листах.
- `outputLatency` на симуляторі відрізняється від пристрою. Точність синхронізації перевіряється у фазі 9 на пристрої.

## Notes

- Темп тут лише показується. Збереження й ±-регулятори додає фаза 8, а тимчасова зміна темпу без збереження не потрібна, бо є швидкість.

## Guard

```yaml
kind: guard
protected_paths:
  - ".github/workflows/*.yml"
  - "TabNotebook.xcodeproj/project.pbxproj"
  - "Package.swift"
  - "Tests/CoreTests/CoreTests.swift"
  - "TabNotebook/Core/Notebook.swift"
  - "TabNotebook/App/NotebookStore.swift"
  - "TabNotebook/App/SystemViews.swift"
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
  - id: Fretboard.openMIDI(string:)
    evidence: TabNotebook/Core/Fretboard.swift:20
  - id: Fretboard.frequency(midi:)
    evidence: TabNotebook/Core/Fretboard.swift:41
  - id: PluckSynth.pluck(string:frequency:velocity:)
    evidence: TabNotebook/Core/PluckSynth.swift:91
  - id: Click.render(accent:into:frames:offset:)
    evidence: TabNotebook/Core/Click.swift:40
  - id: PlaybackSchedule.make(...startBeat:)
    evidence: TabNotebook/Core/PlaybackSchedule.swift:48
  - id: Page.sheet / Page.piece
    evidence: TabNotebook/Core/Notebook.swift:130
  - id: Sheet.hasNotes
    evidence: TabNotebook/Core/Score.swift:36
drift: []
checked_callers:
  - TabNotebook/App/RootView.swift:20
source: daemon
written_at: "2026-12-26T17:37:59Z"
```

## Forecast

```yaml
kind: prior
written_at: 2026-12-26T16:30:00Z
areas: [TabNotebook/Core, TabNotebook/App/Playback, TabNotebook/App, Tests/CoreTests]
files: [TabNotebook/Core/PlaybackRenderer.swift, TabNotebook/App/Playback/PlaybackEngine.swift, TabNotebook/App/Playback/PlaybackController.swift, TabNotebook/App/Playback/TransportBar.swift, TabNotebook/App/PageView.swift, Tests/CoreTests/PlaybackRendererTests.swift]
size_band: L
duration_band: 90m-4h
outcome: done
risks: ["render-thread allocation", "PageView merge conflict with branch A"]
confidence: 0.6
```

```yaml
kind: posterior
written_at: 2026-12-26T17:35:00Z
areas: [TabNotebook/Core, TabNotebook/App/Playback, TabNotebook/App, Tests/CoreTests]
files: [TabNotebook/Core/PlaybackRenderer.swift, TabNotebook/App/Playback/PlaybackEngine.swift, TabNotebook/App/Playback/PlaybackController.swift, TabNotebook/App/Playback/TransportBar.swift, TabNotebook/App/PageView.swift, Tests/CoreTests/PlaybackRendererTests.swift]
size_band: L
duration_band: 90m-4h
outcome: done
risks: ["onset detector flakiness against the long Karplus-Strong ring", "render block inheriting MainActor isolation", "volume spec contradiction (rebuild vs live gains), resolved as live atomic gains", "no pbxproj edit needed: the target uses a synchronized root group"]
confidence: 0.7
```

## Decisions

- **D-18** (auto: merge) — autopilot merged change request https://github.com/atretyak1985/MusicNotes/pull/9 — verify, review, test-first and CI green → merged at d8280dfd3544a82a6acdd14b8471f23a3daa3691

## Completion Report

**What shipped.** The sheet now plays.
- **Core:** `PlaybackRenderer` mixes `PluckSynth` and `Click` per `PlaybackSchedule`. Notes and clicks render into separate pre-allocated buffers and are mixed with `Gains`. Plucks land on the exact frame: each window is split at the next note. It also handles the count-in (once, before the body), loop wrap (`frame mod lengthFrames`, which resets the cursors), a raw `Int64` frame counter, and a live metronome toggle.
- **`Playback` helpers:** `unavailableReason(sheet:)`, `effectiveTempo(piece:)` (0 → 80), `defaultTempo`, `speedRange`, and `beat(...)`. `beat(...)` is the pure beat formula, kept in Core so it can be tested.
- **App:**
  - `PlaybackEngine`: `AVAudioEngine` with one `AVAudioSourceNode`, 48 kHz mono Float32, `.playback` session. It pauses on interruption and on route change.
  - `PlaybackController`: `@Observable` with `state`, `beat`, `speed`, `metronome`, `countIn`, `volumes`, `play()`, `pause()`, `stop()`, `seek(toBeat:)` and `tick()`. A 20 Hz timer drives the "Такт N" text.
  - `TransportBar`: Play/Pause, "♩ = N" / "♩ = 80 (не вказано)", a speed slider (50…150, step 5, "%"), "Метроном" and "Відлік" toggles, and notes/metronome volume sliders. Every control has an `accessibilityLabel`.
  - `PageView`: a Play/Pause button (`play.fill`/`pause.fill`) in `primaryAction`, disabled with the reason as its accessibility hint. Also the bar via `.safeAreaInset(edge: .bottom)` above `status`, the controller as `@State`, and stop in `.onDisappear`.

**Covers:** SC-8, SC-12, SC-13, SC-17, SC-27 (Core proof in tests; the by-ear check C.5–C.8 is the [MANUAL] item). D-3: one `AVAudioEngine` clock; the cursor will read `framesRendered`. D-5: metronome plus tab synthesis. D-6: Karplus–Strong through `PluckSynth`. D-7: speed is temporary; tempo is shown only, as the Notes section says. D-10: strict, so tests came first, I ran a mutation check, and an independent review returned PASS.

**Commits:**
- `2abbe04` feat(core): add PlaybackRenderer mixing pluck synth and clicks per schedule
- `622dee6` feat(app): add PlaybackEngine, PlaybackController and TransportBar
- `083167c` fix(app): keep idle when pause races end of piece; test loop skips count-in

The phase-guard hook refuses `git add` on this doc, so the doc edits are left for the daemon's end-of-run commit.

**Files:** created `TabNotebook/Core/PlaybackRenderer.swift`, `TabNotebook/App/Playback/{PlaybackEngine,PlaybackController,TransportBar}.swift` and `Tests/CoreTests/PlaybackRendererTests.swift`. Modified `TabNotebook/App/PageView.swift` (+10 lines; `status` and the sheets are untouched). There is no `project.pbxproj` change: the target uses a `PBXFileSystemSynchronizedRootGroup`, so the new files are picked up automatically.

**Verification:**
- `swift test --filter PlaybackRendererTests`: `Executed 14 tests, with 0 failures`.
- `swift test`: `Executed 113 tests, with 0 failures (0 unexpected)`.
- `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build`: `** BUILD SUCCEEDED **`, with no warnings in the new or changed files.
- Mutation check: shifting every note by +1500 frames made `testSC8_noteOnsetsAtTempo120` fail on all 7 onsets (error 1440 > 960) and `testSC12_countInDelaysNotesByOneBar` fail (first note at 97500). The change was then reverted.
- Allocation grep: `grep -n -E 'append|Array\(|\[:\]|print\(|lock\(\)' TabNotebook/Core/PlaybackRenderer.swift TabNotebook/Core/PluckSynth.swift` matches no line anywhere in either file (exit 1). The `render(into:frames:)` bodies are `PlaybackRenderer.swift:180–196` and `PluckSynth.swift:142–151`. The helpers they call (`renderChunk`, `renderNotes`, `renderClicks`, `Click.render`) are clean too.
- Review: the `core:code-reviewer` verdict was PASS with no blocking findings. I fixed both of its non-blocking notes in `083167c`: a pause racing the end of the piece used to leave the player `.paused` at beat 0, and the loop test is now stronger (note onsets in lap 2 prove the count-in is not replayed).

**Deviations:**
- Volume is changed live through the renderer's `Gains`, read atomically as raw `Float`s; it does not use `mainMixerNode` bus gains or a rebuild. The doc gave both "pause → rebuild" and "without rebuild via bus gains" for volume. With one source node there are no separate mixer buses, so the in-renderer split buffers plus atomic `Gains` (the doc's own parenthetical) carry it out. Speed still rebuilds: pause → new schedule from the current beat → play.
- The metronome toggle also applies live, with no rebuild.
- I added `PlaybackController.stop()`, `togglePlay()`, `load(sheet:)`, `barNumber`, `failure`, and `Playback.beat(...)` / `Playback.speedRange` / `Playback.noNotesReason`, which the doc did not list.

**Deferrals:** [MANUAL] C.5–C.8 on the iPhone 18 Pro simulator (by ear, no crackle) and [LAND] are not mine. `outputLatency` accuracy on a device is checked in phase 9, as the Risks section says.

**Blocked calls:** each time I tried to edit or `git add` this doc through Bash, the phase-guard hook refused it. I switched to the Edit tool and left the commit to the daemon. Nothing else was blocked.

**Delegation cost:** one foreground `core:code-reviewer` run (15 tool uses, about 3 min). The rest was done inline.

**What would have made this cheaper:** a single, consistent instruction on how volume changes apply (rebuild vs live). I also did not know in advance that the phase doc cannot be staged from Bash.

**Where reality diverged:** the forecast held: size L, about 1 h of work, outcome done. The onset-detector risk did not show up, because a first-difference energy detector worked on the first try. The volume contradiction was resolved as forecast.

**Decisions not in the doc**
- The renderer overwrites the output buffer instead of adding to it, unlike the additive `PluckSynth`/`Click` convention — TabNotebook/Core/PlaybackRenderer.swift:191
- Count-in clicks play even when the metronome is off and use the metronome gain — TabNotebook/Core/PlaybackRenderer.swift:209
- Notes on a string outside 1…6 are dropped when the renderer is built — TabNotebook/Core/PlaybackRenderer.swift:110
- `loop` with `lengthFrames == 0` is treated as no loop — TabNotebook/Core/PlaybackRenderer.swift:104
- Gains below 0 are clamped to 0 and there is no upper clamp — TabNotebook/Core/PlaybackRenderer.swift:159
- Notes ring out naturally: there is no mute at `ScheduledNote.endFrame`, and a new note on the same string replaces the old one (PluckSynth behaviour) — TabNotebook/Core/PlaybackRenderer.swift:110
- Default volumes: notes 1.0, metronome 0.8 — TabNotebook/App/Playback/PlaybackController.swift:18
- The count-in plays only when starting from `idle`, never on resume from pause, a speed rebuild or a seek — TabNotebook/App/Playback/PlaybackController.swift:92
- Play at or past the end restarts from beat 0 — TabNotebook/App/Playback/PlaybackController.swift:91
- A speed change during the count-in drops the rest of the count-in — TabNotebook/App/Playback/PlaybackController.swift:172
- An engine configuration change (route change) pauses, the same as an interruption — TabNotebook/App/Playback/PlaybackEngine.swift:70
- The session is deactivated with `.notifyOthersOnDeactivation` on every stop/pause — TabNotebook/App/Playback/PlaybackEngine.swift:50
- `engine.stop()` (synchronous) is used instead of `pause()` so the renderer swap can never race the render thread — TabNotebook/App/Playback/PlaybackEngine.swift:35
- The render block outputs silence with `isSilence` when no renderer is loaded — TabNotebook/App/Playback/PlaybackEngine.swift:86
- The speed slider commits on drag release; non-drag changes (VoiceOver) apply immediately — TabNotebook/App/Playback/TransportBar.swift:98
- The bar has a show/hide-controls button, expanded by default — TabNotebook/App/Playback/TransportBar.swift:7
- The bar is always shown; on a page without notes it shows only the reason, which also appears as the toolbar button's accessibility hint — TabNotebook/App/PageView.swift:64
- The controller reloads (and stops) when `page.piece` changes, e.g. after re-recognition — TabNotebook/App/PageView.swift:44
