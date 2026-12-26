# Phase 6 — PlaybackEngine і транспорт
Status: Pending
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

- [ ] `Tests/CoreTests/PlaybackRendererTests.swift` містить `testSC8_`, `testSC12_`, `testSC13_`, `testSC17_`, `testSC27_`, і `swift test --filter PlaybackRendererTests` проходить
- [ ] `testSC8_noteOnsetsAtTempo120`: кожна атака в межах 960 кадрів (20 мс) від очікуваної
- [ ] `testSC12_countInDelaysNotesByOneBar`: перша атака ноти в 4/4 при темпі 120 у кадрі 96000 ± 960
- [ ] `testSC13_zeroNotesGainLeavesOnlyClicks`: з гучністю нот 0 енергія поза вікнами клацань дорівнює `0`
- [ ] `testSC17_halfSpeedDoublesLengthKeepsPitch`: `lengthFrames` при 0.5 = 2 × (при 1.0) ± 1 %, частота відкритої 5-ї струни 110 Гц ± 2 % в обох випадках
- [ ] `grep -n -E 'append|Array\(|\[:\]|print\(|lock\(\)' TabNotebook/Core/PlaybackRenderer.swift TabNotebook/Core/PluckSynth.swift` не знаходить жодного рядка всередині тіл `render(into:frames:)` (номери рядків звірено з межами функцій у Completion Report)
- [ ] `swift test` проходить повністю
- [ ] `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` закінчується рядком `** BUILD SUCCEEDED **`
- [ ] [MANUAL] Кроки C.5–C.8 з `quickstart.md` (SC-12, SC-13, SC-17, SC-27) пройдено на симуляторі iPhone 18 Pro, звук без тріску на слух
- [ ] [LAND] PR фази злито в main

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

## Completion Report
