extends GutTest
## Frozen boss frame-data fairness and Boss Gauntlet arena/scoring invariants.

const ECSScript = preload("res://scripts/ecs/ecs.gd")


func _make_ecs() -> Node:
	var ecs = ECSScript.new()
	add_child_autofree(ecs)
	return ecs


# =============================================================================
# BOSS FRAME DATA & COMBAT FAIRNESS
# =============================================================================

func test_all_four_bosses_respect_telegraph_and_unblockable_dodge_windows():
	var dodge := Components.dodge()
	var dodge_iframes: float = dodge.i_frame_end - dodge.i_frame_start
	assert_almost_eq(dodge_iframes, 0.20, 0.001, "player dodge i-frame budget is 0.20s")

	for kind in BossRegistry.all_boss_kinds():
		var cfg := BossRegistry.get_config(kind)
		for phase in range(1, int(cfg.max_phases) + 1):
			var pool := BossSystem.patterns_for(kind, phase)
			assert_gt(pool.size(), 0, "%s phase %d has patterns" % [kind, phase])
			for pat in pool:
				var spec := BossSystem.pattern_spec(pat)
				assert_gte(float(spec.telegraph), 0.40,
					"%s p%d '%s' telegraph >= 0.40s" % [kind, phase, pat])
				if spec.get("unblockable", false):
					assert_lte(float(spec.active), dodge_iframes + 0.0001,
						"%s p%d unblockable '%s' active <= 0.20s dodge i-frames" % [kind, phase, pat])


func test_boss_facing_locks_during_attack_and_tracks_outside_attack():
	var ecs = _make_ecs()
	var boss_sys := BossSystem.new()
	ecs.register_system(boss_sys)

	var p = ecs.create_entity()
	ecs.add_component(p, "position", Components.position(0.0, 0.0))
	ecs.add_component(p, "tag_player", Components.tag_player())

	var b = ecs.create_entity()
	ecs.add_component(b, "position", Components.position(100.0, 0.0))
	ecs.add_component(b, "velocity", Components.velocity())
	ecs.add_component(b, "health", Components.health(320))
	ecs.add_component(b, "weapon", Components.weapon(22, 0.5))
	var en = Components.enemy("crimson_ronin")
	ecs.add_component(b, "enemy", en)
	var bc = Components.boss("Crimson Ronin")
	bc.state = "telegraph"
	bc.pattern = "slash"
	bc.state_timer = 0.01
	ecs.add_component(b, "boss", bc)

	# Player is left of boss -> boss faces -1 and enters attack.
	boss_sys.process(0.02)
	assert_eq(bc.state, "attack")
	assert_eq(bc.facing, -1, "boss committed facing left on attack start")
	assert_almost_eq(ecs.get_component(b, "velocity").x, 0.0, 0.001,
		"non-lunge slash zeroes telegraph drift velocity")

	# Player dodges behind boss to x=200 while attack is active -> facing MUST stay locked at -1.
	ecs.get_component(p, "position").x = 200.0
	boss_sys.process(0.05)
	assert_eq(bc.state, "attack", "still attacking")
	assert_eq(bc.facing, -1, "boss facing stays locked during active attack")
	assert_eq(en.facing, -1, "enemy facing mirror stays locked too")

	# Once attack finishes into recover, boss tracks the player's new side.
	boss_sys.process(0.30)
	assert_eq(bc.state, "recover")
	boss_sys.process(0.016)
	assert_eq(bc.facing, 1, "boss turns to face player again after attack ends")


