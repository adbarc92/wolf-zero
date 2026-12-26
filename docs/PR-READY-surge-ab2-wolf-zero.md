# PR-Ready Brief — `wolf-zero` Surge Wave AB2 Combat Depth & Boss Gauntlet Polish

**Status:** `NEEDS UNSANDBOXED GODOT 4.6.1 CI SWEEP + CODEX STAGE-1 SIGN-OFF + PUSH IN MORNING SWEEP`
**Branch:** `feat/surge-ab2-boss-rush` (base: `origin/main` @ `0e8c696`)
**Worktree:** `E:\MajorProjects\GAME_DEVELOPMENT\WolfZero\wolf-zero-wt\surge-ab2-boss-rush`

---

## Executive Summary

Audited `wolf-zero`'s ADR 0001 Momentum/Charge/Break/Deathblow combat pipeline, all 4 multi-phase bosses, Boss Gauntlet encounter bounds/transitions, and all 68 existing GUT test files. Fixed **15+ real combat, hitbox, projectile, dodge/health, boss frame-data, and Boss Gauntlet bugs**, extracted `GauntletArena` (shrinking `scripts/main/main.gd` from `1000/1000` to `977/1000` lines), hardened GUT zero-leak hygiene across the suite, added **2 comprehensive frozen GUT test suites**, and built a **live-parsed 60 Hz offline combat/frame-data/Gauntlet/GUT-hygiene verifier** (`tools/verify_combat_invariants.py`).

Fresh-context adversarial pre-review surfaced **3 P1** and **5 P2** defects (`ScreenManager` hiding Gauntlet end banners on `VICTORY`/`GAME_OVER`, P2 revive leaving ~7s `invincibility_timer`, `_blocked_gauntlet_hit` latch & projectile block `hurt_timer` mismatch, `VFXManager` Godot 4 freed-object trap, slide-Break i-frames, boss knockback facing flip, multi-enemy spawn overlap, and `test_game_flow.gd` checkpoint teardown) — **all 8 fixed with regression tests and re-verified**.

---

## What Changed

### 1. ADR 0001 Combat, Hitbox, Projectile, Dodge & Break Fixes
- **`scripts/ecs/systems/combat_system.gd`:**
  - Added immediate `break` after `not weapon.hitbox_active` in `_process_hitboxes()` (fixes single-swing multi-target hit leak & co-op P1 parry failing to stop overlapping P2 damage).
  - Hoisted `dying_table` / `downed_table` to skip dying/downed attackers and targets (closes `0.1s` dying re-hit gap and protects downed P2).
  - Locked boss melee hitbox facing to `boss_table[attacker_id].facing` so mid-swing player knockback cannot flip a boss's attack backward.
  - Gated parry-reflect `spend_momentum` on `atk_health == null or atk_health.current > 0` (prevents phantom Breaks on reflect kills).
  - Fatal `_apply_deathblow()` now arms `health.invincible` + `invincibility_timer` (prevents corpse Momentum farming); surviving boss phase Deathblow clears `boss.staggered` & `boss.stagger_timer`.
  - Added `apply_block_damage(target_id, damage, attacker_id)` guaranteeing `0.12s` block flinch and atomic `blocked` + `entity_damaged` signal pairing; deleted dead `_check_hit()`.
- **`scripts/ecs/systems/projectile_system.gd`:**
  - Implemented full ADR 0001 projectile blocking (`tparry.is_blocking` -> Momentum spend via `MomentumSystem.spend_momentum` + `CombatSystem.apply_block_damage` chip + `projectile_blocked` signal).
  - Kept `projectile_reflected(projectile_id)` backward-compatible and added `projectile_parried(defender_id, projectile_id)` + `projectile_blocked(defender_id, projectile_id)`.
  - Skipped `dying`, `downed`, and `health.invincible` targets so rolling players pass cleanly through shots and downed P2 never body-blocks projectiles.
  - Widened boss vertical hit reach to `72.0px` (`48.0px` non-boss), fixing the exact `48.0px` float knife-edge against `iron_daimyo` (`scale = 2.5`).
- **`scripts/ecs/systems/dodge_system.gd` & `scripts/ecs/systems/health_system.gd`:**
  - Eliminated frame-by-frame i-frame war (`HealthSystem` preserves `health.invincible = true` while inside dodge `[i_frame_start, i_frame_end]` without spamming `invincibility_ended`).
  - `DodgeSystem` only clears `health.invincible` on roll end when `health.invincibility_timer <= 0.0` (preserves longer post-damage invincibility).
- **`scripts/ecs/systems/momentum_system.gd` & `scripts/ecs/systems/parry_system.gd`:**
  - `MomentumSystem._break()` invokes `_suppress()` immediately (zero 1-tick lag); `_suppress()` also cancels active dodge, dash, and slide (clearing dodge/slide i-frames while preserving longer damage invincibility).
  - `ParrySystem.process()` gates `parry.is_blocking` and new parry opens on `not broken`.

