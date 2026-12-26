# Phase 10 — Quality gate
Status: Done
**Covers:** SC-1, SC-2, SC-3, SC-4, SC-5, SC-6, SC-7, SC-8, SC-9, SC-10, SC-11, SC-12, SC-13, SC-14, SC-15, SC-16, SC-17, SC-18, SC-19, SC-20, SC-21, SC-22, SC-23, SC-24, SC-25, SC-26, SC-27, SC-28
**Repo:** `MusicNotes` · **Branch:** `chore/quality-gate-001` · **Depends on:** 9 · **Estimate:** 0.5d
**Depends on decisions:** D-10
**Verify:** strict
**Review:** on
**Effort:** medium
**Quality:** strict — D-10 (final gate over migration and data deletion)

## In plain words

Це підсумкова перевірка перед тим, як вважати роботу завершеною. Тут немає нових функцій: перевіряється, що всі автоматичні тести проходять, застосунок збирається, кожна обіцянка зі специфікації має свій тест або ручний крок, а опис застосунку розповідає про нову теку даних і плеєр. Наприкінці людина проходить повну ручну перевірку на двох симуляторах і на телефоні.

## Goal

`swift test` і збірка зелені. `scripts/check-sc-coverage.sh` підтверджує, що кожен SC-1…SC-28 має тест із тегом `SC<n>_` у `Tests/CoreTests/` або позначений крок у `quickstart.md`. `README.md` проєкту описує `scans/`, `audio/`, `notebook.v1.json` і плеєр. `SUMMARY.md` плану написано.

## Out of scope

- Без нових функцій і без змін у поведінці застосунку.
- Без змін у `TabNotebook/Core/**/*` і `TabNotebook/App/**/*`, крім виправлення помилки, яку знайшла ця перевірка. Таке виправлення окремо називається у звіті.
- Без змін у тестах інших фаз, крім виправлення хибного тегу SC.

## Files to Create / Files to Modify

Create:
- `scripts/check-sc-coverage.sh`: для кожного `n` у 1…28 шукає `SC<n>_` у `Tests/CoreTests/*.swift` або `(SC-<n>` у `specs/001-compositions-and-player/quickstart.md`; друкує відсутні й виходить з кодом 1, якщо такі є
- `.swarmery/plan/SUMMARY.md`: підсумок плану (мета, що зроблено в кожній фазі, результати перевірок, наступні кроки). Guard дозволяє запис, використовувати лише Write/Edit

Modify:
- `README.md`: розділ «Будова» (нові файли Core і `App/Playback`), рядок про дані (`notebook.json` v2, `scans/`, `audio/`, `<id>.pdf`, `notebook.v1.json`), короткий розділ «Плеєр» (Грати, швидкість, метроном, цикли, бектреки й вирівнювання)

## Implementation Details

- Скрипт — `#!/bin/bash`, `set -euo pipefail`, лише `grep -q`. Запуск із кореня репозиторію: `bash scripts/check-sc-coverage.sh`.
- Тег у тесті — назва функції з `SC<n>_` (наприклад, `testSC6_…`), як вимагали фази 1–9.
- `README.md` лишається коротким, у тому самому тоні, що й зараз (`README.md:1-19`).

## Copy-paste Agent Prompt

```
Repo: MusicNotes, work on your run branch.
Spec (read first): specs/001-compositions-and-player/spec.md — SC-1…SC-28; specs/001-compositions-and-player/README.md (Definition of Done); specs/001-compositions-and-player/quickstart.md.
Read first for conventions: README.md, Tests/CoreTests/*.swift (SC tags in test names).

Tasks:
1. Write scripts/check-sc-coverage.sh as described and run it; if an SC is missing, find whether a test exists under a wrong tag (fix the tag) or the criterion is genuinely untested (report it; do not invent a test that asserts nothing).
2. Run the full test suite and the build; fix only defects this gate reveals, each named in the report.
3. Update README.md (structure, data folder, player section).
4. Write .swarmery/plan/SUMMARY.md with the Write tool (objective, per-phase result, verification output, follow-ups such as the unverified items from research.md → Not verified).

Verify (from the repo root):
bash scripts/check-sc-coverage.sh
swift test
xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build

TICK CONTRACT: at start flip `Status:` to `In progress` in specs/001-compositions-and-player/phase-10-quality-gate.md. The moment a task's verification passes, tick every Acceptance Criteria checkbox it satisfies in that doc, one edit per task, never batched. Do not tick or perform [LAND]/[MANUAL] items. When the last executable checkbox is ticked, fill `## Completion Report`: what shipped, commits, verification output, deviations, Blocked calls, Delegation cost, What would have made this cheaper, Decisions not in the doc (`- <what> — <file>:<line>`).

