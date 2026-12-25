---
form: levels-and-coop
owner: alex
status: active
globs: ["scripts/levels/**", "scripts/modes/**", "scripts/coop/**", "scripts/main/**"]
level: E1
last-drill: never
---

## Purpose
Guards the ADR 0003 campaign roster (6 levels, 4 bosses), Boss Gauntlet attrition rules, and ADR 0002 Ad-Hoc Local Co-op arena/targeting contracts.

## Interface
`Levels` and `BossRegistry` factories supply level/boss specs to `scripts/main/main.gd`; `BossGauntlet` drives sequential boss bouts; `CoopSession` and `CoopViewport` coordinate drop-in/drop-out 2P state.

## Invariants
I1: `Levels` registers all 6 launch levels (`level_one` through `level_six`) and `BossRegistry` registers all 4 launch bosses (`crimson_ronin`, `oni_warlord`, `geisha_network`, `iron_daimyo`) (ADR 0003).
I2: `Level` implements `arena_to_activate_for_players` (FR-COP-010) and `scripts/main/main.gd` routes campaign arena activation through it; `AISystem` and `BossSystem` exclude both `"dying"` and `"downed"` players from targeting.
I3: `BossGauntlet.heals_between_bouts()` returns `false` (FR-GNT-004) and `BossGauntlet.carries_charges()` returns `true` (FR-GNT-005).

## Hidden decisions
- <!-- UNVERIFIED --> Boss Gauntlet runs solo-ranked and disables F3 partner drop-in so co-op partner absorption cannot skew solo leaderboard defence ratios.
- <!-- UNVERIFIED --> Dropping out a downed partner resolves life deduction before removing P2 so toggling F3 cannot bypass the 3-second channel revive or bleed-out penalty.

## Hazards
- <!-- UNVERIFIED --> Godot 4.6.1 `gdlint` enforces `max-file-lines: 1000` on `scripts/main/main.gd`; extract self-contained subsystems (`CoopViewport`, `BossGauntlet`) instead of growing `main.gd`.
- <!-- UNVERIFIED --> Re-ordering `BossSystem` or `AISystem` player filtering without checking `"downed"` causes bosses to camp a zero-HP downed partner during the 10-second revive window.

## Gates
| ID | Guards | Mode |
|----|--------|------|
| levels-and-coop-invariants | I1, I2, I3 | shadow |

## Unenforced
None.

## Decisions
- `docs/atlas/decisions/0002-levels-and-coop-form.md`
