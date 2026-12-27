# Wolf Zero — Status

Canonical, living status document (`<= 6 KB`). State summary rewritten in place; session log appended newest-first. Dated files under `docs/handoff/` are frozen history.

---

## State summary

_Last updated: 2026-12-27 · `main` @ `9b5af59`_

### TL;DR

**All ADR 0001, ADR 0002, and ADR 0003 launch content is implemented, verified, hardened, and merged to `main` (PRs #32–#36).** The game ships **6 complete campaign levels, 4 multi-phase bosses, the repeatable Boss Gauntlet, and Ad-Hoc Local Co-op** with independent cameras, shared Charges, proximity verbs, and downed/revive flow. `ECS` hot paths are **6.0× faster overall (16.0× on ECS queries)**, and **Atlas v2** Forms + block-mode gates guard the codebase. **Next:** the on-device Android playtest below.

### The shipped shape (ADR 0003)

| | Target | Built |
|---|---|---|
| Levels | **6** (floor 4) | **6** (`level_one` .. `level_six`) |
| Bosses | **4** (Crimson Ronin, Oni Warlord, Geisha Network, Iron Daimyo) | **4** (2–3 phases via `BossRegistry`) |
| Repeatable mode | **Boss Gauntlet** (time & defence, no heals between bouts) | **Complete** (`BossGauntlet` + `GauntletArena` + top-10 leaderboard) |
| Co-op | **Ad-hoc, solo-complete, independent cameras** | **Complete** (`CoopSession` + `CoopViewport` + local P2 + HUD `PartnerStatus`) |
| Weapons / Parked | 1 (Plasma Katana) / Skills, currencies, narrative parked | **1** / Parked |

### Readiness

| Area | State |
|---|---|
| Tests | **318/318 GUT PASS** (1,493 asserts, 0 failures; incl. `test_adr0001_combat_invariants.gd`, `test_boss_frame_data_and_gauntlet.gd`, `test_coop_runtime.gd`) |
| Headless Boot & Lint | `main.tscn --quit-after 150` exit 0 (**0 ObjectDB/RID leaks**); `gdlint scripts test`: **Success: no problems found** |
| Offline Verifier | `tools/verify_combat_invariants.py` **PASS** (`main.gd` `988/1000`, 28 boss patterns, 1,542 spawn checks, `sim_digest = 1036`, 117 `.gd` / 71 GUT clean) |
| Perf Oracle | **187.07 ms** vs 1,148.13 ms baseline (`ecs=35.04ms`, `sim=113.22ms`, `echo=38.81ms`; exact digests `636400`/`1036`/`18163799`) |
| Security & Atlas v2 | `docs/SECURITY.md` offline threat model; 2 **block-mode** Forms (`E2`, `combat-momentum`, `levels-and-coop`), **9/9** sabotage/control fixtures pass |
| Android export | Fresh signed `build/wolf-zero-debug.apk` (`243.7 MB`, built from `a9e38ae`); **ready for USB `adb install -r` phone playtest** |

### Open PRs

- PR #35 (`a9e38ae`) and PR #36 (Atlas `block` promotion, `9b5af59`) are merged on `main`.

### Remaining human / hardware-gated work

- **On-device Android playtest** (`M5-ANDROID-DEVICE-PLAYTEST`): connect phone via USB & run `adb install -r build/wolf-zero-debug.apk`; playtest `bank_floor = 40`, `parry_drain = 34`, `whiff_cost = 15`.
- **GitHub branch protection (Tier 2 owner-only):** require the `atlas` status check on `main` via `gh api` (commands in `docs-hub/packets/2026-12-26-ab2-gamedev-finish-and-hermes-handoff.md`).

---

## Session log

Entries through 2026-12-26 are archived in [`Status-2026-12-27.md`](Status-2026-12-27.md).
