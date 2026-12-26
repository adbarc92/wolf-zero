extends GutTest
## Frozen ADR 0001 combat invariants: melee/projectile block & parry economies,
## 3-parry Break, same-tick Break suppression, single-target hitbox consumption,
## dying/downed exclusion, Deathblow corpse/phase guards, and Dodge+Health i-frames.

const ECSScript = preload("res://scripts/ecs/ecs.gd")
const FRAME := 1.0 / 60.0


func _make_ecs() -> Node:
	var ecs = ECSScript.new()
	add_child_autofree(ecs)
	return ecs


func _add_player(ecs, x: float = 0.0, y: float = 0.0, mom_val: float = 100.0) -> int:
	var p = ecs.create_entity()
	ecs.add_component(p, "position", Components.position(x, y))
	ecs.add_component(p, "velocity", Components.velocity())
	ecs.add_component(p, "collision", Components.collision(32, 64))
	ecs.add_component(p, "health", Components.health(100))
	ecs.add_component(p, "weapon", Components.weapon(15, 0.25))
	var m = Components.momentum()
	m.current = mom_val
	ecs.add_component(p, "momentum", m)
	ecs.add_component(p, "parry", Components.parry())
	ecs.add_component(p, "dodge", Components.dodge())
	ecs.add_component(p, "platformer", Components.platformer())
	ecs.add_component(p, "input_state", Components.input_state())
	ecs.add_component(p, "tag_player", Components.tag_player())
	return p


func _add_enemy(ecs, x: float = 20.0, y: float = 0.0, hp: int = 200, dmg: int = 20) -> int:
	var e = ecs.create_entity()
	ecs.add_component(e, "position", Components.position(x, y))
	ecs.add_component(e, "velocity", Components.velocity())
	ecs.add_component(e, "collision", Components.collision(32, 64))
	ecs.add_component(e, "health", Components.health(hp))
	var w = Components.weapon(dmg, 0.4)
	w.attack_type = "enemy"
	ecs.add_component(e, "weapon", w)
	ecs.add_component(e, "momentum", Components.enemy_momentum())
	var en = Components.enemy("ronin_drone")
	en.facing = -1
	ecs.add_component(e, "enemy", en)
	ecs.add_component(e, "ai", Components.ai("chase"))
	ecs.add_component(e, "tag_enemy", Components.tag_enemy())
	return e


func _add_projectile(ecs, x: float, y: float, dir: int, team: String, dmg: int = 20) -> int:
	var pid = ecs.create_entity()
	ecs.add_component(pid, "position", Components.position(x, y))
	var data = Components.projectile(dmg, 600.0, team)
	data.direction = dir
	ecs.add_component(pid, "projectile", data)
	ecs.add_component(pid, "tag_projectile", Components.tag_projectile())
	return pid


# =============================================================================
# MELEE & PROJECTILE BLOCKING (ADR 0001)
# =============================================================================

func test_melee_block_spends_momentum_chips_health_and_breaks_at_zero():
	var ecs = _make_ecs()
	var mom_sys := MomentumSystem.new()
	var combat := CombatSystem.new()
	ecs.register_system(mom_sys)
	ecs.register_system(combat)

	var p = _add_player(ecs, 0.0, 0.0, 20.0)
	var e = _add_enemy(ecs, 20.0, 0.0, 200, 20)
	ecs.get_component(p, "parry").is_blocking = true
	ecs.get_component(e, "weapon").hitbox_active = true
	watch_signals(combat)
	watch_signals(mom_sys)

	combat.process(FRAME)

	assert_eq(ecs.get_component(p, "health").current, 94, "20 dmg blocked chips for max(1, int(20*0.3)) = 6")
	assert_almost_eq(ecs.get_component(p, "momentum").current, 0.0, 0.001, "block spent 20 Momentum")
	assert_true(ecs.get_component(p, "momentum").broken, "spending Momentum to 0 Breaks blocker")
	assert_signal_emitted_with_parameters(combat, "blocked", [p, e])
	assert_signal_emitted_with_parameters(mom_sys, "entity_broken", [p])


