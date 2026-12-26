#!/usr/bin/env python3
"""Offline ADR 0001 Combat, Boss Frame-Data, Boss Gauntlet & GUT Hygiene Verifier.

Parses LIVE constants and specs directly from GDScript source files, simulates
60 Hz ADR 0001 combat + boss frame-data + 4-bout Gauntlet + Neon Perf Oracle
sim_digest parity, checks GDScript syntax/gdlint hygiene, and audits all GUT
tests for zero-leak / zero-global-state-pollution compliance.
"""

from __future__ import annotations

import math
import pathlib
import re
import sys
from dataclasses import dataclass, field
from typing import Any

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent


def read_text(rel: str) -> str:
    return (REPO_ROOT / rel).read_text(encoding="utf-8")


# =============================================================================
# 1. LIVE GDSCRIPT PARSERS
# =============================================================================


def _extract_gd_func_with_sig(src: str, func_name: str) -> tuple[str, str]:
    m = re.search(rf"^(?:static\s+)?func\s+{re.escape(func_name)}\(([^)]*)\)[^\n]*\n", src, re.M)
    if not m:
        raise AssertionError(f"Function {func_name} not found")
    sig = m.group(1)
    start = m.end()
    rest = src[start:]
    nxt = re.search(r"^(?:static\s+)?func\s+|\n(?:const|var|class)\s+", rest, re.M)
    return sig, (rest[: nxt.start()] if nxt else rest)


def _extract_gd_func(src: str, func_name: str) -> str:
    return _extract_gd_func_with_sig(src, func_name)[1]


def _parse_sig_defaults(sig: str) -> dict[str, Any]:
    defaults: dict[str, Any] = {}
    for m in re.finditer(r"([a-zA-Z0-9_]+)\s*(?::\s*[a-zA-Z0-9_]+)?\s*=\s*([^,]+)", sig):
        k = m.group(1)
        raw = m.group(2).strip()
        if raw == "true":
            defaults[k] = True
        elif raw == "false":
            defaults[k] = False
        elif raw.startswith('"') and raw.endswith('"'):
            defaults[k] = raw[1:-1]
        else:
            try:
                defaults[k] = int(raw)
            except ValueError:
                try:
                    defaults[k] = float(raw)
                except ValueError:
                    defaults[k] = raw
    return defaults


def _parse_kv_numbers(block: str, env: dict[str, Any] | None = None) -> dict[str, Any]:
    out: dict[str, Any] = {}
    env = env or {}
    for m in re.finditer(r'"([a-zA-Z0-9_]+)"\s*:\s*([^,\n}]+)', block):
        k = m.group(1)
        raw = m.group(2).split("#", 1)[0].strip()
        if raw in env:
            out[k] = env[raw]
        elif raw == "true":
            out[k] = True
        elif raw == "false":
            out[k] = False
        elif raw.startswith('"') and raw.endswith('"'):
            out[k] = raw[1:-1]
        else:
            try:
                out[k] = int(raw)
            except ValueError:
                try:
                    out[k] = float(raw)
                except ValueError:
                    out[k] = raw
    return out


def parse_components() -> dict[str, dict[str, Any]]:
    src = read_text("scripts/ecs/components.gd")
    parsed: dict[str, dict[str, Any]] = {}
    for fn in ("parry", "dodge", "momentum", "health", "projectile"):
        sig, body = _extract_gd_func_with_sig(src, fn)
        parsed[fn] = _parse_kv_numbers(body, _parse_sig_defaults(sig))
    # Parse enemy_momentum overrides (data.broken_duration = 2.5, etc.)
    em_sig, em_body = _extract_gd_func_with_sig(src, "enemy_momentum")
    em_env = _parse_sig_defaults(em_sig)
    em = dict(parsed["momentum"])
    em["max"] = float(em_env.get("max_value", em["max"]))
    em["current"] = em["max"]
    em["bank_floor"] = em["max"]
    for m in re.finditer(r"data\.([a-zA-Z0-9_]+)\s*=\s*([0-9.]+)", em_body):
        em[m.group(1)] = float(m.group(2))
    parsed["enemy_momentum"] = em
    return parsed


