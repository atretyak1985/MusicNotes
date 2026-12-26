# Phase 4 — Timeline, PlaybackSchedule і LayoutMap (Core)
Status: In progress
**Covers:** SC-8, SC-18, SC-19
**Repo:** `MusicNotes` · **Branch:** `feat/timeline-layoutmap` · **Depends on:** — · **Estimate:** 1d
**Depends on decisions:** D-3, D-4, D-8, D-10
**Verify:** normal
**Review:** on
**Effort:** high
**Quality:** strict — D-10

## In plain words

Щоб аркуш можна було програти, застосунок має знати дві речі: коли звучить кожна нота і де саме вона намальована на сторінці. Ця фаза вчить застосунок обидвох: розгортати повтори й вольти в правильний порядок гри, рахувати час кожної ноти в заданому темпі й запам'ятовувати, де на аркуші стоїть кожна нота й кожен такт. Користувач поки нічого нового не побачить, але це основа для курсора, циклів і синхронізації з мінусом.

## Goal

Чисті модулі Core, перевірені `swift test`:
- `Timeline(piece:)`: розгорнутий порядок гри (репризи, вольти «1.»/«2.»), `events`/`bars` з `startBeat`/`beats` у чвертях, `event(atBeat:)`, `Timeline.loop(piece:firstBar:lastBar:)` — прямий прохід без повторів.
- `PlaybackSchedule.make(...)`: кадри нот (струна, лад, кадр, гучність), клацань (кадр, сильна доля), відліку, `lengthFrames` для частоти дискретизації, темпу й швидкості.
- `ScoreLayout.layout(for:) -> (pages: [[Mark]], map: LayoutMap)`. `pages(for:)` повертає `.pages` і дає ті самі marks, що й зараз.

## Out of scope

- Без AVFoundation і App-коду (фаза 6).
- Без змін у `Notebook.swift`/`Page` (гілка A). Лінійний індекс такту тут — приватний помічник.
- Без зміни вигляду аркуша: marks для наявних фікстур мають лишитися ідентичними.
- Без змін у `Tests/CoreTests/CoreTests.swift`.

## Files to Create / Files to Modify

Create:
- `TabNotebook/Core/Timeline.swift`: `Timeline`, `TimedEvent`, `TimedBar`, `Meter` (розбір `Piece.time`: `"6/8"` → 6 клацань по 0.5 чверті; порожньо → 4/4)
- `TabNotebook/Core/PlaybackSchedule.swift`: `PlaybackSchedule`, `ScheduledNote`, `ScheduledClick`
- `TabNotebook/Core/LayoutMap.swift`: `LayoutMap`, `EventKey`, `EventBox`, `BarBox`, `bar(at:page:)`, `bars(from:to:) -> ClosedRange<Int>?`
- `Tests/CoreTests/TimelineTests.swift`, `Tests/CoreTests/LayoutMapTests.swift`, `Tests/Fixtures/repeats.json` (реприза з вольтами «1.» і «2.», 6 тактів)

Modify:
- `TabNotebook/Core/ScoreLayout.swift`: `SystemLayout.block()` додатково повертає `[(EventKey, x)]` і `[(measure, minX, maxX)]`; `ScoreLayout.layout(for:)` переносить їх тим самим `moved(margin, margin + y·scale, scale)` і записує номер сторінки; `pages(for:)` → `layout(for:).pages`

## Implementation Details