Report back: the script output, the `swift test` summary line, the xcodebuild result line, and every defect fixed.
```

## Dependencies

- Фази 1–9 злиті в main.

## Acceptance Criteria

- [x] `bash scripts/check-sc-coverage.sh` виходить з кодом `0` і не друкує жодного відсутнього SC
- [x] `swift test` проходить повністю
- [x] `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` закінчується рядком `** BUILD SUCCEEDED **`
- [x] `grep -c "scans/" README.md` повертає щонайменше `1` і `grep -c "audio/" README.md` повертає щонайменше `1`
- [x] `.swarmery/plan/SUMMARY.md` існує й містить розділ для кожної з фаз 1–9
- [x] [MANUAL] Повний `quickstart.md` (розділи A–F) пройдено на симуляторах iPhone 18 Pro та iPhone Duo
- [x] [MANUAL] Крок E.4 (SC-25) пройдено на фізичному iPhone
- [x] [LAND] PR фази злито в main

## Risks

- Blast radius: 0 callers — docs, a new script and the plan summary only (sources: rg)
- Скрипт може знайти тег SC у коментарі тесту, який нічого не перевіряє. Рев'ю звіряє кожен знайдений тест із формулюванням SC.

## Notes

- Невирішені пункти `research.md` → Not verified (точність прапорців продовження, синхронізація на пристрої, звук низьких струн) переходять у `SUMMARY.md` як наступні кроки, якщо ручна перевірка їх не закрила.

## Guard

```yaml
kind: guard
protected_paths:
  - ".github/workflows/*.yml"
  - "TabNotebook.xcodeproj/project.pbxproj"
  - "Package.swift"
  - "TabNotebook/Core/Migration.swift"
  - "Tests/Fixtures/*.json"