func test_projectile_patterns_do_not_open_simultaneous_melee_hitbox():
	for pat in ["fan_barrage", "shockwave", "barrage"]:
		var ecs = _make_ecs()
		var boss_sys := BossSystem.new()
		var proj_sys := ProjectileSystem.new()
		ecs.register_system(boss_sys)
		ecs.register_system(proj_sys)

		var p = ecs.create_entity()
		ecs.add_component(p, "position", Components.position(0.0, 0.0))
		ecs.add_component(p, "tag_player", Components.tag_player())

		var b = ecs.create_entity()
		ecs.add_component(b, "position", Components.position(200.0, 0.0))
		ecs.add_component(b, "velocity", Components.velocity())
		ecs.add_component(b, "health", Components.health(600))
		ecs.add_component(b, "weapon", Components.weapon(24, 0.5))
		var bc = Components.boss("Iron Daimyo")
		bc.kind = "iron_daimyo"
		bc.state = "telegraph"
		bc.pattern = pat
		bc.state_timer = 0.01
		ecs.add_component(b, "boss", bc)

		boss_sys.process(0.05)
		var shots: Array = ecs.get_entities_with("tag_projectile")
		for sid in shots:
			var n = ecs.get_entity_node(sid)
			if n:
				autofree(n)

		assert_eq(bc.state, "attack", "%s entered attack" % pat)
		assert_gt(shots.size(), 0, "%s spawned projectiles" % pat)
		assert_false(ecs.get_component(b, "weapon").hitbox_active,
			"%s must not open melee hitbox on same frame as projectiles" % pat)


# =============================================================================
# GAUNTLET ARENA BOUNDS, SPAWN SAFETY & BOUT CLEANUP
# =============================================================================

func test_gauntlet_arena_has_floor_plus_left_and_right_walls():
	var specs := GauntletArena.geometry_specs()
	assert_eq(specs.size(), 3, "floor + left wall + right wall")
	var has_left := false
	var has_right := false
	for geom in specs:
		var center: Vector2 = geom[0]
		var size: Vector2 = geom[1]
		if center.x <= -20.0 and size.y >= 1200.0:
			has_left = true
		if center.x >= 1300.0 and size.y >= 1200.0:
			has_right = true
	assert_true(has_left, "solid left wall prevents arena escape")
	assert_true(has_right, "solid right wall prevents arena escape")

	var lvl := GauntletArena.build_level()
	assert_eq(lvl.display_name, "Boss Gauntlet")
	assert_eq(lvl.extent_x, GauntletArena.RIGHT_WALL_X)
	assert_eq(lvl.floor_y, GauntletArena.FLOOR_Y)


func test_safe_spawn_x_clamps_and_maintains_minimum_separation():
	for player_x in [0.0, 80.0, 320.0, 640.0, 960.0, 1060.0, 1200.0, 1280.0]:
		for desired_x in [-100.0, 80.0, 320.0, 780.0, 960.0, 1060.0, 1400.0]:
			var sx := GauntletArena.safe_spawn_x(desired_x, player_x)
			assert_gte(sx, 80.0, "spawn stays inside left margin")
			assert_lte(sx, 1200.0, "spawn stays inside right margin")
			assert_gte(absf(sx - player_x), GauntletArena.MIN_SPAWN_SEPARATION - 0.001,
				"spawn %.1f keeps >=320px separation from player %.1f" % [sx, player_x])


func test_clamp_entities_and_clear_projectiles_protect_gauntlet_bouts():
	var ecs = _make_ecs()
	var ghost = ecs.create_entity()
	ecs.add_component(ghost, "position", Components.position(-120.0, 540.0))
	GauntletArena.clamp_entities(ecs, [ghost])
	assert_almost_eq(ecs.get_component(ghost, "position").x, 40.0, 0.001,
		"blinked shinobi_ghost clamped inside left arena boundary")

	ecs.get_component(ghost, "position").x = 1500.0
	GauntletArena.clamp_entities(ecs, [ghost])
	assert_almost_eq(ecs.get_component(ghost, "position").x, 1240.0, 0.001,
		"blinked shinobi_ghost clamped inside right arena boundary")

	for i in range(3):
		var pid = ecs.create_entity()
		ecs.add_component(pid, "position", Components.position(float(i * 50), 540.0))
		ecs.add_component(pid, "projectile", Components.projectile(12))
		ecs.add_component(pid, "tag_projectile", Components.tag_projectile())

	var cleared := GauntletArena.clear_projectiles(ecs)
	assert_eq(cleared, 3, "all leftover projectiles cleared between bouts")
	assert_eq(ecs.get_entities_with("tag_projectile").size(), 0, "zero stray shots remain")


