# Phase 7 — Курсор, автоскрол і виділення циклу на аркуші
Status: In progress
**Covers:** SC-9, SC-10, SC-11, SC-18, SC-19
**Repo:** `MusicNotes` · **Branch:** `feat/cursor-overlay` · **Depends on:** 6 · **Estimate:** 1.5d
**Depends on decisions:** D-4, D-8, D-10
**Verify:** normal
**Review:** on
**Effort:** high
**Quality:** strict — D-10

## In plain words

Тепер під час гри по нотах на аркуші рухається курсор: тонка вертикальна лінія над нотою, що звучить. Коли курсор доходить до краю екрана, аркуш сам прокручується. Тап по такту на паузі переносить туди позицію, а довге натискання з перетягуванням виділяє кілька цілих тактів, які потім програються по колу без пауз. Курсор не збивається, якщо збільшити аркуш, прокрутити його або скласти iPhone Duo. Зберігати цикли з назвою навчиться наступна фаза.

## Goal

- Core: `CursorGeometry` — `cursorRect(beat:timeline:map:) -> (page: Int, rect: CGRect)?` в координатах А4, `pdfRect(_:pageHeight:)` (перевертання y), `seekBeat(forBar:timeline:)` (перше входження такту в розгорнутому порядку), `needsScroll(line:visible:) -> Bool`.
- App: `PlaybackOverlay` — прозорий `UIView` поверх `FittingPDFView`. Курсор і підсвічування виділення перемальовуються на `CADisplayLink`, `PDFViewScaleChanged` і зміну `contentOffset`. Тап по такту → `seek`. Довге натискання (0.3 с) + перетягування → `selection: ClosedRange<Int>`. Під час гри з виділенням програється `Timeline.loop`. Автоскрол — `go(to:on:)`.

## Out of scope

- Без збереження циклів, їх назв і списку (фаза 8).
- Без бектрека (фаза 9).
- Без змін у вигляді PDF чи `ScoreLayout` (вони з фази 4).
- Без зміни поведінки `FittingPDFView` у масштабуванні на Duo (`SystemViews.swift:36-50`): overlay лише додається.
- Без змін у `Notebook.swift` і `NotebookStore.swift`.

## Files to Create / Files to Modify

Create:
- `TabNotebook/Core/CursorGeometry.swift`
- `TabNotebook/App/Playback/PlaybackOverlay.swift`
- `Tests/CoreTests/CursorGeometryTests.swift`

Modify:
- `TabNotebook/App/SystemViews.swift`: `PDFPreview` приймає необов'язковий `PlaybackController` і `LayoutMap` і додає `PlaybackOverlay` як підвид `FittingPDFView` (`makeUIView`), оновлює його в `updateUIView`
- `TabNotebook/App/PageView.swift`: передає `controller` і `layout(for: sheet).map` у `PDFPreview`, лише коли показано чистий аркуш (не «Рукопис»)
- `TabNotebook/App/Playback/PlaybackController.swift`: `selection`, `seek(toBar:)`, `play()` з виділенням → розклад циклу з `Timeline.loop`, `tick()` для `CADisplayLink`

## Implementation Details

