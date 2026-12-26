class_name AISystem
extends ECSSystem
## Basic enemy AI: detection, patrolling, chasing, attacking


signal enemy_detected_player(enemy_id: int, player_id: int)
signal enemy_lost_player(enemy_id: int)
signal enemy_attack_started(enemy_id: int)


var _tick_players: Array = []


func _get_required_components() -> Array[String]:
	return ["ai", "position"]


func process(delta: float) -> void:
	# Hoist living player positions and component tables once per physics tick.
	var pos_table: Dictionary = ecs.get_component_table("position")
	var ai_table: Dictionary = ecs.get_component_table("ai")
	var vel_table: Dictionary = ecs.get_component_table("velocity")
	var enemy_table: Dictionary = ecs.get_component_table("enemy")
	var dying_table: Dictionary = ecs.get_component_table("dying")
	var downed_table: Dictionary = ecs.get_component_table("downed")
	var echoes: Array[int] = ecs.get_entities_with("tag_echo")

	_tick_players.clear()
	for pid in ecs.get_entities_with("tag_player"):
		if dying_table.has(pid) or downed_table.has(pid):
			continue
		var ppos = pos_table.get(pid)
		if ppos != null:
			_tick_players.append([pid, ppos])

	for entity_id in get_entities():
		var ai: Dictionary = ai_table[entity_id]
		var pos: Dictionary = pos_table[entity_id]
		var vel = vel_table.get(entity_id)
		var enemy = enemy_table.get(entity_id)

		# Update cooldowns
		if ai.attack_cooldown > 0:
			ai.attack_cooldown -= delta

		# State machine
		match ai.state:
			"idle":
				var nearest := _nearest_player(pos)
				_process_idle(entity_id, ai, pos, nearest[1], nearest[0])
			"patrol":
				_process_patrol(entity_id, ai, pos, vel, delta)
			"chase":
				_process_chase(entity_id, ai, pos, vel, enemy, pos_table, dying_table, downed_table, echoes, delta)
			"attack":
				_process_attack(entity_id, ai, enemy, delta)
			"telegraph":
				_process_telegraph(entity_id, ai, enemy, delta)
			"stagger":
				_process_stagger(entity_id, ai, delta)


## Returns [entity_id, position_dict] of the closest living player to `pos`, or [-1, null].
func _nearest_player(pos: Dictionary) -> Array:
	var n: int = _tick_players.size()
	if n == 0:
		return [-1, null]
	if n == 1:
		return _tick_players[0]
	var best_id: int = -1
	var best_pos: Variant = null
	var best_dist_sq: float = INF
	var px: float = pos.x
	var py: float = pos.y
	for entry in _tick_players:
		var ppos: Dictionary = entry[1]
		var dx: float = ppos.x - px
		var dy: float = ppos.y - py
		var d2: float = dx * dx + dy * dy
		if d2 < best_dist_sq:
			best_dist_sq = d2
			best_id = entry[0]
			best_pos = ppos
	return [best_id, best_pos]


func _process_idle(entity_id: int, ai: Dictionary, pos: Dictionary, player_pos: Variant, player_id: int) -> void:
	# Check for player detection
	if _can_detect_player(ai, pos, player_pos):
		ai.state = "chase"
		ai.target_entity = player_id
		enemy_detected_player.emit(entity_id, player_id)
		return

	# Transition to patrol if has patrol points
	if ai.patrol_points.size() > 0:
		ai.state = "patrol"


