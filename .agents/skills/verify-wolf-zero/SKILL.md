---
name: verify-wolf-zero
description: Run Wolf Zero's complete local verification pipeline (Godot 4.6.1 import, GUT test suite, headless boot smoke, Neon perf-audit oracle, gdlint, and Atlas v2 gates/parity/sabotage).
---

# Verify Wolf Zero

Run these steps sequentially from the `wolf-zero` repo root (never run two headless Godot 4.6.1 processes against the same worktree concurrently).

## 1. Godot Import (two-pass clean check)
```pwsh
C:\Godot\Godot_v4.6.1-stable_win64_console.exe --headless --path . --import
C:\Godot\Godot_v4.6.1-stable_win64_console.exe --headless --path . --import
```
Pass condition: second pass exits 0 with zero `ERROR`, `SCRIPT ERROR`, or `USER ERROR` lines.

## 2. GUT Test Suite
```pwsh
C:\Godot\Godot_v4.6.1-stable_win64_console.exe --headless --path . -s res://addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json
```
Pass condition: exit 0, `---- All tests passed! ----`, 0 failures, 0 orphan nodes.

## 3. Headless Boot Smoke
```pwsh
C:\Godot\Godot_v4.6.1-stable_win64_console.exe --headless --path . res://scenes/main/main.tscn --quit-after 150
```
Pass condition: exit 0, `ECS initialized with 14 systems`, zero script/runtime errors.

## 4. Neon Performance Oracle (Ratcheted)
```pwsh
C:\Godot\Godot_v4.6.1-stable_win64_console.exe --headless --path . -s res://test/bench_neon_perf_oracle.gd
```
Pass condition: exit 0, bit-identical digests (`ecs=636400`, `sim=1036`, `echo=18163799`), and all timings below ratcheted ceilings (`ecs <= 120ms`, `sim <= 300ms`, `echo <= 120ms`).

## 5. GDScript Lint
```pwsh
uvx --from "gdtoolkit==4.*" gdlint scripts test
```
Pass condition: `Success: no problems found` (or clean on all touched files + `test/`).

## 6. Atlas v2 Map, Lint, Shadow Gates, Sabotage Suite & Parity
```pwsh
node .atlas/atlas.mjs map
node .atlas/atlas.mjs lint
node .atlas/atlas.mjs gates run --where ci --json > .atlas/outcomes.json
node .atlas/atlas.mjs parity --outcomes .atlas/outcomes.json
node tools/atlas-gates/sabotage_test.mjs
```
Pass condition: every command exits 0, `parity` reports `ratio: 1.00`, and all 8 sabotage/control fixtures pass.