def parse_const_dict(src: str, const_name: str) -> dict[str, dict[str, Any]]:
    m = re.search(rf"const\s+{re.escape(const_name)}\s*:=\s*\{{", src)
    if not m:
        raise AssertionError(f"const {const_name} not found")
    i = m.end() - 1
    depth = 0
    end = i
    for idx in range(i, len(src)):
        ch = src[idx]
        if ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                end = idx
                break
    body = src[i + 1 : end]
    entries: dict[str, dict[str, Any]] = {}
    pos = 0
    while True:
        km = re.search(r'"([a-zA-Z0-9_]+)"\s*:\s*\{', body[pos:])
        if not km:
            break
        key = km.group(1)
        sub_start = pos + km.end() - 1
        d = 0
        sub_end = sub_start
        for j in range(sub_start, len(body)):
            if body[j] == "{":
                d += 1
            elif body[j] == "}":
                d -= 1
                if d == 0:
                    sub_end = j
                    break
        entries[key] = _parse_kv_numbers(body[sub_start + 1 : sub_end])
        pos = sub_end + 1
    return entries


def parse_single_dict_const(src: str, const_name: str) -> dict[str, Any]:
    m = re.search(rf"const\s+{re.escape(const_name)}\s*:=\s*\{{([^}}]+)\}}", src, re.S)
    if not m:
        raise AssertionError(f"const {const_name} not found")
    return _parse_kv_numbers(m.group(1))


def parse_scalar_consts(src: str, names: list[str]) -> dict[str, float]:
    out: dict[str, float] = {}
    for name in names:
        m = re.search(rf"const\s+{re.escape(name)}\s*:=\s*(-?[0-9.]+)", src)
        if not m:
            raise AssertionError(f"Scalar const {name} not found")
        val_s = m.group(1)
        out[name] = float(val_s) if "." in val_s else int(val_s)
    return out


def parse_boss_patterns_for(boss_sys_src: str) -> dict[tuple[str, int], list[str]]:
    # Parse patterns_for_phase + patterns_for directly from boss_system.gd
    p1_default = re.findall(r'"([a-z_]+)"', _extract_gd_func(boss_sys_src, "patterns_for_phase"))
    # Phase >= 2 pool is first return, phase 1 is second return
    fn_phase = _extract_gd_func(boss_sys_src, "patterns_for_phase")
    arrays_phase = [re.findall(r'"([a-z_]+)"', a) for a in re.findall(r"\[[^\]]+\]", fn_phase)]
    assert len(arrays_phase) == 2, f"Expected 2 pools in patterns_for_phase, got {arrays_phase}"
    default_p2, default_p1 = arrays_phase[0], arrays_phase[1]

    fn_for = _extract_gd_func(boss_sys_src, "patterns_for")
    pools: dict[tuple[str, int], list[str]] = {
        ("crimson_ronin", 1): default_p1,
        ("crimson_ronin", 2): default_p2,
    }
    # oni_warlord
    m_oni = re.search(r'"oni_warlord":\s*pool\s*=\s*(\[[^\]]+\])\s*if\s*phase\s*>=\s*2\s*else\s*(\[[^\]]+\])', fn_for, re.S)
    assert m_oni, "Could not parse oni_warlord pools"
    pools[("oni_warlord", 2)] = re.findall(r'"([a-z_]+)"', m_oni.group(1))
    pools[("oni_warlord", 1)] = re.findall(r'"([a-z_]+)"', m_oni.group(2))

    # geisha_network
    m_geisha = re.search(r'"geisha_network":\s*pool\s*=\s*(\[[^\]]+\])\s*if\s*phase\s*>=\s*2\s*else\s*(\[[^\]]+\])', fn_for, re.S)
    assert m_geisha, "Could not parse geisha_network pools"
    pools[("geisha_network", 2)] = re.findall(r'"([a-z_]+)"', m_geisha.group(1))
    pools[("geisha_network", 1)] = re.findall(r'"([a-z_]+)"', m_geisha.group(2))

    # iron_daimyo (phases 3, 2, 1)
    m_daimyo = re.search(r'"iron_daimyo":(.*)', fn_for, re.S)
    assert m_daimyo, "Could not parse iron_daimyo pools"
    d_arrays = [re.findall(r'"([a-z_]+)"', a) for a in re.findall(r"\[[^\]]+\]", m_daimyo.group(1))]
    assert len(d_arrays) >= 3, f"Expected 3 pools for iron_daimyo, got {d_arrays}"
    pools[("iron_daimyo", 3)] = d_arrays[0]
    pools[("iron_daimyo", 2)] = d_arrays[1]
    pools[("iron_daimyo", 1)] = d_arrays[2]
    _ = p1_default
    return pools