func test_projectile_block_spends_momentum_chips_health_breaks_and_destroys_shot():
	var ecs = _make_ecs()
	var mom_sys := MomentumSystem.new()
	var combat := CombatSystem.new()
	var proj_sys := ProjectileSystem.new()
	ecs.register_system(mom_sys)
	ecs.register_system(combat)
	ecs.register_system(proj_sys)

	var p = _add_player(ecs, 20.0, 0.0, 15.0)
	ecs.get_component(p, "parry").is_blocking = true
	var shot = _add_projectile(ecs, 10.0, 0.0, 1, "enemy", 20)
	watch_signals(proj_sys)
	watch_signals(combat)
	watch_signals(mom_sys)

	proj_sys.process(FRAME)

	assert_false(ecs.entity_exists(shot), "blocked projectile is destroyed")
	assert_eq(ecs.get_component(p, "health").current, 94, "blocked 20-dmg shot deals 6 chip")
	assert_almost_eq(ecs.get_component(p, "momentum").current, 0.0, 0.001, "shot drained remaining Momentum")
	assert_true(ecs.get_component(p, "momentum").broken, "projectile block reaching 0 Breaks blocker")
	assert_signal_emitted_with_parameters(proj_sys, "projectile_blocked", [p, shot])
	assert_signal_emitted_with_parameters(combat, "blocked", [p, shot])
	assert_signal_not_emitted(proj_sys, "projectile_hit", "blocked shot does not emit unblocked projectile_hit")
	assert_signal_emitted_with_parameters(mom_sys, "entity_broken", [p])


# =============================================================================
# 3-PARRY BREAK, WHIFF PENALTY & SAME-TICK SUPPRESSION
# =============================================================================

func test_three_parries_break_enemy_and_boss_exact_drain_curve():
	var ecs = _make_ecs()
	var mom_sys := MomentumSystem.new()
	var combat := CombatSystem.new()
	ecs.register_system(mom_sys)
	ecs.register_system(combat)

	var p = _add_player(ecs, 0.0, 0.0, 0.0)
	var enemy = _add_enemy(ecs, 20.0, 0.0, 400, 12)
	var boss = _add_enemy(ecs, 20.0, 200.0, 400, 12)
	ecs.add_component(boss, "boss", Components.boss("Crimson Ronin"))

	for target in [enemy, boss]:
		ecs.get_component(p, "position").y = ecs.get_component(target, "position").y
		var tm = ecs.get_component(target, "momentum")
		for i in range(2):
			ecs.get_component(p, "parry").is_parrying = true
			ecs.get_component(target, "weapon").hitbox_active = true
			combat.process(FRAME)
			assert_false(tm.broken, "parry %d does not Break yet" % (i + 1))
		assert_almost_eq(tm.current, 32.0, 0.001, "2 parries drain 68 -> 32.0 remaining")
		ecs.get_component(p, "parry").is_parrying = true
		ecs.get_component(target, "weapon").hitbox_active = true
		combat.process(FRAME)
		assert_almost_eq(tm.current, 0.0, 0.001, "3rd parry empties composure")
		assert_true(tm.broken, "3rd parry Breaks target")


