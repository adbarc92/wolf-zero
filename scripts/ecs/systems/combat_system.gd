class_name CombatSystem
extends ECSSystem
## Handles combat actions: attacks, combos, damage application


signal attack_started(entity_id: int, attack_type: String)
signal attack_hit(attacker_id: int, target_id: int, damage: int)
signal combo_increased(entity_id: int, combo_count: int)
signal entity_damaged(entity_id: int, damage: int, current_hp: int)
signal entity_died(entity_id: int)
signal parried(defender_id: int, attacker_id: int)
signal blocked(defender_id: int, attacker_id: int)
signal deathblow(attacker_id: int, target_id: int)


static func block_damage(raw: int, mult: float) -> int:
	return max(1, int(raw * mult))


func _get_required_components() -> Array[String]:
	return ["weapon", "health"]


func process(delta: float) -> void:
	_process_attack_timers(delta)
	_process_attack_inputs()
	_process_hitboxes()


const _INPUT_ENTITIES: Array[String] = ["weapon", "input_state"]


func _process_attack_timers(delta: float) -> void:
	var weapon_table: Dictionary = ecs.get_component_table("weapon")
	for entity_id in ecs.get_entities_with("weapon"):
		var weapon: Dictionary = weapon_table[entity_id]

		# Update attack timer
		if weapon.attack_timer > 0:
			weapon.attack_timer -= delta
			if weapon.attack_timer <= 0:
				weapon.is_attacking = false
				weapon.hitbox_active = false
				weapon.attack_type = "none"

		# Update combo timer
		if weapon.combo_timer > 0:
			weapon.combo_timer -= delta
			if weapon.combo_timer <= 0:
				weapon.combo_current = 0


func _process_attack_inputs() -> void:
	var weapon_table: Dictionary = ecs.get_component_table("weapon")
	var input_table: Dictionary = ecs.get_component_table("input_state")
	for entity_id in ecs.get_entities_with_all(_INPUT_ENTITIES):
		var weapon: Dictionary = weapon_table[entity_id]
		var input: Dictionary = input_table[entity_id]

		# Can't attack while already attacking
		if weapon.is_attacking:
			continue

		# Light attack
		if input.attack_light:
			_start_light_attack(entity_id, weapon)
		# Heavy attack
		elif input.attack_heavy:
			_start_heavy_attack(entity_id, weapon, input)


func _start_light_attack(entity_id: int, weapon: Dictionary) -> void:
	weapon.is_attacking = true
	weapon.attack_timer = weapon.attack_speed
	weapon.hitbox_active = true
	weapon.attack_type = "light"

	# Combo handling
	if weapon.combo_current < weapon.combo_max:
		weapon.combo_current += 1
		combo_increased.emit(entity_id, weapon.combo_current)
	weapon.combo_timer = weapon.combo_window

	attack_started.emit(entity_id, "light_%d" % weapon.combo_current)

	# Spawn attack VFX
	var pos = get_component(entity_id, "position")
	var input = get_component(entity_id, "input_state")
	if pos and VFXManager:
		var facing = input.facing if input else 1
		var attack_pos = Vector2(pos.x + facing * 40, pos.y)
		VFXManager.attack_effect(attack_pos, facing, "light_%d" % weapon.combo_current)


func _start_heavy_attack(entity_id: int, weapon: Dictionary, input: Dictionary) -> void:
	weapon.is_attacking = true
	weapon.attack_timer = weapon.attack_speed * 1.5  # Heavy is slower
	weapon.hitbox_active = true

	# Determine heavy attack type based on direction
	var dir = input.attack_direction
	if dir.y < -0.5:
		weapon.attack_type = "heavy_up"
	elif dir.y > 0.5:
		weapon.attack_type = "heavy_down"
	else:
		weapon.attack_type = "heavy_forward"

	# Reset combo on heavy attack
	weapon.combo_current = 0
	weapon.combo_timer = 0

	attack_started.emit(entity_id, weapon.attack_type)

	# Spawn attack VFX
	var pos = get_component(entity_id, "position")
	if pos and VFXManager:
		var facing = input.facing if input else 1
		var attack_pos = Vector2(pos.x + facing * 40, pos.y)
		VFXManager.attack_effect(attack_pos, facing, weapon.attack_type)


## Decide an attacker's facing: input_state.facing -> velocity sign -> stored enemy.facing.
static func resolve_facing(input_state, velocity, enemy) -> int:
	if input_state != null:
		return input_state.facing
	if velocity != null and abs(velocity.x) > 1.0:
		return -1 if velocity.x < 0.0 else 1
	if enemy != null:
		return enemy.get("facing", 1)
	return 1