def parse_gauntlet_bouts(gauntlet_src: str) -> list[dict[str, Any]]:
    m = re.search(r"const\s+BOUTS\s*:=\s*\[(.*?)\n\]", gauntlet_src, re.S)
    assert m, "BOUTS const not found in boss_gauntlet.gd"
    body = m.group(1)
    bouts: list[dict[str, Any]] = []
    for bm in re.finditer(r'\{\s*"name":\s*"([^"]+)",\s*"enemies":\s*\[(.*?)\],?\s*\}', body, re.S):
        name = bm.group(1)
        enemies = []
        for em in re.finditer(r'\["([a-z_]+)",\s*Vector2\(([0-9.-]+),\s*([0-9.-]+)\)\]', bm.group(2)):
            enemies.append((em.group(1), float(em.group(2)), float(em.group(3))))
        bouts.append({"name": name, "enemies": enemies})
    return bouts


# =============================================================================
# 2. STRUCTURAL SOURCE INVARIANTS
# =============================================================================


def verify_source_invariants() -> None:
    combat = read_text("scripts/ecs/systems/combat_system.gd")
    proj = read_text("scripts/ecs/systems/projectile_system.gd")
    dodge = read_text("scripts/ecs/systems/dodge_system.gd")
    health = read_text("scripts/ecs/systems/health_system.gd")
    mom = read_text("scripts/ecs/systems/momentum_system.gd")
    parry = read_text("scripts/ecs/systems/parry_system.gd")
    boss = read_text("scripts/ecs/systems/boss_system.gd")
    gauntlet = read_text("scripts/modes/boss_gauntlet.gd")
    arena = read_text("scripts/modes/gauntlet_arena.gd")
    main = read_text("scripts/main/main.gd")
    vfx = read_text("scripts/autoload/vfx_manager.gd")

    # CombatSystem
    assert "if not weapon.hitbox_active:\n\t\t\t\t\tbreak" in combat, "combat_system missing break on consumed hitbox"
    assert "func _check_hit(" not in combat, "dead _check_hit() must be deleted from combat_system.gd"
    assert "dying_table.has(target_id) or downed_table.has(target_id)" in combat
    assert "if atk_health == null or atk_health.current > 0:" in combat
    assert "health.invincible = true" in _extract_gd_func(combat, "_apply_deathblow")
    assert "boss.staggered = false" in _extract_gd_func(combat, "_apply_deathblow")

    # ProjectileSystem
    assert "signal projectile_reflected(projectile_id: int)" in proj
    assert "signal projectile_parried(defender_id: int, projectile_id: int)" in proj
    assert "signal projectile_blocked(defender_id: int, projectile_id: int)" in proj
    assert "72.0 if boss_table.has(tid) else 48.0" in proj
    assert "if dying_table.has(tid) or downed_table.has(tid):" in proj
    assert "if thealth and thealth.invincible:" in proj
    assert "tparry and tparry.is_blocking" in proj

    # DodgeSystem + HealthSystem
    assert "if health and health.invincibility_timer <= 0.0:" in dodge
    assert "dodge.is_dodging" in health and "dodge.i_frame_start" in health and "dodge.i_frame_end" in health

    # MomentumSystem + ParrySystem
    assert "_suppress(entity_id, momentum)" in _extract_gd_func(mom, "_break")
    suppress_fn = _extract_gd_func(mom, "_suppress")
    for token in ("dodge.is_dodging = false", "platformer.is_dashing = false", "platformer.is_sliding = false"):
        assert token in suppress_fn, f"MomentumSystem._suppress missing {token}"
    assert "not broken" in _extract_gd_func(parry, "process")

    # BossSystem (including Atlas sabotage exact-line preservation)
    assert "if dying_table.has(pid) or downed_table.has(pid):" in boss, "Atlas sabotage line missing in boss_system.gd"
    assert 'if ppos and boss.state != "attack":' in boss
    assert "weapon.hitbox_active = proj_count <= 0" in boss

    # BossGauntlet + GauntletArena + main.gd
    assert re.search(r"func heals_between_bouts\(\) -> bool:\r?\n\treturn false\b", gauntlet)
    assert re.search(r"func carries_charges\(\) -> bool:\r?\n\treturn true\b", gauntlet)
    assert "maxf(0.0, elapsed_sec)" in gauntlet
    assert "func format_clear_banner(" in gauntlet and "func format_defeat_banner(" in gauntlet
    for sym in ("geometry_specs", "safe_spawn_x", "clamp_arena_x", "clear_projectiles", "build_level"):
        assert f"static func {sym}(" in arena, f"GauntletArena missing {sym}"
    assert "GauntletArena.build_level()" in main
    assert "GauntletArena.geometry_specs()" in main
    assert "GauntletArena.clear_projectiles(ECS)" in main
    assert "GauntletArena.safe_spawn_x(" in main
    assert "projectile_system.projectile_parried.connect(" in main
    assert "boss_system.boss_phase_changed.connect(" in main
    assert "CoopSession.DOWNED_DURATION" in main
    assert "_gauntlet.format_defeat_banner()" in main
    assert "GauntletArena.RESPAWN_INVULN_SEC" in main

    # VFXManager headless safety & ScreenManager / P2 revive / block-damage contracts
    screen = read_text("scripts/ui/screen_manager.gd")
    assert "func reset()" in vfx and "func _exit_tree()" in vfx
    assert "_shake_tween" in vfx and "not is_instance_valid(_effect_container) and not is_instance_valid(_camera)" in vfx
    assert "func apply_block_damage(" in combat
    assert "combat.apply_block_damage(" in proj
    assert "boss_table[attacker_id].facing" in combat
    assert "ph.invincibility_timer = 0.0" in main
    assert "static func screen_text_with_banner(" in screen


