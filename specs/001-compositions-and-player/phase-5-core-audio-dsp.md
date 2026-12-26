# Phase 5 — Звук у Core: Fretboard, PluckSynth, клацання, TapTempo
Status: Pending
**Covers:** SC-15, SC-24
**Repo:** `MusicNotes` · **Branch:** `feat/core-audio-dsp` · **Depends on:** — · **Estimate:** 1d
**Depends on decisions:** D-5, D-6, D-11, D-10
**Verify:** normal
**Review:** on
**Effort:** medium
**Quality:** strict — D-10

## In plain words

Застосунок має сам «зіграти» табулатуру, тобто перетворити цифри на струнах на звук гітари. Ця фаза створює простий синтезатор щипка струни: кожна з шести струн звучить своїм голосом, а нова нота на струні глушить попередню, як на справжній гітарі. Ще тут з'являються клацання метронома і розрахунок темпу за тапами пальцем, з якого користувач потім задаватиме темп і вирівнюватиме мінус. Усе це перевіряється автоматичними тестами, ще до появи кнопок.

## Goal

Чисті модулі Core без AVFoundation:
- `Fretboard`: стрій EADGBE (MIDI 64/59/55/50/45/40 для струн 1…6), `pitch(string:fret:) -> Pitch?` (`.note(midi, velocity)` або `.muted`), `frequency(midi:)`.
- `PluckSynth`: Karplus–Strong, 6 голосів з буферами, виділеними один раз у `init(sampleRate:)`, `pluck(string:frequency:velocity:)`, `mute(string:)`, `render(into: UnsafeMutablePointer<Float>, frames: Int)` без алокацій.
- `Click`: `render(accent:into:frames:offset:)` — коротке клацання (наприклад, 2 кГц / 1.5 кГц, 15 мс, експоненційне згасання), сильна доля гучніша на +6 дБ.
- `TapTempo`: `bpm(taps: [TimeInterval]) -> Double?` (≥ 4 тапи, медіана інтервалів, викиди > 25 % від медіани відкидаються) і `TapAlignment.align(taps:) -> (bpm: Double, offsetSeconds: Double)?` (offset = перший тап, скоригований на медіанну сітку).

## Out of scope

- Без AVFoundation, AVAudioEngine і UI (фаза 6).
- Без розкладу подій у часі (`PlaybackSchedule` — фаза 4).
- Без моделі `Backtrack` і її збереження (фази 1 і 9).
- Без змін у наявних файлах Core і тестах.

## Files to Create / Files to Modify

Create:
- `TabNotebook/Core/Fretboard.swift`
- `TabNotebook/Core/PluckSynth.swift`
- `TabNotebook/Core/Click.swift`
- `TabNotebook/Core/TapTempo.swift`
- `Tests/CoreTests/AudioDSPTests.swift`
- `Tests/CoreTests/TapTempoTests.swift`

Modify: немає.

## Implementation Details

- Розбір ладу (`Note.fret` — рядок, `Score.swift:126`): `"0"…"24"` → лад; `"(5)"` → лад 5 з гучністю 0.5; `"x"`/`"X"` → `.muted` (короткий шумовий імпульс 20 мс); рядки з цифрами на початку (`"12h"`) → провідні цифри; усе інше → `nil` (подія мовчить).
- Karplus–Strong: довжина лінії затримки = `sampleRate / f`, дробова частина — all-pass або лінійна інтерполяція; збудження білим шумом (детермінований генератор із seed, щоб тести були стабільні); фільтр усереднення з коефіцієнтом згасання 0.996. `mute(string:)` швидко гасить голос за 10 мс, щоб не було клацання.
- Реальний час: жодних `Array.append`, `Dictionary`, `print`, блокувань у `render`. Буфер кожного голосу розрахований на найнижчу ноту (E2, 82.4 Гц) на 48 кГц, тобто ≥ 583 семпли.
- `TapAlignment`: для тапів `t0…tn` з медіанним інтервалом `p` береться `bpm = 60 / p` і `offset = t0` (перший тап позначає такт 1, D-11).
- Тести мають SC у назвах: `testSC15_fourTapsAt750msGive80bpm` (80 ± 1), `testSC15_outlierTapIsIgnored`, `testSC24_tapsEvery500msFrom2sGive120bpmAndOffset2s` (120 ± 0.5, 2.0 ± 0.02), `testFretboardOpenStringsAndFrets` (струна 6, лад 5 → A2 = MIDI 45 + 5 = 50), `testFretParsing` (`"(5)"`, `"x"`, `"12h"`, `"?"`), `testPluckPitch` (оцінка частоти через перетини нуля після 4096 семплів для струни 5 відкритої: 110 Гц ± 2 %), `testPluckDecays` (RMS останніх 100 мс < 25 % від RMS перших 100 мс за 2 с), `testNewNoteOnSameStringReplacesVoice`, `testClickAccentLouder`.

