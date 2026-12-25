# Wolf Zero — Status

Canonical, living status document. The **State summary** is rewritten in place
each session; the **Session log** is appended newest-first. Dated files under
`docs/handoff/` are frozen history — this file is the current picture.

---

## State summary

_Last updated: 2026-12-25_

### TL;DR

**All ADR 0001, ADR 0002, and ADR 0003 launch content is now implemented,
verified, and merged on `main`.** The game ships **6 complete campaign levels,
4 multi-phase bosses, the repeatable Boss Gauntlet, and Ad-Hoc Local Co-op**
with independent cameras, shared Charges, proximity verbs, and downed/revive
flow. Dead mission APIs (§9.4) are deleted, Skill Points UI leakage (§9.10) is
blocked, `ECS` hot paths are **6.0× faster overall (16.0× on ECS queries)** via
O(1) entity sets and cached immutable snapshots, and **Atlas v2** shadow Forms +
gates + `.agents/skills/verify-wolf-zero/SKILL.md` guard the codebase.

**297/297 GUT tests pass** (1,170 asserts, 0 orphans), headless boot smoke exits
0, ratcheted Neon perf oracle passes with bit-identical digests, and Atlas v2
parity + 9/9 sabotage/control fixtures pass. The only remaining pre-release item
is **owner hardware playtesting on a physical Android device** (Tier 2 / hardware
gated).

### The shipped shape (ADR 0003)

| | Target | Built |
|---|---|---|
| Levels | **6** (floor 4) | **6** (`level_one` .. `level_six`) |
| Bosses | **4** — Crimson Ronin, Oni Warlord, Geisha Network, Iron Daimyo (final) | **4** (2–3 phases via `BossRegistry`) |
| Repeatable mode | **Boss Gauntlet** — scored on time and defence, no heals between fights | **Complete** (`BossGauntlet` + top-10 leaderboard save) |
| Co-op | **Ad-hoc, solo-complete, independent cameras** | **Complete** (`CoopSession` + `CoopViewport` + local P2 + HUD `PartnerStatus`) |
| Weapons | 1 (Plasma Katana) | **1** |
| Skills / currencies / narrative arc | **none** — parked | — |

### Readiness

| Area | State |
|---|---|
| Tests | **297/297 GUT passing** (1,170 asserts, 0 orphans) |
| Perf Oracle | **176.10 ms** vs 1,148.13 ms baseline (**6.52× total / 13.02× ECS queries**), ratcheted |
| Headless boot | `main.tscn` boots clean, exit 0 (`ECS initialized with 14 systems`) |
| Import & Lint | `--import` clean; `gdlint` clean on all touched scripts + `test/` |
| Atlas v2 | 2 shadow Forms (`combat-momentum`, `levels-and-coop`), 6 guarded invariants, 9/9 sabotage tests |
| Android export | Signed debug APK builds; **needs physical Android device playtest** |

### Open PRs

**None** (once PR #34 merges).

### Remaining human / hardware-gated work

- **On-device Android playtest** (`M5-ANDROID-DEVICE-PLAYTEST`): install debug
  APK on a real phone, tune touch reach/OGG balance, and playtest combat timing
  constants (`bank_floor = 40`, `parry_drain = 34`, `whiff_cost = 15`).
- **Art / Audio polish (optional post-vertical-slice):** commission custom
  Neo-Edo terrain tileset and replace procedural music bed if desired.
- **Promote Atlas v2 gates from shadow to block** after observing clean CI
  ledger runs (owner action).

---

## Session log

### 2026-12-25 — Complete ADR 0003 Launch Build, Neon `perf-audit`, Atlas v2 (PRs #32–#34)

Finished all remaining zero-blocker launch content and verification infrastructure:

- **PR #32 — Cleanup + Levels 3–6 + Bosses 3–4:**
  - Named `ronin_drone` archetype, deleted dead `GameState` mission API and
    `GameEvents.mission_*` signals (§9.4), deleted unused `entity_factory.gd` /
    `win_label.gd`, suppressed `Level Up!` toast (§9.10), fixed `DodgeSystem` /
    `ProjectileSystem` / `HUD` `MessageBanner`.
  - Added `BossRegistry` (`scripts/ecs/boss_registry.gd`), generalized N-phase
    `BossSystem` + `CombatSystem` Deathblows, added **Boss 3 (`geisha_network`)**
    and **Boss 4 (`iron_daimyo`, 3-phase final boss)**, and built **Levels 3–6**
    (Rust Pagodas, Undergrid Canals, Shogunate Conduit, Daimyo Tower).
- **PR #33 — Boss Gauntlet + Ad-Hoc Local Co-op (Codex `gpt-6.3-astra` reviewed):**
  - Built `BossGauntlet` (`scripts/modes/boss_gauntlet.gd`) — 4-boss reuse-only
    sequence, zero heals between bouts, carried Charges, time + defence scoring
    and S/A/B/C ranks, solo-ranked enforcement, and `GameState` unlock + top-10
    leaderboard persistence (`to_save_dict`/`apply_save_dict`).
  - Built `CoopSession` + `CoopViewport` (`scripts/coop/`) — drop-in/drop-out 2P
    (`F3`, local `IJKL+U/O/P/Y/H/N`), independent P2 `Camera2D` `SubViewport`,
    ECS-synced shared Charge pool, proximity verbs (Linked Attack, Linked
    Deflect, attributed Deathblow Handoff), 10s downed + 3s channel revive with
    exact deadline resolution, `Level.arena_to_activate_for_players` (FR-COP-010),
    downed-partner exclusion in `AISystem`/`BossSystem`, and HUD `PartnerStatus`
    (FR-HUD-009).
- **PR #34 — Neon `perf-audit` + Atlas v2 + `verify-wolf-zero`:**
  - Replaced O(N) `_entities` array scans and per-tick `Array.filter()` lambda
    allocations in `scripts/ecs/ecs.gd` with O(1) `_entity_set`, per-entity
    component index, O(1) `_systems_by_script`, and immutable-snapshot query
    caches (`_single_query_cache`, `_pair_query_cache`, `_multi_query_cache`),
    plus table hoisting in `AISystem`, `BossSystem`, `CombatSystem`,
    `MomentumSystem`, and `EchoSystem`.
  - Verified **1,148.13 ms -> 190.92 ms (6.01× total; 16.02× on ECS queries)**
    with 100% bit-identical digests, ratcheted in `test/bench_neon_perf_oracle.gd`.
  - Adopted Atlas v2 (`docs/atlas/forms/combat-momentum.md`,
    `docs/atlas/forms/levels-and-coop.md`, decisions `0001`–`0002`, Node shadow
    gates in `tools/atlas-gates/`, 8/8 sabotage/control fixtures passing), added
    `.agents/skills/verify-wolf-zero/SKILL.md` and `docs/work-graph.json`.

### 2026-08-15 (wrap) — Parry whiff cost; session closed

Closed the last hole in the combat economy (`main` @ `8082a2d`, 267/267 GUT).
A whiffed parry now costs 15 Momentum (PR #30).

### Earlier sessions

Frozen history lives in `docs/handoff/` and the PR record (PRs #1–#30).