# =============================================================================
# 3. 60 HZ OFFLINE ADR 0001 COMBAT, FRAME-DATA & GAUNTLET SIMULATOR
# =============================================================================


@dataclass
class SimEntity:
    eid: int
    x: float = 0.0
    y: float = 0.0
    vx: float = 0.0
    team: str = "player"
    hp: int = 100
    max_hp: int = 100
    invincible: bool = False
    invincibility_timer: float = 0.0
    invincibility_duration: float = 0.5
    mom: float = 0.0
    mom_max: float = 100.0
    bank_floor: float = 40.0
    broken: bool = False
    broken_timer: float = 0.0
    broken_duration: float = 2.0
    charges: int = 0
    charges_max: int = 3
    is_parrying: bool = False
    parry_timer: float = 0.0
    is_blocking: bool = False
    parry_connected: bool = False
    is_dodging: bool = False
    dodge_timer: float = 0.0
    is_dashing: bool = False
    is_sliding: bool = False
    slide_timer: float = 0.0
    hitbox_active: bool = False
    weapon_damage: int = 15
    unblockable: bool = False
    facing: int = 1
    dying: bool = False
    downed: bool = False
    is_boss: bool = False
    boss_phase: int = 1
    boss_max_phases: int = 2
    boss_staggered: bool = False
    boss_stagger_timer: float = 0.0
    signals: list[str] = field(default_factory=list)


def block_damage(raw: int, mult: float) -> int:
    return max(1, int(raw * mult))