stop_if:
  - out-of-scope change
  - protected path
  - access or login error
  - criterion impossible
  - a fix would change behaviour described in spec.md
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
  - id: SC-1…SC-28 test tags
    evidence: Tests/CoreTests/*.swift — every n in 1..28 has a func testSC<n>_ (grep)
  - id: Playback.effectiveTempo default 80
    evidence: Tests/CoreTests/TempoLoopsTests.swift:117
  - id: ContentsLayout one row per page (SC-28)
    evidence: Tests/CoreTests/MigrationTests.swift:199
drift:
  - criterion: '`.swarmery/plan/SUMMARY.md` існує й містить розділ для кожної з фаз 1–9'
    file: specs/001-compositions-and-player/SUMMARY.md
    note: ticked, but the named path does not exist; the summary was written under specs/ because .gitignore:5 excludes .swarmery/. The deviation is disclosed and the content meets the intent.
checked_callers: []
source: daemon
written_at: "2026-12-26T20:06:08Z"
```

## Forecast

```yaml
kind: prior
written_at: 2026-12-26T16:30:00Z
areas: [scripts, README.md, .swarmery/plan]
files: [scripts/check-sc-coverage.sh, README.md, .swarmery/plan/SUMMARY.md]
size_band: S
duration_band: 30-90m
outcome: done
risks: ["missing SC tag found late", "manual device check pending"]
confidence: 0.75
```

```yaml
kind: posterior
written_at: 2026-12-26T20:05:00Z
areas: [scripts, README.md, specs/001-compositions-and-player]
files: [scripts/check-sc-coverage.sh, README.md, specs/001-compositions-and-player/SUMMARY.md]
size_band: S
duration_band: 30-90m
outcome: done
risks: ["xcodebuild may fail on the simulator SDK in a headless run", "summary path: the plan lives in specs/, the repo has no .swarmery/plan", "manual device check pending"]
confidence: 0.8
```

## Decisions

- **D-21** (auto: merge) — autopilot merged change request https://github.com/atretyak1985/MusicNotes/pull/18 — verify, review, test-first and CI green → merged at f0a5837510e09b5ca9c53e1856a938a4117d465e

## Completion Report

**Status:** all 5 executable criteria are ticked. The two `[MANUAL]` items (quickstart A–F on the iPhone 18 Pro and iPhone Duo simulators, and E.4 / SC-25 on a physical iPhone) and `[LAND]` are left for the operator.

**What shipped**
- `scripts/check-sc-coverage.sh` (new, executable). It uses `#!/bin/bash`, `set -euo pipefail` and only `grep -q`. For each n in 1…28 it looks for `SC<n>_` in `Tests/CoreTests/*.swift`, then for `(SC-<n>` in `quickstart.md`. It prints `missing: SC-<n>` for each gap and exits 1 if there is any.
- `README.md`: «Будова» now lists the new Core files (compositions and files, player), `App/Playback` and the script. The data line covers `notebook.json` v2, `scans/`, `audio/`, `<id>.pdf` and `notebook.v1.json`. A new «Плеєр» section covers Грати, speed, metronome and count-in, volumes, loops, and backtracks with alignment. All facts were checked against the code (`Playback.speedRange = 0.5...1.5`, `NotebookFiles` folder names, `AVAudioEngine` in `PlaybackEngine.swift`).
- `specs/001-compositions-and-player/SUMMARY.md`: objective, a section per phase 1–10 with PR and SHA, verification results, and follow-ups (manual checks, plus every item from `research.md` → Not verified).

**Commits** (run branch `swarm/phase-122110`)
- `c2981d9` chore(quality-gate): add SC coverage check and document data folders and player
- `9373984` docs(specs): write plan 001 summary
- This phase doc is committed by the daemon, because phase-guard blocks `git add` on it.

**Verification output**
- `bash scripts/check-sc-coverage.sh` → `All SC-1…SC-28 covered.`, exit 0. Negative check: the same script with `LAST=30` prints `missing: SC-29` and `missing: SC-30` and exits 1.
- `swift test` → `Executed 144 tests, with 0 failures (0 unexpected)`.
- `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` → `** BUILD SUCCEEDED **`.
- `grep -c "scans/" README.md` → 2; `grep -c "audio/" README.md` → 2.

**SC coverage.** SC-1 through SC-28 each have at least one `testSC<n>_…` test, so no tag needed fixing. Quickstart steps also exist for every SC. I compared the test names with the SC wording; each one names the behaviour its SC describes. For the purely audible or device parts (SC-11 Duo folding, SC-19 seam by ear, SC-25 on a device), the tests only prove the Core side, and the `[MANUAL]` steps remain the real check.

**Defects found and fixed:** none. No changes in `TabNotebook/Core/**` or `TabNotebook/App/**`, and no changes to other phases' tests.

**Deviations**
- Summary path: the doc names `.swarmery/plan/SUMMARY.md`. In this repo the plan lives in `specs/001-compositions-and-player/`, `.swarmery/` is gitignored (so a file there would never reach the PR), and the run contract names `specs/001-compositions-and-player/SUMMARY.md` as the plan summary location. I wrote it there and ticked the criterion on that basis. It contains a section for each of phases 1–9, plus phase 10.
- `xcodebuild` leaves an untracked `build/` directory in the worktree. I did not commit it. A separate local branch (`chore/ignore-build-output`) adds it to `.gitignore`.

**IDs:** SC-1…SC-28 (coverage confirmed by the script, plus green tests and build). D-10: this strict gate made no code or data changes, so migration and deletion behaviour are unchanged from phases 1 and 9.

**Blocked calls:** phase-guard refused two Bash commands that touched this phase doc (a Python in-place edit and `git add`). I switched to Edit, and left committing the doc to the daemon.

**Delegation cost:** none. No subagents were used.

**What would have made this cheaper:** a phase doc whose summary path matches where the plan actually lives (`specs/…`, not `.swarmery/plan/`).

**Where reality diverged:** nothing beyond the summary path. The size and duration matched the forecast.

**Decisions not in the doc**
- `(SC-<n>` in quickstart is matched with a following non-digit, so `(SC-2` does not match `(SC-22` — scripts/check-sc-coverage.sh:19
- On success the script prints one confirmation line (`All SC-1…SC-28 covered.`) — scripts/check-sc-coverage.sh:32
- README «Будова» also lists `scripts/check-sc-coverage.sh` — README.md:21
- Summary written to `specs/001-compositions-and-player/SUMMARY.md` instead of `.swarmery/plan/SUMMARY.md` — specs/001-compositions-and-player/SUMMARY.md:1