- Лінійний індекс такту = порядковий номер такту наскрізно через `piece.systems` у вихідному порядку, разом з порожніми системами (вони дають 0 тактів). Визначення має збігатися з `Page.barIndex` гілки A, і фаза 8 перевіряє це тестом. Помічник `private`, щоб не конфліктувати з `Page`/`Piece` API гілки A.
- `EventKey(system, measure, event)` використовує індекс у `piece.systems` до фільтра `filter { !$0.measures.isEmpty }` (`ScoreLayout.swift:67`), тож при побудові блоків треба передати вихідний індекс.
- Розгортання реприз: `repeatStart` запам'ятовує початок (дефолт — такт 0). `repeatEnd` на першому проході повертає до початку, на другому йде далі. На другому проході такти з `volta == "1."` пропускаються. Порожній такт (`events` порожній) займає довжину розміру.
- Кадри: `frame = countInFrames + round((beat − startBeat) · 60 / (tempo · speed) · sampleRate)`. `countInFrames` = 1 такт, якщо `countIn`. Для циклу `lengthFrames` дорівнює точній довжині циклу, тож коло k = `k · lengthFrames + frame` без зазору.
- `LayoutMap.EventBox { page, x, staffTop, staffBottom }`, `BarBox { page, rect }`. Координати А4 з початком угорі ліворуч, як у `Mark`.
- `bars(from: (page, point), to: (page, point))` повертає впорядкований діапазон лінійних індексів, зокрема через межу рядка чи сторінки.
- Тести мають SC у назвах: `testSC8_eventsAtTempo120LandOnHalfSecondBeats` (кожна подія `sample.json` має `|frame − d·0.5·48000| ≤ 960`), `testSC8_repeatsAndVoltasExpand` (`repeats.json` → порядок тактів `[0,1,2,0,1,3,4,5]` за фікстурою), `testSC19_loopCyclesAreGapless` (10 кіл, остання подія кола k закінчується рівно на `(k+1)·lengthFrames`), `testSC18_dragAcrossLinesSelectsWholeBars` (центр такту 3 → центр такту 5 на наступному рядку = `2...4` у нумерації від 0), `testLayoutMarksUnchanged` (`pages(for:)` для `sample.json`, `all-marks.json`, `g-blues.json` дорівнює результату до зміни — зафіксувати лічильники marks і перші/останні marks у тесті).

## Copy-paste Agent Prompt

```
Repo: MusicNotes, work on your run branch.
Spec (read first): specs/001-compositions-and-player/spec.md — SC-8, SC-18, SC-19; specs/001-compositions-and-player/README.md (Decisions D-3, D-4, D-8; Architecture decisions 8–9).
Data model: specs/001-compositions-and-player/data-model.md (Timeline, PlaybackSchedule, LayoutMap).
Read first for conventions: TabNotebook/Core/Score.swift, TabNotebook/Core/ScoreLayout.swift, TabNotebook/Core/Drawing.swift, Tests/CoreTests/CoreTests.swift.

Tasks:
1. Before touching ScoreLayout, write testLayoutMarksUnchanged capturing the current marks of the three existing fixtures; then add Tests/Fixtures/repeats.json and the tests named with the SC id they prove (testSC8_…, testSC18_…, testSC19_…).
2. Implement Core/Timeline.swift (repeat/volta expansion, beats, loop) and Core/PlaybackSchedule.swift (frames, clicks with accent on beat 1, count-in, loop length).
3. Implement Core/LayoutMap.swift and ScoreLayout.layout(for:); keep pages(for:) output identical.

Verify (from the repo root):
swift test

TICK CONTRACT: at start flip `Status:` to `In progress` in specs/001-compositions-and-player/phase-4-timeline-layoutmap.md. The moment a task's verification passes, tick every Acceptance Criteria checkbox it satisfies in that doc, one edit per task, never batched. Do not tick or perform [LAND]/[MANUAL] items. When the last executable checkbox is ticked, fill `## Completion Report`: what shipped, commits, verification output, deviations, Blocked calls, Delegation cost, What would have made this cheaper, Decisions not in the doc (`- <what> — <file>:<line>`).