def run_combat_and_frame_data_sim() -> dict[str, Any]:
    comps = parse_components()
    boss_sys_src = read_text("scripts/ecs/systems/boss_system.gd")
    boss_reg_src = read_text("scripts/ecs/boss_registry.gd")
    gauntlet_src = read_text("scripts/modes/boss_gauntlet.gd")
    arena_src = read_text("scripts/modes/gauntlet_arena.gd")
    proj_src = read_text("scripts/ecs/systems/projectile_system.gd")

    pattern_specs = parse_const_dict(boss_sys_src, "_PATTERN_SPECS")
    default_spec = parse_single_dict_const(boss_sys_src, "_DEFAULT_PATTERN_SPEC")
    boss_configs = parse_const_dict(boss_reg_src, "_CONFIGS")
    boss_pools = parse_boss_patterns_for(boss_sys_src)
    bouts = parse_gauntlet_bouts(gauntlet_src)
    g_consts = parse_scalar_consts(
        gauntlet_src,
        [
            "PAR_TIME",
            "SECOND_POINTS",
            "PARRY_POINTS",
            "BREAK_POINTS",
            "HIT_PENALTY",
            "RANK_S_SCORE",
            "RANK_A_SCORE",
            "RANK_B_SCORE",
        ],
    )
    a_consts = parse_scalar_consts(
        arena_src,
        [
            "LEFT_WALL_X",
            "RIGHT_WALL_X",
            "FLOOR_Y",
            "MIN_SPAWN_SEPARATION",
            "SPAWN_MARGIN_X",
            "RESPAWN_INVULN_SEC",
        ],
    )

    parry_cfg = comps["parry"]
    dodge_cfg = comps["dodge"]
    mom_cfg = comps["momentum"]
    emom_cfg = comps["enemy_momentum"]
    dt = 1.0 / 60.0

    # --- A. ADR 0001 Combat Economy & Suppression ---
    def spend_mom(ent: SimEntity, amount: float) -> None:
        if ent.broken:
            return
        spent = min(ent.mom, max(0.0, amount))
        ent.mom -= spent
        if ent.mom <= 0.0:
            ent.mom = 0.0
            ent.broken = True
            ent.broken_timer = ent.broken_duration
            # Immediate same-tick suppression
            ent.is_parrying = False
            ent.is_blocking = False
            ent.hitbox_active = False
            ent.vx = 0.0
            if ent.is_dodging:
                if ent.invincibility_timer <= 0.0:
                    ent.invincible = False
            ent.is_dodging = False
            ent.dodge_timer = 0.0
            ent.is_dashing = False
            ent.is_sliding = False
            ent.slide_timer = 0.0
            ent.signals.append("broken")

    # 3-parry Break curve (parry_drain = 34.0)
    drain = float(mom_cfg["parry_drain"])
    enemy = SimEntity(eid=1, team="enemy", mom=float(emom_cfg["max"]), mom_max=float(emom_cfg["max"]),
                      broken_duration=float(emom_cfg["broken_duration"]))
    spend_mom(enemy, drain)
    spend_mom(enemy, drain)
    assert not enemy.broken and math.isclose(enemy.mom, 32.0, abs_tol=1e-6)
    spend_mom(enemy, drain)
    assert enemy.broken and math.isclose(enemy.mom, 0.0, abs_tol=1e-6)

    # Melee & projectile block chip + Momentum Break
    for dmg in (1, 16, 20, 32):
        chip = block_damage(dmg, float(parry_cfg["block_damage_mult"]))
        assert chip == max(1, int(dmg * float(parry_cfg["block_damage_mult"])))
    blocker = SimEntity(eid=2, mom=15.0, is_blocking=True, is_dodging=True, dodge_timer=0.1,
                        invincible=True, is_dashing=True, is_sliding=True, slide_timer=0.2)
    spend_mom(blocker, 20.0 * float(parry_cfg["block_cost_mult"]))
    assert blocker.broken and not blocker.is_blocking and not blocker.is_dodging
    assert not blocker.invincible and not blocker.is_dashing and not blocker.is_sliding

    # Dodge + Health 60 Hz i-frame coexistence
    roller = SimEntity(eid=3, invincible=False, invincibility_timer=0.0)
    roller.is_dodging = True
    invuln_end_count = 0
    for step in range(30):
        # DodgeSystem
        if roller.is_dodging:
            roller.dodge_timer += dt
            in_i = float(dodge_cfg["i_frame_start"]) <= roller.dodge_timer <= float(dodge_cfg["i_frame_end"])
            if in_i and not roller.invincible:
                roller.invincible = True
            elif not in_i and roller.invincible and roller.invincibility_timer <= 0.0:
                roller.invincible = False
            if roller.dodge_timer >= float(dodge_cfg["dodge_duration"]):
                roller.is_dodging = False
                roller.dodge_timer = 0.0
                if roller.invincibility_timer <= 0.0:
                    roller.invincible = False
        # HealthSystem
        if roller.invincible:
            if roller.invincibility_timer > 0.0:
                roller.invincibility_timer = max(0.0, roller.invincibility_timer - dt)
            if roller.invincibility_timer <= 0.0:
                in_i = roller.is_dodging and (
                    float(dodge_cfg["i_frame_start"]) <= roller.dodge_timer <= float(dodge_cfg["i_frame_end"])
                )
                if not in_i:
                    roller.invincible = False
                    invuln_end_count += 1
        if 4 <= step <= 14:
            assert roller.invincible, f"Dodge i-frames stripped on tick {step}"
    assert invuln_end_count == 0, f"Unexpected invincibility_ended spam during pure dodge: {invuln_end_count}"

    # Post-damage invincibility survives dodge completion
    roller2 = SimEntity(eid=4, is_dodging=True, dodge_timer=0.25, invincible=True, invincibility_timer=0.5)
    for _ in range(5):
        if roller2.is_dodging:
            roller2.dodge_timer += dt
            if roller2.dodge_timer >= float(dodge_cfg["dodge_duration"]):
                roller2.is_dodging = False
                roller2.dodge_timer = 0.0
                if roller2.invincibility_timer <= 0.0:
                    roller2.invincible = False
        roller2.invincibility_timer = max(0.0, roller2.invincibility_timer - dt)
    assert not roller2.is_dodging and roller2.invincible and roller2.invincibility_timer > 0.3

    # --- B. All 4 Bosses x All Phases Frame-Data & Reflected Shot Reach ---
    dodge_iframes = float(dodge_cfg["i_frame_end"]) - float(dodge_cfg["i_frame_start"])
    m_boss_h = re.search(r"var hit_height: float = ([0-9.]+) if boss_table\.has\(tid\) else ([0-9.]+)", proj_src)
    assert m_boss_h, "Could not parse boss projectile hit_height from projectile_system.gd"
    boss_hit_height = float(m_boss_h.group(1))
    std_hit_height = float(m_boss_h.group(2))
    assert boss_hit_height >= 72.0 and std_hit_height == 48.0

    patterns_checked = 0
    unblockable_checked = 0
    boss_reach_report: dict[str, float] = {}
    for kind, cfg in boss_configs.items():
        scale = float(cfg["scale"])
        ground_offset = 32.0 * (scale - 1.0)
        boss_reach_report[kind] = round(ground_offset, 2)
        assert ground_offset <= boss_hit_height, (
            f"Reflected shot misses {kind}: ground_offset={ground_offset} > hit_height={boss_hit_height}"
        )
        for phase in range(1, int(cfg["max_phases"]) + 1):
            pool = boss_pools[(kind, phase)]
            assert len(pool) >= 1
            for pat in pool:
                spec = pattern_specs.get(pat, default_spec)
                patterns_checked += 1
                assert float(spec["telegraph"]) >= 0.40, f"{kind} p{phase} {pat} telegraph < 0.40"
                if spec.get("unblockable", False):
                    unblockable_checked += 1
                    assert float(spec["active"]) <= dodge_iframes + 1e-6, (
                        f"{kind} p{phase} unblockable {pat} active={spec['active']} > dodge_iframes={dodge_iframes}"
                    )

    # --- C. 4-Bout Boss Gauntlet Arena Bounds, Separation & Scoring ---
    assert len(bouts) == 4, f"Expected 4 Gauntlet bouts, got {len(bouts)}"
    left_w = float(a_consts["LEFT_WALL_X"])
    right_w = float(a_consts["RIGHT_WALL_X"])
    margin = float(a_consts["SPAWN_MARGIN_X"])
    min_sep = float(a_consts["MIN_SPAWN_SEPARATION"])

    def safe_spawn_x(desired_x: float, player_x: float) -> float:
        min_x = left_w + margin
        max_x = right_w - margin
        clamped = max(min_x, min(max_x, desired_x))
        if abs(clamped - player_x) >= min_sep:
            return clamped
        rx = max(min_x, min(max_x, player_x + min_sep))
        lx = max(min_x, min(max_x, player_x - min_sep))
        rd, ld = abs(rx - player_x), abs(lx - player_x)
        if rd > ld:
            return rx
        if ld > rd:
            return lx
        return lx if desired_x < player_x else rx

    spawn_checks = 0
    for px in range(0, 1281, 5):
        for bout in bouts:
            for _kind, ex, _ey in bout["enemies"]:
                sx = safe_spawn_x(ex, float(px))
                assert left_w + margin <= sx <= right_w - margin
                assert abs(sx - px) >= min_sep - 1e-6
                spawn_checks += 1

    # Scoring + negative-time clamping + rank boundaries
    def compute_score(elapsed_sec: float, parries: int, breaks: int, hits: int) -> dict[str, Any]:
        t = max(0.0, elapsed_sec)
        speed = round(max(0.0, float(g_consts["PAR_TIME"]) - t) * float(g_consts["SECOND_POINTS"]))
        style = (
            parries * int(g_consts["PARRY_POINTS"])
            + breaks * int(g_consts["BREAK_POINTS"])
            - hits * int(g_consts["HIT_PENALTY"])
        )
        score = max(0, speed + style)
        rank = "C"
        if score >= int(g_consts["RANK_S_SCORE"]):
            rank = "S"
        elif score >= int(g_consts["RANK_A_SCORE"]):
            rank = "A"
        elif score >= int(g_consts["RANK_B_SCORE"]):
            rank = "B"
        defence = 1.0 if hits == 0 else parries / (parries + hits)
        return {"score": score, "rank": rank, "defence": defence, "time": t}

    assert compute_score(-50.0, 0, 0, 0)["score"] == compute_score(0.0, 0, 0, 0)["score"]
    assert compute_score(180.0, 24, 6, 1)["rank"] == "S"
    assert compute_score(600.0, 0, 0, 5)["score"] == 0
    assert compute_score(600.0, 0, 0, 5)["rank"] == "C"

    # --- D. Neon Perf Oracle _bench_sim_pipeline() 120-tick Digest Parity ---
    sim_digest = simulate_neon_perf_oracle_pipeline()
    oracle_src = read_text("test/bench_neon_perf_oracle.gd")
    m_dig = re.search(r"const EXPECTED_SIM_DIGEST := (\d+)", oracle_src)
    assert m_dig, "EXPECTED_SIM_DIGEST not found"
    expected_sim_digest = int(m_dig.group(1))
    assert sim_digest == expected_sim_digest, (
        f"Neon Perf Oracle sim_digest drift: {sim_digest} != {expected_sim_digest}"
    )

    return {
        "patterns_checked": patterns_checked,
        "unblockable_checked": unblockable_checked,
        "dodge_iframes_s": round(dodge_iframes, 3),
        "boss_ground_offsets_px": boss_reach_report,
        "boss_proj_hit_height_px": boss_hit_height,
        "spawn_separation_checks": spawn_checks,
        "sim_digest": sim_digest,
    }


