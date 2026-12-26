class_name GauntletArena
extends RefCounted
## Arena geometry, spawn safety, camera setup, and bout cleanup for Boss Gauntlet.

const LEFT_WALL_X := 0.0
const RIGHT_WALL_X := 1280.0
const FLOOR_Y := 600.0
const MIN_SPAWN_SEPARATION := 320.0
const SPAWN_MARGIN_X := 80.0
const RESPAWN_INVULN_SEC := 1.5
const PLAYER_SPAWN := Vector2(320.0, 540.0)


## Solid arena geometry: floor + left wall (x = -20, h = 1200) + right wall (x = 1300, h = 1200)
## so neither players, knockback, boss lunges, nor shinobi blinks can escape and softlock.
static func geometry_specs() -> Array:
	return [
		[Vector2(640.0, 620.0), Vector2(1600.0, 40.0)],
		[Vector2(-20.0, 40.0), Vector2(40.0, 1200.0)],
		[Vector2(1300.0, 40.0), Vector2(40.0, 1200.0)],
	]


## Clamps x strictly inside the solid arena walls.
static func clamp_arena_x(x: float) -> float:
	return clampf(x, 40.0, 1240.0)


## Keeps active Gauntlet entities inside the arena (guards blink teleports).
static func clamp_entities(ecs_ref, entity_ids: Array) -> void:
	if ecs_ref == null:
		return
	for eid in entity_ids:
		if not ecs_ref.entity_exists(eid):
			continue
		var pos = ecs_ref.get_component(eid, "position")
		if pos == null:
			continue
		var cx := clamp_arena_x(pos.x)
		if cx != pos.x:
			pos.x = cx
			var node = ecs_ref.get_entity_node(eid)
			if node and node is Node2D:
				node.position.x = cx


## Clamps desired_x into [80, 1200] and guarantees >= MIN_SPAWN_SEPARATION from player_x,
## searching both sides of the arena so multi-enemy bouts never stack on identical X.
static func safe_spawn_x(desired_x: float, player_x: float, occupied_xs: Array = []) -> float:
	var min_x: float = LEFT_WALL_X + SPAWN_MARGIN_X
	var max_x: float = RIGHT_WALL_X - SPAWN_MARGIN_X
	var right_x: float = clampf(player_x + MIN_SPAWN_SEPARATION, min_x, max_x)
	var left_x: float = clampf(player_x - MIN_SPAWN_SEPARATION, min_x, max_x)
	var chosen: float = clampf(desired_x, min_x, max_x)
	if absf(chosen - player_x) < MIN_SPAWN_SEPARATION:
		var right_dist: float = absf(right_x - player_x)
		var left_dist: float = absf(left_x - player_x)
		if right_dist > left_dist:
			chosen = right_x
		elif left_dist > right_dist:
			chosen = left_x
		else:
			chosen = left_x if desired_x < player_x else right_x
	if occupied_xs.is_empty():
		return chosen
	var anchors: Array[float] = [chosen, left_x, right_x, min_x, max_x]
	for anchor in anchors:
		for offset in [0.0, -120.0, 120.0, -240.0, 240.0]:
			var cand := clampf(anchor + offset, min_x, max_x)
			if absf(cand - player_x) < MIN_SPAWN_SEPARATION:
				continue
			var overlaps := false
			for ox in occupied_xs:
				if absf(cand - float(ox)) < 80.0:
					overlaps = true
					break
			if not overlaps:
				return cand
	return chosen


## Destroys all live projectile entities and frees their nodes between bouts.
static func clear_projectiles(ecs_ref) -> int:
	if ecs_ref == null:
		return 0
	var ids: Array = ecs_ref.get_entities_with("tag_projectile").duplicate()
	var cleared := 0
	for pid in ids:
		if not ecs_ref.entity_exists(pid):
			continue
		var node = ecs_ref.get_entity_node(pid)
		if node != null and is_instance_valid(node):
			node.queue_free()
		ecs_ref.destroy_entity(pid)
		cleared += 1
	return cleared


## Builds the single-screen Boss Gauntlet Level config.
static func build_level() -> Level:
	var lvl := Level.new()
	lvl.display_name = "Boss Gauntlet"
	lvl.spawn = PLAYER_SPAWN
	lvl.floor_y = FLOOR_Y
	lvl.extent_x = RIGHT_WALL_X
	lvl.goal_x = RIGHT_WALL_X
	return lvl


## Locks the camera to the single-screen Gauntlet arena bounds.
static func configure_camera(cam: Camera2D) -> void:
	if cam == null:
		return
	cam.limit_left = int(LEFT_WALL_X)
	cam.limit_right = int(RIGHT_WALL_X)
	cam.limit_top = -400
	cam.limit_bottom = 720
