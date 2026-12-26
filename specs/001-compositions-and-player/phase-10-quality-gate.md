# Phase 10 — Quality gate
Status: Pending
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

- [ ] `bash scripts/check-sc-coverage.sh` виходить з кодом `0` і не друкує жодного відсутнього SC
- [ ] `swift test` проходить повністю
- [ ] `xcodebuild -project TabNotebook.xcodeproj -target TabNotebook -sdk iphonesimulator build` закінчується рядком `** BUILD SUCCEEDED **`
- [ ] `grep -c "scans/" README.md` повертає щонайменше `1` і `grep -c "audio/" README.md` повертає щонайменше `1`
- [ ] `.swarmery/plan/SUMMARY.md` існує й містить розділ для кожної з фаз 1–9
- [ ] [MANUAL] Повний `quickstart.md` (розділи A–F) пройдено на симуляторах iPhone 18 Pro та iPhone Duo
- [ ] [MANUAL] Крок E.4 (SC-25) пройдено на фізичному iPhone
- [ ] [LAND] PR фази злито в main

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

## Completion Report