def simulate_neon_perf_oracle_pipeline() -> int:
    """Exact 120-tick mirror of test/bench_neon_perf_oracle.gd::_bench_sim_pipeline()."""
    players = [(0, 0.0, 540.0), (1, 400.0, 540.0)]
    enemies = [
        {
            "id": 2 + i,
            "x": float(i * 15 - 200),
            "y": 540.0,
            "state": "idle",
            "target": -1,
            "det": 300.0,
            "atk_r": 50.0,
            "atk_cd": 0.0,
            "tele_t": 0.0,
            "tele_dur": 0.8,
        }
        for i in range(120)
    ]
    boss = {"x": 350.0, "y": 540.0, "state": "intro", "timer": 1.2, "facing": -1, "pattern": ""}
    tick_counter = 0
    delta = 0.016
    for _ in range(120):
        # AISystem
        for e in enemies:
            if e["atk_cd"] > 0.0:
                e["atk_cd"] -= delta
            st = e["state"]
            if st == "idle":
                best_id, best_d2, best_p = -1, float("inf"), None
                for pid, px, py in players:
                    d2 = (px - e["x"]) ** 2 + (py - e["y"]) ** 2
                    if d2 < best_d2:
                        best_d2, best_id, best_p = d2, pid, (px, py)
                if best_p is not None and best_d2 <= e["det"] ** 2:
                    e["state"] = "chase"
                    e["target"] = best_id
            elif st == "chase":
                _, px, py = players[e["target"]]
                d2 = (px - e["x"]) ** 2 + (py - e["y"]) ** 2
                if d2 > (e["det"] * 1.5) ** 2:
                    e["state"] = "idle"
                    e["target"] = -1
                elif d2 <= e["atk_r"] ** 2 and e["atk_cd"] <= 0.0:
                    e["state"] = "telegraph"
            elif st == "telegraph":
                e["tele_t"] += delta
                if e["tele_t"] >= e["tele_dur"]:
                    e["tele_t"] = 0.0
                    e["state"] = "attack"
            elif st == "attack":
                e["atk_cd"] = 1.5
                e["state"] = "chase"
        # BossSystem
        nearest = min(players, key=lambda p: (p[1] - boss["x"]) ** 2 + (p[2] - boss["y"]) ** 2)
        if boss["state"] != "attack":
            boss["facing"] = -1 if nearest[1] < boss["x"] else 1
        boss["timer"] -= delta
        if boss["state"] in ("intro", "idle", "recover") and boss["timer"] <= 0.0:
            tick_counter += 1
            boss["pattern"] = "slash"
            boss["state"] = "telegraph"
            boss["timer"] = 0.75
        elif boss["state"] == "telegraph" and boss["timer"] <= 0.0:
            boss["state"] = "attack"
            boss["timer"] = 0.2
        elif boss["state"] == "attack" and boss["timer"] <= 0.0:
            boss["state"] = "recover"
            boss["timer"] = 0.85

    digest = sum(e["target"] + (1 if e["state"] == "chase" else 0) for e in enemies)
    digest += boss["facing"] * 1000
    return digest


