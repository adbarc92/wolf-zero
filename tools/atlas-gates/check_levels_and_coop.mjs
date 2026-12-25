#!/usr/bin/env node
import fs from 'node:fs';
import path from 'node:path';

function parseRoot() {
  const idx = process.argv.indexOf('--root');
  if (idx !== -1 && process.argv[idx + 1]) {
    return path.resolve(process.argv[idx + 1]);
  }
  return process.cwd();
}

function readText(root, rel) {
  return fs.readFileSync(path.join(root, rel), 'utf8');
}

const root = parseRoot();
const errors = [];

// INV-LC-01: 6 campaign levels in Levels and 4 launch bosses in BossRegistry
const levelsSrc = readText(root, 'scripts/levels/levels.gd');
for (const lvl of ['level_one', 'level_two', 'level_three', 'level_four', 'level_five', 'level_six']) {
  if (!levelsSrc.includes(`"${lvl}"`)) {
    errors.push(`INV-LC-01: scripts/levels/levels.gd missing campaign level "${lvl}"`);
  }
}
const bossRegSrc = readText(root, 'scripts/ecs/boss_registry.gd');
for (const boss of ['crimson_ronin', 'oni_warlord', 'geisha_network', 'iron_daimyo']) {
  if (!bossRegSrc.includes(`"${boss}"`)) {
    errors.push(`INV-LC-01: scripts/ecs/boss_registry.gd missing launch boss "${boss}"`);
  }
}

// INV-LC-02: Multi-player arena trigger (FR-COP-010) + downed/dying targeting exclusion
const levelBaseSrc = readText(root, 'scripts/levels/level.gd');
const mainSrc = readText(root, 'scripts/main/main.gd');
const aiSrc = readText(root, 'scripts/ecs/systems/ai_system.gd');
const bossSysSrc = readText(root, 'scripts/ecs/systems/boss_system.gd');
if (!levelBaseSrc.includes('func arena_to_activate_for_players(')) {
  errors.push('INV-LC-02: scripts/levels/level.gd missing arena_to_activate_for_players()');
}
if (!mainSrc.includes('arena_to_activate_for_players(')) {
  errors.push('INV-LC-02: scripts/main/main.gd must call arena_to_activate_for_players()');
}
const exclusionPattern = /if\s+(?:dying_table\.has\([^)]+\)\s+or\s+downed_table\.has\([^)]+\)|has_component\([^,]+,\s*"dying"\)\s+or\s+has_component\([^,]+,\s*"downed"\))\s*:/;
if (!exclusionPattern.test(aiSrc)) {
  errors.push('INV-LC-02: scripts/ecs/systems/ai_system.gd must actively exclude both dying and downed players');
}
if (!exclusionPattern.test(bossSysSrc)) {
  errors.push('INV-LC-02: scripts/ecs/systems/boss_system.gd must actively exclude both dying and downed players');
}

// INV-LC-03: BossGauntlet enforces no heals between bouts (FR-GNT-004) and carries Charges (FR-GNT-005)
const gauntletSrc = readText(root, 'scripts/modes/boss_gauntlet.gd');
if (!/func heals_between_bouts\(\)\s*->\s*bool:\s*\r?\n\s*return false\b/.test(gauntletSrc)) {
  errors.push('INV-LC-03: BossGauntlet.heals_between_bouts() must return false');
}
if (!/func carries_charges\(\)\s*->\s*bool:\s*\r?\n\s*return true\b/.test(gauntletSrc)) {
  errors.push('INV-LC-03: BossGauntlet.carries_charges() must return true');
}

if (errors.length > 0) {
  for (const err of errors) console.error(err);
  process.exit(1);
}
console.log('levels-and-coop-invariants: PASS (INV-LC-01, INV-LC-02, INV-LC-03)');
