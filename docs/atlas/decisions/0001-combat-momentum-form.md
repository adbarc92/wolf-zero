# 0001 Combat Momentum Form

## Status
Accepted (shadow)

## Context
Wolf Zero's launch feel depends on ADR 0001 (Momentum/Charge/Break/Deathblow), ADR 0003 launch-scope cuts (no Skill Points UI, no dead mission API), and O(1) ECS query performance verified at 16x over the uncached baseline. Regressions in system registration order, UI leakage, or ECS query scanning can pass unit tests silently while breaking gameplay feel or frame time.

## Decision
Adopt `docs/atlas/forms/combat-momentum.md` with mechanical shadow gate `combat-momentum-invariants` (`tools/atlas-gates/check_combat_and_scope.mjs`), validated by failing sabotage fixtures in `tools/atlas-gates/sabotage_test.mjs`.

## Alternatives considered
- Prose-only notes in `docs/STATUS.md` — rejected because agents miss non-enforced constraints during refactors.
- Godot-only GUT checks — kept for behavioral tests, paired with a zero-Godot Node static gate so pre-commit and Atlas CI run in milliseconds.

## Consequences
- Every PR touching `scripts/ecs/**`, `scripts/autoload/**`, or `scripts/ui/**` runs `combat-momentum-invariants` in shadow mode.
- Sabotage fixtures live in `tools/atlas-gates/sabotage_test.mjs` and verify `INV-CM-01`, `INV-CM-02`, and `INV-CM-03` all fail closed when violated.