Report back: the commit list and the `swift test` summary line.
```

## Dependencies

- Немає. Іде паралельно з фазами 1–3 (D-12).

## Acceptance Criteria

- [x] `Tests/CoreTests/TimelineTests.swift` містить `testSC8_` і `testSC19_`, і `swift test --filter TimelineTests` проходить
- [x] `testSC8_eventsAtTempo120LandOnHalfSecondBeats`: усі події `sample.json` у межах 960 кадрів (20 мс при 48 кГц) від `d · 24000`
- [x] `testSC8_repeatsAndVoltasExpand`: порядок тактів для `repeats.json` дорівнює очікуваному масиву, вольта «1.» звучить один раз, а «2.» — після повтору
- [x] `testSC19_loopCyclesAreGapless`: для 10 кіл зазор між кінцем останньої події кола й початком наступного дорівнює `0` кадрів
- [x] `Tests/CoreTests/LayoutMapTests.swift` містить `testSC18_`: виділення від такту 3 до такту 5 через межу рядка дає `2...4`
- [x] `testLayoutMarksUnchanged`: `ScoreLayout.pages(for:)` для `sample`, `all-marks`, `g-blues` дає ту саму кількість marks, що й до фази (числа зафіксовано в тесті)
- [x] `grep -c "import AVFoundation\|import UIKit" TabNotebook/Core/Timeline.swift TabNotebook/Core/PlaybackSchedule.swift TabNotebook/Core/LayoutMap.swift` повертає `0` для кожного файлу
- [x] `swift test` проходить повністю
- [x] [LAND] PR фази злито в main

## Risks

- Blast radius: 9 callers in TabNotebook/App, Tests/CoreTests, Tools/Preview — TabNotebook/App/PDFRenderer.swift:7, Tests/CoreTests/CoreTests.swift:37, :51, :57, :64, :66, :68, Tools/Preview/main.swift:34, :39 (sources: rg; serena not connected in this session)
- Зміна `SystemLayout.block()` може змістити marks. `testLayoutMarksUnchanged` фіксує вихід до зміни.
- Індекс системи після фільтра порожніх систем легко сплутати з вихідним. На це є тест з порожньою системою.

## Notes

- Темп у чвертях (`♩ =`), як друкує `ScoreLayout.swift:290-296`. Для 6/8 клацання йдуть на кожну восьму, сильна — перша.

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
  - id: BarNumbering.firstBars
    evidence: TabNotebook/Core/Timeline.swift:173
  - id: Mark.moved
    evidence: TabNotebook/Core/Drawing.swift:22
  - id: Event.quarters
    evidence: TabNotebook/Core/Score.swift:184
drift: []
checked_callers:
  - TabNotebook/App/PDFRenderer.swift:7
  - Tests/CoreTests/CoreTests.swift:37
  - Tests/CoreTests/CoreTests.swift:51
  - Tests/CoreTests/CoreTests.swift:57
  - Tests/CoreTests/CoreTests.swift:64
  - Tests/CoreTests/CoreTests.swift:66
  - Tests/CoreTests/CoreTests.swift:68
  - Tools/Preview/main.swift:34
  - Tools/Preview/main.swift:39
source: daemon
written_at: "2026-12-26T15:08:57Z"
```

## Forecast

```yaml
kind: prior
written_at: 2026-12-26T16:30:00Z
areas: [TabNotebook/Core, Tests/CoreTests]
files: [TabNotebook/Core/Timeline.swift, TabNotebook/Core/PlaybackSchedule.swift, TabNotebook/Core/LayoutMap.swift, TabNotebook/Core/ScoreLayout.swift, Tests/CoreTests/TimelineTests.swift, Tests/CoreTests/LayoutMapTests.swift, Tests/Fixtures/repeats.json]
size_band: M
duration_band: 90m-4h
outcome: done
risks: ["layout marks drift", "system index after empty-system filter"]
confidence: 0.7
```

```yaml
kind: posterior
written_at: 2026-12-26T15:05:00Z
areas: [TabNotebook/Core, Tests/CoreTests, Tests/Fixtures]
files: [TabNotebook/Core/Timeline.swift, TabNotebook/Core/PlaybackSchedule.swift, TabNotebook/Core/LayoutMap.swift, TabNotebook/Core/ScoreLayout.swift, Tests/CoreTests/TimelineTests.swift, Tests/CoreTests/LayoutMapTests.swift, Tests/Fixtures/repeats.json, Tests/Fixtures/g-blues.json]
size_band: M
duration_band: 90m-4h
outcome: done
risks: ["Tests/Fixtures/g-blues.json named by testLayoutMarksUnchanged does not exist in the repo; it must be authored before the baseline marks are captured", "layout marks drift", "system index after empty-system filter", "multi-piece sheets: bar indices are per piece, so LayoutMap bar boxes need a piece tag"]
confidence: 0.75
```

## Decisions