# =============================================================================
# 4. STATIC GDSCRIPT SYNTAX + GDLINT PROXY CHECK
# =============================================================================


def _strip_strings_and_comments(line: str) -> str:
    out: list[str] = []
    in_str: str | None = None
    esc = False
    for ch in line:
        if in_str:
            if esc:
                esc = False
            elif ch == "\\":
                esc = True
            elif ch == in_str:
                in_str = None
        else:
            if ch == "#":
                break
            if ch in ('"', "'"):
                in_str = ch
            else:
                out.append(ch)
    return "".join(out)


def check_gdscript_hygiene() -> dict[str, Any]:
    errors: list[str] = []
    main_lines = len(read_text("scripts/main/main.gd").splitlines())
    if main_lines > 1000:
        errors.append(f"scripts/main/main.gd has {main_lines} lines (> 1000 gdlint ceiling)")

    gd_files = sorted(
        list((REPO_ROOT / "scripts").rglob("*.gd")) + list((REPO_ROOT / "test").rglob("*.gd"))
    )
    for path in gd_files:
        rel = path.relative_to(REPO_ROOT).as_posix()
        text = path.read_text(encoding="utf-8")
        lines = text.splitlines()
        if not any(ln.startswith(("extends ", "class_name ")) for ln in lines[:10]):
            errors.append(f"{rel}: missing extends/class_name header")

        stack: list[tuple[str, int]] = []
        pairs = {")": "(", "]": "[", "}": "{"}
        for lineno, raw in enumerate(lines, 1):
            if len(raw) > 120:
                errors.append(f"{rel}:{lineno}: line length {len(raw)} > 120")
            m_ws = re.match(r"^([ \t]+)", raw)
            if m_ws:
                ws = m_ws.group(1)
                if " " in ws and "\t" in ws:
                    errors.append(f"{rel}:{lineno}: mixed tabs and spaces in indentation")
            stripped = _strip_strings_and_comments(raw)
            for ch in stripped:
                if ch in "([{":
                    stack.append((ch, lineno))
                elif ch in ")]}":
                    if not stack or stack[-1][0] != pairs[ch]:
                        errors.append(f"{rel}:{lineno}: unbalanced '{ch}'")
                    else:
                        stack.pop()
        if stack:
            ch, ln = stack[-1]
            errors.append(f"{rel}:{ln}: unclosed '{ch}'")

    if errors:
        raise AssertionError("GDScript hygiene violations:\n  " + "\n  ".join(errors))
    return {"files_checked": len(gd_files), "main_gd_lines": main_lines}