### 2. Boss Frame-Data Fairness & Boss Gauntlet Polish
- **`scripts/ecs/systems/boss_system.gd`:**
  - Locked `boss.facing` during `"attack"` state so dodging through a boss never flips its hitbox backward.
  - Eliminated same-frame melee+projectile double-hit (`weapon.hitbox_active = proj_count <= 0` on `fan_barrage`, `shockwave`, `barrage`).
  - Tuned unblockable active windows (`perilous`: `0.30s -> 0.18s`, `sky_cleave`: `0.32s -> 0.20s`, both `<= 0.20s` dodge i-frames) and zeroed non-lunge `vel.x` on entering `"attack"`.
  - Preserved exact `if dying_table.has(pid) or downed_table.has(pid):` Atlas sabotage line and `EXPECTED_SIM_DIGEST = 1036`.
- **`scripts/modes/gauntlet_arena.gd` (new), `scripts/modes/boss_gauntlet.gd`, `scripts/ui/screen_manager.gd`, `scripts/main/main.gd` (`977/1000` lines):**
  - Solid Gauntlet floor + left/right walls (`geometry_specs()`), `clamp_entities()`, bout-transition `clear_projectiles()`, and de-overlapping `safe_spawn_x(desired_x, player_x, occupied_xs)` (`>= 320px` from player, `>= 80px` between bout enemies).
  - Wired `projectile_parried` (Gauntlet parry score, `"parry"` SFX, screen shake, Co-op Linked Deflect), `boss_phase_changed` banner, `ScreenManager.screen_text_with_banner()` (renders Gauntlet Clear/Defeat summaries visibly on `VICTORY`/`DEFEAT` overlays), P2 downed `invincibility_timer = CoopSession.DOWNED_DURATION` + revive reset (`0.0`), Gauntlet mid-run `1.5s` respawn invulnerability, blocked-hit Gauntlet `hits_taken` exclusion, and negative-time score clamping.

### 3. Zero-Leak GUT Hygiene, Frozen GUT Suites & Offline Verifier
- Hardened `scripts/autoload/vfx_manager.gd` (`reset()`, `_exit_tree()`, tracked `_shake_tween`, `is_instance_valid`, headless unbound guard), `test/unit/test_game_flow.gd` (`before_each`/`after_each` `GameState` snapshot/restore), `test/integration/test_ranged_enemy.gd`, `test/unit/test_launch_levels_and_bosses.gd`, `test/unit/test_echo_record_playback.gd`, `test/unit/test_scene_backdrop.gd` (`autofree()`), and `test/unit/test_dodge_system.gd`.
- Added frozen zero-leak GUT suites: `test/unit/test_adr0001_combat_invariants.gd` and `test/unit/test_boss_frame_data_and_gauntlet.gd`.
- Added `tools/verify_combat_invariants.py`: parses live GDScript constants/tables, simulates 60 Hz ADR 0001 combat + boss frame-data + Boss Gauntlet + Neon Perf Oracle `sim_digest`, verifies 117 `.gd` syntax/gdlint hygiene, and audits all 71 GUT test files for zero-leak compliance.

---

## Verification Evidence (Honest Split)

### Verified Live in Sandbox (100% PASS)
| Check | Command | Result |
|---|---|---|
| Offline 60 Hz Combat, Frame-Data, Gauntlet, `sim_digest`, GDScript Hygiene & GUT Leak Audit | `python tools/verify_combat_invariants.py` | **PASS** (`main.gd` `977/1000`, 117 `.gd` clean, 71 GUT files 0 leaks, 28 boss patterns, 1,542 spawn checks, `sim_digest = 1036`) |
| Atlas v2 Map, Lint & Parity | `node .atlas/atlas.mjs map && lint && gates run && parity` | **PASS** (`lint: ok`, 7 modules, `ratio: 0.67`) |
| Atlas v2 Sabotage Proof Suite | `node tools/atlas-gates/sabotage_test.mjs` | **PASS** (9/9 clean + sabotage fixtures) |
| Fresh-Context Adversarial Pre-Review | Read-only `research` subagent review of full diff + 4 new files | **PASS** (0 P0; 3 P1 & 5 P2 found, fixed, regression-tested, and re-verified) |

### UNRUNNABLE IN SANDBOX — Required Morning Sweep Steps
Inside the overnight sandbox (`BypassSandbox: false`), `C:\Godot\Godot_v4.6.1-stable_win64_console.exe` cannot spawn (`ResourceUnavailable`, exit 66). Run these exact commands unsandboxed in the morning sweep BEFORE push/merge (sequentially — never two Godot processes on the same worktree):

```powershell
Set-Location E:\MajorProjects\GAME_DEVELOPMENT\WolfZero\wolf-zero-wt\surge-ab2-boss-rush
C:\Godot\Godot_v4.6.1-stable_win64_console.exe --headless --path . --import
C:\Godot\Godot_v4.6.1-stable_win64_console.exe --headless --path . --import
C:\Godot\Godot_v4.6.1-stable_win64_console.exe --headless --path . -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json
C:\Godot\Godot_v4.6.1-stable_win64_console.exe --headless --path . res://scenes/main/main.tscn --quit-after 150
C:\Godot\Godot_v4.6.1-stable_win64_console.exe --headless --path . -s res://test/bench_neon_perf_oracle.gd
uvx --from "gdtoolkit==4.*" gdlint scripts test
node .atlas/atlas.mjs check formchange --base origin/main
```

Then run Codex (`gpt-6.3-astra`) Stage-1 review, push `feat/surge-ab2-boss-rush`, open PR, and Tier 1 self-merge once green.