## Copy-paste Agent Prompt

```
Repo: MusicNotes, work on your run branch.
Spec (read first): specs/001-compositions-and-player/spec.md — SC-15, SC-24; specs/001-compositions-and-player/README.md (Decisions D-5, D-6, D-11; Architecture decision 11).
Read first for conventions: TabNotebook/Core/Score.swift (Note, Event), Tests/CoreTests/CoreTests.swift (XCTest style).

Tasks:
1. Write Tests/CoreTests/AudioDSPTests.swift and Tests/CoreTests/TapTempoTests.swift first; name tests with the SC id they prove (testSC15_…, testSC24_…).
2. Implement Core/Fretboard.swift (tuning, fret parsing, frequency).
3. Implement Core/PluckSynth.swift (Karplus–Strong, 6 preallocated voices, allocation-free render, seeded noise).
4. Implement Core/Click.swift and Core/TapTempo.swift (TapTempo + TapAlignment).
Use Foundation only — no AVFoundation or UIKit in these files.

Verify (from the repo root):
swift test

TICK CONTRACT: at start flip `Status:` to `In progress` in specs/001-compositions-and-player/phase-5-core-audio-dsp.md. The moment a task's verification passes, tick every Acceptance Criteria checkbox it satisfies in that doc, one edit per task, never batched. Do not tick or perform [LAND]/[MANUAL] items. When the last executable checkbox is ticked, fill `## Completion Report`: what shipped, commits, verification output, deviations, Blocked calls, Delegation cost, What would have made this cheaper, Decisions not in the doc (`- <what> — <file>:<line>`).

Report back: the commit list and the `swift test` summary line.
```

## Dependencies

- Немає. Іде паралельно з фазами 1–4 (D-12).

## Acceptance Criteria

- [ ] `Tests/CoreTests/TapTempoTests.swift` містить `testSC15_` і `testSC24_`, і `swift test --filter TapTempoTests` проходить
- [ ] `testSC15_fourTapsAt750msGive80bpm`: результат у межах `79...81`
- [ ] `testSC24_tapsEvery500msFrom2sGive120bpmAndOffset2s`: `bpm` у межах `119.5...120.5`, `offsetSeconds` у межах `1.98...2.02`
- [ ] `Tests/CoreTests/AudioDSPTests.swift`: `testPluckPitch` дає 110 Гц ± 2 % для відкритої 5-ї струни
- [ ] `testPluckDecays`: RMS останніх 100 мс з 2 с < 25 % від RMS перших 100 мс
- [ ] `testFretParsing`: `"(5)"` → лад 5 з гучністю 0.5, `"x"` → `.muted`, `"12h"` → лад 12, `"?"` → `nil`
- [ ] `grep -c "import AVFoundation\|import UIKit" TabNotebook/Core/PluckSynth.swift TabNotebook/Core/Fretboard.swift TabNotebook/Core/Click.swift TabNotebook/Core/TapTempo.swift` повертає `0` для кожного файлу
- [ ] `swift test` проходить повністю
- [x] [LAND] PR фази злито в main

## Risks

- Blast radius: 0 callers — new files only (sources: rg)
- Низькі струни (довгі лінії затримки) можуть звучати глухо або фальшиво через округлення довжини, тому потрібна дробова інтерполяція. Перевірка на слух — у фазі 6.
- Алокація в `render` дає тріск у реальному часі, а тести цього не побачать. Перевіряє рев'ю.

## Notes

- Звучання на пристрої не перевірене (`research.md` → Not verified). Слухова перевірка — `[MANUAL]` у фазі 6.

## Guard

```yaml
kind: guard
protected_paths:
  - ".github/workflows/*.yml"
  - "TabNotebook.xcodeproj/project.pbxproj"
  - "Package.swift"
  - "Tests/CoreTests/CoreTests.swift"
  - "TabNotebook/Core/Score.swift"
  - "TabNotebook/Core/ScoreLayout.swift"
  - "TabNotebook/Core/Notebook.swift"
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
files: [TabNotebook/Core/Fretboard.swift, TabNotebook/Core/PluckSynth.swift, TabNotebook/Core/Click.swift, TabNotebook/Core/TapTempo.swift, Tests/CoreTests/AudioDSPTests.swift, Tests/CoreTests/TapTempoTests.swift]
size_band: M
duration_band: 30-90m
outcome: done
risks: ["fractional delay tuning", "allocation in render"]
confidence: 0.75
```

## Decisions

- **D-14** (auto: merge) — autopilot merged change request https://github.com/atretyak1985/MusicNotes/pull/2 — verify, review, test-first and CI green → merged at 00b1addd7758791a2483e7bbe67c1328c44ccede

## Completion Report
