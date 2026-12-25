extends SceneTree
## Frozen Neon perf-audit 10x-100x stress benchmark oracle for Wolf Zero.
## Run: godot --headless --path . -s res://test/bench_neon_perf_oracle.gd

const SYSTEM_QUERIES: Array = [
	["input_state", "tag_player"],
	["momentum"],
	["ai", "position"],
	["boss", "position"],
	["parry", "input_state"],
	["platformer", "velocity", "collision", "input_state"],
	["dodge", "velocity", "input_state"],
	["position", "velocity"],
	["echo_data"],
	["weapon", "health"],
	["projectile", "position"],
	["health"],
	["sprite", "position"],
]

## Ratchet ceilings (ms) and deterministic digests locked after Neon perf-audit.
## Baseline before audit: ecs=572.88ms, sim=504.97ms, echo=70.28ms (total 1148.13ms).
## Post-audit verified:   ecs=35.77ms (16.0x), sim=115.91ms (4.4x), echo=39.24ms (1.8x).
const CEILING_ECS_MS := 120.0
const CEILING_SIM_MS := 300.0
const CEILING_ECHO_MS := 120.0
const EXPECTED_ECS_DIGEST := 636400
const EXPECTED_SIM_DIGEST := 1036
const EXPECTED_ECHO_DIGEST := 18163799

var _ran := false
var _ecs_script: GDScript
var _components: GDScript
var _input_sys_script: GDScript
var _mom_sys_script: GDScript
var _ai_sys_script: GDScript
var _boss_sys_script: GDScript
var _combat_sys_script: GDScript
var _echo_sys_script: GDScript


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true

	_ecs_script = load("res://scripts/ecs/ecs.gd")
	_components = load("res://scripts/ecs/components.gd")
	_input_sys_script = load("res://scripts/ecs/systems/input_system.gd")
	_mom_sys_script = load("res://scripts/ecs/systems/momentum_system.gd")
	_ai_sys_script = load("res://scripts/ecs/systems/ai_system.gd")
	_boss_sys_script = load("res://scripts/ecs/systems/boss_system.gd")
	_combat_sys_script = load("res://scripts/ecs/systems/combat_system.gd")
	_echo_sys_script = load("res://scripts/ecs/systems/echo_system.gd")

	var r1 := _bench_ecs_queries()
	var r2 := _bench_sim_pipeline()
	var r3 := _bench_echo_recording()

	var total_ms: float = r1.ms + r2.ms + r3.ms
	print("PERF_ORACLE_JSON:" + JSON.stringify({
		"ecs_queries_500x300_ms": snappedf(r1.ms, 0.01),
		"ecs_digest": r1.digest,
		"sim_pipeline_120x120_ms": snappedf(r2.ms, 0.01),
		"sim_digest": r2.digest,
		"echo_record_1800_ms": snappedf(r3.ms, 0.01),
		"echo_digest": r3.digest,
		"total_ms": snappedf(total_ms, 0.01),
	}))

	var failed := false
	if r1.digest != EXPECTED_ECS_DIGEST:
		push_error("DIGEST DRIFT ecs_queries: %d != %d" % [r1.digest, EXPECTED_ECS_DIGEST])
		failed = true
	if r2.digest != EXPECTED_SIM_DIGEST:
		push_error("DIGEST DRIFT sim_pipeline: %d != %d" % [r2.digest, EXPECTED_SIM_DIGEST])
		failed = true
	if r3.digest != EXPECTED_ECHO_DIGEST:
		push_error("DIGEST DRIFT echo_record: %d != %d" % [r3.digest, EXPECTED_ECHO_DIGEST])
		failed = true
	if r1.ms > CEILING_ECS_MS:
		push_error("PERF REGRESSION ecs_queries: %.2fms > %.2fms" % [r1.ms, CEILING_ECS_MS])
		failed = true
	if r2.ms > CEILING_SIM_MS:
		push_error("PERF REGRESSION sim_pipeline: %.2fms > %.2fms" % [r2.ms, CEILING_SIM_MS])
		failed = true
	if r3.ms > CEILING_ECHO_MS:
		push_error("PERF REGRESSION echo_record: %.2fms > %.2fms" % [r3.ms, CEILING_ECHO_MS])
		failed = true
	quit(1 if failed else 0)
	return true


