# Phase 5 — Звук у Core: Fretboard, PluckSynth, клацання, TapTempo
Status: Done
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

- [x] `Tests/CoreTests/TapTempoTests.swift` містить `testSC15_` і `testSC24_`, і `swift test --filter TapTempoTests` проходить
- [x] `testSC15_fourTapsAt750msGive80bpm`: результат у межах `79...81`
- [x] `testSC24_tapsEvery500msFrom2sGive120bpmAndOffset2s`: `bpm` у межах `119.5...120.5`, `offsetSeconds` у межах `1.98...2.02`
- [x] `Tests/CoreTests/AudioDSPTests.swift`: `testPluckPitch` дає 110 Гц ± 2 % для відкритої 5-ї струни
- [x] `testPluckDecays`: RMS останніх 100 мс з 2 с < 25 % від RMS перших 100 мс
- [x] `testFretParsing`: `"(5)"` → лад 5 з гучністю 0.5, `"x"` → `.muted`, `"12h"` → лад 12, `"?"` → `nil`
- [x] `grep -c "import AVFoundation\|import UIKit" TabNotebook/Core/PluckSynth.swift TabNotebook/Core/Fretboard.swift TabNotebook/Core/Click.swift TabNotebook/Core/TapTempo.swift` повертає `0` для кожного файлу
- [x] `swift test` проходить повністю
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
  - id: Fretboard.pitch(string:fret:)
    evidence: TabNotebook/Core/Fretboard.swift:26
  - id: PluckSynth.render(into:frames:)
    evidence: TabNotebook/Core/PluckSynth.swift:142
  - id: Click.render(accent:into:frames:offset:)
    evidence: TabNotebook/Core/Click.swift:40
  - id: TapAlignment.align(taps:)
    evidence: TabNotebook/Core/TapTempo.swift:36
drift: []
checked_callers: []
source: daemon
written_at: "2026-12-26T14:55:19Z"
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

```yaml
kind: posterior
written_at: 2026-12-26T14:52:00Z
areas: [TabNotebook/Core, Tests/CoreTests]
files: [TabNotebook/Core/Fretboard.swift, TabNotebook/Core/PluckSynth.swift, TabNotebook/Core/Click.swift, TabNotebook/Core/TapTempo.swift, Tests/CoreTests/AudioDSPTests.swift, Tests/CoreTests/TapTempoTests.swift]
size_band: M
duration_band: 30-90m
outcome: done
risks: ["fractional delay tuning shifts measured pitch", "zero-crossing pitch estimate noisy on KS output", "allocation in render"]
confidence: 0.8
```

## Decisions

- **D-14** (auto: merge) — autopilot merged change request https://github.com/atretyak1985/MusicNotes/pull/2 — verify, review, test-first and CI green → merged at 00b1addd7758791a2483e7bbe67c1328c44ccede

## Completion Report

**What shipped.** Four Foundation-only Core modules and two test files (34 tests in total pass; 21 of them are new):
- `TabNotebook/Core/Fretboard.swift`: `Pitch` (`.note(midi:velocity:)` / `.muted`), EADGBE `openMIDI = [64,59,55,50,45,40]`, `pitch(string:fret:)` (`"0"…"24"`, `"(5)"` → velocity 0.5, `"x"`/`"X"` → `.muted`, leading digits as in `"12h"` → 12, anything else → `nil`), and `frequency(midi:)` (A4 = 440 Hz).
- `TabNotebook/Core/PluckSynth.swift`: Karplus–Strong with 6 voices (one per string) and one flat delay-line buffer of `6 × (ceil(sr/60)+4)` samples. At 48 kHz that is 804 samples per voice, ≥ 583. It and the voice-state array are allocated once in `init(sampleRate:seed:)`. Fractional delay uses linear interpolation (loop delay = `sr/f − 0.5` + 0.5 from the averaging filter). Loop decay is 0.996. Excitation is seeded xorshift64 noise. `pluck(string:frequency:velocity:)` replaces the voice on its string. `mute(string:)` applies a 10 ms linear ramp. `mutedPluck(string:velocity:)` makes the 20 ms noise burst for `x`. `render(into:frames:)` does no allocation, locking or printing, and does not touch lazy `static let`s (constants are copied into instance lets).
- `TabNotebook/Core/Click.swift`: a struct with `init(sampleRate:)` and `render(accent:into:frames:offset:)`. Strong beat is 2 kHz, other beats 1.5 kHz. Length is 15 ms with exponential decay to −60 dB. Accent gain 0.8 vs 0.4 (+6 dB). Waveforms are precomputed in `init`.
- `TabNotebook/Core/TapTempo.swift`: `TapTempo.bpm(taps:)` requires ≥ 4 taps. It takes the median of the intervals, drops intervals more than 25 % from that median, then takes the median of the rest. `TapAlignment.align(taps:)` returns `(bpm, offsetSeconds)`: the first tap, corrected by the mean residual of the taps against the median grid.
- `Tests/CoreTests/TapTempoTests.swift` (7 tests, including `testSC15_fourTapsAt750msGive80bpm`, `testSC15_outlierTapIsIgnored`, `testSC24_tapsEvery500msFrom2sGive120bpmAndOffset2s`). `Tests/CoreTests/AudioDSPTests.swift` (14 tests, including `testFretboardOpenStringsAndFrets`, `testFretParsing`, `testPluckPitch`, `testPluckDecays`, `testNewNoteOnSameStringReplacesVoice`, `testClickAccentLouder`, and additional tests for low E pitch, determinism, mute, muted burst, additive render, and a click spanning two blocks).

