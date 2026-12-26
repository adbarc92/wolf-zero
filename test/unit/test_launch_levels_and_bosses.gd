extends GutTest
## Frozen acceptance oracle for Wolf Zero PR 1:
## - Cleanup (§9.3 ronin_drone, §9.4 dead files, §9.10 no Skill Points UI, DodgeSystem/ProjectileSystem fixes)
## - BossRegistry + Boss 3 (Geisha Network) + Boss 4 (Iron Daimyo, 3-phase final boss)
## - Levels 3-6 (ADR 0003 full 6-level campaign)

const Main = preload("res://scripts/main/main.gd")
const ECSScript = preload("res://scripts/ecs/ecs.gd")
const HudScene = preload("res://scenes/ui/hud.tscn")

const EXPLICIT_ENEMIES := [
	"ronin_drone",
	"cyber_ashigaru",
	"oni_mech",
	"elite_oni",
	"shinobi_ghost",
	"tech_priest",
]

const LAUNCH_BOSSES := [
	"crimson_ronin",
	"oni_warlord",
	"geisha_network",
	"iron_daimyo",
]


func _make_ecs() -> Node:
	var ecs = ECSScript.new()
	add_child_autofree(ecs)
	return ecs


# =============================================================================
# CLEANUP & BUGFIXES
# =============================================================================

func test_ronin_drone_is_an_explicit_archetype():
	var drone := Main.archetype("ronin_drone")
	var unknown := Main.archetype("__bogus_unknown_kind__")
	assert_gte(drone.health, 45, "ronin_drone has tuned health")
	assert_gte(drone.damage, 16, "ronin_drone keeps lethal damage")
	assert_ne(drone, unknown, "ronin_drone no longer silently falls through to unknown default")


func test_dead_legacy_scripts_removed():
	assert_false(FileAccess.file_exists("res://scripts/entities/entity_factory.gd"),
		"unused entity_factory.gd deleted")
	assert_false(FileAccess.file_exists("res://scripts/ui/win_label.gd"),
		"unused win_label.gd deleted")


func test_dodge_system_handles_entity_without_health_component():
	var ecs = _make_ecs()
	var sys := DodgeSystem.new()
	ecs.register_system(sys)
	var e = ecs.create_entity()
	var d = Components.dodge()
	d.dodge_cooldown = 0.05
	ecs.add_component(e, "dodge", d)
	var inp = Components.input_state()
	inp.dodge_pressed = false
	ecs.add_component(e, "input_state", inp)

	sys.process(0.1)
	assert_eq(typeof(d.dodge_cooldown), TYPE_FLOAT, "cooldown clamp preserves float type")
	assert_almost_eq(d.dodge_cooldown, 0.0, 0.001, "cooldown floors at 0.0")

	inp.dodge_pressed = true
	sys.process(0.05)
	assert_true(d.is_dodging, "dodge starts cleanly without a health component")
	inp.dodge_pressed = false
	sys.process(0.35)
	assert_false(d.is_dodging, "dodge finishes cleanly without crashing on null health")


func test_projectile_parry_marks_connected_and_grants_momentum():
	var ecs = _make_ecs()
	var mom_sys := MomentumSystem.new()
	var proj_sys := ProjectileSystem.new()
	ecs.register_system(mom_sys)
	ecs.register_system(proj_sys)

	var p = ecs.create_entity()
	ecs.add_component(p, "position", Components.position(100, 0))
	ecs.add_component(p, "health", Components.health(100))
	ecs.add_component(p, "momentum", Components.momentum())
	var pr = Components.parry()
	pr.is_parrying = true
	pr.connected = false
	ecs.add_component(p, "parry", pr)
	ecs.add_component(p, "tag_player", Components.tag_player())

	var pid = proj_sys.spawn(Vector2(95, 0), 1, "enemy", 12)
	var pnode = ecs.get_entity_node(pid)
	if pnode:
		autofree(pnode)
	proj_sys.process(0.016)

	assert_true(pr.connected, "parrying a projectile marks the parry window connected (no whiff penalty)")
	assert_gt(ecs.get_component(p, "momentum").current, 0.0,
		"parrying a projectile awards Momentum")
	assert_eq(ecs.get_component(pid, "projectile").team, "player",
		"reflected projectile flips to player team")


func test_hud_has_no_stale_thresholds_or_skill_points_and_renders_messages():
	var hud = HudScene.instantiate()
	add_child_autofree(hud)
	assert_null(hud.find_child("MomentumThresholds", true, false),
		"stale 25/50/75 MomentumThresholds removed after ADR 0001")
	assert_null(hud.find_child("SkillPointsLabel", true, false),
		"no Skill Points label at launch (§9.10)")
	assert_null(hud.find_child("XpBar", true, false),
		"no XP bar at launch (§9.10)")

	GameEvents.ui_show_message.emit("Rust Pagodas", 1.5)
	var banner = hud.find_child("MessageBanner", true, false)
	assert_not_null(banner, "HUD creates a MessageBanner for ui_show_message")
	assert_true(banner.visible, "banner is visible while active")
	assert_eq(banner.text, "Rust Pagodas", "banner shows emitted message text")


