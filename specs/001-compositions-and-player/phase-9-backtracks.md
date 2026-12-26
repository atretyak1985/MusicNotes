# Phase 9 — Бектреки: імпорт, вирівнювання, синхронна гра
Status: In progress
**Covers:** SC-13, SC-22, SC-23, SC-24, SC-25, SC-26
**Repo:** `MusicNotes` · **Branch:** `feat/backtracks` · **Depends on:** 8 · **Estimate:** 1.5d
**Depends on decisions:** D-3, D-9, D-11, D-10
**Verify:** strict
**Review:** on
**Effort:** high
**Quality:** strict — D-10 (data deletion: audio files)

## In plain words

Остання велика частина — грати під власний мінус. До сторінки можна додати кілька аудіофайлів, назвати їх і вибрати в плеєрі той, що потрібен, або «Без треку». Щоб трек збігався з нотами, користувач один раз вирівнює його: тапає в долю, поки трек грає, а потім підправляє кнопками й перевіряє з метрономом. Після цього трек, ноти й курсор ідуть разом. Сповільнення змінює швидкість треку без зміни висоти, а цикл щоразу повертає трек на початок виділеного шматка. Видалений трек чи сторінка не лишають після себе файлів.

## Goal

- Core: `Backtrack.trackTime(beat:)`, `Backtrack.rate(tempo:speed:)`, `Backtrack.segment(firstBeat:lastBeat:) -> (start: TimeInterval, duration: TimeInterval)`. На `Page`: `addBacktrack`, `removeBacktrack` (скидає `activeBacktrackID`), `setActiveBacktrack`, `align(_:bpm:offset:)`. Шляхи `audio/` і видалення файлів треків у `NotebookFiles`.
- App: імпорт (`fileImporter`, типи `.audio`) з копіюванням у `audio/<id>.<ext>`. Вузли `AVAudioPlayerNode → AVAudioUnitTimePitch` у `PlaybackEngine` зі стартом з одного `AVAudioTime`. Повзунок «Трек» у `TransportBar`. `TrackMenu` («Без треку», треки, «Додати трек…», «Вирівняти…», «Перейменувати», «Видалити»). `BacktrackAlignView`.

## Out of scope

- Без автовизначення темпу чи першої долі (Non-goals; D-11).
- Без спільної бібліотеки треків (D-9).
- Без змін у міграції та схемі Claude.
- Без змін у логіці курсора й виділення (фаза 7), крім читання часу з того самого годинника.
- Без змін у `Tests/CoreTests/CoreTests.swift`.

## Files to Create / Files to Modify

Create:
- `TabNotebook/App/Playback/TrackMenu.swift`
- `TabNotebook/App/Playback/BacktrackAlignView.swift`
- `Tests/CoreTests/BacktrackTests.swift`

Modify:
- `TabNotebook/Core/Backtrack.swift`: відображення часу, `rate`, `segment`
- `TabNotebook/Core/Notebook.swift`: CRUD бектреків на `Page`
- `TabNotebook/Core/NotebookFiles.swift`: `audioURL`, `removeAudio(for page:)`, перевірка сиріт в `audio/`
- `TabNotebook/App/NotebookStore.swift`: `importBacktrack(_:url:)` (security-scoped копія), `deleteBacktrack`, `setActiveBacktrack`, `alignBacktrack`, `renameBacktrack`; `delete` видаляє `audio/` сторінки (уже з фази 1, тут перевірка)
- `TabNotebook/App/Playback/PlaybackEngine.swift`: `AVAudioPlayerNode`, `AVAudioUnitTimePitch`, спільний старт, `scheduleSegment` для циклу на 2 кола вперед, гучність треку
- `TabNotebook/App/Playback/PlaybackController.swift`: активний трек, `volumes.track`
- `TabNotebook/App/Playback/TransportBar.swift`: `TrackMenu`, повзунок «Трек»

## Implementation Details