func _process_hitboxes() -> void:
	# Get all entities with active hitboxes
	var weapon_table: Dictionary = ecs.get_component_table("weapon")
	var pos_table: Dictionary = ecs.get_component_table("position")
	var input_table: Dictionary = ecs.get_component_table("input_state")
	var vel_table: Dictionary = ecs.get_component_table("velocity")
	var enemy_table: Dictionary = ecs.get_component_table("enemy")
	var col_table: Dictionary = ecs.get_component_table("collision")
	var health_table: Dictionary = ecs.get_component_table("health")
	var boss_table: Dictionary = ecs.get_component_table("boss")
	var player_tag_table: Dictionary = ecs.get_component_table("tag_player")
	var echo_tag_table: Dictionary = ecs.get_component_table("tag_echo")

	for attacker_id in ecs.get_entities_with("weapon"):
		var weapon: Dictionary = weapon_table[attacker_id]
		if not weapon.hitbox_active:
			continue

		var attacker_pos = pos_table.get(attacker_id)
		if not attacker_pos:
			continue

		var facing: int = resolve_facing(
			input_table.get(attacker_id),
			vel_table.get(attacker_id),
			enemy_table.get(attacker_id)
		)
		var is_player_team: bool = player_tag_table.has(attacker_id) or echo_tag_table.has(attacker_id)
		var attacker_is_boss: bool = boss_table.has(attacker_id)
		var target_tag := "tag_enemy" if is_player_team else "tag_player"

		for target_id in ecs.get_entities_with(target_tag):
			var target_pos = pos_table.get(target_id)
			var target_health = health_table.get(target_id)
			if not target_pos or not target_health or target_health.invincible or not col_table.has(target_id):
				continue
			var dx: float = target_pos.x - attacker_pos.x
			if (facing > 0 and dx < 0.0) or (facing < 0 and dx > 0.0):
				continue
			var attack_width: float = 72.0 if (attacker_is_boss or boss_table.has(target_id)) else 40.0
			if absf(dx) <= 60.0 and absf(target_pos.y - attacker_pos.y) <= attack_width:
				_apply_damage(attacker_id, target_id, weapon)


func _check_hit(attacker_id: int, target_id: int, facing: int) -> bool:
	var attacker_pos = get_component(attacker_id, "position")
	var target_pos = get_component(target_id, "position")
	var target_collision = get_component(target_id, "collision")
	var target_health = get_component(target_id, "health")

	if not attacker_pos or not target_pos or not target_collision or not target_health:
		return false

	# Check invincibility
	if target_health.invincible:
		return false

	# Simple hitbox check (scaled bosses stand taller, so allow wider vertical reach).
	var attack_range = 60.0  # Base attack range
	var attack_width = 72.0 if (has_component(target_id, "boss") or has_component(attacker_id, "boss")) else 40.0

	var dx = target_pos.x - attacker_pos.x
	var dy = target_pos.y - attacker_pos.y

	# Check if target is in front of attacker
	if facing > 0 and dx < 0:
		return false
	if facing < 0 and dx > 0:
		return false

	# Check distance
	if abs(dx) > attack_range or abs(dy) > attack_width:
		return false

	return true


## Player-team attackers hit enemies; everything else hits the player. Only the
## player team can land a Deathblow — a Broken player is open to ordinary damage,
## not to an instant finish.
func _is_player_team(entity_id: int) -> bool:
	return has_component(entity_id, "tag_player") or has_component(entity_id, "tag_echo")


func _is_broken(entity_id: int) -> bool:
	var momentum = get_component(entity_id, "momentum")
	return momentum != null and momentum.broken


## Landing an attack builds the attacker's Momentum — aggression is what funds
## the ability to defend. Routed through MomentumSystem so the HUD keeps up.
func _gain_on_hit(attacker_id: int) -> void:
	var momentum = get_component(attacker_id, "momentum")
	var momentum_system = ecs.get_system(MomentumSystem)
	if momentum and momentum_system:
		momentum_system.add_momentum(attacker_id, momentum.gain_attack)


