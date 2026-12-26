extends GutTest
## Regression tests for Ad-Hoc Local Co-op downed targeting, invincibility, and revive deadlines.

const ECSScript = preload("res://scripts/ecs/ecs.gd")


func _make_ecs() -> Node:
	var ecs = ECSScript.new()
	add_child_autofree(ecs)
	return ecs


func test_downed_partner_is_excluded_from_ai_and_boss_targeting():
	var ecs = _make_ecs()
	var ai_sys := AISystem.new()
	var boss_sys := BossSystem.new()
	ecs.register_system(ai_sys)
	ecs.register_system(boss_sys)

	var p1 = ecs.create_entity()
	ecs.add_component(p1, "position", Components.position(0, 0))
	ecs.add_component(p1, "health", Components.health(100))
	ecs.add_component(p1, "tag_player", Components.tag_player())

	# P2 is much closer to the enemy & boss, but is downed.
	var p2 = ecs.create_entity()
	ecs.add_component(p2, "position", Components.position(220, 0))
	ecs.add_component(p2, "health", Components.health(0))
	ecs.add_component(p2, "downed", {"timer": 10.0})
	ecs.add_component(p2, "tag_player", Components.tag_player())

	var e = ecs.create_entity()
	ecs.add_component(e, "position", Components.position(250, 0))
	ecs.add_component(e, "velocity", Components.velocity())
	ecs.add_component(e, "ai", Components.ai("idle"))
	ecs.add_component(e, "enemy", Components.enemy("ronin_drone"))
	ai_sys.process(0.016)
	assert_eq(ecs.get_component(e, "ai").target_entity, p1,
		"AISystem skips downed P2 and targets standing P1")

	var b = ecs.create_entity()
	ecs.add_component(b, "position", Components.position(200, 0))
	ecs.add_component(b, "velocity", Components.velocity())
	ecs.add_component(b, "health", Components.health(320))
	ecs.add_component(b, "weapon", Components.weapon())
	ecs.add_component(b, "boss", Components.boss("Crimson Ronin"))
	boss_sys.process(0.016)
	assert_eq(ecs.get_component(b, "boss").facing, -1,
		"BossSystem skips downed P2 (+1) and faces standing P1 (-1)")


func test_tick_revive_bleeds_out_when_deadline_precedes_revive_in_same_frame():
	var coop := CoopSession.new()
	coop.drop_in(2, Vector2(200, 540))
	coop.mark_downed(2)

	# 7.1s unrevived (2.9s left), then 2.8s channeling (0.1s left, 0.2s needed to revive).
	assert_eq(coop.tick_revive(2, 7.1, false, false), "downed")
	assert_eq(coop.tick_revive(2, 2.8, true, true), "channeling")
	# A 0.3s frame crosses bleed-out at +0.1s BEFORE revive would finish at +0.2s.
	assert_eq(coop.tick_revive(2, 0.3, true, true), "bled_out",
		"bleed-out wins when it occurs earlier in the frame than revive completion")
	assert_false(coop.is_downed(2))


func test_clear_break_consumes_deathblow_handoff():
	var coop := CoopSession.new()
	coop.drop_in(2, Vector2(200, 540))
	coop.register_break(2, 55)
	assert_true(coop.is_deathblow_handoff(1, 55), "P1 finishing P2's break is a handoff")
	coop.clear_break(55)
	assert_false(coop.is_deathblow_handoff(1, 55), "cleared break does not re-trigger handoff")


func test_downed_partner_stays_invincible_and_chasing_enemy_drops_target():
	var ecs = _make_ecs()
	var health_sys := HealthSystem.new()
	var ai_sys := AISystem.new()
	ecs.register_system(health_sys)
	ecs.register_system(ai_sys)

	var p2 = ecs.create_entity()
	ecs.add_component(p2, "position", Components.position(200, 0))
	var ph = Components.health(100)
	ph.current = 0
	ph.invincible = true
	ph.invincibility_timer = 0.2
	ecs.add_component(p2, "health", ph)
	ecs.add_component(p2, "downed", {"timer": 10.0})
	ecs.add_component(p2, "tag_player", Components.tag_player())

	health_sys.process(1.0)
	assert_true(ph.invincible, "downed partner stays invincible past hit i-frame duration")

	var e = ecs.create_entity()
	ecs.add_component(e, "position", Components.position(240, 0))
	ecs.add_component(e, "velocity", Components.velocity())
	var ai_c = Components.ai("chase")
	ai_c.state = "chase"
	ai_c.target_entity = p2
	ecs.add_component(e, "ai", ai_c)
	ecs.add_component(e, "enemy", Components.enemy("ronin_drone"))

	ai_sys.process(0.016)
	assert_eq(ai_c.target_entity, -1, "chasing enemy drops target when P2 is downed")
	assert_eq(ai_c.state, "idle", "enemy returns to idle so it can retarget standing P1")