- Курсор: лінія 2 pt кольору `tint` від `staffTop − 6` до `staffBottom + 6` події, що звучить. Між подіями x інтерполюється лінійно за часткою долі, щоб рух був плавним. Перетворення: А4 (початок угорі) → `pdfRect` (`y' = pageHeight − y − h`) → `pdfView.convert(rect, from: page)` → координати overlay. Перерахунок щокадру, без кешу (README, Risks).
- Автоскрол: якщо прямокутник поточного рядка (об'єднання `BarBox` системи) не повністю лежить у видимій області, викликається `pdfView.go(to: rect, on: page)` з відступом 24 pt. Не частіше разу на рядок.
- Жести: `UITapGestureRecognizer` (один тап) → `map.bar(at:page:)` → `controller.seek(toBar:)`, лише на паузі. `UILongPressGestureRecognizer(minimumPressDuration: 0.3)`: `.began` — перший такт, `.changed` — `map.bars(from:to:)`, `.ended` — фіксація. `require(toFail:)` не потрібен, бо прокрутка PDF лишається звичайним перетягуванням. Тап поза тактом скидає виділення.
- Підсвічування виділення: заливка `tint.opacity(0.15)` по кожному `BarBox` діапазону.
- Цикл: `controller.selection != nil` → `PlaybackSchedule` з `Timeline.loop(firstBar:lastBar:)`, `PlaybackRenderer` повторює коло за модулем (фаза 6).
- Тести мають SC у назвах: `testSC9_scrollWhenLineLeavesVisibleRect`, `testSC10_seekToBarStartsAtFirstEventOfBar` (для `repeats.json` такт 3 → `startBeat` першого входження), `testSC11_cursorRectSitsOnSoundingEvent` (x курсора дорівнює `EventBox.x` події на її `startBeat` з похибкою 0.5 pt; `pdfRect` перевертає y для А4-висоти 841.89), `testSC18_selectionSnapsToWholeBars`, `testSC19_loopScheduleRepeatsSelectedBarsOnly`.

## Copy-paste Agent Prompt

```
Repo: MusicNotes, work on your run branch.
Spec (read first): specs/001-compositions-and-player/spec.md — SC-9, SC-10, SC-11, SC-18, SC-19; specs/001-compositions-and-player/README.md (Decisions D-4, D-8; Architecture decision 12).
Read first for conventions: TabNotebook/App/SystemViews.swift (FittingPDFView, PDFPreview), TabNotebook/App/PageView.swift, TabNotebook/App/Playback/PlaybackController.swift, TabNotebook/Core/LayoutMap.swift, TabNotebook/Core/Timeline.swift.

Tasks:
1. Write Tests/CoreTests/CursorGeometryTests.swift first; name tests with the SC id they prove (testSC9_…, testSC10_…, testSC11_…, testSC18_…, testSC19_…).
2. Implement Core/CursorGeometry.swift (cursor rect with interpolation, y flip, seek beat, scroll decision).
3. Implement App/Playback/PlaybackOverlay.swift (display link redraw, tap seek, long-press drag selection, highlight, autoscroll).
4. Extend PDFPreview/PageView/PlaybackController: overlay only on the clean sheet, selection → loop schedule.
Do not change FittingPDFView's autoScales workaround.

Verify (from the repo root):
swift test
xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build

TICK CONTRACT: at start flip `Status:` to `In progress` in specs/001-compositions-and-player/phase-7-cursor-overlay-loops.md. The moment a task's verification passes, tick every Acceptance Criteria checkbox it satisfies in that doc, one edit per task, never batched. Do not tick or perform [LAND]/[MANUAL] items. When the last executable checkbox is ticked, fill `## Completion Report`: what shipped, commits, verification output, deviations, Blocked calls, Delegation cost, What would have made this cheaper, Decisions not in the doc (`- <what> — <file>:<line>`).

Report back: the commit list, the `swift test` summary line, the xcodebuild result line.
```

## Dependencies

- Фаза 6: `PlaybackController`, `PlaybackRenderer`, `TransportBar`. Фаза 4: `LayoutMap`, `Timeline.loop`.

## Acceptance Criteria

- [x] `Tests/CoreTests/CursorGeometryTests.swift` містить `testSC9_`, `testSC10_`, `testSC11_`, `testSC18_`, `testSC19_`, і `swift test --filter CursorGeometryTests` проходить
- [x] `testSC11_cursorRectSitsOnSoundingEvent`: |x курсора − `EventBox.x`| ≤ 0.5 pt для кожної події `sample.json`, а `pdfRect` для А4 дає `y' = 841.89 − y − h`
- [x] `testSC10_seekToBarStartsAtFirstEventOfBar`: для такту 3 `repeats.json` повертається `startBeat` першого входження
- [x] `testSC19_loopScheduleRepeatsSelectedBarsOnly`: розклад для `2...3` містить лише події тактів 2 і 3, а `lengthFrames` дорівнює їхній сумарній довжині
- [x] `grep -c "autoScales = false" TabNotebook/App/SystemViews.swift` повертає те саме число, що й до фази (`1`)
- [x] `swift test` проходить повністю
- [x] `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` закінчується рядком `** BUILD SUCCEEDED **`
- [ ] [MANUAL] Кроки C.1–C.4 і D.4 з `quickstart.md` (SC-9, SC-10, SC-11, SC-18, SC-19) пройдено на симуляторах iPhone 18 Pro і iPhone Duo, зокрема складання і розкладання Duo під час гри
- [x] [LAND] PR фази злито в main

## Risks

- Blast radius: 0 callers outside the phase's files — PDFPreview is used only at TabNotebook/App/PageView.swift:22, which this phase modifies (sources: rg; serena not connected in this session)
- Перевернута вісь y PDFKit дає курсор у дзеркальному місці. `testSC11_` перевіряє перевертання, ручна перевірка — на Duo.
- Довге натискання може конфліктувати з вибором тексту `PDFView`. Поки показано overlay, власні `UILongPressGestureRecognizer` з `pdfView.documentView?.gestureRecognizers` вимикаються (`isEnabled = false`), а коли overlay зникає, вони вмикаються знову. Скрол і масштаб не чіпаються.
- Автоскрол щокадру смикає аркуш. Тому — не частіше разу на рядок.

## Notes

- Поведінку курсора на Duo під час згинання не перевірено (`research.md` → Not verified). Це `[MANUAL]`-критерій.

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
  - id: PlaybackRenderer.init(schedule:gains:metronome:loop:)
    evidence: TabNotebook/Core/PlaybackRenderer.swift:99
  - id: Timeline.loop(piece:firstBar:lastBar:)
    evidence: TabNotebook/Core/Timeline.swift:68
  - id: LayoutMap.hit(at:page:)
    evidence: TabNotebook/Core/LayoutMap.swift:59
  - id: LayoutMap.bars(from:to:)
    evidence: TabNotebook/Core/LayoutMap.swift:68
  - id: LayoutMap.boxes(bar:piece:)
    evidence: TabNotebook/Core/LayoutMap.swift:49
  - id: EventKey.init(piece:system:measure:event:)
    evidence: TabNotebook/Core/LayoutMap.swift:13
  - id: ScheduledNote.frame/endFrame (var)
    evidence: TabNotebook/Core/PlaybackSchedule.swift:5
  - id: Playback.beat(startBeat:framesRendered:...)
    evidence: TabNotebook/Core/PlaybackRenderer.swift:36
drift: []
checked_callers:
  - TabNotebook/App/PageView.swift:27
source: daemon
written_at: "2026-12-26T18:51:36Z"
```

## Forecast

```yaml
kind: prior
written_at: 2026-12-26T16:30:00Z
areas: [TabNotebook/Core, TabNotebook/App/Playback, TabNotebook/App, Tests/CoreTests]
files: [TabNotebook/Core/CursorGeometry.swift, TabNotebook/App/Playback/PlaybackOverlay.swift, TabNotebook/App/Playback/PlaybackController.swift, TabNotebook/App/SystemViews.swift, TabNotebook/App/PageView.swift, Tests/CoreTests/CursorGeometryTests.swift]
size_band: L
duration_band: 90m-4h
outcome: done
risks: ["PDFKit y-flip", "long-press conflicts with PDFView text selection", "Duo fold"]
confidence: 0.55
```

```yaml
kind: posterior
written_at: 2026-12-26T18:45:00Z
areas: [TabNotebook/Core, TabNotebook/App/Playback, TabNotebook/App, Tests/CoreTests]
files: [TabNotebook/Core/CursorGeometry.swift, TabNotebook/App/Playback/PlaybackOverlay.swift, TabNotebook/App/Playback/PlaybackController.swift, TabNotebook/App/SystemViews.swift, TabNotebook/App/PageView.swift, Tests/CoreTests/CursorGeometryTests.swift]
size_band: L
duration_band: 90m-4h
outcome: done
risks: ["resuming mid-lap needs a rotated loop schedule (PlaybackRenderer restarts each lap from frame 0)", "beat coordinates differ between the full and the loop timeline", "PDFView's own long-press/double-tap recognizers vs overlay gestures", "Swift 5 mode + withObservationTracking Sendable closures", "Duo fold cannot be checked headlessly"]
confidence: 0.65
```

## Completion Report

**Outcome:** all 7 executable criteria ticked. `[MANUAL]` (quickstart C.1–C.4, D.4 on the iPhone 18 Pro and iPhone Duo simulators, including folding) and `[LAND]` are left for the operator.

**What shipped**
- `TabNotebook/Core/CursorGeometry.swift` (new):
  - `cursorRect(beat:timeline:map:piece:)`: a 2 pt line from `staffTop − 6` to `staffBottom + 6`, in A4 coordinates. x moves linearly with the fraction of the beat toward the next event's digit on the same line, or to the right edge of the bar. In an empty bar the cursor slides across the whole bar.
  - `pdfRect(_:pageHeight:)` with `y' = h − y − height`, and `a4Point(_:pageHeight:)`.
  - `seekBeat(forBar:timeline:)`: the first occurrence of the bar in the expanded play order.
  - `lineRect(bar:)` / `lineRect(beat:)`: the union of a system's `BarBox`es.
  - `needsScroll(line:visible:)`, `selectionRects(_:map:)`.
  - `mapBeat(_:from:to:)` (loop ↔ full timeline) and `loopBeat(_:total:)`.
  - `PlaybackSchedule.loop(...)`: a rotated one-lap schedule, so a loop can resume mid-lap. The length of a lap is always the full selection, and the count-in plays only before the first lap.
- `Tests/CoreTests/CursorGeometryTests.swift` (new): `testSC9_scrollWhenLineLeavesVisibleRect`, `testSC10_seekToBarStartsAtFirstEventOfBar`, `testSC11_cursorRectSitsOnSoundingEvent`, `testSC18_selectionSnapsToWholeBars`, `testSC19_loopScheduleRepeatsSelectedBarsOnly`, plus 3 helper tests (empty bar, beat mapping, lap wrap). SC19 also renders 10 laps through `PlaybackRenderer(loop: true)`.
- `TabNotebook/App/Playback/PlaybackOverlay.swift` (new):
  - A transparent, non-interactive `UIView` added as a subview of `FittingPDFView`. Its gestures are attached to the `PDFView`.
  - Redraws on `CADisplayLink` while playing, and on `PDFViewScaleChanged`, scroll-view `contentOffset` KVO, `layoutSubviews` (Duo fold) and `withObservationTracking` of the controller.
  - Tap → `seek(toBar:)`, only when not playing. A tap outside a bar clears the selection.
  - `UILongPressGestureRecognizer(0.3 s)` + drag → `map.bars(from:to:)`; the range is committed on `.ended`.
  - Selection fill uses `tint` at 0.15 opacity.
  - Autoscroll calls `go(to:on:)` with 24 pt padding, once per line.
  - While the overlay is shown, the `documentView` long-press recognizers are disabled; they are re-enabled on `detach`.
- `PlaybackController.swift`:
  - `selection: ClosedRange<Int>?`; while a selection exists, a loop timeline is used and `cursorTimeline` exposes it.
  - `seek(toBar:)`.
  - `tick()` in loop mode takes the beat modulo the lap and never stops.
  - `start` uses `PlaybackSchedule.loop` + `PlaybackRenderer(loop: true)` when a selection exists.
- `SystemViews.swift`: `PDFPreview` takes optional `playback` + `map` and owns the overlay through a `Coordinator`; the overlay is torn down in `dismantleUIView`. `FittingPDFView` is untouched (`grep -c "autoScales = false"` → `1`).
- `PageView.swift`: computes `layoutMap` from `ScoreLayout.layout(for: sheet).map` in the load task, only for the clean sheet. The overlay is attached only when the map is set.

**Commits:**
- `8c12438` feat(core): cursor geometry, bar seek and rotated loop schedule
- `dad3943` feat(playback): cursor overlay with tap seek, bar selection loop and autoscroll
- `d260ebe` fix(playback): reset position on piece change with a loop; re-wire double-tap wait on attach

The edits to this doc are left for the daemon to commit: phase-guard blocks `git add` on the phase doc.

**Verification output**
- `swift test --filter CursorGeometryTests` → `Executed 8 tests, with 0 failures (0 unexpected)`. The tests first failed for the right reason: `cannot find 'CursorGeometry' in scope`.
- `swift test` → `Executed 121 tests, with 0 failures (0 unexpected)`
- `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` → `** BUILD SUCCEEDED **`, with no warnings in the touched files.
- `grep -c "autoScales = false" TabNotebook/App/SystemViews.swift` → `1`

**Review:** one independent `core:code-reviewer` pass, verdict FAIL, with one P1:
- **P1:** `load(sheet:)` with an active selection left a stale `beat` mapped through the old timelines. Fixed in `d260ebe`.
- **Non-blocking:** the double-tap `require(toFail:)` was wired only on the first attach. It is now re-applied on every attach.
- **No issues found:** loop rotation, beat coordinates, the observation chain, retain cycles and the y-flip.

The fix was not re-reviewed.

**IDs satisfied:** SC-9, SC-10, SC-11 (geometry and y-flip; the Duo/zoom part is `[MANUAL]`), SC-18, SC-19 (loop schedule plus 10 seamless laps in the renderer; the ≤ 20 ms seam by ear is `[MANUAL]`). D-4 (PDFView + transparent overlay), D-8 (whole-bar selection kept in screen state only; saving is phase 8), D-10 (strict: tests first, independent review).

**Where reality diverged:** `PlaybackRenderer(loop:)` restarts every lap at body frame 0. A plain `PlaybackSchedule.make(startBeat:)` would therefore loop from the resume point instead of from the start of the selection. I added `PlaybackSchedule.loop` as a rotated schedule, as an extension in `CursorGeometry.swift`, so `PlaybackSchedule.swift` and `PlaybackRenderer.swift` stay untouched. `beat` uses loop-timeline coordinates while a selection exists, so `mapBeat` was also needed. `pbxproj` needed no edit, because the project uses `PBXFileSystemSynchronizedRootGroup`.

**Blocked calls:** phase-guard refused Bash writes and `git add` on the phase doc, which I edited with the Edit tool instead. It also refused a combined `cat` of the protected `ScoreLayout.swift`, which I read with Read. No stop trigger fired.

**Delegation cost:** one `core:code-reviewer` run (13 tool uses, about 3 min). It caught a real P1.

**What would have made this cheaper:** the doc could have said that `PlaybackRenderer` loops from lap start, so resuming mid-loop needs a rotated schedule. It could also have said that phase-guard blocks shell writes and staging of the phase doc itself.

**Decisions not in the doc**
- The loop schedule is rotated so pause → play resumes mid-lap, and the count-in plays only before the first lap — TabNotebook/Core/CursorGeometry.swift:144
- Interpolation targets the next event's digit only if it is contiguous in time, on the same line and further right; otherwise it targets the bar's right edge — TabNotebook/Core/CursorGeometry.swift:133
- In an empty bar (no event at the beat) the cursor slides across the `BarBox` — TabNotebook/Core/CursorGeometry.swift:31
- `needsScroll` returns false for an empty visible rect (the view is not laid out yet), with a 0.5 pt tolerance — TabNotebook/Core/CursorGeometry.swift:58
- While a selection exists, `beat` is in loop-timeline coordinates; clearing the selection maps the position to the first occurrence of the same bar plus the in-bar offset — TabNotebook/Core/CursorGeometry.swift:77, TabNotebook/App/Playback/PlaybackController.swift:225
- A new selection moves the position to the loop start, and restarts playback if it was playing — TabNotebook/App/Playback/PlaybackController.swift:224
- `seek(toBar:)` on a bar outside the selection clears the selection first — TabNotebook/App/Playback/PlaybackController.swift:147
- In loop mode `tick()` never stops; the beat is taken modulo the lap — TabNotebook/App/Playback/PlaybackController.swift:161
- A new piece clears the selection and resets the position to 0 — TabNotebook/App/Playback/PlaybackController.swift:95
- Gestures respond only to bars of piece 0, the piece the controller plays; a tap on another piece's bar counts as "outside a bar" — TabNotebook/App/Playback/PlaybackOverlay.swift:32
- A tap outside a bar clears the selection even while playing; seeking is blocked only while playing — TabNotebook/App/Playback/PlaybackOverlay.swift:305, :309
- The cursor is hidden at idle on beat 0 with no selection, unless the user has tapped a bar; it hides again when play goes back to idle — TabNotebook/App/Playback/PlaybackOverlay.swift:164
- A long press that starts outside a bar is cancelled and creates no selection — TabNotebook/App/Playback/PlaybackOverlay.swift:319
- During a selection drag the scroll view's pan recognizer is disabled, and re-enabled when the drag ends — TabNotebook/App/Playback/PlaybackOverlay.swift:326
- The drag range goes into `controller.selection` only on `.ended`, so the audio is not restarted on every `.changed` — TabNotebook/App/Playback/PlaybackOverlay.swift:332
- The single tap waits for PDFView's double-tap (zoom) to fail, and is re-wired on every attach — TabNotebook/App/Playback/PlaybackOverlay.swift:275
- The tap is recognized simultaneously with PDFView's own gestures; the long press is exclusive — TabNotebook/App/Playback/PlaybackOverlay.swift:364
- The autoscroll decision is made once when the cursor enters a line, and resets when playback stops, so a user who scrolls away mid-line is not pulled back — TabNotebook/App/Playback/PlaybackOverlay.swift:186
- The visible rect for autoscroll is `pdfView.bounds` inset by `safeAreaInsets` — TabNotebook/App/Playback/PlaybackOverlay.swift:189
- The controller is observed via `withObservationTracking`, reading `beat` only when not playing, so there are no per-frame notifications; a generation counter drops stale chains — TabNotebook/App/Playback/PlaybackOverlay.swift:219
- The layout map is computed once per load task, not in `body` — TabNotebook/App/PageView.swift:44