- Годинник один (D-3): `outputTime(beat) = beat · 60 / (tempo · speed)`, `trackTime(beat) = offset + beat · 60 / bpm`, `rate = tempo · speed / bpm` (`AVAudioUnitTimePitch.rate`, діапазон 1/32…32; повзунок швидкості цей діапазон не перевищує). Звідси `trackTime = offset + outputTime · rate`, тобто дрейфу немає за побудовою.
- Старт: `let start = AVAudioTime(hostTime: mach_absolute_time() + 0.1 с)`. `sourceNode` починає рендер із кадру, вирахуваного від `start` (рендерер мовчить до цього моменту), `playerNode.play(at: start)`. Сегмент треку від `trackTime(startBeat)`. Якщо `trackTime < 0`, тиша до 0 планується `delay`-ем старту плеєра.
- Цикл: `segment(firstBeat:lastBeat:)` планується двічі вперед (`scheduleSegment(... completionCallbackType: .dataPlayedBack)`). Callback планує наступне коло. Тривалість сегмента = `(lastBeat − firstBeat) · 60 / bpm`.
- Імпорт: `url.startAccessingSecurityScopedResource()` → копія в `audio/<uuid>.<ext>` → `Backtrack(name: файл без розширення, bpm: effectiveTempo, offset: 0)`. Перший трек стає активним.
- `BacktrackAlignView`: «Грати трек» (лише трек від 0 с), велика кнопка «Тап» (записує час треку з `playerNode.playerTime`), після ≥ 4 тапів — `TapAlignment.align` → bpm/offset. Кнопки −100/−10/+10/+100 мс і −1/−0.1/+0.1/+1 уд./хв. «Перевірити» грає трек + метроном від такту 1. «Зберегти» → `store.alignBacktrack`.
- Тести мають SC у назвах: `testSC22_activeSwitchingAndNoTrack`, `testSC22_removingActiveResetsToNone`, `testSC23_deletingTrackAndPageLeavesNoAudioFiles` (тимчасова тека), `testSC23_mergeSplitLeaveNoOrphanAudio`, `testSC24_alignmentStepsChangeValuesByStep`, `testSC25_trackAndNotesNeverDrift` (для 300 долей при speed 1.0 і 0.7: |`offset + outputTime·rate` − `trackTime(beat)`| < 1 мс), `testSC26_loopSegmentStartsAtFirstBarTrackTime`.

## Copy-paste Agent Prompt

```
Repo: MusicNotes, work on your run branch.
Spec (read first): specs/001-compositions-and-player/spec.md — SC-22, SC-23, SC-24, SC-25, SC-26; specs/001-compositions-and-player/README.md (Decisions D-3, D-9, D-11; Architecture decision 10).
Data model: specs/001-compositions-and-player/data-model.md (Backtrack, Backtrack state transitions); contract: specs/001-compositions-and-player/contracts/notebook-json-v2.md (audio/ layout).
Read first for conventions: TabNotebook/Core/Backtrack.swift, TabNotebook/Core/NotebookFiles.swift, TabNotebook/Core/TapTempo.swift, TabNotebook/App/Playback/PlaybackEngine.swift, TabNotebook/App/Playback/PlaybackController.swift, TabNotebook/App/Playback/TransportBar.swift, TabNotebook/App/NotebookStore.swift.

Tasks:
1. Write Tests/CoreTests/BacktrackTests.swift first; name tests with the SC id they prove (testSC22_…, testSC23_…, testSC24_…, testSC25_…, testSC26_…).
2. Core: Backtrack time mapping/rate/segment, Page backtrack CRUD, NotebookFiles audio paths and orphan check.
3. Store: import (security-scoped copy), delete, activate, align, rename.
4. Engine: player node → time pitch, shared AVAudioTime start, loop segments two cycles ahead, track gain.
5. UI: TrackMenu, track volume slider, BacktrackAlignView (taps, fine-tune, check with metronome).

Verify (from the repo root):
swift test
xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build

TICK CONTRACT: at start flip `Status:` to `In progress` in specs/001-compositions-and-player/phase-9-backtracks.md. The moment a task's verification passes, tick every Acceptance Criteria checkbox it satisfies in that doc, one edit per task, never batched. Do not tick or perform [LAND]/[MANUAL] items. When the last executable checkbox is ticked, fill `## Completion Report`: what shipped, commits, verification output, deviations, Blocked calls, Delegation cost, What would have made this cheaper, Decisions not in the doc (`- <what> — <file>:<line>`).

