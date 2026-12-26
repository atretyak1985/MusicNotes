# Phase 4 — Timeline, PlaybackSchedule і LayoutMap (Core)
Status: Pending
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

- [ ] `Tests/CoreTests/TimelineTests.swift` містить `testSC8_` і `testSC19_`, і `swift test --filter TimelineTests` проходить
- [ ] `testSC8_eventsAtTempo120LandOnHalfSecondBeats`: усі події `sample.json` у межах 960 кадрів (20 мс при 48 кГц) від `d · 24000`
- [ ] `testSC8_repeatsAndVoltasExpand`: порядок тактів для `repeats.json` дорівнює очікуваному масиву, вольта «1.» звучить один раз, а «2.» — після повтору
- [ ] `testSC19_loopCyclesAreGapless`: для 10 кіл зазор між кінцем останньої події кола й початком наступного дорівнює `0` кадрів
- [ ] `Tests/CoreTests/LayoutMapTests.swift` містить `testSC18_`: виділення від такту 3 до такту 5 через межу рядка дає `2...4`
- [ ] `testLayoutMarksUnchanged`: `ScoreLayout.pages(for:)` для `sample`, `all-marks`, `g-blues` дає ту саму кількість marks, що й до фази (числа зафіксовано в тесті)
- [ ] `grep -c "import AVFoundation\|import UIKit" TabNotebook/Core/Timeline.swift TabNotebook/Core/PlaybackSchedule.swift TabNotebook/Core/LayoutMap.swift` повертає `0` для кожного файлу
- [ ] `swift test` проходить повністю
- [ ] [LAND] PR фази злито в main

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

## Completion Report
