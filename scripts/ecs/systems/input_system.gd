class_name InputSystem
extends ECSSystem
## Processes player input and updates input state components


var _p2_prev_keys: Dictionary = {}


func _get_required_components() -> Array[String]:
	return ["input_state", "tag_player"]


func process(_delta: float) -> void:
	for entity_id in get_entities():
		var input = get_component(entity_id, "input_state")
		if not input.get("is_local", true):
			continue
		if has_component(entity_id, "downed") or has_component(entity_id, "dying"):
			_clear_input(input)
			continue

		if input.get("control_source", "p1") == "p2_local":
			_process_p2_local_input(input)
		else:
			_process_movement_input(input)
			_process_combat_input(input)
			_process_ability_input(input)
		_update_facing(input)


func _clear_input(input: Dictionary) -> void:
	input.move_direction = 0.0
	input.jump_just_pressed = false
	input.jump_pressed = false
	input.crouch_pressed = false
	input.attack_light = false
	input.attack_heavy = false
	input.dodge_pressed = false
	input.dash_pressed = false
	input.parry_pressed = false
	input.parry_held = false
	input.echo_pressed = false


func _p2_just_pressed(key: int) -> bool:
	var now := Input.is_physical_key_pressed(key)
	var prev: bool = _p2_prev_keys.get(key, false)
	_p2_prev_keys[key] = now
	return now and not prev


## Local co-op P2 controls: J/L move, I jump, K crouch, U light, O heavy, P parry, Y dodge, H dash, N echo.
func _process_p2_local_input(input: Dictionary) -> void:
	var left := Input.is_physical_key_pressed(KEY_J)
	var right := Input.is_physical_key_pressed(KEY_L)
	input.move_direction = (1.0 if right else 0.0) - (1.0 if left else 0.0)
	input.jump_just_pressed = _p2_just_pressed(KEY_I)
	input.jump_pressed = Input.is_physical_key_pressed(KEY_I)
	input.crouch_pressed = Input.is_physical_key_pressed(KEY_K)
	input.attack_light = _p2_just_pressed(KEY_U)
	input.attack_heavy = _p2_just_pressed(KEY_O)
	if input.attack_heavy:
		var dir := Vector2(input.move_direction, -1.0 if input.jump_pressed else (1.0 if input.crouch_pressed else 0.0))
		input.attack_direction = dir.normalized() if dir != Vector2.ZERO else Vector2(input.facing, 0.0)
	input.dodge_pressed = _p2_just_pressed(KEY_Y)
	input.dash_pressed = _p2_just_pressed(KEY_H)
	input.parry_pressed = _p2_just_pressed(KEY_P)
	input.parry_held = Input.is_physical_key_pressed(KEY_P)
	input.echo_pressed = _p2_just_pressed(KEY_N)


func _process_movement_input(input: Dictionary) -> void:
	# Horizontal movement
	input.move_direction = Input.get_axis("move_left", "move_right")

	# Jump
	input.jump_just_pressed = Input.is_action_just_pressed("jump")
	input.jump_pressed = Input.is_action_pressed("jump")

	# Crouch
	input.crouch_pressed = Input.is_action_pressed("crouch")


func _process_combat_input(input: Dictionary) -> void:
	# Light attack
	input.attack_light = Input.is_action_just_pressed("attack_light")

	# Heavy attack with direction
	input.attack_heavy = Input.is_action_just_pressed("attack_heavy")
	if input.attack_heavy:
		input.attack_direction = _get_attack_direction(input)

	# Dodge
	input.dodge_pressed = Input.is_action_just_pressed("dodge")


func _process_ability_input(input: Dictionary) -> void:
	# Echo activation
	input.echo_pressed = Input.is_action_just_pressed("echo_activate")
	# Dash
	input.dash_pressed = Input.is_action_just_pressed("dash")
	# Parry
	input.parry_pressed = Input.is_action_just_pressed("parry")
	input.parry_held = Input.is_action_pressed("parry")


func _get_attack_direction(input: Dictionary) -> Vector2:
	var direction = Vector2.ZERO

	# Check for directional input
	if Input.is_action_pressed("move_left"):
		direction.x = -1
	elif Input.is_action_pressed("move_right"):
		direction.x = 1

	if Input.is_action_pressed("jump"):  # Up
		direction.y = -1
	elif input.crouch_pressed:  # Down
		direction.y = 1

	# Default to forward if no direction
	if direction == Vector2.ZERO:
		direction.x = input.facing

	return direction.normalized()


func _update_facing(input: Dictionary) -> void:
	# Update facing based on movement direction
	if input.move_direction > 0:
		input.facing = 1
	elif input.move_direction < 0:
		input.facing = -1
	# If no input, keep current facing
