extends GutTest
## Frozen acceptance oracle for Wolf Zero PR 2A: Boss Gauntlet (§2.11 FR-GNT-001..015).

const Main = preload("res://scripts/main/main.gd")
const GameStateScript = preload("res://scripts/autoload/game_state.gd")

const KNOWN_ENEMIES := [
	"ronin_drone",
	"cyber_ashigaru",
	"oni_mech",
	"elite_oni",
	"shinobi_ghost",
	"tech_priest",
]


func test_gauntlet_bouts_cover_all_four_bosses_with_reuse_only():
	var bouts := BossGauntlet.bouts()
	assert_eq(bouts.size(), 4, "Gauntlet runs all four campaign bosses in sequence")
	var expected_bosses := ["crimson_ronin", "oni_warlord", "geisha_network", "iron_daimyo"]
	for i in range(4):
		var bout: Dictionary = bouts[i]
		assert_true(bout.has("name") and bout.has("enemies"), "bout %d has name and enemies" % i)
		var saw_boss := false
		for spec in bout.enemies:
			var kind: String = spec[0]
			var valid: bool = BossRegistry.is_boss(kind) or KNOWN_ENEMIES.has(kind)
			assert_true(valid, "Gauntlet reuses campaign roster only (FR-GNT-009): %s" % kind)
			if kind == expected_bosses[i]:
				saw_boss = true
		assert_true(saw_boss, "bout %d features %s" % [i, expected_bosses[i]])


func test_gauntlet_flow_no_heals_and_charges_carry_between_bouts():
	var g := BossGauntlet.new()
	g.start()
	assert_true(g.active, "Gauntlet starts active")
	assert_eq(g.current_bout, 0, "starts at bout 0")
	assert_false(g.heals_between_bouts(), "no heals between fights (FR-GNT-004)")
	assert_true(g.carries_charges(), "banked Charges carry over between fights (FR-GNT-005)")

	var hp_before := 62
	var charges_before := 2
	g.tick(18.5)
	g.record_parry()
	g.record_parry()
	g.record_parry()
	g.record_break()
	var next_state := g.advance_bout(hp_before, charges_before)
	assert_eq(g.current_bout, 1, "advanced to bout 1")
	assert_eq(next_state.hp, 62, "HP is NOT restored between bouts")
	assert_eq(next_state.charges, 2, "banked Charges carry over intact")
	assert_false(g.completed, "not finished after bout 0")

	g.advance_bout(50, 3)
	g.advance_bout(40, 1)
	var final_state := g.advance_bout(35, 2)
	assert_true(g.completed, "completing bout 3 finishes the Gauntlet")
	assert_false(g.active, "run ends when completed")
	assert_true(final_state.completed, "advance_bout reports completion")


func test_gauntlet_scoring_rewards_speed_parries_and_clean_defence():
	var strong := BossGauntlet.compute_score(180.0, 24, 6, 1)
	var sloppy := BossGauntlet.compute_score(420.0, 3, 1, 18)
	assert_gt(strong.score, sloppy.score, "faster + higher parry/break + fewer hits scores higher")
	assert_gt(strong.defence_ratio, sloppy.defence_ratio, "defence ratio reflects parries vs hits")
	assert_true(strong.rank in ["S", "A"], "strong run earns S or A rank")
	assert_true(sloppy.rank in ["B", "C"], "sloppy run earns lower rank")


func test_gauntlet_defeat_ends_run_with_no_continue():
	var g := BossGauntlet.new()
	g.start()
	g.tick(45.0)
	g.fail_run()
	assert_false(g.active, "losing all lives ends the Gauntlet (FR-GNT-012)")
	assert_false(g.completed, "failed run is not marked completed")


func test_gauntlet_unlock_and_leaderboard_persistence_in_game_state():
	var state = GameStateScript.new()
	autofree(state)
	assert_false(state.gauntlet_unlocked, "Gauntlet starts locked until 1 campaign boss is defeated")
	state.unlock_gauntlet()
	assert_true(state.gauntlet_unlocked, "defeating a campaign boss unlocks Boss Gauntlet (FR-GNT-011)")

	state.record_gauntlet_run({"score": 5000, "time": 240.0, "parries": 15, "breaks": 4, "hits_taken": 3, "rank": "A"})
	state.record_gauntlet_run({"score": 8200, "time": 175.0, "parries": 28, "breaks": 7, "hits_taken": 0, "rank": "S"})
	state.record_gauntlet_run({"score": 3100, "time": 350.0, "parries": 6, "breaks": 2, "hits_taken": 12, "rank": "C"})

	assert_eq(state.gauntlet_leaderboard.size(), 3, "leaderboard stores runs")
	assert_eq(state.gauntlet_leaderboard[0].score, 8200, "highest score ranks first")
	assert_eq(state.gauntlet_leaderboard[2].score, 3100, "lowest score ranks last")

	# Round-trip serialization through save dict without touching user://
	var saved: Dictionary = state.to_save_dict()
	var restored = GameStateScript.new()
	autofree(restored)
	restored.apply_save_dict(saved)
	assert_true(restored.gauntlet_unlocked, "gauntlet_unlocked persists in save data")
	assert_eq(restored.gauntlet_leaderboard.size(), 3, "leaderboard persists in save data")
	assert_eq(restored.gauntlet_leaderboard[0].rank, "S", "top rank survives round-trip")