func test_whiff_costs_fifteen_while_melee_and_projectile_parries_award_fifteen():
	var ecs = _make_ecs()
	var mom_sys := MomentumSystem.new()
	var parry_sys := ParrySystem.new()
	var combat := CombatSystem.new()
	var proj_sys := ProjectileSystem.new()
	ecs.register_system(mom_sys)
	ecs.register_system(parry_sys)
	ecs.register_system(combat)
	ecs.register_system(proj_sys)

	var p = _add_player(ecs, 0.0, 0.0, 50.0)
	var inp = ecs.get_component(p, "input_state")
	var pr = ecs.get_component(p, "parry")
	var pm = ecs.get_component(p, "momentum")

	# 1. Whiffed parry -> -15 Momentum
	inp.parry_pressed = true
	parry_sys.process(FRAME)
	inp.parry_pressed = false
	for _i in range(15):
		parry_sys.process(FRAME)
	assert_almost_eq(pm.current, 35.0, 0.01, "whiffed parry drains 15 Momentum")

	# 2. Landed melee parry -> +15 Momentum and 0 whiff penalty
	pr.cooldown = 0.0
	var e = _add_enemy(ecs, 20.0, 0.0, 200, 12)
	inp.parry_pressed = true
	parry_sys.process(FRAME)
	inp.parry_pressed = false
	ecs.get_component(e, "weapon").hitbox_active = true
	combat.process(FRAME)
	for _i in range(15):
		parry_sys.process(FRAME)
	assert_almost_eq(pm.current, 50.0, 0.01, "melee parry awards +15 with 0 whiff cost")

	# 3. Landed projectile parry -> +15 Momentum, 0 whiff, emits both reflect + parry signals
	pr.cooldown = 0.0
	inp.parry_pressed = true
	parry_sys.process(FRAME)
	inp.parry_pressed = false
	var shot = _add_projectile(ecs, 10.0, 0.0, -1, "enemy", 12)
	watch_signals(proj_sys)
	proj_sys.process(FRAME)
	for _i in range(15):
		parry_sys.process(FRAME)
	assert_almost_eq(pm.current, 65.0, 0.01, "projectile parry awards +15 with 0 whiff cost")
	assert_signal_emitted_with_parameters(proj_sys, "projectile_reflected", [shot])
	assert_signal_emitted_with_parameters(proj_sys, "projectile_parried", [p, shot])


func test_same_tick_break_suppresses_dodge_dash_slide_and_blocks_whiff_guard():
	var ecs = _make_ecs()
	var mom_sys := MomentumSystem.new()
	var parry_sys := ParrySystem.new()
	ecs.register_system(mom_sys)
	ecs.register_system(parry_sys)

	var p = _add_player(ecs, 0.0, 0.0, 15.0)
	var dodge = ecs.get_component(p, "dodge")
	var plat = ecs.get_component(p, "platformer")
	var health = ecs.get_component(p, "health")
	var inp = ecs.get_component(p, "input_state")
	var pr = ecs.get_component(p, "parry")

	dodge.is_dodging = true
	dodge.dodge_timer = 0.12
	health.invincible = true
	health.invincibility_timer = 0.0
	plat.is_dashing = true
	plat.is_sliding = true
	plat.slide_timer = 0.25

	# Whiff with parry_held = true drains the last 15.0 Momentum and Breaks on this exact tick.
	pr.is_parrying = true
	pr.parry_timer = 0.005
	pr.connected = false
	inp.parry_held = true
	parry_sys.process(FRAME)

	assert_true(mom_sys.is_broken(p), "whiff broke the entity")
	assert_false(dodge.is_dodging, "same-tick Break cancels active dodge")
	assert_almost_eq(dodge.dodge_timer, 0.0, 0.001, "dodge timer reset immediately")
	assert_false(health.invincible, "dodge-only invincibility cleared immediately on Break")
	assert_false(plat.is_dashing, "same-tick Break cancels dash")
	assert_false(plat.is_sliding, "same-tick Break cancels slide")
	assert_almost_eq(plat.slide_timer, 0.0, 0.001, "slide timer cleared immediately")
	assert_false(pr.is_blocking, "whiff-Break must never activate is_blocking on the same tick")


# =============================================================================
# SINGLE-TARGET CONSUMPTION, DYING/DOWNED, DEATHBLOW & REFLECT KILL
# =============================================================================

