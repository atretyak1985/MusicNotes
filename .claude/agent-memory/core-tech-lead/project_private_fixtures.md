---
name: private-fixtures
description: Tests/Fixtures/g-blues.json (and StarterPages.pdf, some screenshots) are deliberately gitignored private notes — never name them in plan criteria or CI tests
metadata:
  type: project
---

`Tests/Fixtures/g-blues.json` is gitignored on purpose ("Ноти лишаються тільки на цьому Mac") — the operator's real sheet music stays off git.

**Why:** in plan 001-compositions-and-player, phase 4 named g-blues in a criterion; daemon worktrees never get it, so the run stopped criterion-impossible (D-13). Autopilot accepted the tracked synthetic `blues-shuffle.json` as the substitute.

**How to apply:** when planning or answering decisions, name only tracked fixtures (`sample.json`, `all-marks.json`, `repeats.json`, `blues-shuffle.json`); real-notes checks go to `[MANUAL]` quickstart items.