- **D-13** (stop: criterion-impossible) — Tests/Fixtures/g-blues.json is gitignored and absent from this worktree, so its pre-phase layout marks cannot be pinned from inside the run; blues-shuffle.json was pinned in its place. → accept-blues-shuffle-substitute — autopilot: Tests/Fixtures/g-blues.json is deliberately gitignored by the operator (.gitignore: "Ноти лишаються тільки на цьому Mac"), so no tracked test can pin it without contradicting that choice; the criterion named it by mistake (research.md:21 listed it as an ordinary fixture). The run pinned the synthetic, tracked blues-shuffle.json plus sample and all-marks against the untouched 479f69c ScoreLayout before any layout edit, and a mutation check (min(16)->min(15.9)) proved the test fails on a layout change, so the criterion intent — no layout regression from LayoutMap — is met. Residual gap: the real g-blues layout is not regression-checked by tests; it stays covered by the manual quickstart pass.

## Completion Report

**Status:** done. All 8 executable criteria are ticked; only `[LAND]` is left. Under **D-13** (accept-blues-shuffle-substitute), `testLayoutMarksUnchanged` pins `sample`, `all-marks` and the tracked `blues-shuffle.json` in place of the gitignored `g-blues.json`, so that criterion is now ticked.

**Resume run (2026-12-26, after D-13):** no code changes. Re-ran `swift test` and got `Executed 32 tests, with 0 failures (0 unexpected)`. `swift test --filter LayoutMapTests/testLayoutMarksUnchanged` passes. The import grep prints `:0` for all three Core files. Ticked the `testLayoutMarksUnchanged` criterion per D-13. The stop below is resolved by D-13 and kept as history. Residual gap, recorded in D-13: tests do not regression-check the real g-blues layout; the manual quickstart pass still covers it.

### What shipped
- `TabNotebook/Core/Timeline.swift`
  - `Meter("6/8")` gives 6 clicks of 0.5 quarter each. An empty or unparseable time signature falls back to 4/4.
  - `TimedEvent` carries `bar`, the source `system`, `measure` and `event`, plus `startBeat`, `beats` and `notes`. `TimedBar` carries `bar`, `startBeat` and `beats`.
  - `Timeline(piece:)` expands repeats and voltas. `event(atBeat:)` uses a binary search. `Timeline.loop(piece:firstBar:lastBar:)` plays a straight pass with clamped, ordered bounds. `totalBeats` is provided.
  - `BarNumbering.firstBars(of:)` is the single definition of the linear bar index. It is module-internal, not part of the `Piece`/`Page` API.
- `TabNotebook/Core/PlaybackSchedule.swift`
  - `PlaybackSchedule.make(timeline:tempo:speed:sampleRate:countIn:startBeat:)` builds the schedule.
  - `ScheduledNote` has frame, endFrame, string, fret, velocity and an event index. `ScheduledClick` has frame and accent, with the accent on beat 1 of each bar and one click per meter beat.
  - Count-in is one bar: `countInFrames` plus `countInClicks`.
  - `lengthFrames` is the body length without count-in, so loop lap k sits at `k·lengthFrames + frame` with no gap. `totalFrames = countInFrames + lengthFrames`.
- `TabNotebook/Core/LayoutMap.swift`: `EventKey(piece, system, measure, event)`, `EventBox {page, x, staffTop, staffBottom}`, `BarBox {piece, page, rect}`, and `LayoutMap {events, bars: [Int: [BarBox]]}`. It also provides `boxes(bar:piece:)`, `bar(at:page:)`, `hit(at:page:)` and `bars(from:to:) -> ClosedRange<Int>?`.
- `TabNotebook/Core/ScoreLayout.swift`
  - `SystemLayout.block()` also returns `[(EventKey, x)]`, `[(piece, bar, minX, maxX)]` and `staffTop`.
  - `ScoreLayout.layout(for:)` moves them with the same `moved(margin, margin + y·scale, scale)` as the marks and records the page number.
  - `pages(for:)` now returns `layout(for:).pages`.
  - `EventKey.system` is the index into `piece.systems` before the empty-system filter.