func _bench_ecs_queries() -> Dictionary:
	var t0 := Time.get_ticks_usec()
	var ecs = _ecs_script.new()
	ecs.register_system(_input_sys_script.new())
	ecs.register_system(_mom_sys_script.new())
	ecs.register_system(_ai_sys_script.new())
	ecs.register_system(_boss_sys_script.new())
	ecs.register_system(_combat_sys_script.new())
	ecs.register_system(_echo_sys_script.new())

	var created: Array[int] = []
	for i in range(500):
		var e: int = ecs.create_entity()
		created.append(e)
		ecs.add_component(e, "position", _components.position(float(i * 10), 540.0))
		ecs.add_component(e, "velocity", _components.velocity())
		ecs.add_component(e, "sprite", _components.sprite())
		if i < 2:
			ecs.add_component(e, "tag_player", _components.tag_player())
			ecs.add_component(e, "input_state", _components.input_state())
			ecs.add_component(e, "health", _components.health(100))
			ecs.add_component(e, "weapon", _components.weapon())
			ecs.add_component(e, "momentum", _components.momentum())
			ecs.add_component(e, "parry", _components.parry())
			ecs.add_component(e, "dodge", _components.dodge())
			ecs.add_component(e, "platformer", _components.platformer())
			ecs.add_component(e, "collision", _components.collision())
			ecs.add_component(e, "echo_data", _components.echo_data())
		elif i < 202:
			ecs.add_component(e, "tag_enemy", _components.tag_enemy())
			ecs.add_component(e, "ai", _components.ai("idle"))
			ecs.add_component(e, "enemy", _components.enemy("ronin_drone"))
			ecs.add_component(e, "health", _components.health(50))
			ecs.add_component(e, "weapon", _components.weapon())
			ecs.add_component(e, "momentum", _components.enemy_momentum())
			ecs.add_component(e, "collision", _components.collision())
		elif i < 302:
			ecs.add_component(e, "projectile", _components.projectile(12))
			ecs.add_component(e, "tag_projectile", _components.tag_projectile())

	var typed_queries: Array = []
	for q in SYSTEM_QUERIES:
		var arr: Array[String] = []
		arr.assign(q)
		typed_queries.append(arr)

	var digest: int = 0
	for _tick in range(300):
		for q in typed_queries:
			digest += ecs.get_entities_with_all(q).size()
		digest += ecs.get_entities_with("tag_enemy").size()
		digest += ecs.get_entities_with("tag_player").size()
		if ecs.get_system(_mom_sys_script) != null:
			digest += 1
		if ecs.entity_exists(created[499]):
			digest += 1

	for i in range(400, 500):
		ecs.destroy_entity(created[i])
	digest += ecs.get_entities_with("position").size()

	# Verify warmed pair + multi-component cache invalidation and exact membership
	var pair_q: Array[String] = ["ai", "position"]
	var tri_q: Array[String] = ["platformer", "velocity", "collision", "input_state"]
	var before_pair: Array[int] = ecs.get_entities_with_all(pair_q)
	var before_tri: Array[int] = ecs.get_entities_with_all(tri_q)
	var target_enemy: int = created[2]
	ecs.remove_component(target_enemy, "ai")
	var after_pair: Array[int] = ecs.get_entities_with_all(pair_q)
	if after_pair.has(target_enemy) or not before_pair.has(target_enemy):
		push_error("CACHE INVALIDATION BUG on pair query after remove_component")
		digest = -1
	var bonus_p: int = ecs.create_entity()
	ecs.add_component(bonus_p, "platformer", _components.platformer())
	ecs.add_component(bonus_p, "velocity", _components.velocity())
	ecs.add_component(bonus_p, "collision", _components.collision())
	ecs.add_component(bonus_p, "input_state", _components.input_state())
	var after_tri: Array[int] = ecs.get_entities_with_all(tri_q)
	if not after_tri.has(bonus_p) or before_tri.has(bonus_p):
		push_error("CACHE INVALIDATION BUG on multi query after add_component")
		digest = -1
	ecs.destroy_entity(bonus_p)
	if ecs.get_entities_with_all(tri_q).has(bonus_p):
		push_error("CACHE INVALIDATION BUG on multi query after destroy_entity")
		digest = -1

	ecs.free()
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0
	return {"ms": ms, "digest": digest}