func test_single_swing_hits_only_one_of_two_overlapping_targets():
	var ecs = _make_ecs()
	var mom_sys := MomentumSystem.new()
	var combat := CombatSystem.new()
	ecs.register_system(mom_sys)
	ecs.register_system(combat)

	var p = _add_player(ecs, 0.0, 0.0, 0.0)
	ecs.get_component(p, "weapon").hitbox_active = true
	var e1 = _add_enemy(ecs, 20.0, 0.0, 100, 10)
	var e2 = _add_enemy(ecs, 22.0, 0.0, 100, 10)

	combat.process(FRAME)

	var hits := 0
	if ecs.get_component(e1, "health").current < 100:
		hits += 1
	if ecs.get_component(e2, "health").current < 100:
		hits += 1
	assert_eq(hits, 1, "one active swing consumes its hitbox on the first target")


func test_coop_p1_parry_prevents_boss_swing_from_hitting_overlapping_p2():
	var ecs = _make_ecs()
	var mom_sys := MomentumSystem.new()
	var combat := CombatSystem.new()
	ecs.register_system(mom_sys)
	ecs.register_system(combat)

	var p1 = _add_player(ecs, 0.0, 0.0, 0.0)
	var p2 = _add_player(ecs, 5.0, 0.0, 0.0)
	ecs.get_component(p1, "parry").is_parrying = true
	var boss = _add_enemy(ecs, 30.0, 0.0, 320, 26)
	ecs.add_component(boss, "boss", Components.boss("Crimson Ronin"))
	ecs.get_component(boss, "weapon").hitbox_active = true

	combat.process(FRAME)

	assert_eq(ecs.get_component(p1, "health").current, 100, "P1 parried cleanly")
	assert_eq(ecs.get_component(p2, "health").current, 100, "consumed boss swing does not leak onto P2")
	assert_false(ecs.get_component(boss, "weapon").hitbox_active, "boss hitbox closed by P1 parry")


func test_dying_and_downed_targets_are_ignored_by_combat_and_projectiles():
	var ecs = _make_ecs()
	var combat := CombatSystem.new()
	var proj_sys := ProjectileSystem.new()
	ecs.register_system(combat)
	ecs.register_system(proj_sys)

	var p1 = _add_player(ecs, 0.0, 0.0, 0.0)
	ecs.add_component(p1, "dying", Components.dying())
	var p2 = _add_player(ecs, 10.0, 0.0, 0.0)
	ecs.add_component(p2, "downed", {"timer": 10.0})
	var e = _add_enemy(ecs, 25.0, 0.0, 100, 25)
	ecs.get_component(e, "weapon").hitbox_active = true

	combat.process(FRAME)
	assert_eq(ecs.get_component(p1, "health").current, 100, "dying target ignored by CombatSystem")
	assert_eq(ecs.get_component(p2, "health").current, 100, "downed target ignored by CombatSystem")

	var shot = _add_projectile(ecs, 20.0, 0.0, -1, "enemy", 20)
	proj_sys.process(FRAME)
	assert_true(ecs.entity_exists(shot), "projectile passes cleanly past dying/downed players")
	assert_eq(ecs.get_component(p1, "health").current, 100, "dying player not hit by projectile")
	assert_eq(ecs.get_component(p2, "health").current, 100, "downed P2 does not body-block projectile")