func _process_patrol(entity_id: int, ai: Dictionary, pos: Dictionary, vel: Dictionary, delta: float) -> void:
	# Check for nearest living player
	var nearest := _nearest_player(pos)
	var player_id: int = nearest[0]
	var player_pos: Variant = nearest[1]
	if player_id >= 0 and _can_detect_player(ai, pos, player_pos):
		ai.state = "chase"
		ai.target_entity = player_id
		enemy_detected_player.emit(entity_id, player_id)
		return

	# Check for Echo distraction
	if ai.can_be_distracted:
		var echoes = ecs.get_entities_with("tag_echo")
		for echo_id in echoes:
			var echo_pos = ecs.get_component(echo_id, "position")
			if _can_detect_player(ai, pos, echo_pos):
				ai.state = "chase"
				ai.target_entity = echo_id
				return

	# Move toward current patrol point
	if ai.patrol_points.is_empty():
		ai.state = "idle"
		return

	var target: Vector2 = ai.patrol_points[ai.patrol_index]
	var distance = abs(target.x - pos.x)

	if distance < 10:
		# Reached patrol point, wait then move to next
		ai.wait_timer -= delta
		if ai.wait_timer <= 0:
			ai.patrol_index = (ai.patrol_index + 1) % ai.patrol_points.size()
			ai.wait_timer = 1.0  # Wait time at each point
		if vel:
			vel.x = 0
	else:
		# Move toward point
		var direction = sign(target.x - pos.x)
		if vel:
			vel.x = direction * vel.max_speed * 0.5  # Patrol at half speed


## The x just past the player, on the side opposite the shinobi (to flank).
static func blink_target_x(player_x: float, self_x: float, offset: float = 160.0) -> float:
	return player_x + (offset if self_x < player_x else -offset)


## Heal amount clamped so it never exceeds max.
static func support_heal(current: int, max_hp: int, amount: int) -> int:
	return min(max_hp, current + amount)


func _process_chase(
	entity_id: int, ai: Dictionary, pos: Dictionary, vel: Variant,
	enemy: Variant, pos_table: Dictionary, dying_table: Dictionary, downed_table: Dictionary,
	echoes: Array[int], _delta: float
) -> void:
	# Aggro: a nearby echo decoy steals the enemy's attention.
	if ai.can_be_distracted and not echoes.is_empty():
		var r_sq: float = ai.detection_range * ai.detection_range
		for echo_id in echoes:
			var echo_pos = pos_table.get(echo_id)
			if echo_pos == null:
				continue
			var ex: float = echo_pos.x - pos.x
			var ey: float = echo_pos.y - pos.y
			if ex * ex + ey * ey <= r_sq and ai.target_entity != echo_id:
				ai.target_entity = echo_id
				break

	# Check if target still valid and standing (drop dying/downed targets so AI retargets).
	var target_id: int = ai.target_entity
	if target_id < 0 or not pos_table.has(target_id) or dying_table.has(target_id) or downed_table.has(target_id):
		ai.state = "idle"
		ai.target_entity = -1
		enemy_lost_player.emit(entity_id)
		return

	var target_pos: Dictionary = pos_table[target_id]

	# Check if lost player (avoid Vector2 allocation on every chasing enemy)
	var dx: float = target_pos.x - pos.x
	var dy: float = target_pos.y - pos.y
	var dist_sq: float = dx * dx + dy * dy
	var lose_range: float = ai.detection_range * 1.5
	if dist_sq > lose_range * lose_range:
		ai.state = "idle"
		ai.target_entity = -1
		enemy_lost_player.emit(entity_id)
		return

	var behavior: String = enemy.get("behavior", "melee") if enemy != null else "melee"
	if behavior == "support":
		# Keep distance from the player.
		if vel and target_pos:
			var to_player = target_pos.x - pos.x
			if abs(to_player) < 260.0:
				vel.x = -sign(to_player) * vel.max_speed   # flee
			else:
				vel.x = 0.0
		# Periodic heal pulse to nearby wounded allies.
		enemy.support_timer -= _delta
		if enemy.support_timer <= 0.0:
			enemy.support_timer = 3.0
			for ally in ecs.get_entities_with("tag_enemy"):
				if ally == entity_id:
					continue
				var apos = pos_table.get(ally)
				var ah = ecs.get_component(ally, "health")
				if apos and ah and Vector2(apos.x - pos.x, apos.y - pos.y).length() <= 400.0:
					ah.current = support_heal(ah.current, ah.max, 12)
		return

	if behavior == "shinobi":
		var spr = get_component(entity_id, "sprite")
		if enemy.cloak_timer > 0.0:
			enemy.cloak_timer -= _delta
			if spr: spr.modulate.a = 0.35
		elif spr:
			spr.modulate.a = 1.0
		enemy.blink_timer -= _delta
		if enemy.blink_timer <= 0.0 and target_pos:
			pos.x = blink_target_x(target_pos.x, pos.x)
			var n = ecs.get_entity_node(entity_id)
			if n: n.position.x = pos.x
			enemy.blink_timer = 2.5
			enemy.cloak_timer = 0.5
			if spr: spr.modulate.a = 0.35
		# fall through to normal chase (range->telegraph->attack)

	# Check if in attack range
	var atk_r: float = ai.attack_range
	if dist_sq <= atk_r * atk_r and ai.attack_cooldown <= 0:
		ai.state = "telegraph"
		return

	# Move toward target
	var direction = sign(target_pos.x - pos.x)
	if vel:
		vel.x = direction * vel.max_speed