func _bench_sim_pipeline() -> Dictionary:
	var ecs = _ecs_script.new()
	var mom_sys = _mom_sys_script.new()
	var ai_sys = _ai_sys_script.new()
	var boss_sys = _boss_sys_script.new()
	var combat_sys = _combat_sys_script.new()
	ecs.register_system(mom_sys)
	ecs.register_system(ai_sys)
	ecs.register_system(boss_sys)
	ecs.register_system(combat_sys)

	for p in range(2):
		var pid: int = ecs.create_entity()
		ecs.add_component(pid, "position", _components.position(float(p * 400), 540.0))
		ecs.add_component(pid, "velocity", _components.velocity())
		ecs.add_component(pid, "health", _components.health(100))
		ecs.add_component(pid, "weapon", _components.weapon())
		ecs.add_component(pid, "momentum", _components.momentum())
		ecs.add_component(pid, "collision", _components.collision())
		ecs.add_component(pid, "tag_player", _components.tag_player())

	for i in range(120):
		var eid: int = ecs.create_entity()
		ecs.add_component(eid, "position", _components.position(float(i * 15 - 200), 540.0))
		ecs.add_component(eid, "velocity", _components.velocity())
		ecs.add_component(eid, "health", _components.health(50))
		ecs.add_component(eid, "weapon", _components.weapon())
		ecs.add_component(eid, "momentum", _components.enemy_momentum())
		ecs.add_component(eid, "ai", _components.ai("idle"))
		ecs.add_component(eid, "enemy", _components.enemy("ronin_drone"))
		ecs.add_component(eid, "collision", _components.collision())
		ecs.add_component(eid, "tag_enemy", _components.tag_enemy())

	var bid: int = ecs.create_entity()
	ecs.add_component(bid, "position", _components.position(350.0, 540.0))
	ecs.add_component(bid, "velocity", _components.velocity())
	ecs.add_component(bid, "health", _components.health(520))
	ecs.add_component(bid, "weapon", _components.weapon())
	ecs.add_component(bid, "momentum", _components.enemy_momentum())
	ecs.add_component(bid, "boss", _components.boss("Iron Daimyo"))
	ecs.add_component(bid, "collision", _components.collision())
	ecs.add_component(bid, "tag_enemy", _components.tag_enemy())

	var t0 := Time.get_ticks_usec()
	for _tick in range(120):
		mom_sys.process(0.016)
		ai_sys.process(0.016)
		boss_sys.process(0.016)
		combat_sys.process(0.016)
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0

	var digest: int = 0
	for eid in ecs.get_entities_with("ai"):
		var ai = ecs.get_component(eid, "ai")
		digest += ai.target_entity + (1 if ai.state == "chase" else 0)
	digest += ecs.get_component(bid, "boss").facing * 1000

	ecs.free()
	return {"ms": ms, "digest": digest}


func _bench_echo_recording() -> Dictionary:
	var ecs = _ecs_script.new()
	var echo_sys = _echo_sys_script.new()
	ecs.register_system(echo_sys)

	var pid: int = ecs.create_entity()
	var pos: Dictionary = _components.position(0.0, 540.0)
	ecs.add_component(pid, "position", pos)
	ecs.add_component(pid, "velocity", _components.velocity())
	ecs.add_component(pid, "sprite", _components.sprite())
	ecs.add_component(pid, "input_state", _components.input_state())
	ecs.add_component(pid, "weapon", _components.weapon())
	ecs.add_component(pid, "echo_data", _components.echo_data())
	ecs.add_component(pid, "tag_player", _components.tag_player())

	var t0 := Time.get_ticks_usec()
	for i in range(1800):
		pos.x = float(i)
		echo_sys.process(0.016)
	var ms := float(Time.get_ticks_usec() - t0) / 1000.0

	var ed: Dictionary = ecs.get_component(pid, "echo_data")
	var rec: Array = ed.recording
	var first_x: int = int(rec[0].position.x) if rec.size() > 0 else -1
	var last_x: int = int(rec[rec.size() - 1].position.x) if rec.size() > 0 else -1
	var digest: int = rec.size() * 100000 + first_x * 100 + last_x
	ecs.free()
	return {"ms": ms, "digest": digest}
