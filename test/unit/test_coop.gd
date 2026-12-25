extends GutTest
## Frozen acceptance oracle for Wolf Zero PR 2B: Ad-Hoc Local Co-op (§2.5 / ADR 0002).

const ECSScript = preload("res://scripts/ecs/ecs.gd")
const HudScene = preload("res://scenes/ui/hud.tscn")


class FakeCoopLevel extends Level:
	func _init() -> void:
		goal_x = 1200.0

	func arenas() -> Array:
		return [
			{"trigger_x": 300.0, "checkpoint": Vector2(250, 0), "enemies": [["ronin_drone", Vector2(400, 0)]]},
			{"trigger_x": 800.0, "checkpoint": Vector2(750, 0), "enemies": [["oni_mech", Vector2(900, 0)]]},
		]


func _make_ecs() -> Node:
	var ecs = ECSScript.new()
	add_child_autofree(ecs)
	return ecs


# =============================================================================
# FR-COP-010: MULTI-PLAYER ARENA TRIGGER
# =============================================================================

func test_arena_activates_when_either_player_crosses_trigger():
	var lvl := FakeCoopLevel.new()
	assert_eq(lvl.arena_to_activate_for_players([100.0, 150.0], []), -1,
		"neither player has reached arena 0")
	assert_eq(lvl.arena_to_activate_for_players([100.0, 350.0], []), 0,
		"Player 2 crossing trigger activates arena 0 even when Player 1 is behind")
	assert_eq(lvl.arena_to_activate_for_players([850.0, 200.0], [0]), 1,
		"Player 1 crossing arena 1 trigger activates arena 1")
	assert_eq(lvl.arena_to_activate(350.0, []), 0,
		"single-player arena_to_activate stays backward compatible")


# =============================================================================
# DROP-IN / DROP-OUT & INDEPENDENT CAMERAS (ADR 0002)
# =============================================================================

func test_coop_session_drop_in_drop_out_and_independent_cameras():
	var coop := CoopSession.new()
	assert_false(coop.is_coop(), "starts solo")
	assert_eq(coop.player_count(), 1, "1 player in solo")

	var joined := coop.drop_in(2, Vector2(220, 540))
	assert_true(joined, "Player 2 drops in cleanly")
	assert_true(coop.is_coop(), "session is now co-op")
	assert_eq(coop.player_count(), 2, "2 active players")

	# Independent cameras: moving P2 far away from P1 never leashes either camera
	coop.update_player_pos(1, Vector2(300, 540))
	coop.update_player_pos(2, Vector2(2800, 540))
	assert_almost_eq(coop.camera_target_for(1).x, 300.0, 0.1, "P1 camera follows P1 independently")
	assert_almost_eq(coop.camera_target_for(2).x, 2800.0, 0.1, "P2 camera follows P2 independently (no leash)")

	# Graceful drop-out back to solo (FR-COP-011)
	coop.drop_out(2)
	assert_false(coop.is_coop(), "gracefully degrades to solo on partner drop-out")
	assert_eq(coop.player_count(), 1, "back to 1 player")


# =============================================================================
# SHARED CHARGE POOL & PROXIMITY VERBS (FR-CPM-001/006/007/008)
# =============================================================================

func test_shared_charge_pool_between_players():
	var coop := CoopSession.new()
	coop.drop_in(2, Vector2(200, 540))
	assert_eq(coop.shared_charges, 0, "starts empty")
	assert_true(coop.bank_charge(), "P1 banks a Charge into shared pool")
	assert_eq(coop.shared_charges, 1, "pool now has 1 Charge")
	assert_true(coop.spend_charge(), "P2 spends Charge from shared pool")
	assert_eq(coop.shared_charges, 0, "pool decremented to 0")
	assert_false(coop.spend_charge(), "cannot spend when empty")


func test_proximity_verbs_linked_attack_deflect_and_deathblow_handoff():
	var coop := CoopSession.new()
	coop.drop_in(2, Vector2(240, 540))

	# Linked Attack: both players hit same target within 0.5s
	assert_false(coop.register_hit(1, 42, 10.0), "first hit arms the link window")
	assert_false(coop.register_hit(1, 42, 10.2), "same player does not self-link")
	assert_true(coop.register_hit(2, 42, 10.35), "partner hit within 0.5s triggers Linked Attack")
	assert_false(coop.register_hit(1, 99, 12.0), "new target after window resets")
	assert_false(coop.register_hit(2, 99, 12.7), "hit outside 0.5s window does not link")

	# Linked Deflect: both players parry within 0.5s and 300px
	assert_false(coop.register_parry(1, Vector2(500, 540), 20.0), "first parry arms deflect window")
	assert_true(coop.register_parry(2, Vector2(620, 540), 20.3), "nearby partner parry triggers Linked Deflect")
	assert_false(coop.register_parry(1, Vector2(100, 540), 30.0), "reset deflect window")
	assert_false(coop.register_parry(2, Vector2(900, 540), 30.2), "far partner parry (>300px) does not link")

	# Deathblow Handoff: P1 Breaks enemy, P2 executes Deathblow
	coop.register_break(1, 77)
	assert_false(coop.is_deathblow_handoff(1, 77), "self-finishing is not a handoff")
	assert_true(coop.is_deathblow_handoff(2, 77), "partner finishing P1's Break is a Deathblow handoff")


