class_name EchoSystem
extends ECSSystem
## Handles Holographic Echo: recording player actions and playing them back


signal echo_activated(entity_id: int, echo_entity_id: int)
signal echo_ended(echo_entity_id: int)
signal recording_frame(entity_id: int)

## Frame data structure for recording
class EchoFrame:
	var position: Vector2
	var velocity: Vector2
	var animation: String
	var facing: int
	var is_attacking: bool
	var attack_type: String

	func _init(pos: Vector2, vel: Vector2, anim: String, face: int, attacking: bool, atk_type: String):
		position = pos
		velocity = vel
		animation = anim
		facing = face
		is_attacking = attacking
		attack_type = atk_type


func _get_required_components() -> Array[String]:
	return ["echo_data"]


func process(delta: float) -> void:
	_process_recording(delta)
	_process_activation()
	_process_playback(delta)


const _RECORDING_REQ: Array[String] = ["echo_data", "tag_player"]
const _ACTIVATION_REQ: Array[String] = ["echo_data", "input_state", "tag_player"]


func _process_recording(_delta: float) -> void:
	## Record player actions continuously
	var echo_table: Dictionary = ecs.get_component_table("echo_data")
	var pos_table: Dictionary = ecs.get_component_table("position")
	var vel_table: Dictionary = ecs.get_component_table("velocity")
	var sprite_table: Dictionary = ecs.get_component_table("sprite")
	var input_table: Dictionary = ecs.get_component_table("input_state")
	var weapon_table: Dictionary = ecs.get_component_table("weapon")
	for entity_id in ecs.get_entities_with_all(_RECORDING_REQ):
		var echo_data: Dictionary = echo_table[entity_id]
		if not echo_data.is_recording:
			continue

		var pos = pos_table.get(entity_id)
		if not pos:
			continue
		var vel = vel_table.get(entity_id)
		var sprite = sprite_table.get(entity_id)
		var input = input_table.get(entity_id)
		var weapon = weapon_table.get(entity_id)

		# Create frame data
		var frame := EchoFrame.new(
			Vector2(pos.x, pos.y),
			Vector2(vel.x if vel else 0, vel.y if vel else 0),
			sprite.animation if sprite else "idle",
			input.facing if input else 1,
			weapon.is_attacking if weapon else false,
			weapon.attack_type if weapon else "none"
		)

		var rec: Array = echo_data.recording
		rec.append(frame)

		# Trim recording to max time (assuming 60 FPS)
		var max_frames: int = int(echo_data.max_record_time * 60)
		var excess: int = rec.size() - max_frames
		if excess == 1:
			rec.remove_at(0)
		elif excess > 1:
			echo_data.recording = rec.slice(excess)

		recording_frame.emit(entity_id)


func _process_activation() -> void:
	var echo_table: Dictionary = ecs.get_component_table("echo_data")
	var input_table: Dictionary = ecs.get_component_table("input_state")
	for entity_id in ecs.get_entities_with_all(_ACTIVATION_REQ):
		var echo_data: Dictionary = echo_table[entity_id]
		var input: Dictionary = input_table[entity_id]

		if not input.echo_pressed:
			continue
		if echo_data.recording.is_empty():
			continue

		# A Charge is Echo's only cost and only gate: no cooldown, no threshold.
		var momentum_system = ecs.get_system(MomentumSystem)
		if not momentum_system or not momentum_system.spend_charge(entity_id):
			continue

		_spawn_echo(entity_id, echo_data)


func _spawn_echo(owner_id: int, echo_data: Dictionary) -> void:
	var pos = get_component(owner_id, "position")
	if not pos:
		return

	# Create a render node so AnimationSystem draws the echo (translucent cyan).
	var echo_node := Node2D.new()
	echo_node.name = "Echo"
	echo_node.position = Vector2(pos.x, pos.y)
	var container = ecs.get_entity_node(owner_id)
	if container and container.get_parent():
		container.get_parent().add_child(echo_node)
	var echo_id = ecs.create_entity_with_node(echo_node)

	# Add components
	ecs.add_component(echo_id, "position", Components.position(pos.x, pos.y))
	ecs.add_component(echo_id, "velocity", Components.velocity())
	ecs.add_component(echo_id, "sprite", Components.sprite())
	ecs.add_component(echo_id, "tag_echo", Components.tag_echo())
	ecs.add_component(echo_id, "weapon", Components.weapon(
		get_component(owner_id, "weapon").damage if has_component(owner_id, "weapon") else 10
	))

	# Copy recording to echo instance
	var instance = Components.echo_instance()
	instance.owner_entity = owner_id
	instance.recorded_actions = echo_data.recording.duplicate()
	ecs.add_component(echo_id, "echo_instance", instance)

	echo_activated.emit(owner_id, echo_id)


func _process_playback(delta: float) -> void:
	for echo_id in ecs.get_entities_with("echo_instance"):
		var instance = get_component(echo_id, "echo_instance")
		var pos = get_component(echo_id, "position")
		var vel = get_component(echo_id, "velocity")
		var sprite = get_component(echo_id, "sprite")
		var weapon = get_component(echo_id, "weapon")

		# Update elapsed time
		instance.elapsed += delta

		# Check if echo should end
		if instance.elapsed >= instance.duration:
			_destroy_echo(echo_id)
			continue

		# Calculate which frame to play
		var total_frames = instance.recorded_actions.size()
		if total_frames == 0:
			_destroy_echo(echo_id)
			continue

		var progress = instance.elapsed / instance.duration
		var frame_index = int(progress * total_frames)
		frame_index = min(frame_index, total_frames - 1)

		# Apply frame data
		var frame: EchoFrame = instance.recorded_actions[frame_index]
		pos.x = frame.position.x
		pos.y = frame.position.y
		vel.x = frame.velocity.x
		vel.y = frame.velocity.y
		if abs(vel.x) < 1.0:
			vel.x = float(frame.facing) * 50.0  # facing hint for combat (echo moves via position, not velocity)

		if sprite:
			sprite.animation = frame.animation
			sprite.flip_h = frame.facing < 0
			sprite.modulate = Color(0.0, 0.8, 1.0, 0.6)  # Cyan, translucent

		if weapon:
			weapon.is_attacking = frame.is_attacking
			weapon.attack_type = frame.attack_type
			weapon.hitbox_active = frame.is_attacking

		# Sync node position
		var node = get_node(echo_id)
		if node and node is Node2D:
			node.position = Vector2(pos.x, pos.y)


func _destroy_echo(echo_id: int) -> void:
	echo_ended.emit(echo_id)

	# Destroy associated node if exists
	var node = get_node(echo_id)
	if node:
		node.queue_free()

	ecs.destroy_entity(echo_id)