func _apply_damage(attacker_id: int, target_id: int, weapon: Dictionary) -> void:
	# Deathblow: a Broken target is finished by the next landed attack. There is
	# no separate input — being open IS the opening.
	if _is_broken(target_id) and _is_player_team(attacker_id):
		_apply_deathblow(attacker_id, target_id, weapon)
		return

	# Parry: a parrying target negates the hit, reflects damage, and staggers the attacker.
	var target_parry = get_component(target_id, "parry")
	if target_parry and target_parry.is_parrying and not weapon.get("unblockable", false):
		target_parry.is_parrying = false
		var atk_health = get_component(attacker_id, "health")
		if atk_health:
			var reflect: int = max(weapon.damage, 10)
			atk_health.current -= reflect
			entity_damaged.emit(attacker_id, reflect, atk_health.current)
			if atk_health.current <= 0:
				entity_died.emit(attacker_id)
		var atk_ai = get_component(attacker_id, "ai")
		if atk_ai:
			atk_ai.state = "stagger"
			atk_ai.stagger_timer = 1.0
		var atk_boss = get_component(attacker_id, "boss")
		if atk_boss:
			atk_boss.staggered = true
			atk_boss.stagger_timer = 1.4
		# Mark the window as having done its job, so ParrySystem doesn't bill it
		# as a whiff when it closes.
		target_parry.connected = true
		var mom = get_component(target_id, "momentum")
		var mom_sys = ecs.get_system(MomentumSystem)
		if mom and mom_sys:
			mom_sys.add_momentum(target_id, mom.gain_parry)
			# A parry tears composure off the attacker. Enough of them Break it.
			mom_sys.spend_momentum(attacker_id, mom.parry_drain)
		parried.emit(target_id, attacker_id)
		if VFXManager:
			VFXManager.screen_shake(0.5, 0.15)
		weapon.hitbox_active = false  # consume the attack
		return

	# Block: a blocking target spends Momentum to absorb the blow, and takes chip
	# damage on top. No knockback/stagger, no reflect. Spending the bar to zero
	# leaves the blocker Broken, which is the cost block never used to have.
	var target_block = get_component(target_id, "parry")
	if target_block and target_block.is_blocking and not weapon.get("unblockable", false):
		var block_sys = ecs.get_system(MomentumSystem)
		if block_sys:
			block_sys.spend_momentum(target_id, weapon.damage * target_block.block_cost_mult)
		var th = get_component(target_id, "health")
		if th and not th.invincible:
			var dmg_blocked := block_damage(weapon.damage, target_block.block_damage_mult)
			th.current -= dmg_blocked
			th.hurt_timer = 0.12
			th.invincible = true
			th.invincibility_timer = th.invincibility_duration
			entity_damaged.emit(target_id, dmg_blocked, th.current)
			if th.current <= 0:
				entity_died.emit(target_id)
		blocked.emit(target_id, attacker_id)
		weapon.hitbox_active = false
		return

	var target_health = get_component(target_id, "health")
	var target_enemy = get_component(target_id, "enemy")

	var damage = weapon.damage

	# Bonus damage from combo
	damage += weapon.combo_current * 2

	# Check armor
	if target_enemy and target_enemy.has_armor and target_enemy.armor_hits > 0:
		if weapon.attack_type.begins_with("heavy"):
			target_enemy.armor_hits -= 1
		else:
			damage = int(damage * 0.5)  # Reduced damage against armor

	# Apply damage
	target_health.current -= damage
	target_health.invincible = true
	target_health.invincibility_timer = target_health.invincibility_duration
	target_health.hurt_timer = 0.25

	# Knockback away from the attacker
	var target_vel = get_component(target_id, "velocity")
	var attacker_pos_k = get_component(attacker_id, "position")
	var target_pos_k = get_component(target_id, "position")
	if target_vel and attacker_pos_k and target_pos_k:
		var dir := 1.0 if target_pos_k.x >= attacker_pos_k.x else -1.0
		var knock := 250.0
		if weapon.attack_type.begins_with("heavy"):
			knock = 450.0
		target_vel.x = dir * knock
		target_vel.y = -120.0  # small pop

	attack_hit.emit(attacker_id, target_id, damage)
	entity_damaged.emit(target_id, damage, target_health.current)
	_gain_on_hit(attacker_id)

	# Hit VFX (hitstop, shake, sparks)
	var target_pos = get_component(target_id, "position")
	if target_pos and VFXManager:
		var is_critical = weapon.combo_current >= 4  # Critical on high combo
		VFXManager.hit_effect(Vector2(target_pos.x, target_pos.y), damage, is_critical)

	# Check death
	if target_health.current <= 0:
		entity_died.emit(target_id)

	# Disable hitbox after hit to prevent multi-hit
	weapon.hitbox_active = false


## Finish a Broken target. A regular enemy dies outright, whatever health is
## left — Breaking something is genuinely faster than wearing it down. A boss
## instead loses one phase, and only dies to a Deathblow in its final phase.
func _apply_deathblow(attacker_id: int, target_id: int, weapon: Dictionary) -> void:
	var health = get_component(target_id, "health")
	if not health:
		return

	var boss = get_component(target_id, "boss")
	var remaining := 0
	if boss:
		var max_phases: int = boss.get("max_phases", BossSystem.PHASE_MAX)
		remaining = BossSystem.deathblow_health(boss.phase, health.max, max_phases)
	var dealt: int = maxi(0, health.current - remaining)
	health.current = remaining

	weapon.hitbox_active = false  # consume the attack
	deathblow.emit(attacker_id, target_id)
	attack_hit.emit(attacker_id, target_id, dealt)
	entity_damaged.emit(target_id, dealt, health.current)
	_gain_on_hit(attacker_id)

	# The opening is spent. A boss with a phase left comes back up rather than
	# being Deathblown twice off one Break.
	var mom_sys = ecs.get_system(MomentumSystem)
	if mom_sys:
		mom_sys.recover(target_id)

	var pos = get_component(target_id, "position")
	if pos and VFXManager:
		VFXManager.hit_effect(Vector2(pos.x, pos.y), dealt, true)
		VFXManager.screen_shake(0.9, 0.25)

	if health.current <= 0:
		entity_died.emit(target_id)


## Apply damage to an entity from external source
func apply_damage_to(target_id: int, damage: int, _source_id: int = -1) -> void:
	var health = get_component(target_id, "health")
	if not health or health.invincible:
		return

	health.current -= damage
	health.invincible = true
	health.invincibility_timer = health.invincibility_duration
	health.hurt_timer = 0.25

	entity_damaged.emit(target_id, damage, health.current)

	if health.current <= 0:
		entity_died.emit(target_id)
