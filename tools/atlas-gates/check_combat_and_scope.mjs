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

function walkFiles(dir, exts) {
  const out = [];
  if (!fs.existsSync(dir)) return out;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      out.push(...walkFiles(full, exts));
    } else if (exts.some((ext) => entry.name.endsWith(ext))) {
      out.push(full);
    }
  }
  return out;
}

const root = parseRoot();
const errors = [];

// INV-CM-01: MomentumSystem registered strictly second (immediately after InputSystem) in main.gd
const mainSrc = readText(root, 'scripts/main/main.gd');
const regMatches = [...mainSrc.matchAll(/ECS\.register_system\(\s*([A-Za-z0-9_]+)\.new\(\)\s*\)/g)].map((m) => m[1]);
if (regMatches.length < 2 || regMatches[0] !== 'InputSystem' || regMatches[1] !== 'MomentumSystem') {
  errors.push(
    `INV-CM-01: Expected InputSystem then MomentumSystem first in main.gd _initialize_ecs(), got [${regMatches.slice(0, 3).join(', ')}]`
  );
}

// INV-CM-02: No dead mission API in autoloads and no Skill Points UI leakage in scripts/ui or scenes/ui
const gameStateSrc = readText(root, 'scripts/autoload/game_state.gd');
const gameEventsSrc = readText(root, 'scripts/autoload/game_events.gd');
for (const banned of ['func start_mission', 'func complete_mission', 'signal mission_started', 'signal mission_completed']) {
  if (gameStateSrc.includes(banned) || gameEventsSrc.includes(banned)) {
    errors.push(`INV-CM-02: Dead mission API symbol "${banned}" found in scripts/autoload/`);
  }
}
for (const dir of ['scripts/ui', 'scenes/ui']) {
  for (const file of walkFiles(path.join(root, dir), ['.gd', '.tscn'])) {
    const content = fs.readFileSync(file, 'utf8');
    if (/skill[_\s-]*point|Level Up!/i.test(content)) {
      errors.push(`INV-CM-02: Skill Points / Level Up UI leakage found in ${path.relative(root, file)}`);
    }
  }
}

// INV-CM-03: ECS uses O(1) _entity_set + read-only query cache hits and has no O(N) `in _entities` scans
const ecsSrc = readText(root, 'scripts/ecs/ecs.gd');
for (const required of ['_entity_set', '_single_query_cache', '_pair_query_cache', '_multi_query_cache']) {
  if (!ecsSrc.includes(required)) {
    errors.push(`INV-CM-03: scripts/ecs/ecs.gd missing O(1) index/cache symbol "${required}"`);
  }
}
if (!/_single_query_cache\.get\([^\n]+\)\r?\n\s*if cached != null:\r?\n\s*return cached/.test(ecsSrc)) {
  errors.push('INV-CM-03: scripts/ecs/ecs.gd single-component query cache hit return bypassed');
}
if (!/_multi_query_cache\.get\([^\n]+\)\r?\n\s*if cached != null:\r?\n\s*return cached/.test(ecsSrc)) {
  errors.push('INV-CM-03: scripts/ecs/ecs.gd multi-component query cache hit return bypassed');
}
if (!ecsSrc.includes('result.make_read_only()')) {
  errors.push('INV-CM-03: scripts/ecs/ecs.gd must freeze cached query snapshots via make_read_only()');
}
if (/\bin\s+_entities\b/.test(ecsSrc)) {
  errors.push('INV-CM-03: scripts/ecs/ecs.gd contains O(N) linear `in _entities` scan');
}

if (errors.length > 0) {
  for (const err of errors) console.error(err);
  process.exit(1);
}
console.log('combat-momentum-invariants: PASS (INV-CM-01, INV-CM-02, INV-CM-03)');