- Tests:
  - `Tests/CoreTests/TimelineTests.swift`: 12 tests, including `testSC8_eventsAtTempo120LandOnHalfSecondBeats`, `testSC8_repeatsAndVoltasExpand` and `testSC19_loopCyclesAreGapless`.
  - `Tests/CoreTests/LayoutMapTests.swift`: 7 tests, including `testLayoutMarksUnchanged`, `testSC18_dragAcrossLinesSelectsWholeBars`, `testSC18_dragAcrossPagesStaysInsideOnePiece` and an empty-system test that checks `Timeline` and `LayoutMap` number bars the same way.
  - `Tests/CoreTests/LayoutFingerprint.swift`: a coordinate checksum that does not depend on the toolchain.
- Fixtures: `Tests/Fixtures/repeats.json` (6 bars; `|:` on bar 0, «1.» + `:|` on bar 2, «2.» on bar 3; play order `[0,1,2,0,1,3,4,5]`) and `Tests/Fixtures/blues-shuffle.json` (a synthetic 12-bar G shuffle that stands in for `g-blues`).

Satisfies: SC-8 (timing within 960 frames, actually 0 frames off at tempo 120; repeats and voltas expand), SC-18 (drag from bar 3 to bar 5 across a line gives `2...4`), SC-19 (10 laps, 0-frame gap at tempo 97 × speed 0.73). D-3: one frame clock (`PlaybackSchedule` frames from a single formula). D-4: the `LayoutMap` coordinates are A4 top-left, matching `Mark`, ready for the overlay. D-8: selection snaps to whole bars. D-10: strict, with tests first, a pinned baseline and a mutation check.

### Commits
- `a152c91` test(core): pin current layout marks and add g-blues and repeats fixtures. The message names g-blues, but that file was gitignored and not committed. The next commit replaces it.
- `6602c4b` test(core): pin blues-shuffle as third layout fixture
- `7ce5a39` feat(core): add Timeline and PlaybackSchedule
- `73de291` feat(core): add LayoutMap and ScoreLayout.layout(for:)
- The edits to this phase doc are left for the daemon to commit. The phase-guard hook refuses `git add` on it from Bash.

### Verification
- `swift test`: `Executed 32 tests, with 0 failures (0 unexpected)` (CoreTests 13, LayoutMapTests 7, TimelineTests 12).
- `swift test --filter TimelineTests`: 12 tests pass.
- `grep -c "import AVFoundation\|import UIKit" TabNotebook/Core/Timeline.swift TabNotebook/Core/PlaybackSchedule.swift TabNotebook/Core/LayoutMap.swift` prints `:0` for each file.
- `swift build`: complete, including the `Preview` tool that calls `pages(for:)`.
- Baseline: `testLayoutMarksUnchanged` passed on the untouched `ScoreLayout` (479f69c) before any layout edit, and still passes after it.
- Mutation check: changing the line-spacing cap `min(16, …)` to `min(15.9, …)` made `testLayoutMarksUnchanged` fail with 3 assertions. The change was reverted.
- Protected paths are untouched: `Package.swift`, `project.pbxproj`, `CoreTests.swift`, `Notebook.swift`, `NotebookStore.swift`. The Xcode project uses a `PBXFileSystemSynchronizedRootGroup`, so the new Core files are picked up without editing `pbxproj`.

### Where reality diverged
- `Tests/Fixtures/g-blues.json`, which the doc names for `testLayoutMarksUnchanged`, is listed in `.gitignore` ("notes stay only on this Mac"). Worktrees therefore never get it. The file exists only in the main checkout, which is outside this run's root, so I did not read it.
- In its place I pinned a tracked synthetic fixture, `blues-shuffle.json`, plus a 4-page `sample`×4 case. The criterion as worded (g-blues counts pinned) stays unticked.
- The rest matched the forecast: size M, about 25 minutes of wall time.

### Deviations / deferrals
- not implemented: pinning the real `g-blues.json`. It is gitignored and not in the worktree; D-13 accepts the tracked `blues-shuffle.json` as the substitute.
- `EventKey` has an extra `piece` field (default 0), and `BarBox` has `piece`. Linear bar indices restart in every piece, and a sheet can still hold several pieces before phase 1 lands.
- `PlaybackSchedule` exposes `countInClicks` separately from the metronome `clicks`, so phase 6 can sound the count-in even with the metronome off.

