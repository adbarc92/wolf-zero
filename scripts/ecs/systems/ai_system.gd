class_name AISystem
extends ECSSystem
## Basic enemy AI: detection, patrolling, chasing, attacking


signal enemy_detected_player(enemy_id: int, player_id: int)
signal enemy_lost_player(enemy_id: int)
signal enemy_attack_started(enemy_id: int)


func _get_required_components() -> Array[String]:
	return ["ai", "position"]


func process(delta: float) -> void:
	for entity_id in get_entities():
		var ai = get_component(entity_id, "ai")
		var pos = get_component(entity_id, "position")
		var vel = get_component(entity_id, "velocity")
		var enemy = get_component(entity_id, "enemy")
		var nearest := _nearest_player(pos)
		var player_id: int = nearest[0]
		var player_pos: Variant = nearest[1]

		# Update cooldowns
		if ai.attack_cooldown > 0:
			ai.attack_cooldown -= delta

		# State machine
		match ai.state:
			"idle":
				_process_idle(entity_id, ai, pos, player_pos, player_id)
			"patrol":
				_process_patrol(entity_id, ai, pos, vel, delta)
			"chase":
				_process_chase(entity_id, ai, pos, vel, player_pos, player_id, delta)
			"attack":
				_process_attack(entity_id, ai, enemy, delta)
			"telegraph":
				_process_telegraph(entity_id, ai, enemy, delta)
			"stagger":
				_process_stagger(entity_id, ai, delta)


## Returns [entity_id, position_dict] of the closest living player to `pos`, or [-1, null].
func _nearest_player(pos: Dictionary) -> Array:
	var best_id: int = -1
	var best_pos: Variant = null
	var best_dist_sq: float = INF
	for pid in ecs.get_entities_with("tag_player"):
		if has_component(pid, "dying") or has_component(pid, "downed"):
			continue
		var ppos = ecs.get_component(pid, "position")
		if not ppos:
			continue
		var dx: float = ppos.x - pos.x
		var dy: float = ppos.y - pos.y
		var d2: float = dx * dx + dy * dy
		if d2 < best_dist_sq:
			best_dist_sq = d2
			best_id = pid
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


# _player_pos / _player_id are vestigial: chase resolves its target through
# ai.target_entity, which the caller has already set.
func _process_chase(
	entity_id: int, ai: Dictionary, pos: Dictionary, vel: Dictionary,
	_player_pos: Variant, _player_id: int, _delta: float
) -> void:
	var enemy = get_component(entity_id, "enemy")
	# Aggro: a nearby echo decoy steals the enemy's attention.
	if ai.can_be_distracted:
		var echoes = ecs.get_entities_with("tag_echo")
		for echo_id in echoes:
			var echo_pos = ecs.get_component(echo_id, "position")
			if echo_pos == null:
				continue
			var d_echo = Vector2(echo_pos.x - pos.x, echo_pos.y - pos.y).length()
			if d_echo <= ai.detection_range and ai.target_entity != echo_id:
				ai.target_entity = echo_id
				break

	# Check if target still valid
	if ai.target_entity < 0 or not ecs.entity_exists(ai.target_entity):
		ai.state = "idle"
		ai.target_entity = -1
		enemy_lost_player.emit(entity_id)
		return

	var target_pos = ecs.get_component(ai.target_entity, "position")
	if not target_pos:
		ai.state = "idle"
		return

	# Check if lost player
	var distance = Vector2(target_pos.x - pos.x, target_pos.y - pos.y).length()
	if distance > ai.detection_range * 1.5:
		ai.state = "idle"
		ai.target_entity = -1
		enemy_lost_player.emit(entity_id)
		return

	if enemy and enemy.get("behavior", "melee") == "support":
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
				var apos = ecs.get_component(ally, "position")
				var ah = ecs.get_component(ally, "health")
				if apos and ah and Vector2(apos.x - pos.x, apos.y - pos.y).length() <= 400.0:
					ah.current = support_heal(ah.current, ah.max, 12)
		return

	if enemy and enemy.get("behavior", "melee") == "shinobi":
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
	if distance <= ai.attack_range and ai.attack_cooldown <= 0:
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

	var distance = Vector2(player_pos.x - pos.x, player_pos.y - pos.y).length()
	return distance <= ai.detection_range


## Set patrol points for an enemy
func set_patrol_points(entity_id: int, points: Array) -> void:
	var ai = get_component(entity_id, "ai")
	if ai:
		ai.patrol_points = points
		ai.patrol_index = 0
		ai.state = "patrol"
