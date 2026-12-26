# PR-Ready Brief — `wolf-zero` Surge Wave AB2 Combat Depth, Boss Gauntlet Polish & Lifecycle Hardening

**Status:** `LOCAL GODOT 4.6.1 CI GREEN (318/318 GUT, 0 BOOT LEAKS, 187.07ms PERF ORACLE, 0 GDLINT) — PENDING CODEX STAGE-1 SIGN-OFF`
**Branch:** `feat/surge-ab2-boss-rush` (base: `origin/main` @ `0e8c696`)
**Worktree:** `E:\MajorProjects\GAME_DEVELOPMENT\WolfZero\wolf-zero-wt\surge-ab2-boss-rush`

---

## Executive Summary

Audited `wolf-zero`'s ADR 0001 Momentum/Charge/Break/Deathblow combat pipeline, all 4 multi-phase bosses, Boss Gauntlet encounter bounds/transitions, Ad-Hoc Local Co-op downed/revive interactions, headless shutdown lifecycle, and all existing GUT test files. Fixed **15+ real combat, hitbox, projectile, dodge/health, boss frame-data, co-op, lifecycle/RID-leak, and Boss Gauntlet bugs**, rescued `docs/SECURITY.md` and lifecycle teardown from stale `w6-wolf-zero-gold`, fixed all 3 pre-existing repo-wide `gdlint` warnings, extracted `GauntletArena` (keeping `scripts/main/main.gd` at `988/1000` lines), added **2 comprehensive frozen GUT test suites + expanded `test_coop_runtime.gd`**, and built a **live-parsed 60 Hz offline verifier** (`tools/verify_combat_invariants.py`).

Fresh-context adversarial pre-review surfaced **3 P1** and **5 P2** defects — **all 8 fixed with regression tests and verified live under Godot 4.6.1**.

---

## What Changed

### 1. ADR 0001 Combat, Hitbox, Projectile, Dodge & Break Fixes
- **`scripts/ecs/systems/combat_system.gd`:** Immediate `break` on consumed `weapon.hitbox_active`, skip `dying`/`downed` attackers & targets, lock boss melee hitbox facing to `boss.facing` under knockback, gate parry-reflect `spend_momentum` on living attacker, arm `health.invincible` on fatal Deathblow, clear `boss.staggered` on surviving boss phase Deathblow, added `apply_block_damage()` (`0.12s` flinch + atomic `blocked`/`entity_damaged` pairing), deleted dead `_check_hit()`.
- **`scripts/ecs/systems/projectile_system.gd`:** Full ADR 0001 projectile blocking via `CombatSystem.apply_block_damage()`, `projectile_parried` & `projectile_blocked` signals (keeping `projectile_reflected` backward-compatible), `dying`/`downed`/`invincible` pass-through, and `72.0px` boss vertical hit reach (fixes `iron_daimyo` `dy = 48.0px` reflect hits).
- **`scripts/ecs/systems/dodge_system.gd`, `health_system.gd`, `momentum_system.gd`, `parry_system.gd`:** Eliminated frame-by-frame i-frame war & roll-end stripping of post-damage `invincibility_timer`; `HealthSystem` preserves downed invincibility; `MomentumSystem._break()` suppresses immediately (cancelling dodge/dash/slide + slide i-frames); `ParrySystem` gates `is_blocking` on `not broken`.

### 2. Boss Frame-Data Fairness, Boss Gauntlet & Co-op Polish
- **`scripts/ecs/systems/boss_system.gd`:** Locked `boss.facing` during `"attack"`, disabled melee hitbox on projectile patterns (`fan_barrage`/`shockwave`/`barrage`), tuned unblockables (`perilous` `0.18s`, `sky_cleave` `0.20s` `<= 0.20s` dodge i-frames), zeroed non-lunge drift; preserved Atlas sabotage line & `EXPECTED_SIM_DIGEST = 1036`.
- **`scripts/modes/gauntlet_arena.gd` (new), `boss_gauntlet.gd`, `screen_manager.gd`, `ai_system.gd`, `main.gd` (`988/1000` lines):** Solid Gauntlet walls, de-overlapping `safe_spawn_x`, `clamp_entities`, `clear_projectiles`, `RESPAWN_INVULN_SEC = 1.5s`, `projectile_parried` + `boss_phase_changed` wiring, visible `ScreenManager.screen_text_with_banner()` on `VICTORY`/`DEFEAT`, P2 downed/revive `invincibility_timer`, `AISystem` downed-target chase drop, HUD `GameEvents.combo_hit` wiring, blocked-hit Gauntlet exclusion, and negative-time score clamping.

### 3. Zero-Leak Lifecycle Teardown, Security, `gdlint` & Frozen Verification
- Added `docs/SECURITY.md` (offline threat model), `ECS.clear_systems()` + `_exit_tree()` teardown across `ECS`/`Main`/`HUD`/`Tutorial`/`TouchControls`/`AudioManager`/`InputManager`/`VFXManager`, and `AnimationSystem._on_unregistered()` (eliminating boot-smoke ObjectDB/RID leaks).
- Fixed all 3 pre-existing `gdlint` errors (`sfx_generator.gd`, `animation_system.gd`) -> repo-wide `Success: no problems found`.
- Hardened `test_game_flow.gd` + 4 `autofree()` tests; added `test_adr0001_combat_invariants.gd`, `test_boss_frame_data_and_gauntlet.gd`, expanded `test_coop_runtime.gd`, and added `tools/verify_combat_invariants.py`.

---

## Live Verification Evidence (100% PASS)

| Check | Command | Result |
|---|---|---|
| Godot 4.6.1 Two-Pass Import | `Godot_v4.6.1-stable_win64_console.exe --headless --path . --import` (×2) | **PASS** (exit 0) |
| Full GUT Test Suite | `Godot ... -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json` | **PASS** (**318/318 tests**, **1,493 asserts**, 0 failures) |
| Headless Boot Smoke | `Godot ... res://scenes/main/main.tscn --quit-after 150` | **PASS** (exit 0, `ECS initialized with 14 systems`, **0 ObjectDB/RID leaks**) |
| Neon Performance Oracle | `Godot ... -s res://test/bench_neon_perf_oracle.gd` | **PASS** (**187.07 ms**: `ecs=35.04ms`, `sim=113.22ms`, `echo=38.81ms`; exact digests `636400`/`1036`/`18163799`) |
| GDScript Lint (Repo-Wide) | `uvx --from "gdtoolkit==4.*" gdlint scripts test` | **PASS** (`Success: no problems found`) |
| Offline Verifier | `python tools/verify_combat_invariants.py` | **PASS** (`main.gd` `988/1000`, 117 `.gd` clean, 71 GUT files 0 leaks, 28 boss patterns, 1,542 spawn checks, `sim_digest = 1036`) |
| Atlas v2 Map, Lint, Sabotage, Parity & Formchange | `atlas map && lint && gates run && parity && check formchange --base origin/main` + `sabotage_test.mjs` | **PASS** (`lint: ok`, 7 modules, `ratio: 0.67`, 9/9 sabotage, `formchange: ok`) |
| Fresh-Context Adversarial Pre-Review | Read-only `research` subagent review | **PASS** (0 P0; 3 P1 & 5 P2 fixed and re-verified) |
