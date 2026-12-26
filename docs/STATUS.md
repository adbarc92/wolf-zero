# Wolf Zero — Status

Canonical, living status document (`<= 6 KB`). State summary rewritten in place; session log appended newest-first. Dated files under `docs/handoff/` are frozen history.

---

## State summary

_Last updated: 2026-12-26 · `feat/surge-ab2-boss-rush` off `main` @ `0e8c696`_

### TL;DR

**All ADR 0001, ADR 0002, and ADR 0003 launch content is implemented, verified, and hardened on `feat/surge-ab2-boss-rush`.** The game ships **6 complete campaign levels, 4 multi-phase bosses, the repeatable Boss Gauntlet, and Ad-Hoc Local Co-op** with independent cameras, shared Charges, proximity verbs, and downed/revive flow. `ECS` hot paths are **6.0× faster overall (16.0× on ECS queries)**, **Atlas v2** shadow Forms + gates guard the codebase, and Surge Wave AB2 closed 15+ combat/hitbox/projectile/dodge/boss/Gauntlet edge cases with 2 new frozen GUT suites and the 60 Hz offline `tools/verify_combat_invariants.py` verifier (`main.gd` at `977/1000` lines, 117 `.gd` clean, 71 GUT files 0 leak violations).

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
| Security & Atlas v2 | `docs/SECURITY.md` offline threat model; 2 shadow Forms (`combat-momentum`, `levels-and-coop`), **9/9** sabotage/control fixtures pass |
| Android export | Signed debug APK builds; **needs physical Android device playtest** |

### Open PRs

- `feat/surge-ab2-boss-rush` (local worktree `wolf-zero-wt/surge-ab2-boss-rush`, PR-ready: [`docs/PR-READY-surge-ab2-wolf-zero.md`](PR-READY-surge-ab2-wolf-zero.md)).

### Remaining human / hardware-gated work

- **Morning unsandboxed Godot 4.6.1 sweep + Codex Stage-1 review:** run `.agents/skills/verify-wolf-zero/SKILL.md` (`--import`, GUT, `main.tscn --quit-after 150`, `bench_neon_perf_oracle.gd`, `gdlint scripts test`) and push/merge `feat/surge-ab2-boss-rush`.
- **On-device Android playtest** (`M5-ANDROID-DEVICE-PLAYTEST`): install debug APK on phone; playtest `bank_floor = 40`, `parry_drain = 34`, `whiff_cost = 15`.
- **Promote Atlas v2 gates from shadow to block** after clean CI ledger runs (owner action).

---

## Session log

### 2026-12-26 — Surge Wave AB2: ADR 0001 Combat Depth, Boss Gauntlet Polish & GUT Hygiene (`feat/surge-ab2-boss-rush`)

- **Combat, Hitbox, Projectile & Dodge/Health Fixes:** `CombatSystem` breaks on consumed `hitbox_active`, skips `dying`/`downed`, locks boss facing under knockback, gates parry-reflect Break on living attacker, arms fatal Deathblow invincibility, clears surviving boss stagger, adds `apply_block_damage()` (`0.12s` flinch + atomic signal pairing), deletes `_check_hit()`. `ProjectileSystem` adds ADR 0001 blocking, `projectile_parried`/`projectile_blocked`, `dying`/`downed`/`invincible` pass-through, and `72.0px` boss reach (`iron_daimyo` `dy = 48.0px`). `DodgeSystem`+`HealthSystem` stop i-frame war & damage-invuln stripping; `MomentumSystem._break()` suppresses immediately (cancelling dodge/dash/slide + slide i-frames); `ParrySystem` guards `is_blocking` on Broken.
- **Boss Frame-Data & Gauntlet Polish:** `BossSystem` locks attack facing, disables melee hitbox on projectile patterns, tunes `perilous` (`0.18s`) & `sky_cleave` (`0.20s` `<= 0.20s` dodge i-frames), zeroes non-lunge drift. Extracted `GauntletArena` (`main.gd` shrunk to `977/1000` lines): solid walls, de-overlapping `safe_spawn_x`, `clamp_entities`, `clear_projectiles`, `RESPAWN_INVULN_SEC = 1.5s`. Wired `projectile_parried`, `boss_phase_changed`, visible `ScreenManager.screen_text_with_banner()` on `VICTORY`/`DEFEAT`, P2 downed/revive `invincibility_timer`, and blocked-hit Gauntlet exclusion.
- **GUT Hygiene, Lifecycle Teardown & Security:** Added `docs/SECURITY.md`, `ECS.clear_systems()` + `_exit_tree()` teardown across `ECS`/`Main`/`HUD`/`Tutorial`/`TouchControls`/`AudioManager`/`InputManager`/`VFXManager` + `AnimationSystem._on_unregistered()` (0 boot-smoke ObjectDB/RID leaks), HUD `GameEvents.combo_hit` wiring, co-op downed-target chase drop + `HealthSystem` downed invincibility (`test_coop_runtime.gd`), repo-wide `gdlint` cleanup (`sfx_generator.gd`, `animation_system.gd` -> 0 errors), and frozen suites `test_adr0001_combat_invariants.gd`, `test_boss_frame_data_and_gauntlet.gd`, `tools/verify_combat_invariants.py`. Verified live under Godot 4.6.1: **318/318 GUT PASS**, **187.07 ms** perf oracle, **0 `gdlint` issues**.

### 2026-12-25 — Complete ADR 0003 Launch Build, Neon `perf-audit`, Atlas v2 (PRs #32–#34)

- Shipped Levels 3–6, Geisha Network, 3-phase Iron Daimyo, `BossRegistry`, `BossGauntlet`, Ad-Hoc Local Co-op, 6.0×–16.0× Neon ECS perf-audit (`176.10 ms`), Atlas v2 Forms + 9/9 sabotage proofs, and `verify-wolf-zero` (297/297 GUT, 0 orphans).

### 2026-08-15 (wrap) — Parry whiff cost; session closed

- Closed combat economy (`main` @ `8082a2d`, 267/267 GUT); whiffed parry costs 15 Momentum (PR #30).