func _process_telegraph(entity_id: int, ai: Dictionary, enemy: Dictionary, delta: float) -> void:
	if not enemy:
		ai.state = "attack"
		return

	enemy.is_telegraphing = true
	enemy.telegraph_timer += delta

	if enemy.telegraph_timer >= enemy.telegraph_time:
		enemy.is_telegraphing = false
		enemy.telegraph_timer = 0
		ai.state = "attack"
		enemy_attack_started.emit(entity_id)


func _process_attack(entity_id: int, ai: Dictionary, enemy: Dictionary, _delta: float) -> void:
	# Face the target and open the weapon hitbox for this attack.
	var weapon = get_component(entity_id, "weapon")
	var pos = get_component(entity_id, "position")
	if weapon and pos and ai.target_entity >= 0 and ecs.entity_exists(ai.target_entity):
		var target_pos = ecs.get_component(ai.target_entity, "position")
		if target_pos and enemy:
			enemy.facing = -1 if target_pos.x < pos.x else 1
		if enemy and enemy.get("is_ranged", false):
			var proj_sys = ecs.get_system(ProjectileSystem)
			if proj_sys:
				var dir = enemy.facing
				var from = Vector2(pos.x + dir * 30.0, pos.y)
				var dmg = weapon.damage if weapon else 8
				proj_sys.spawn(from, dir, "enemy", dmg)
			ai.attack_cooldown = 1.7
			ai.state = "chase"
			if enemy:
				enemy.is_telegraphing = false
				enemy.telegraph_timer = 0.0
			return
		weapon.is_attacking = true
		weapon.hitbox_active = true
		weapon.attack_type = "enemy"
		weapon.attack_timer = weapon.attack_speed  # CombatSystem timers self-close the window

	ai.attack_cooldown = 1.5  # time between attacks
	ai.state = "chase"

	if enemy:
		enemy.is_telegraphing = false
		enemy.telegraph_timer = 0


func _process_stagger(entity_id: int, ai: Dictionary, delta: float) -> void:
	var vel = get_component(entity_id, "velocity")
	if vel:
		vel.x = 0.0
	var enemy = get_component(entity_id, "enemy")
	if enemy:
		enemy.is_telegraphing = false
		enemy.telegraph_timer = 0.0
	var weapon = get_component(entity_id, "weapon")
	if weapon:
		weapon.hitbox_active = false
	ai.stagger_timer -= delta
	if ai.stagger_timer <= 0.0:
		ai.state = "chase"


func _can_detect_player(ai: Dictionary, pos: Dictionary, player_pos: Variant) -> bool:
	if not player_pos:
		return false
	var dx: float = player_pos.x - pos.x
	var dy: float = player_pos.y - pos.y
	var r: float = ai.detection_range
	return dx * dx + dy * dy <= r * r


## Set patrol points for an enemy
func set_patrol_points(entity_id: int, points: Array) -> void:
	var ai = get_component(entity_id, "ai")
	if ai:
		ai.patrol_points = points
		ai.patrol_index = 0
		ai.state = "patrol"
