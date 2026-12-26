# Phase 7 — Курсор, автоскрол і виділення циклу на аркуші
Status: Pending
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

- [ ] `Tests/CoreTests/CursorGeometryTests.swift` містить `testSC9_`, `testSC10_`, `testSC11_`, `testSC18_`, `testSC19_`, і `swift test --filter CursorGeometryTests` проходить
- [ ] `testSC11_cursorRectSitsOnSoundingEvent`: |x курсора − `EventBox.x`| ≤ 0.5 pt для кожної події `sample.json`, а `pdfRect` для А4 дає `y' = 841.89 − y − h`
- [ ] `testSC10_seekToBarStartsAtFirstEventOfBar`: для такту 3 `repeats.json` повертається `startBeat` першого входження
- [ ] `testSC19_loopScheduleRepeatsSelectedBarsOnly`: розклад для `2...3` містить лише події тактів 2 і 3, а `lengthFrames` дорівнює їхній сумарній довжині
- [ ] `grep -c "autoScales = false" TabNotebook/App/SystemViews.swift` повертає те саме число, що й до фази (`1`)
- [ ] `swift test` проходить повністю
- [ ] `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` закінчується рядком `** BUILD SUCCEEDED **`
- [ ] [MANUAL] Кроки C.1–C.4 і D.4 з `quickstart.md` (SC-9, SC-10, SC-11, SC-18, SC-19) пройдено на симуляторах iPhone 18 Pro і iPhone Duo, зокрема складання і розкладання Duo під час гри
- [ ] [LAND] PR фази злито в main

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

## Completion Report