func test_fatal_deathblow_sets_invincible_and_surviving_boss_clears_stagger():
	var ecs = _make_ecs()
	var mom_sys := MomentumSystem.new()
	var combat := CombatSystem.new()
	ecs.register_system(mom_sys)
	ecs.register_system(combat)

	var p = _add_player(ecs, 0.0, 0.0, 0.0)
	var grunt = _add_enemy(ecs, 20.0, 0.0, 120, 12)
	mom_sys.spend_momentum(grunt, 999.0)
	ecs.get_component(p, "weapon").hitbox_active = true

	combat.process(FRAME)
	var gh = ecs.get_component(grunt, "health")
	assert_eq(gh.current, 0, "fatal Deathblow kills grunt")
	assert_true(gh.invincible, "fatal Deathblow sets invincible to prevent corpse Momentum farming")
	assert_almost_eq(gh.invincibility_timer, gh.invincibility_duration, 0.001, "invincibility timer armed")

	# Surviving Phase 1 boss Deathblow must clear stagger immediately so Phase 2 starts cleanly.
	var boss = _add_enemy(ecs, 20.0, 200.0, 320, 22)
	var bc = Components.boss("Crimson Ronin")
	bc.staggered = true
	bc.stagger_timer = 2.4
	ecs.add_component(boss, "boss", bc)
	ecs.get_component(p, "position").y = 200.0
	mom_sys.spend_momentum(boss, 999.0)
	ecs.get_component(p, "weapon").hitbox_active = true

	combat.process(FRAME)
	assert_eq(ecs.get_component(boss, "health").current, 160, "Phase 1 boss drops to Phase 2 HP")
	assert_false(bc.staggered, "surviving boss clears staggered on phase transition")
	assert_almost_eq(bc.stagger_timer, 0.0, 0.001, "surviving boss clears stagger_timer")


func test_parry_reflect_kill_does_not_break_dead_attacker():
	var ecs = _make_ecs()
	var mom_sys := MomentumSystem.new()
	var combat := CombatSystem.new()
	ecs.register_system(mom_sys)
	ecs.register_system(combat)

	var p = _add_player(ecs, 0.0, 0.0, 0.0)
	ecs.get_component(p, "parry").is_parrying = true
	var low_hp_enemy = _add_enemy(ecs, 20.0, 0.0, 10, 18)
	ecs.get_component(low_hp_enemy, "momentum").current = 20.0
	ecs.get_component(low_hp_enemy, "weapon").hitbox_active = true
	watch_signals(mom_sys)
	watch_signals(combat)

	combat.process(FRAME)

	assert_lte(ecs.get_component(low_hp_enemy, "health").current, 0, "parry reflect killed attacker")
	assert_signal_emitted_with_parameters(combat, "entity_died", [low_hp_enemy])
	assert_false(ecs.get_component(low_hp_enemy, "momentum").broken, "dead attacker is not Broken")
	assert_signal_not_emitted(mom_sys, "entity_broken", "no phantom Break on reflect kill")


# =============================================================================
# DODGE + HEALTH I-FRAMES & BOSS REFLECTED PROJECTILE REACH
# =============================================================================

func test_dodge_and_health_systems_cooperate_without_iframe_spam_or_stripping():
	var ecs = _make_ecs()
	var dodge_sys := DodgeSystem.new()
	var health_sys := HealthSystem.new()
	ecs.register_system(dodge_sys)
	ecs.register_system(health_sys)

	var p = _add_player(ecs, 0.0, 0.0, 0.0)
	var inp = ecs.get_component(p, "input_state")
	var health = ecs.get_component(p, "health")
	watch_signals(health_sys)

	# 1. Pure dodge: i-frames active through 0.05..0.25 with ZERO invincibility_ended spam.
	inp.dodge_pressed = true
	for _i in range(10):
		dodge_sys.process(FRAME)
		health_sys.process(FRAME)
		inp.dodge_pressed = false
	assert_true(health.invincible, "mid-dodge stays invincible after HealthSystem runs")
	assert_signal_not_emitted(health_sys, "invincibility_ended", "HealthSystem does not spam end during roll")

	# 2. Post-damage invincibility longer than remaining roll survives roll completion.
	health.invincibility_timer = 0.5
	for _i in range(10):
		dodge_sys.process(FRAME)
		health_sys.process(FRAME)
	assert_false(ecs.get_component(p, "dodge").is_dodging, "roll finished")
	assert_true(health.invincible, "post-damage invincibility survives dodge completion")
	assert_gt(health.invincibility_timer, 0.2, "remaining damage invincibility timer intact")