# =============================================================================
# DOWNED & 3s CHANNEL REVIVE (FR-REV-001..004)
# =============================================================================

func test_downed_bleedout_and_three_second_channel_revive():
	var coop := CoopSession.new()
	coop.drop_in(2, Vector2(200, 540))

	coop.mark_downed(2)
	assert_true(coop.is_downed(2), "P2 enters downed state (10s window)")
	assert_almost_eq(coop.downed_timer(2), 10.0, 0.01, "10s downed window")

	# Channel revive for 2.0s (incomplete), then 1.1s more -> revived!
	assert_eq(coop.tick_revive(2, 2.0, true, true), "channeling", "2s channel in progress")
	assert_true(coop.is_downed(2), "still downed before 3s")
	assert_eq(coop.tick_revive(2, 1.1, true, true), "revived", "3s channel completes revive (FR-REV-002)")
	assert_false(coop.is_downed(2), "P2 is back up")

	# Leaving downed player unrevived for >10s causes bleedout
	coop.mark_downed(2)
	assert_eq(coop.tick_revive(2, 10.1, false, false), "bled_out", "bleeds out after 10s without revive")


# =============================================================================
# ECS MULTI-PLAYER ISOLATION & NEAREST-PLAYER TARGETING
# =============================================================================

func test_input_system_does_not_overwrite_non_local_player_input():
	var ecs = _make_ecs()
	var sys := InputSystem.new()
	ecs.register_system(sys)

	var p2 = ecs.create_entity()
	var inp := Components.input_state()
	inp["is_local"] = false
	inp.move_direction = 1.0
	inp.attack_light = true
	ecs.add_component(p2, "input_state", inp)
	ecs.add_component(p2, "tag_player", Components.tag_player())

	sys.process(0.016)
	assert_almost_eq(inp.move_direction, 1.0, 0.001, "non-local P2 move_direction preserved")
	assert_true(inp.attack_light, "non-local P2 attack_light preserved")


func test_ai_and_boss_target_nearest_living_player():
	var ecs = _make_ecs()
	var ai_sys := AISystem.new()
	var boss_sys := BossSystem.new()
	ecs.register_system(ai_sys)
	ecs.register_system(boss_sys)

	var p1 = ecs.create_entity()
	ecs.add_component(p1, "position", Components.position(0, 0))
	ecs.add_component(p1, "health", Components.health(100))
	ecs.add_component(p1, "tag_player", Components.tag_player())

	var p2 = ecs.create_entity()
	ecs.add_component(p2, "position", Components.position(500, 0))
	ecs.add_component(p2, "health", Components.health(100))
	ecs.add_component(p2, "tag_player", Components.tag_player())

	# Enemy sits near P2 at x=540
	var e = ecs.create_entity()
	ecs.add_component(e, "position", Components.position(540, 0))
	ecs.add_component(e, "velocity", Components.velocity())
	ecs.add_component(e, "ai", Components.ai("idle"))
	ecs.add_component(e, "enemy", Components.enemy("ronin_drone"))
	ai_sys.process(0.016)
	assert_eq(ecs.get_component(e, "ai").target_entity, p2,
		"AISystem detects and targets closer Player 2 instead of hardcoded players[0]")

	# Boss sits at x=450 (closer to P2 on its right at x=500 than P1 on its left at x=0)
	var b = ecs.create_entity()
	ecs.add_component(b, "position", Components.position(450, 0))
	ecs.add_component(b, "velocity", Components.velocity())
	ecs.add_component(b, "health", Components.health(320))
	ecs.add_component(b, "weapon", Components.weapon())
	ecs.add_component(b, "boss", Components.boss("Crimson Ronin"))
	boss_sys.process(0.016)
	assert_eq(ecs.get_component(b, "boss").facing, 1,
		"BossSystem faces closer Player 2 (+1) rather than distant Player 1 (-1)")


# =============================================================================
# FR-HUD-009: PARTNER STATUS WIDGET
# =============================================================================

func test_hud_partner_status_shows_in_coop_and_hides_on_drop_out():
	var hud = HudScene.instantiate()
	add_child_autofree(hud)
	var partner = hud.find_child("PartnerStatus", true, false)
	assert_not_null(partner, "HUD builds a PartnerStatus widget (FR-HUD-009)")
	assert_false(partner.visible, "PartnerStatus starts hidden in solo")

	GameEvents.coop_partner_updated.emit(75, 100, false)
	assert_true(partner.visible, "PartnerStatus becomes visible when partner updates")
	assert_true(partner.text.contains("75"), "PartnerStatus displays partner HP")

	GameEvents.coop_partner_updated.emit(0, 100, true)
	assert_true(partner.text.to_upper().contains("DOWN"), "PartnerStatus flags DOWNED partner")

	GameEvents.coop_partner_left.emit()
	assert_false(partner.visible, "PartnerStatus hides when partner drops out")
