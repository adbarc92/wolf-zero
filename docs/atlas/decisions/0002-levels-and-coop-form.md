# 0002 Levels and Co-op Form

## Status
Accepted (shadow)

## Context
With all 6 levels, 4 bosses, Boss Gauntlet, and Ad-Hoc Local Co-op landed on `main`, accidental drift in level/boss registries, single-player arena activation regression, downed-partner targeting, or Gauntlet heal/charge rules would break ADR 0002 and ADR 0003 launch contracts.

## Decision
Adopt `docs/atlas/forms/levels-and-coop.md` with mechanical shadow gate `levels-and-coop-invariants` (`tools/atlas-gates/check_levels_and_coop.mjs`), backed by failing sabotage fixtures in `tools/atlas-gates/sabotage_test.mjs`.

## Alternatives considered
- Rely solely on GUT integration tests — GUT catches runtime regressions but does not guard static contract drift in Node-only Atlas CI.

## Consequences
- Every PR touching `scripts/levels/**`, `scripts/modes/**`, `scripts/coop/**`, or `scripts/main/**` runs `levels-and-coop-invariants` in shadow mode.
- Sabotage fixtures live in `tools/atlas-gates/sabotage_test.mjs` and verify `INV-LC-01`, `INV-LC-02`, and `INV-LC-03` all fail closed when violated.