func test_invincible_player_does_not_consume_shot_and_reflect_hits_iron_daimyo():
	var ecs = _make_ecs()
	var combat := CombatSystem.new()
	var proj_sys := ProjectileSystem.new()
	ecs.register_system(combat)
	ecs.register_system(proj_sys)

	var p = _add_player(ecs, 20.0, 0.0, 0.0)
	ecs.get_component(p, "health").invincible = true
	var shot = _add_projectile(ecs, 10.0, 0.0, 1, "enemy", 20)
	watch_signals(proj_sys)

	proj_sys.process(FRAME)
	assert_true(ecs.entity_exists(shot), "invincible/rolling player does not consume enemy shot")
	assert_signal_not_emitted(proj_sys, "projectile_hit", "no hit signal against invincible player")

	# Reflected player shot at dy = 48.0 (Iron Daimyo 2.5x ground offset) must connect!
	var daimyo = _add_enemy(ecs, 100.0, 500.0, 600, 32)
	var bc = Components.boss("Iron Daimyo")
	bc.kind = "iron_daimyo"
	bc.max_phases = 3
	ecs.add_component(daimyo, "boss", bc)
	var reflect_shot = _add_projectile(ecs, 90.0, 548.0, 1, "player", 24)

	proj_sys.process(FRAME)
	assert_false(ecs.entity_exists(reflect_shot), "reflected shot connects with Iron Daimyo at dy=48")
	assert_eq(ecs.get_component(daimyo, "health").current, 576, "Iron Daimyo took 24 reflected damage")


func test_projectile_block_uses_block_flinch_hurt_timer():
	var ecs = _make_ecs()
	var mom_sys := MomentumSystem.new()
	var combat := CombatSystem.new()
	var proj_sys := ProjectileSystem.new()
	ecs.register_system(mom_sys)
	ecs.register_system(combat)
	ecs.register_system(proj_sys)

	var p = _add_player(ecs, 20.0, 0.0, 50.0)
	ecs.get_component(p, "parry").is_blocking = true
	_add_projectile(ecs, 10.0, 0.0, 1, "enemy", 20)

	proj_sys.process(FRAME)
	assert_almost_eq(ecs.get_component(p, "health").hurt_timer, 0.12, 0.001,
		"blocked projectile uses 0.12s block flinch, not 0.25s full hitstun")


func test_boss_knockback_mid_swing_does_not_flip_locked_hitbox_facing():
	var ecs = _make_ecs()
	var combat := CombatSystem.new()
	ecs.register_system(combat)

	var boss = _add_enemy(ecs, 100.0, 0.0, 320, 22)
	var bc = Components.boss("Crimson Ronin")
	bc.facing = 1
	ecs.add_component(boss, "boss", bc)
	# Knockback pushed boss leftward (vel.x < 0), while player dodged behind at x=70.
	ecs.get_component(boss, "velocity").x = -250.0
	ecs.get_component(boss, "weapon").hitbox_active = true
	var p = _add_player(ecs, 70.0, 0.0, 0.0)

	combat.process(FRAME)
	assert_eq(ecs.get_component(p, "health").current, 100,
		"boss hitbox uses locked boss.facing (+1), not knockback velocity sign (-1)")


func test_breaking_while_sliding_clears_slide_iframes():
	var ecs = _make_ecs()
	var mom_sys := MomentumSystem.new()
	ecs.register_system(mom_sys)

	var p = _add_player(ecs, 0.0, 0.0, 10.0)
	var plat = ecs.get_component(p, "platformer")
	var h = ecs.get_component(p, "health")
	plat.is_sliding = true
	plat.slide_timer = 0.30
	h.invincible = true
	h.invincibility_timer = 0.30

	mom_sys.spend_momentum(p, 15.0)
	assert_true(mom_sys.is_broken(p), "player is Broken")
	assert_false(plat.is_sliding, "slide cancelled on Break")
	assert_false(h.invincible, "slide i-frames cleared on Break so Broken player is vulnerable")
	assert_almost_eq(h.invincibility_timer, 0.0, 0.001, "slide i-frame timer zeroed on Break")