**IDs satisfied:** SC-15, SC-24 (tests), D-5 (metronome click + tab synthesis sources), D-6 (procedural Karplus–Strong pluck), D-11 (tap alignment: first tap = bar 1), D-10 (strict: tests written first, extra edge-case tests).

**Commits:** `d82fd56 feat(core): add Fretboard, Karplus-Strong PluckSynth, Click and TapTempo`, This phase-doc edit (ticks + report) is left uncommitted for the daemon to commit at run end, because the phase-guard hook refuses `git add` on this file.

**Verification output:**
- `swift test` → `Executed 34 tests, with 0 failures (0 unexpected)` (AudioDSPTests 14, CoreTests 13, TapTempoTests 7)
- `swift test --filter TapTempoTests` → `Executed 7 tests, with 0 failures (0 unexpected)`
- `grep -c "import AVFoundation\|import UIKit" …` → `PluckSynth.swift:0`, `Fretboard.swift:0`, `Click.swift:0`, `TapTempo.swift:0`

**Deviations.**
- The pitch tests run the zero-crossing count on a signal low-passed inside the test (4 one-pole stages, cutoff 1.5 × f). At 48 kHz the averaging filter in Karplus–Strong damps harmonics so little that raw zero crossings measured about 1.4 kHz for a 110 Hz note. The low-pass removes those extra crossings without moving the fundamental.
- The noise excitation is lightly smoothed (one-pole, 0.5) and has its DC removed. The doc said only "white noise". This gives a softer, finger-like pluck with no DC offset.
- `Click` is a struct created with `init(sampleRate:)`, because `render(accent:into:frames:offset:)` needs a sample rate.
- The new Core files reach the Xcode app target through the project's `PBXFileSystemSynchronizedRootGroup`, so `project.pbxproj` (a protected path) was not touched. The app was not built with Xcode in this run; only `swift test` was run.

**Deferrals.** Listening check and real-time behaviour on a device: `[MANUAL]` in phase 6. `[LAND]` is not mine.

**Blocked calls.** The phase-guard hook refused a Bash/python write to this phase doc, which I redid with the Edit tool. It also refused `git add` of this doc, so the daemon commits it.

**Delegation cost.** None: no subagents.

**What would have made this cheaper.** If the doc had said that the zero-crossing pitch estimate needs a low-pass at 48 kHz (Karplus–Strong output is harmonically rich), one test iteration would have been saved.

**Decisions not in the doc**
- Fret text is trimmed of whitespace before parsing — TabNotebook/Core/Fretboard.swift:28
- Parentheses make any parseable inner fret a ghost note (e.g. `"(12h)"`), not just plain numbers — TabNotebook/Core/Fretboard.swift:31
- Frets above 24 (e.g. `"25"`) and strings outside 1…6 return `nil` — TabNotebook/Core/Fretboard.swift:36
- Voice buffers are sized for 60 Hz (not 82.4 Hz) to leave room for drop tunings — TabNotebook/Core/PluckSynth.swift:14
- Frequencies are clamped to [buffer minimum, sr/4] — TabNotebook/Core/PluckSynth.swift:93
- Excitation noise is smoothed with a one-pole filter (coefficient 0.5) and its DC is removed — TabNotebook/Core/PluckSynth.swift:22, :110
- Default noise seed is 0x9E3779B97F4A7C15; seed 0 maps to 1 (xorshift cannot start from 0) — TabNotebook/Core/PluckSynth.swift:56
- `PluckSynth.render` and `Click.render` mix (add) into the buffer rather than overwrite it; the caller zeroes the buffer — TabNotebook/Core/PluckSynth.swift:142, TabNotebook/Core/Click.swift:40
- A voice goes idle after one delay-line length of samples below 1e-5 (avoids denormal work) — TabNotebook/Core/PluckSynth.swift:191
- The muted-note burst has a linear envelope at 0.5 × velocity amplitude — TabNotebook/Core/PluckSynth.swift:209
- Click `offset` is the click-sample index at `buffer[0]`: negative means the click starts later in the block, positive means it continues from an earlier block — TabNotebook/Core/Click.swift:40
- Normal beat gain is 0.4 against 0.8 for the accent — TabNotebook/Core/Click.swift:11
- Taps are sorted and non-positive intervals are dropped before the median — TabNotebook/Core/TapTempo.swift:17
- The alignment offset is t0 plus the mean residual of on-grid taps; taps more than 25 % of a period off the grid are ignored — TabNotebook/Core/TapTempo.swift:46

**Where reality diverged.** Size and duration matched the forecast. The risk that actually hit was not fractional tuning (pitch was right the first time). It was the zero-crossing estimator itself, which needed the in-test low-pass described above.
