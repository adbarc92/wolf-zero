#!/usr/bin/env node
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const repoRoot = process.cwd();
const filesToStage = [
  'scripts/main/main.gd',
  'scripts/autoload/game_state.gd',
  'scripts/autoload/game_events.gd',
  'scripts/ecs/ecs.gd',
  'scripts/ecs/boss_registry.gd',
  'scripts/ecs/systems/ai_system.gd',
  'scripts/ecs/systems/boss_system.gd',
  'scripts/levels/level.gd',
  'scripts/levels/levels.gd',
  'scripts/modes/boss_gauntlet.gd',
  'scripts/ui/hud.gd',
];

function stageCleanCopy() {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'wz-atlas-sabotage-'));
  for (const rel of filesToStage) {
    const dest = path.join(tmp, rel);
    fs.mkdirSync(path.dirname(dest), { recursive: true });
    fs.copyFileSync(path.join(repoRoot, rel), dest);
  }
  return tmp;
}

function runGate(gateScript, rootDir) {
  try {
    const out = execFileSync(process.execPath, [path.join(repoRoot, gateScript), '--root', rootDir], {
      encoding: 'utf8',
      stdio: ['ignore', 'pipe', 'pipe'],
    });
    return { code: 0, output: out };
  } catch (err) {
    return {
      code: err.status ?? 1,
      output: `${err.stdout ?? ''}${err.stderr ?? ''}`,
    };
  }
}

const cases = [
  {
    name: 'clean control: combat-momentum-invariants',
    gate: 'tools/atlas-gates/check_combat_and_scope.mjs',
    mutate: () => {},
    expectCode: 0,
    expectTag: 'PASS',
  },
  {
    name: 'clean control: levels-and-coop-invariants',
    gate: 'tools/atlas-gates/check_levels_and_coop.mjs',
    mutate: () => {},
    expectCode: 0,
    expectTag: 'PASS',
  },
  {
    name: 'sabotage INV-CM-01: swap MomentumSystem after AISystem',
    gate: 'tools/atlas-gates/check_combat_and_scope.mjs',
    mutate: (dir) => {
      const p = path.join(dir, 'scripts/main/main.gd');
      const s = fs.readFileSync(p, 'utf8');
      fs.writeFileSync(
        p,
        s.replace('ECS.register_system(MomentumSystem.new())', 'ECS.register_system(AISystem.new())')
      );
    },
    expectCode: 1,
    expectTag: 'INV-CM-01',
  },
  {
    name: 'sabotage INV-CM-02: re-introduce Skill Points UI label',
    gate: 'tools/atlas-gates/check_combat_and_scope.mjs',
    mutate: (dir) => {
      const p = path.join(dir, 'scripts/ui/hud.gd');
      fs.appendFileSync(p, '\nvar _leak := "Skill Points: 3"\n');
    },
    expectCode: 1,
    expectTag: 'INV-CM-02',
  },
  {
    name: 'sabotage INV-CM-03a: re-introduce O(N) `in _entities` scan',
    gate: 'tools/atlas-gates/check_combat_and_scope.mjs',
    mutate: (dir) => {
      const p = path.join(dir, 'scripts/ecs/ecs.gd');
      fs.appendFileSync(p, '\nfunc _bad(id: int) -> bool:\n\treturn id in _entities\n');
    },
    expectCode: 1,
    expectTag: 'INV-CM-03',
  },
  {
    name: 'sabotage INV-CM-03b: bypass multi-query cache hit while keeping declarations',
    gate: 'tools/atlas-gates/check_combat_and_scope.mjs',
    mutate: (dir) => {
      const p = path.join(dir, 'scripts/ecs/ecs.gd');
      fs.writeFileSync(
        p,
        fs.readFileSync(p, 'utf8').replace(
          /var cached: Variant = _multi_query_cache\.get\(component_types\)\r?\n\tif cached != null:\r?\n\t\treturn cached/,
          'var _ignored_cache: Variant = _multi_query_cache.get(component_types)'
        )
      );
    },
    expectCode: 1,
    expectTag: 'INV-CM-03',
  },
  {
    name: 'sabotage INV-LC-01: drop level_six from Levels registry',
    gate: 'tools/atlas-gates/check_levels_and_coop.mjs',
    mutate: (dir) => {
      const p = path.join(dir, 'scripts/levels/levels.gd');
      fs.writeFileSync(p, fs.readFileSync(p, 'utf8').replaceAll('"level_six"', '"level_cut"'));
    },
    expectCode: 1,
    expectTag: 'INV-LC-01',
  },
  {
    name: 'sabotage INV-LC-02: drop downed_table.has(pid) branch while preserving table lookup',
    gate: 'tools/atlas-gates/check_levels_and_coop.mjs',
    mutate: (dir) => {
      const p = path.join(dir, 'scripts/ecs/systems/boss_system.gd');
      fs.writeFileSync(
        p,
        fs.readFileSync(p, 'utf8').replace('if dying_table.has(pid) or downed_table.has(pid):', 'if dying_table.has(pid):')
      );
    },
    expectCode: 1,
    expectTag: 'INV-LC-02',
  },
  {
    name: 'sabotage INV-LC-03: allow healing between Boss Gauntlet bouts',
    gate: 'tools/atlas-gates/check_levels_and_coop.mjs',
    mutate: (dir) => {
      const p = path.join(dir, 'scripts/modes/boss_gauntlet.gd');
      fs.writeFileSync(
        p,
        fs.readFileSync(p, 'utf8').replace(/func heals_between_bouts\(\) -> bool:\r?\n\treturn false/, 'func heals_between_bouts() -> bool:\n\treturn true')
      );
    },
    expectCode: 1,
    expectTag: 'INV-LC-03',
  },
];

let failed = 0;
for (const c of cases) {
  const dir = stageCleanCopy();
  try {
    c.mutate(dir);
    const res = runGate(c.gate, dir);
    const ok = res.code === c.expectCode && res.output.includes(c.expectTag);
    if (!ok) {
      failed += 1;
      console.error(`FAIL [${c.name}]: expected code=${c.expectCode} tag=${c.expectTag}, got code=${res.code} out=${res.output.trim()}`);
    } else {
      console.log(`PASS [${c.name}]`);
    }
  } finally {
    fs.rmSync(dir, { recursive: true, force: true });
  }
}

if (failed > 0) process.exit(1);
console.log(`All ${cases.length} Atlas sabotage + control fixtures verified.`);