# =============================================================================
# BOSS REGISTRY & MULTI-PHASE BOSSES (3 & 4)
# =============================================================================

func test_boss_registry_covers_all_four_launch_bosses():
	for kind in LAUNCH_BOSSES:
		assert_true(BossRegistry.is_boss(kind), "%s registered as boss" % kind)
		var cfg := BossRegistry.get_config(kind)
		assert_gt(cfg.hp, 250, "%s has boss-scale HP" % kind)
		assert_gt(cfg.dmg, 15, "%s has boss damage" % kind)
		assert_gte(cfg.max_phases, 2, "%s has at least 2 phases" % kind)
		assert_ne(cfg.name, "", "%s has display name" % kind)
	assert_eq(BossRegistry.get_config("iron_daimyo").max_phases, 3,
		"Iron Daimyo is a 3-phase final boss")
	for kind in EXPLICIT_ENEMIES:
		assert_false(BossRegistry.is_boss(kind), "%s is not a boss" % kind)


func test_three_phase_math_and_deathblow_progression():
	assert_eq(BossSystem.phase_for_hp(600, 600, 3), 1)
	assert_eq(BossSystem.phase_for_hp(401, 600, 3), 1)
	assert_eq(BossSystem.phase_for_hp(400, 600, 3), 2)
	assert_eq(BossSystem.phase_for_hp(201, 600, 3), 2)
	assert_eq(BossSystem.phase_for_hp(200, 600, 3), 3)
	assert_eq(BossSystem.phase_for_hp(1, 600, 3), 3)

	assert_eq(BossSystem.deathblow_health(1, 600, 3), 400, "phase 1 deathblow -> phase 2 top")
	assert_eq(BossSystem.deathblow_health(2, 600, 3), 200, "phase 2 deathblow -> phase 3 top")
	assert_eq(BossSystem.deathblow_health(3, 600, 3), 0, "phase 3 deathblow kills")


func test_geisha_network_distinct_patterns_and_projectile_barrage():
	var p1 := BossSystem.patterns_for("geisha_network", 1)
	var p2 := BossSystem.patterns_for("geisha_network", 2)
	assert_gt(p1.size(), 1, "Geisha Network has multiple phase 1 patterns")
	assert_gt(p2.size(), p1.size(), "Geisha Network expands pattern pool in phase 2")
	assert_true(p1.has("fan_barrage") or p2.has("fan_barrage"),
		"Geisha Network uses ranged fan_barrage pattern")
	assert_true(p2.has("perilous"), "Geisha Network uses perilous attacks in phase 2")

	var ecs = _make_ecs()
	var boss_sys := BossSystem.new()
	var proj_sys := ProjectileSystem.new()
	ecs.register_system(boss_sys)
	ecs.register_system(proj_sys)

	var p = ecs.create_entity()
	ecs.add_component(p, "position", Components.position(0, 0))
	ecs.add_component(p, "tag_player", Components.tag_player())

	var b = ecs.create_entity()
	ecs.add_component(b, "position", Components.position(200, 0))
	ecs.add_component(b, "velocity", Components.velocity())
	ecs.add_component(b, "health", Components.health(380))
	ecs.add_component(b, "weapon", Components.weapon(20, 0.5))
	var bc = Components.boss("Geisha Network")
	bc.kind = "geisha_network"
	bc.state = "telegraph"
	bc.pattern = "fan_barrage"
	bc.state_timer = 0.05
	ecs.add_component(b, "boss", bc)

	boss_sys.process(0.1)
	var shots: Array = ecs.get_entities_with("tag_projectile")
	for sid in shots:
		var snode = ecs.get_entity_node(sid)
		if snode:
			autofree(snode)
	assert_eq(bc.state, "attack", "Geisha Network enters attack state")
	assert_gt(shots.size(), 0,
		"fan_barrage spawns enemy projectiles for the player to parry or dodge")