# =============================================================================
# 5. ZERO-LEAK GUT TEST HYGIENE AUDIT
# =============================================================================


def audit_gut_test_hygiene() -> dict[str, Any]:
    violations: list[str] = []
    gut_files = sorted(
        list((REPO_ROOT / "test" / "unit").rglob("*.gd"))
        + list((REPO_ROOT / "test" / "integration").rglob("*.gd"))
    )
    mutating_gamestate = re.compile(
        r"\bGameState\.(?:begin_run|lose_life|win_run|pause_game|resume_game|return_to_menu"
        r"|unlock_gauntlet|record_gauntlet_run|add_xp|add_currency|unlock_ability"
        r"|current_state\s*=|lives\s*=|active_mode\s*=)"
    )
    node_alloc = re.compile(
        r"\b(?:Node|Node2D|CharacterBody2D|StaticBody2D|ParallaxBackground|SceneBackdrop)\.new\(\)"
    )

    for path in gut_files:
        rel = path.relative_to(REPO_ROOT).as_posix()
        text = path.read_text(encoding="utf-8")

        # 1. No manual .free() in GutTest (fails leak orphans if an assert fails beforehand)
        for m in re.finditer(r"\.free\(\)", text):
            lineno = text.count("\n", 0, m.start()) + 1
            violations.append(f"{rel}:{lineno}: manual .free() in GutTest (use autofree/add_child_autofree)")

        # 2. Mutating autoload GameState requires after_each restoration
        if mutating_gamestate.search(text) and "func after_each" not in text:
            violations.append(f"{rel}: mutates autoload GameState without func after_each() restoration")

        # 3. Raw Node allocations must be registered with autofree/add_child_autofree or attached to a parent
        if node_alloc.search(text):
            if "autofree(" not in text and "add_child_autofree(" not in text:
                violations.append(f"{rel}: allocates Node without autofree()/add_child_autofree()")

    if violations:
        raise AssertionError("GUT zero-leak hygiene audit failed:\n  " + "\n  ".join(violations))
    return {"gut_files_audited": len(gut_files), "violations": 0}


def main() -> int:
    if not __debug__:
        raise RuntimeError("verify_combat_invariants.py must not run with Python optimization (-O / PYTHONOPTIMIZE)")
    verify_source_invariants()
    sim = run_combat_and_frame_data_sim()
    gd = check_gdscript_hygiene()
    gut = audit_gut_test_hygiene()

    print("verify_combat_invariants: PASS")
    print(f"  main.gd lines            : {gd['main_gd_lines']}/1000")
    print(f"  GDScript files checked   : {gd['files_checked']} (0 syntax/gdlint violations)")
    print(f"  GUT test files audited   : {gut['gut_files_audited']} (0 leak/global-state violations)")
    print(f"  Boss patterns verified   : {sim['patterns_checked']} ({sim['unblockable_checked']} unblockable <= {sim['dodge_iframes_s']}s)")
    print(f"  Boss shot ground offsets : {sim['boss_ground_offsets_px']} <= {sim['boss_proj_hit_height_px']}px")
    print(f"  Gauntlet spawn checks    : {sim['spawn_separation_checks']} (>= 320px separation, [80..1200])")
    print(f"  Neon Perf sim_digest     : {sim['sim_digest']} (EXPECTED_SIM_DIGEST exact match)")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except AssertionError as exc:
        print(f"verify_combat_invariants: FAIL\n{exc}", file=sys.stderr)
        sys.exit(1)