# =============================================================================
# BOSS GAUNTLET SCORING CLAMP, BANNERS & 4-BOUT ATTRITION
# =============================================================================

func test_gauntlet_score_clamps_negative_time_and_formats_banners():
	var neg := BossGauntlet.compute_score(-45.0, 0, 0, 0)
	var zero := BossGauntlet.compute_score(0.0, 0, 0, 0)
	assert_eq(neg.score, zero.score, "negative elapsed time cannot inflate score above 0s bonus")
	assert_almost_eq(neg.time, 0.0, 0.001, "negative elapsed time clamped to 0.0")

	var g := BossGauntlet.new()
	g.start()
	assert_false(g.heals_between_bouts(), "no heals between bouts")
	assert_true(g.carries_charges(), "banked Charges carry across bouts")
	g.tick(120.0)
	g.record_parry()
	g.record_break()
	var s1 := g.advance_bout(71, 2)
	assert_eq(s1.hp, 71, "HP carries unhealed")
	assert_eq(s1.charges, 2, "Charges carry")

	# Defeat banner on Bout 2/4
	g.fail_run()
	var defeat := g.format_defeat_banner()
	assert_true(defeat.contains("GAUNTLET DEFEAT"), "defeat banner header")
	assert_true(defeat.contains("BOUT 2/4"), "defeat banner reports active bout")

	# Full 4-bout clear banner
	g.start()
	g.tick(150.0)
	for _i in range(25):
		g.record_parry()
	for _i in range(6):
		g.record_break()
	for _i in range(4):
		g.advance_bout(40, 3)
	var clear := g.format_clear_banner()
	assert_true(clear.contains("GAUNTLET CLEAR"), "clear banner header")
	assert_true(clear.contains("RANK S"), "high-skill clear earns S rank banner")

	var vic_screen := ScreenManager.screen_text_with_banner(GameState.State.VICTORY, 3, clear)
	assert_true(vic_screen.contains("VICTORY") and vic_screen.contains("GAUNTLET CLEAR"),
		"ScreenManager displays Gauntlet Clear summary visibly on VICTORY overlay")
	var def_screen := ScreenManager.screen_text_with_banner(GameState.State.GAME_OVER, 0, defeat)
	assert_true(def_screen.contains("DEFEAT") and def_screen.contains("GAUNTLET DEFEAT"),
		"ScreenManager displays Gauntlet Defeat summary visibly on DEFEAT overlay")


func test_multi_enemy_safe_spawn_x_avoids_overlap_when_flipped():
	for player_x in [810.0, 1000.0, 320.0, 470.0]:
		var s1 := GauntletArena.safe_spawn_x(1020.0, player_x, [])
		var s2 := GauntletArena.safe_spawn_x(820.0, player_x, [s1])
		assert_gte(absf(s1 - player_x), GauntletArena.MIN_SPAWN_SEPARATION - 0.001)
		assert_gte(absf(s2 - player_x), GauntletArena.MIN_SPAWN_SEPARATION - 0.001)
		assert_gte(absf(s1 - s2), 80.0,
			"Bout 2/3 boss (%.1f) and add (%.1f) do not stack for player_x=%.1f" % [s1, s2, player_x])


func test_derive_clip_preserves_run_fallback_for_enemy_attack_type():
	var clip := AnimationSystem.derive_clip(
		{"x": 520.0, "y": 0.0},
		{"on_ground": true},
		{"is_attacking": true, "attack_type": "enemy"},
		{},
		{}
	)
	assert_eq(clip, "run", "lunging enemy/boss with attack_type='enemy' preserves run fallback")