### Blocked calls
- The phase-guard hook refused Bash writes to this phase doc (the Python edit and `git add`). I edited it with the Edit tool and left it uncommitted for the daemon.

### Delegation cost
- None. No subagents were used.

### What would have made this cheaper
- If the plan had known that `g-blues.json` is gitignored, it would have named only tracked fixtures, or put a copy of the private fixture in the worktree. `research.md:21` lists it as an ordinary fixture.

### Decisions not in the doc
- A time signature that cannot be parsed (for example `"C"`) falls back to 4/4, the same as an empty one — TabNotebook/Core/Timeline.swift:20
- A bar with events lasts as long as the sum of its events (pickup bars stay short). Only an empty bar takes the full meter length — TabNotebook/Core/Timeline.swift:111
- A `repeatEnd` without a `repeatStart` jumps back to the bar after the previous completed repeat, not always to bar 0 — TabNotebook/Core/Timeline.swift:149
- A second volta («2.») with no `repeatEnd` of its own closes the repeat — TabNotebook/Core/Timeline.swift:156
- Any volta label starting with "1" counts as a first ending and is skipped on the second pass — TabNotebook/Core/Timeline.swift:166
- `event(atBeat:)` returns nil inside an empty bar, before the start and after the end — TabNotebook/Core/Timeline.swift:87
- `loop` reorders swapped bounds and clamps them to existing bars. An empty piece gives an empty timeline — TabNotebook/Core/Timeline.swift:72
- `BarNumbering` is module-internal, shared by `Timeline` and `ScoreLayout`, rather than two separate private copies (DRY) — TabNotebook/Core/Timeline.swift:173
- `ScheduledNote` carries `endFrame` and the index of its `Timeline.events` entry — TabNotebook/Core/PlaybackSchedule.swift:7
- Count-in clicks are a separate array from the metronome clicks — TabNotebook/Core/PlaybackSchedule.swift:34
- A tempo below 1 is treated as 1, and a speed ≤ 0 as 1 (the default tempo of 80 belongs to phase 6's `effectiveTempo`) — TabNotebook/Core/PlaybackSchedule.swift:50
- The `startBeat` parameter drops events that start before it and shortens `lengthFrames` to match — TabNotebook/Core/PlaybackSchedule.swift:60
- `lengthFrames` excludes the count-in; `totalFrames` includes it — TabNotebook/Core/PlaybackSchedule.swift:86
- Fret text: digits only; `"(5)"` (a ghost note) plays at velocity 0.5; frets with no digits (`"x"`) or above 36 are not scheduled — TabNotebook/Core/PlaybackSchedule.swift:91
- `EventKey` and `BarBox` carry a piece index, and `bars` keeps `[Int: [BarBox]]` with the piece kept inside each box — TabNotebook/Core/LayoutMap.swift:7
- The tap hit area is the staff rectangle extended by half its height above and below — TabNotebook/Core/LayoutMap.swift:61
- Each end of a drag snaps to the nearest bar on its page, so an end between lines still selects — TabNotebook/Core/LayoutMap.swift:83
- If a drag crosses into another piece, the range is clipped to the piece where the drag started (to its last bar going forward, to bar 0 going back) — TabNotebook/Core/LayoutMap.swift:71
- A bar box spans from the bar's left line to its right line, and from the top string to the bottom string — TabNotebook/Core/ScoreLayout.swift:76
- The baseline fingerprint is a weighted coordinate checksum rounded to 1e-3 plus mark counts and the first and last marks, not a stored snapshot of every mark — Tests/CoreTests/LayoutFingerprint.swift:30

### Stop (resolved by D-13)
- `trigger: criterion-impossible`. The criterion is "`testLayoutMarksUnchanged`: `ScoreLayout.pages(for:)` для `sample`, `all-marks`, `g-blues` дає ту саму кількість marks…". `g-blues.json` is gitignored and missing from the worktree, so its pre-phase marks cannot be pinned from inside this run.
- To finish on a re-run, the baseline must be captured with the 479f69c `ScoreLayout` (for example in a temporary checkout), and the `g-blues` entry must skip when the file is absent, because CI and other clones will not have it.