func test_iron_daimyo_three_phase_deathblow_and_distinct_patterns():
	var p1 := BossSystem.patterns_for("iron_daimyo", 1)
	var p2 := BossSystem.patterns_for("iron_daimyo", 2)
	var p3 := BossSystem.patterns_for("iron_daimyo", 3)
	assert_gte(p1.size(), 2, "Iron Daimyo phase 1 has >= 2 patterns")
	assert_ne(p1, p2, "Iron Daimyo phase 2 shifts pattern pool")
	assert_ne(p2, p3, "Iron Daimyo phase 3 shifts pattern pool")
	assert_true(p3.has("perilous"), "Iron Daimyo phase 3 includes perilous attacks")

	var ecs = _make_ecs()
	var mom_sys := MomentumSystem.new()
	var boss_sys := BossSystem.new()
	var combat := CombatSystem.new()
	ecs.register_system(mom_sys)
	ecs.register_system(boss_sys)
	ecs.register_system(combat)

	var p = ecs.create_entity()
	ecs.add_component(p, "position", Components.position(0, 0))
	ecs.add_component(p, "velocity", Components.velocity())
	ecs.add_component(p, "collision", Components.collision(32, 64))
	ecs.add_component(p, "health", Components.health(100))
	ecs.add_component(p, "momentum", Components.momentum())
	ecs.add_component(p, "input_state", Components.input_state())
	var w = Components.weapon(15, 0.25)
	ecs.add_component(p, "weapon", w)
	ecs.add_component(p, "tag_player", Components.tag_player())

	var b = ecs.create_entity()
	ecs.add_component(b, "position", Components.position(20, 0))
	ecs.add_component(b, "velocity", Components.velocity())
	ecs.add_component(b, "collision", Components.collision(32, 64))
	ecs.add_component(b, "health", Components.health(600))
	ecs.add_component(b, "momentum", Components.enemy_momentum())
	var bc = Components.boss("Iron Daimyo")
	bc.kind = "iron_daimyo"
	bc.max_phases = 3
	ecs.add_component(b, "boss", bc)
	ecs.add_component(b, "tag_enemy", Components.tag_enemy())

	# Deathblow 1: phase 1 -> phase 2
	mom_sys.spend_momentum(b, 999.0)
	w.hitbox_active = true
	combat.process(0.016)
	boss_sys.process(0.016)
	assert_eq(ecs.get_component(b, "health").current, 400, "1st Deathblow drops Iron Daimyo to 400 HP")
	assert_eq(bc.phase, 2, "Iron Daimyo advances to phase 2")

	# Deathblow 2: phase 2 -> phase 3
	mom_sys.spend_momentum(b, 999.0)
	w.hitbox_active = true
	combat.process(0.016)
	boss_sys.process(0.016)
	assert_eq(ecs.get_component(b, "health").current, 200, "2nd Deathblow drops Iron Daimyo to 200 HP")
	assert_eq(bc.phase, 3, "Iron Daimyo advances to phase 3")

	# Deathblow 3: phase 3 -> dead
	watch_signals(combat)
	mom_sys.spend_momentum(b, 999.0)
	w.hitbox_active = true
	combat.process(0.016)
	assert_eq(ecs.get_component(b, "health").current, 0, "3rd Deathblow defeats Iron Daimyo")
	assert_signal_emitted(combat, "entity_died")


# =============================================================================
# LEVELS 3-6 STRUCTURAL & CONTENT INVARIANTS
# =============================================================================

func test_all_six_levels_are_valid_and_distinct():
	var seen_names := {}
	for id in Levels.order():
		var lvl := Levels.create(id)
		assert_not_null(lvl, "%s creates cleanly" % id)
		assert_false(seen_names.has(lvl.display_name),
			"%s has a unique Neo-Edo display_name (%s)" % [id, lvl.display_name])
		seen_names[lvl.display_name] = true
		assert_gt(lvl.extent_x, lvl.goal_x, "%s extent > goal" % id)
		assert_gt(lvl.goal_x, lvl.spawn.x, "%s goal > spawn" % id)
		assert_gte(lvl.platforms().size(), 5, "%s has floor + elevated platforms" % id)

		var arenas := lvl.arenas()
		assert_gte(arenas.size(), 4, "%s has at least 4 arenas" % id)
		var prev_x := -1.0
		for a in arenas:
			assert_gt(a.trigger_x, prev_x, "%s arena triggers strictly increase" % id)
			assert_lt(a.trigger_x, lvl.goal_x, "%s arena triggers precede goal" % id)
			assert_lte(a.checkpoint.x, a.trigger_x, "%s checkpoint precedes trigger" % id)
			assert_gt(a.enemies.size(), 0, "%s arena has enemies" % id)
			for spec in a.enemies:
				var kind: String = spec[0]
				var known: bool = BossRegistry.is_boss(kind) or EXPLICIT_ENEMIES.has(kind)
				assert_true(known, "%s references only valid known enemy/boss types (%s)" % [id, kind])
			prev_x = a.trigger_x


func test_level_three_climaxes_with_geisha_network():
	var arenas := Levels.create("level_three").arenas()
	var last = arenas[arenas.size() - 1]
	var has_geisha := false
	for spec in last.enemies:
		if spec[0] == "geisha_network":
			has_geisha = true
	assert_true(has_geisha, "Level 3 final arena features Boss 3: Geisha Network")


func test_level_six_climaxes_with_iron_daimyo():
	var lvl := Levels.create("level_six")
	var arenas := lvl.arenas()
	var last = arenas[arenas.size() - 1]
	var has_daimyo := false
	for spec in last.enemies:
		if spec[0] == "iron_daimyo":
			has_daimyo = true
	assert_true(has_daimyo, "Level 6 final arena features Boss 4: Iron Daimyo")
	assert_gte(lvl.platforms().size(), 8, "Level 6 Daimyo Tower has multi-level platform combat")