Report back: the commit list, the `swift test` summary line, the xcodebuild result line.
```

## Dependencies

- Фаза 8: `TransportBar` з темпом і циклами, `PlaybackController.selection`. Фаза 5: `TapAlignment`. Фаза 1: `Backtrack`, `NotebookFiles`.

## Acceptance Criteria

- [x] `Tests/CoreTests/BacktrackTests.swift` містить `testSC22_`, `testSC23_`, `testSC24_`, `testSC25_`, `testSC26_`, і `swift test --filter BacktrackTests` проходить
- [x] `testSC23_deletingTrackAndPageLeavesNoAudioFiles`: після видалення треку, а потім сторінки, тека `audio/` у тимчасовому каталозі порожня (`contentsOfDirectory.count == 0`)
- [x] `testSC24_alignmentStepsChangeValuesByStep`: +10 мс → `offset + 0.010`, −0.1 → `bpm − 0.1` (точність 1e-9)
- [x] `testSC25_trackAndNotesNeverDrift`: максимальна розбіжність за 300 долей < 0.001 с при speed 1.0 і 0.7
- [x] `testSC26_loopSegmentStartsAtFirstBarTrackTime`: `segment.start == offset + firstBeat · 60 / bpm`
- [ ] `swift test` проходить повністю
- [ ] `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` закінчується рядком `** BUILD SUCCEEDED **`
- [ ] [MANUAL] Розділ E з `quickstart.md` (SC-22, SC-23, SC-24, SC-26) пройдено на симуляторі iPhone 18 Pro
- [ ] [MANUAL] SC-13 для треку: повзунок «Трек» на 0 вимикає лише трек, а ноти й метроном звучать з тією самою гучністю (симулятор iPhone 18 Pro, на слух)
- [ ] [MANUAL] Крок E.4 (SC-25) пройдено на фізичному iPhone: розбіжність трек/метроном ≤ 50 мс на початку й у кінці п'єси при 100 % і 70 %
- [ ] [LAND] PR фази злито в main

## Risks

- Blast radius: 1 caller in TabNotebook/App — TabNotebook/App/RootView.swift:124 (sources: rg; serena not connected in this session)
- Розсинхрон на пристрої через різну затримку вузлів: спільний `AVAudioTime`, курсор віднімає `outputLatency`. Перевірка — `[MANUAL]` на фізичному iPhone.
- Security-scoped URL з «Файлів» без `startAccessing…` дає помилку копіювання. Помилка показується через `store.alert`.
- `AVAudioUnitTimePitch` дає артефакти на сильному сповільненні (50 %). Це прийнятно для розучування, оцінюється на слух.

## Notes

- Формати: `mp3`, `m4a`, `wav`, `aac` (`data-model.md`). Інші файли `fileImporter` не пропускає (`allowedContentTypes: [.mp3, .mpeg4Audio, .wav, .aiff, .audio]`, з них розширення з переліку).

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
areas: [TabNotebook/Core, TabNotebook/App, TabNotebook/App/Playback, Tests/CoreTests]
files: [TabNotebook/Core/Backtrack.swift, TabNotebook/Core/Notebook.swift, TabNotebook/Core/NotebookFiles.swift, TabNotebook/App/NotebookStore.swift, TabNotebook/App/Playback/PlaybackEngine.swift, TabNotebook/App/Playback/PlaybackController.swift, TabNotebook/App/Playback/TransportBar.swift, TabNotebook/App/Playback/TrackMenu.swift, TabNotebook/App/Playback/BacktrackAlignView.swift, Tests/CoreTests/BacktrackTests.swift]
size_band: L
duration_band: 90m-4h
outcome: done
risks: ["device sync > 50 ms", "security-scoped import", "time-pitch artifacts"]
confidence: 0.55
```

```yaml
kind: posterior
written_at: 2026-12-26T19:45:00Z
areas: [TabNotebook/Core, TabNotebook/App, TabNotebook/App/Playback, Tests/CoreTests]
files: [TabNotebook/Core/Backtrack.swift, TabNotebook/Core/Notebook.swift, TabNotebook/Core/NotebookFiles.swift, TabNotebook/App/NotebookStore.swift, TabNotebook/App/Playback/PlaybackEngine.swift, TabNotebook/App/Playback/PlaybackController.swift, TabNotebook/App/Playback/TransportBar.swift, TabNotebook/App/Playback/TrackMenu.swift, TabNotebook/App/Playback/BacktrackAlignView.swift, Tests/CoreTests/BacktrackTests.swift]
size_band: L
duration_band: 90m-4h
outcome: done
risks: ["host-time gate in the source-node render block must keep framesRendered semantics (cursor logic is out of scope)", "AVAudioUnitTimePitch latency is only approximately compensated, so device sync is checkable only by [MANUAL]", "loop over a repeat sign: straight loop vs track that plays the repeat", "xcodeproj uses synchronized folders, so new files need no edit of the protected pbxproj"]
confidence: 0.65
```

## Completion Report
