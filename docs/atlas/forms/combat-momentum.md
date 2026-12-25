---
form: combat-momentum
owner: alex
status: active
globs: ["scripts/ecs/**", "scripts/autoload/**", "scripts/ui/**"]
level: E1
last-drill: never
---

## Purpose
Guards the ADR 0001 Momentum/Charge/Break/Deathblow combat pipeline, ECS query performance contracts, and ADR 0003 launch-scope UI boundaries.

## Interface
Autoloads (`ECS`, `GameState`, `GameEvents`) and `ECSSystem` subclasses registered by `scripts/main/main.gd`; `scripts/ui/hud.gd` consumes `GameEvents` signals.

## Invariants
I1: `MomentumSystem` registers immediately after `InputSystem` in `scripts/main/main.gd` so Broken suppression clears inputs and hitboxes before `ParrySystem`, `DodgeSystem`, and `CombatSystem` execute (ADR 0001).
I2: The removed mission API (`start_mission`, `complete_mission`, `mission_started`) stays absent from `scripts/autoload/`, and Skill Points are never surfaced in `scripts/ui/` or `scenes/ui/` (§9.4, §9.10).
I3: `scripts/ecs/ecs.gd` maintains O(1) entity membership (`_entity_set`) and immutable-snapshot query caches (`_single_query_cache`, `_pair_query_cache`, `_multi_query_cache`) rather than O(N) linear `_entities` scans.

## Hidden decisions
- <!-- UNVERIFIED --> Enemy Momentum spawns full with zero idle decay so waiting enemies out cannot Break them; player Momentum starts empty and decays when idle (ADR 0001).
- <!-- UNVERIFIED --> `MomentumSystem` runs before `AISystem`/`BossSystem` so staggered bosses drop active hitboxes on the same physics tick they Break.

## Hazards
- <!-- UNVERIFIED --> Mutating arrays returned by `ECS.get_entities_with*()` in place corrupts the shared query cache; cached snapshots are read-only and replaced on invalidation.
- <!-- UNVERIFIED --> GDScript `Dictionary == {}` compares by value, not identity; never compare component tables against an empty constant dictionary to detect unseen types.

## Gates
| ID | Guards | Mode |
|----|--------|------|
| combat-momentum-invariants | I1, I2, I3 | shadow |

## Unenforced
None.

## Decisions
- `docs/atlas/decisions/0001-combat-momentum-form.md`
