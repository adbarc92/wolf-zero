extends Node
## Main game controller
##
## Initializes ECS systems and manages game flow.

@onready var game: Node2D = $Game
@onready var entities_node: Node2D = $Game/Entities
@onready var camera: Camera2D = $Game/Camera2D

var _player_entity_id: int = -1
var _partner_entity_id: int = -1
var _player_spawn: Vector2
var _echo_was_ready: bool = false
var _arenas_activated: Array = []
var _arena_enemies: Dictionary = {}  # arena_index -> Array[entity_id]
var _current_arena: int = -1
var _won: bool = false
var _audio: AudioManager
var _level: Level
var _gauntlet: BossGauntlet = BossGauntlet.new()
var _gauntlet_enemies: Array = []
var _coop: CoopSession = CoopSession.new()
var _coop_clock: float = 0.0
var _last_attacker_slot: Dictionary = {}  # target_entity_id -> player slot (1 or 2)
var _p2_view: CoopViewport = CoopViewport.new()
var _syncing_shared_charges: bool = false


const _ARCHETYPES := {
	"ronin_drone": {
		"health": 50, "damage": 18, "speed": 210.0, "armor_hits": 0,
		"is_ranged": false, "detection": 320.0, "attack_range": 52.0, "tint": Color(0.95, 0.9, 1.0),
	},
	"cyber_ashigaru": {
		"health": 30, "damage": 14, "speed": 260.0, "armor_hits": 0,
		"is_ranged": true, "detection": 420.0, "attack_range": 320.0, "tint": Color(0.7, 1.0, 0.8),
	},
	"oni_mech": {
		"health": 120, "damage": 30, "speed": 140.0, "armor_hits": 3,
		"is_ranged": false, "detection": 300.0, "attack_range": 60.0, "tint": Color(1.0, 0.6, 0.5),
	},
	"elite_oni": {
		"health": 200, "damage": 38, "speed": 170.0, "armor_hits": 4,
		"is_ranged": false, "detection": 380.0, "attack_range": 64.0, "tint": Color(1.0, 0.3, 0.3),
	},
	"shinobi_ghost": {
		"health": 40, "damage": 16, "speed": 300.0, "armor_hits": 0,
		"is_ranged": false, "behavior": "shinobi", "detection": 500.0,
		"attack_range": 60.0, "tint": Color(0.5, 0.5, 0.7),
	},
	"tech_priest": {
		"health": 35, "damage": 6, "speed": 230.0, "armor_hits": 0,
		"is_ranged": false, "behavior": "support", "detection": 520.0,
		"attack_range": 40.0, "tint": Color(0.7, 0.9, 0.5),
	},
}

const _DEFAULT_ARCHETYPE := {
	"health": 50, "damage": 18, "speed": 200.0, "armor_hits": 0,
	"is_ranged": false, "detection": 300.0, "attack_range": 50.0, "tint": Color.WHITE,
}


static func archetype(kind: String) -> Dictionary:
	return _ARCHETYPES.get(kind, _DEFAULT_ARCHETYPE)


func _ready() -> void:
	_initialize_ecs()
	_connect_signals()
	_setup_vfx_manager()
	add_child(SceneBackdrop.new())

	_audio = AudioManager.new()
	add_child(_audio)

	# First-run onboarding prompts (Lane D). Shown once, then persisted as seen.
	if not GameState.player_data.get("tutorial_seen", false):
		add_child(Tutorial.new())
		GameState.player_data["tutorial_seen"] = true
		GameState.save_game()

	add_child(ScreenManager.new())
	process_mode = Node.PROCESS_MODE_ALWAYS   # so _unhandled_input/_process run while paused

	# Dev-only on-screen input-action guide (F1 to toggle)
	if OS.is_debug_build():
		add_child(DebugOverlay.new())

	var touch := TouchControls.new()
	if OS.is_debug_build():
		touch.force_visible = true
	add_child(touch)

	GameState.current_state = GameState.State.MENU


func _initialize_ecs() -> void:
	ECS.register_system(InputSystem.new())
	# Momentum runs second, straight after input: a Broken combatant has to have
	# its inputs and hitbox dropped before Parry/Dodge/Combat read them.
	ECS.register_system(MomentumSystem.new())
	ECS.register_system(AISystem.new())
	ECS.register_system(BossSystem.new())
	ECS.register_system(ParrySystem.new())
	ECS.register_system(JumpSystem.new())
	ECS.register_system(DodgeSystem.new())
	ECS.register_system(MovementSystem.new())
	ECS.register_system(PhysicsSyncSystem.new())
	ECS.register_system(EchoSystem.new())
	ECS.register_system(CombatSystem.new())
	ECS.register_system(ProjectileSystem.new())
	ECS.register_system(HealthSystem.new())

	var anim := AnimationSystem.new()
	anim.frame_sets = {
		"player": CharacterFrames.player(),
		"enemy": CharacterFrames.enemy(),
		"boss": CharacterFrames.boss(),
	}
	ECS.register_system(anim)

	print("ECS initialized with %d systems" % ECS.get_debug_info().system_count)


func _setup_vfx_manager() -> void:
	# Set camera for screen shake
	VFXManager.set_camera(camera)

	# Set effect container for spawning VFX
	VFXManager.set_effect_container(entities_node)


func _connect_signals() -> void:
	# Connect combat system signals to game events
	var combat_system: CombatSystem = ECS.get_system(CombatSystem)
	if combat_system:
		combat_system.entity_damaged.connect(_on_entity_damaged)
		combat_system.entity_died.connect(_on_entity_died)
		combat_system.parried.connect(_on_parried)
		combat_system.attack_hit.connect(_on_combat_attack_hit)
		combat_system.deathblow.connect(_on_deathblow)
		# SFX
		combat_system.attack_started.connect(_on_sfx_attack_started)
		combat_system.attack_hit.connect(_on_sfx_attack_hit)
		combat_system.parried.connect(_on_sfx_parried)
		combat_system.blocked.connect(_on_sfx_blocked)
		combat_system.entity_died.connect(_on_sfx_entity_died)

	# Connect momentum system signals
	var momentum_system: MomentumSystem = ECS.get_system(MomentumSystem)
	if momentum_system:
		momentum_system.momentum_changed.connect(_on_momentum_changed)
		momentum_system.charge_banked.connect(_on_charge_banked)
		momentum_system.charge_spent.connect(_on_charge_spent)
		momentum_system.entity_broken.connect(_on_entity_broken)
		momentum_system.entity_recovered.connect(_on_entity_recovered)

	# Connect echo system signals
	var echo_system: EchoSystem = ECS.get_system(EchoSystem)
	if echo_system:
		echo_system.echo_activated.connect(_on_echo_activated)
		echo_system.echo_ended.connect(_on_echo_ended)
		echo_system.echo_activated.connect(_on_sfx_echo)

	# Connect SFX for jump / dodge / projectile systems
	var jump_system = ECS.get_system(JumpSystem)
	if jump_system:
		jump_system.jumped.connect(_on_sfx_jumped)
	var dodge_system = ECS.get_system(DodgeSystem)
	if dodge_system:
		dodge_system.dodge_started.connect(_on_sfx_dodge)
	var projectile_system = ECS.get_system(ProjectileSystem)
	if projectile_system:
		projectile_system.projectile_hit.connect(_on_sfx_projectile_hit)


func _start_level() -> void:
	GameState.active_mode = "campaign"
	_gauntlet.fail_run()
	_gauntlet_enemies.clear()
	GameState.begin_run()
	GameEvents.lives_changed.emit(GameState.lives)
	_arenas_activated.clear()
	_arena_enemies.clear()
	_current_arena = -1
	_won = false
	_level = Levels.create(GameState.current_level_id)
	_player_spawn = _level.spawn
	_player_entity_id = _spawn_player(_player_spawn)
	GameState.player_entity_id = _player_entity_id
	_build_level()
	GameEvents.ui_show_message.emit(_level.display_name, 2.5)


func _start_gauntlet() -> void:
	if _partner_entity_id >= 0:
		drop_out_partner()
	GameState.active_mode = "gauntlet"
	GameState.begin_run()
	GameEvents.lives_changed.emit(GameState.lives)
	_arenas_activated.clear()
	_arena_enemies.clear()
	_gauntlet_enemies.clear()
	_current_arena = -1
	_won = false
	_level = Level.new()
	_level.display_name = "Boss Gauntlet"
	_level.spawn = Vector2(320, 540)
	_level.floor_y = 600.0
	_level.extent_x = 1280.0
	_level.goal_x = 1280.0
	_player_spawn = _level.spawn
	_player_entity_id = _spawn_player(_player_spawn)
	GameState.player_entity_id = _player_entity_id
	_add_platform(Vector2(640, 620), Vector2(1600, 40))
	camera.limit_left = 0
	camera.limit_right = 1280
	camera.limit_top = -400
	camera.limit_bottom = 720
	_gauntlet.start()
	_spawn_gauntlet_bout()


func _spawn_gauntlet_bout() -> void:
	_gauntlet_enemies.clear()
	var bout := _gauntlet.current_bout_data()
	if bout.is_empty():
		return
	for spec in bout.enemies:
		if BossRegistry.is_boss(spec[0]):
			_gauntlet_enemies.append(_spawn_boss(spec[1], spec[0]))
		else:
			_gauntlet_enemies.append(_spawn_enemy(spec[1], spec[0]))
	GameEvents.ui_show_message.emit(bout.name, 2.5)


func _on_gauntlet_bout_cleared() -> void:
	var health = ECS.get_component(_player_entity_id, "health")
	var momentum = ECS.get_component(_player_entity_id, "momentum")
	var hp: int = health.current if health else 0
	var charges: int = momentum.charges if momentum else 0
	var next_state := _gauntlet.advance_bout(hp, charges)
	if next_state.completed:
		_won = true
		var summary := _gauntlet.summary()
		GameState.record_gauntlet_run(summary)
		GameState.save_game()
		GameEvents.ui_show_message.emit(
			"GAUNTLET CLEAR  RANK %s  %d" % [summary.rank, summary.score], 4.0
		)
		GameState.win_run()
		get_tree().paused = true
	else:
		_spawn_gauntlet_bout()


func drop_in_partner(spawn_pos: Vector2 = Vector2.ZERO) -> bool:
	if _player_entity_id < 0 or _partner_entity_id >= 0 or _gauntlet.active:
		return false
	var pos := spawn_pos
	if pos == Vector2.ZERO:
		var p1 = ECS.get_component(_player_entity_id, "position")
		pos = Vector2(p1.x - 48.0, p1.y) if p1 else _player_spawn
	if not _coop.drop_in(2, pos):
		return false
	_partner_entity_id = _spawn_player(pos, true, "p2_local")
	var p1_mom = ECS.get_component(_player_entity_id, "momentum")
	if p1_mom:
		_coop.shared_charges = p1_mom.charges
		_sync_shared_charges_to_players()
	_p2_view.attach(self, get_viewport().world_2d, pos, _level)
	GameState.is_solo = false
	var ph = ECS.get_component(_partner_entity_id, "health")
	GameEvents.coop_partner_updated.emit(ph.current, ph.max, false)
	GameEvents.ui_show_message.emit("Partner Joined (IJKL + U/O/P)", 2.0)
	return true


func drop_out_partner() -> void:
	if _partner_entity_id < 0:
		return
	# Resolve outstanding downed state before removing P2 so drop-out/rejoin
	# cannot bypass bleed-out or life deduction.
	if _coop.is_downed(2):
		var run_over := GameState.lose_life()
		GameEvents.lives_changed.emit(GameState.lives)
		if run_over:
			get_tree().paused = true
	_p2_view.detach()
	var node = ECS.get_entity_node(_partner_entity_id)
	if node:
		node.queue_free()
	if ECS.entity_exists(_partner_entity_id):
		ECS.destroy_entity(_partner_entity_id)
	_partner_entity_id = -1
	_coop.drop_out(2)
	GameState.is_solo = true
	GameEvents.coop_partner_left.emit()
	GameEvents.ui_show_message.emit("Partner Left — Solo Mode", 1.8)


func _sync_shared_charges_to_players() -> void:
	if _syncing_shared_charges:
		return
	_syncing_shared_charges = true
	var max_charges := CoopSession.MAX_SHARED_CHARGES
	for pid in [_player_entity_id, _partner_entity_id]:
		if pid >= 0 and ECS.entity_exists(pid):
			var m = ECS.get_component(pid, "momentum")
			if m:
				max_charges = m.charges_max
				m.charges = clampi(_coop.shared_charges, 0, max_charges)
	GameEvents.charges_changed.emit(_coop.shared_charges, max_charges)
	_syncing_shared_charges = false


func _clear_level() -> void:
	_p2_view.detach()
	_last_attacker_slot.clear()
	if _partner_entity_id >= 0:
		_coop.drop_out(2)
		_partner_entity_id = -1
		GameState.is_solo = true
		GameEvents.coop_partner_left.emit()
	ECS.clear_all()
	for c in entities_node.get_children():
		c.queue_free()
	var world = game.get_node_or_null("World")
	if world:
		for c in world.get_children():
			c.queue_free()
	var win = get_node_or_null("WinLayer")
	if win:
		win.queue_free()
	_player_entity_id = -1


func _restart_level() -> void:
	_clear_level()
	await get_tree().process_frame
	if GameState.active_mode == "gauntlet":
		_start_gauntlet()
	else:
		_start_level()


## Level cleared: advance into the next registered level, or finish the run if
## this was the last one. Drives progression through GameState.current_level_id.
func _advance_or_finish() -> void:
	var next_id := Levels.next_after(GameState.current_level_id)
	if next_id != "":
		GameState.current_level_id = next_id
		GameEvents.ui_show_message.emit("Stage Clear", 2.0)
		_restart_level()
	else:
		GameState.win_run()
		get_tree().paused = true


func _build_level() -> void:
	for p in _level.platforms():
		_add_platform(p[0], p[1])
	camera.limit_left = 0
	camera.limit_right = int(_level.extent_x)
	camera.limit_top = -400
	camera.limit_bottom = int(_level.floor_y) + 120

	var goal := ColorRect.new()
	goal.size = Vector2(20, 300)
	goal.position = Vector2(_level.goal_x, _level.floor_y - 300)
	goal.color = Color(0.0, 0.9, 1.0, 0.6)
	game.get_node("World").add_child(goal)


func _spawn_player(position: Vector2, is_local: bool = true, control_source: String = "p1") -> int:
	# Create player node (for rendering)
	var player_node = CharacterBody2D.new()
	player_node.name = "Player" if control_source == "p1" else "Player2"
	player_node.position = position
	player_node.add_to_group("player")
	entities_node.add_child(player_node)

	# Add collision shape
	var collision = CollisionShape2D.new()
	var shape = RectangleShape2D.new()
	shape.size = Vector2(32, 64)
	collision.shape = shape
	collision.position = Vector2(0, 0)
	player_node.add_child(collision)

	# Visual is created by AnimationSystem (AnimatedSprite2D named "Anim").

	# Create entity with ECS
	var entity_id = ECS.create_entity_with_node(player_node)

	# Add components
	ECS.add_component(entity_id, "position", Components.position(position.x, position.y))
	ECS.add_component(entity_id, "velocity", Components.velocity())
	ECS.add_component(entity_id, "collision", Components.collision(32, 64))
	ECS.add_component(entity_id, "sprite", Components.sprite())
	ECS.add_component(entity_id, "health", Components.health(100))
	ECS.add_component(entity_id, "weapon", Components.weapon(15, 0.25))
	ECS.add_component(entity_id, "momentum", Components.momentum())
	ECS.add_component(entity_id, "platformer", Components.platformer(-650))
	ECS.add_component(entity_id, "dodge", Components.dodge())
	ECS.add_component(entity_id, "parry", Components.parry())
	var inp := Components.input_state()
	inp["is_local"] = is_local
	inp["control_source"] = control_source
	ECS.add_component(entity_id, "input_state", inp)
	ECS.add_component(entity_id, "echo_data", Components.echo_data())
	ECS.add_component(entity_id, "tag_player", Components.tag_player())

	# Apply unlocked abilities from save
	var platformer = ECS.get_component(entity_id, "platformer")
	platformer.has_dash = GameState.player_data.has_dash
	platformer.has_grapple = GameState.player_data.has_grapple
	platformer.has_air_dash = GameState.player_data.has_air_dash
	platformer.has_dash = true  # Slice grants dash (P0)

	# Mega Man X-style responsiveness, applied to the player only: the shared
	# component defaults stay slower so enemies still ramp up and coast, which is
	# what makes them readable. Ground movement here reaches speed and stops in
	# about a frame, and dash re-arms almost immediately so it can be chained.
	var vel = ECS.get_component(entity_id, "velocity")
	vel.acceleration = 8000.0
	vel.friction = 6000.0
	platformer.dash_cooldown_time = 0.05

	# Apply echo upgrades. Echo's cost is a Charge, so there is no cooldown to set.
	var echo_data = ECS.get_component(entity_id, "echo_data")
	echo_data.max_record_time = GameState.player_data.echo_record_time

	if control_source == "p1":
		GameEvents.player_spawned.emit(entity_id)
		print("Player spawned with entity ID: ", entity_id)

		# Emit initial HUD values
		var health = ECS.get_component(entity_id, "health")
		GameEvents.ui_update_health.emit(health.current, health.max)

		var momentum = ECS.get_component(entity_id, "momentum")
		GameEvents.ui_update_momentum.emit(momentum.current, momentum.max)
		GameEvents.charges_changed.emit(momentum.charges, momentum.charges_max)

	return entity_id


func _spawn_enemy(position: Vector2, enemy_type: String) -> int:
	# Create enemy node
	var enemy_node = CharacterBody2D.new()
	enemy_node.name = "Enemy_" + str(ECS._next_entity_id)
	enemy_node.position = position
	entities_node.add_child(enemy_node)

	# Add collision shape
	var collision = CollisionShape2D.new()
	var shape = RectangleShape2D.new()
	shape.size = Vector2(32, 64)
	collision.shape = shape
	enemy_node.add_child(collision)

	# Visual is created by AnimationSystem (AnimatedSprite2D named "Anim").

	# Create entity
	var entity_id = ECS.create_entity_with_node(enemy_node)

	# Add components
	ECS.add_component(entity_id, "position", Components.position(position.x, position.y))
	ECS.add_component(entity_id, "velocity", Components.velocity())
	ECS.add_component(entity_id, "collision", Components.collision(32, 64))
	ECS.add_component(entity_id, "sprite", Components.sprite())
	ECS.get_component(entity_id, "sprite").frame_set = "enemy"

	# Apply archetype-driven setup
	var arch := archetype(enemy_type)
	var base_health = int(arch.health)
	if GameState.is_solo:
		base_health = int(base_health * 0.85)  # 15% reduction
	ECS.add_component(entity_id, "health", Components.health(base_health))
	ECS.add_component(entity_id, "weapon", Components.weapon(int(arch.damage), 0.5))
	ECS.add_component(entity_id, "momentum", Components.enemy_momentum())
	ECS.add_component(entity_id, "platformer", Components.platformer())
	ECS.add_component(entity_id, "ai", Components.ai("patrol"))
	ECS.add_component(entity_id, "enemy", Components.enemy(enemy_type))
	ECS.add_component(entity_id, "tag_enemy", Components.tag_enemy())

	# Apply archetype values
	var avel = ECS.get_component(entity_id, "velocity"); avel.max_speed = arch.speed
	var aenemy = ECS.get_component(entity_id, "enemy")
	aenemy.is_ranged = arch.is_ranged
	aenemy.has_armor = arch.armor_hits > 0
	aenemy.armor_hits = arch.armor_hits
	ECS.get_component(entity_id, "enemy").behavior = arch.get("behavior", "melee")
	var aai = ECS.get_component(entity_id, "ai")
	aai.detection_range = arch.detection
	aai.attack_range = arch.attack_range
	ECS.get_component(entity_id, "sprite").modulate = arch.tint

	# Set up patrol points
	var ai = ECS.get_component(entity_id, "ai")
	ai.patrol_points = [
		Vector2(position.x - 100, position.y),
		Vector2(position.x + 100, position.y),
	]

	print("Enemy spawned: ", enemy_type, " with entity ID: ", entity_id)
	return entity_id


func _spawn_boss(position: Vector2, kind: String = "crimson_ronin") -> int:
	var cfg := BossRegistry.get_config(kind)
	var node = CharacterBody2D.new()
	node.name = cfg.name.replace(" ", "")
	node.position = position
	node.scale = Vector2(cfg.scale, cfg.scale)
	entities_node.add_child(node)
	var cs = CollisionShape2D.new()
	var shape = RectangleShape2D.new(); shape.size = Vector2(32, 64)
	cs.shape = shape; node.add_child(cs)
	var id = ECS.create_entity_with_node(node)
	ECS.add_component(id, "position", Components.position(position.x, position.y))
	ECS.add_component(id, "velocity", Components.velocity())
	ECS.add_component(id, "collision", Components.collision(32, 64))
	var spr = Components.sprite(); spr.frame_set = "boss"; spr.modulate = cfg.tint
	ECS.add_component(id, "sprite", spr)
	ECS.add_component(id, "health", Components.health(cfg.hp))
	ECS.add_component(id, "weapon", Components.weapon(cfg.dmg, 0.5))
	ECS.add_component(id, "momentum", Components.enemy_momentum())
	ECS.add_component(id, "platformer", Components.platformer())
	var en = Components.enemy(kind); en.facing = -1
	ECS.add_component(id, "enemy", en)
	ECS.add_component(id, "boss", Components.boss(cfg.name))
	ECS.add_component(id, "tag_enemy", Components.tag_enemy())
	var bc = ECS.get_component(id, "boss"); bc.kind = kind; bc.is_final = cfg.final
	bc.max_phases = cfg.max_phases
	GameEvents.ui_show_message.emit(cfg.name, 2.5)
	GameEvents.boss_spawned.emit(cfg.name)
	GameEvents.boss_health.emit(cfg.hp, cfg.hp)
	return id


func _activate_arena(index: int) -> void:
	_arenas_activated.append(index)
	_current_arena = index
	var arena = _level.arenas()[index]
	_player_spawn = arena.checkpoint
	var ids: Array = []
	for spec in arena.enemies:
		if BossRegistry.is_boss(spec[0]):
			ids.append(_spawn_boss(spec[1], spec[0]))
		else:
			ids.append(_spawn_enemy(spec[1], spec[0]))
	_arena_enemies[index] = ids


func _restore_arena(index: int) -> void:
	# Despawn any survivors from this arena.
	for eid in _arena_enemies.get(index, []):
		if ECS.entity_exists(eid):
			var n = ECS.get_entity_node(eid)
			if n:
				n.queue_free()
			ECS.destroy_entity(eid)
	# Re-spawn the roster.
	var arena = _level.arenas()[index]
	var ids: Array = []
	for spec in arena.enemies:
		if BossRegistry.is_boss(spec[0]):
			ids.append(_spawn_boss(spec[1], spec[0]))
		else:
			ids.append(_spawn_enemy(spec[1], spec[0]))
	_arena_enemies[index] = ids


func _add_platform(position: Vector2, size: Vector2) -> void:
	var platform = StaticBody2D.new()
	platform.position = position
	game.get_node("World").add_child(platform)

	var collision = CollisionShape2D.new()
	var shape = RectangleShape2D.new()
	shape.size = size
	collision.shape = shape
	platform.add_child(collision)

	var visual = ColorRect.new()
	visual.size = size
	visual.position = -size / 2
	visual.color = Color(0.3, 0.2, 0.4)
	platform.add_child(visual)


func _unhandled_input(event: InputEvent) -> void:
	match GameState.current_state:
		GameState.State.MENU:
			if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_G:
				if GameState.gauntlet_unlocked or OS.is_debug_build():
					_start_gauntlet()
				else:
					GameEvents.ui_show_message.emit(
						"Defeat a campaign boss to unlock Boss Gauntlet", 2.5
					)
			elif event.is_action_pressed("ui_accept") or event.is_action_pressed("jump"):
				GameState.current_level_id = Levels.first()
				_start_level()
		GameState.State.PLAYING:
			if event.is_action_pressed("pause"):
				GameState.pause_game()
			elif event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F3:
				if _gauntlet.active:
					GameEvents.ui_show_message.emit("Boss Gauntlet is solo-ranked", 2.0)
				elif _partner_entity_id < 0:
					drop_in_partner()
				else:
					drop_out_partner()
		GameState.State.PAUSED:
			if event.is_action_pressed("pause"):
				GameState.resume_game()
			elif event.is_action_pressed("restart"):
				GameState.resume_game()
				_restart_level()
		GameState.State.VICTORY, GameState.State.GAME_OVER:
			if event.is_action_pressed("restart"):
				get_tree().paused = false
				_restart_level()


func _active_player_xs() -> Array:
	var xs: Array = []
	for pid in ECS.get_entities_with("tag_player"):
		var p = ECS.get_component(pid, "position")
		if p:
			xs.append(p.x)
	return xs


func _process(delta: float) -> void:
	_process_dying(delta)

	if _player_entity_id < 0:
		return

	if GameState.current_state == GameState.State.PLAYING:
		_coop_clock += delta
		if _gauntlet.active:
			_gauntlet.tick(delta)

		# Update camera to follow local player independently (ADR 0002)
		var player_pos = ECS.get_component(_player_entity_id, "position")
		if player_pos:
			_coop.update_player_pos(1, Vector2(player_pos.x, player_pos.y))
			if _partner_entity_id >= 0 and ECS.entity_exists(_partner_entity_id):
				var p2 = ECS.get_component(_partner_entity_id, "position")
				if p2:
					_coop.update_player_pos(2, Vector2(p2.x, p2.y))
					_tick_partner_revive(delta, Vector2(player_pos.x, player_pos.y), Vector2(p2.x, p2.y))
					_p2_view.update_target(_coop.camera_target_for(2), _level.floor_y)
			var cam_target := _coop.camera_target_for(1)
			camera.position = Vector2(cam_target.x, _level.floor_y - 120)

			var bosses = ECS.get_entities_with("boss")
			if bosses.size() > 0:
				var bh = ECS.get_component(bosses[0], "health")
				if bh:
					GameEvents.boss_health.emit(bh.current, bh.max)

			if not _gauntlet.active:
				var idx = _level.arena_to_activate_for_players(
					_active_player_xs(), _arenas_activated
				)
				if idx >= 0:
					_activate_arena(idx)

				var final_idx = _level.arenas().size() - 1
				var final_cleared = _arenas_activated.has(final_idx) \
					and _arena_enemies.has(final_idx) \
					and _living_count(_arena_enemies[final_idx]) == 0
				if not _won and _level.is_level_won(player_pos.x, final_cleared):
					_won = true
					_advance_or_finish()

	# Echo readiness is the Charge pool and nothing else.
	var momentum = ECS.get_component(_player_entity_id, "momentum")
	if momentum:
		var echo_ready: bool = momentum.charges > 0
		if echo_ready != _echo_was_ready:
			_echo_was_ready = echo_ready
			if echo_ready:
				GameEvents.echo_ready.emit()
			else:
				GameEvents.echo_not_ready.emit()


# =============================================================================
# EVENT HANDLERS
# =============================================================================

func _on_entity_damaged(entity_id: int, damage: int, current_hp: int) -> void:
	var health = ECS.get_component(entity_id, "health")
	var max_hp = health.max if health else 100

	if entity_id == _player_entity_id:
		if _gauntlet.active:
			_gauntlet.record_hit_taken()
		GameEvents.player_damaged.emit(damage, current_hp)
		GameEvents.ui_update_health.emit(current_hp, max_hp)
	elif entity_id == _partner_entity_id:
		GameEvents.coop_partner_updated.emit(current_hp, max_hp, _coop.is_downed(2))
	else:
		GameEvents.enemy_damaged.emit(entity_id, damage)

	# Show damage number
	var pos = ECS.get_component(entity_id, "position")
	if pos:
		GameEvents.ui_show_damage_number.emit(Vector2(pos.x, pos.y - 40), damage, false)

	# Visual feedback
	var node = ECS.get_entity_node(entity_id)
	if node:
		var tween = create_tween()
		var sprite = node.get_node_or_null("Anim")
		if sprite:
			tween.tween_property(sprite, "modulate", Color.RED, 0.05)
			tween.tween_property(sprite, "modulate", Color.WHITE, 0.1)


static func _is_victory(living_enemy_count: int) -> bool:
	return living_enemy_count <= 0


func _living_count(ids: Array) -> int:
	var n := 0
	for eid in ids:
		if ECS.entity_exists(eid):
			n += 1
	return n


static func _respawn_player_state(health: Dictionary, pos: Dictionary, spawn: Vector2) -> void:
	health.current = health.max
	health.invincible = false
	health.invincibility_timer = 0.0
	pos.x = spawn.x
	pos.y = spawn.y


func _tick_partner_revive(delta: float, p1_pos: Vector2, p2_pos: Vector2) -> void:
	if not _coop.is_downed(2):
		return
	var in_range := p1_pos.distance_to(p2_pos) <= 96.0
	var inp = ECS.get_component(_player_entity_id, "input_state")
	var holding: bool = bool(inp and (inp.crouch_pressed or inp.parry_held))
	var outcome := _coop.tick_revive(2, delta, in_range, holding)
	if outcome == "revived":
		if ECS.has_component(_partner_entity_id, "downed"):
			ECS.remove_component(_partner_entity_id, "downed")
		var ph = ECS.get_component(_partner_entity_id, "health")
		if ph:
			ph.current = maxi(1, int(ph.max / 2))
			ph.invincible = false
			GameEvents.coop_partner_updated.emit(ph.current, ph.max, false)
		GameEvents.ui_show_message.emit("Partner Revived!", 1.8)
	elif outcome == "bled_out":
		if ECS.has_component(_partner_entity_id, "downed"):
			ECS.remove_component(_partner_entity_id, "downed")
		_finish_player_death(_partner_entity_id)


func _on_entity_died(entity_id: int) -> void:
	if entity_id == _partner_entity_id:
		if not _coop.is_downed(2):
			_coop.mark_downed(2)
			ECS.add_component(entity_id, "downed", {"timer": CoopSession.DOWNED_DURATION})
			var vel = ECS.get_component(entity_id, "velocity")
			if vel:
				vel.x = 0.0
			var weapon = ECS.get_component(entity_id, "weapon")
			if weapon:
				weapon.hitbox_active = false
			var ph = ECS.get_component(entity_id, "health")
			var max_hp: int = ph.max if ph else 100
			if ph:
				ph.invincible = true
			GameEvents.coop_partner_updated.emit(0, max_hp, true)
			GameEvents.ui_show_message.emit("Partner Downed! Hold Crouch/Parry nearby to revive", 2.5)
		return
	if ECS.has_component(entity_id, "dying"):
		return  # already dying
	# Freeze the entity and play its death animation; despawn/respawn is deferred.
	ECS.add_component(entity_id, "dying", Components.dying())
	var vel = ECS.get_component(entity_id, "velocity")
	if vel:
		vel.x = 0.0
	var ai = ECS.get_component(entity_id, "ai")
	if ai:
		ai.state = "dead"  # AISystem has no "dead" case -> it idles; that's fine
	var weapon = ECS.get_component(entity_id, "weapon")
	if weapon:
		weapon.hitbox_active = false
	if entity_id == _player_entity_id:
		GameEvents.player_died.emit()


func _process_dying(delta: float) -> void:
	for eid in ECS.get_entities_with("dying"):
		var d = ECS.get_component(eid, "dying")
		d.timer -= delta
		if d.timer > 0.0:
			continue
		if eid == _player_entity_id:
			_finish_player_death(eid)
		else:
			_finish_enemy_death(eid)


func _finish_player_death(eid: int) -> void:
	ECS.remove_component(eid, "dying")
	var run_over := GameState.lose_life()
	GameEvents.lives_changed.emit(GameState.lives)
	if run_over:
		if _gauntlet.active:
			_gauntlet.fail_run()
		# Defeated: freeze the field under the DEFEAT overlay.
		get_tree().paused = true
		return
	# Otherwise respawn at checkpoint (existing logic):
	var health = ECS.get_component(eid, "health")
	var pos = ECS.get_component(eid, "position")
	_respawn_player_state(health, pos, _player_spawn)
	var node = ECS.get_entity_node(eid)
	if node:
		node.position = _player_spawn
		if node is CharacterBody2D:
			node.velocity = Vector2.ZERO
	if eid == _partner_entity_id:
		GameEvents.coop_partner_updated.emit(health.current, health.max, false)
	else:
		GameEvents.ui_update_health.emit(health.current, health.max)
	print("Player respawned")
	if not _gauntlet.active and _current_arena >= 0 and eid == _player_entity_id:
		_restore_arena(_current_arena)


func _finish_enemy_death(eid: int) -> void:
	var enemy = ECS.get_component(eid, "enemy")
	var enemy_type = enemy.type if enemy else "unknown"
	GameEvents.enemy_killed.emit(eid, enemy_type)

	# Give XP
	GameState.add_xp(25)
	GameState.add_currency("neon_yen", 10)

	var b = ECS.get_component(eid, "boss")
	if b and not _gauntlet.active:
		if not GameState.gauntlet_unlocked:
			GameState.unlock_gauntlet()
			GameState.save_game()
		if b.get("is_final", true) and not _won:
			_won = true
			GameEvents.boss_defeated.emit()
			_advance_or_finish()
	elif b and _gauntlet.active:
		GameEvents.boss_defeated.emit()

	# Destroy enemy (this also removes its dying component)
	var node = ECS.get_entity_node(eid)
	if node:
		node.queue_free()
	ECS.destroy_entity(eid)

	if _gauntlet.active and _living_count(_gauntlet_enemies) == 0:
		_on_gauntlet_bout_cleared()


func _on_momentum_changed(entity_id: int, current: float, max_val: float) -> void:
	if entity_id == _player_entity_id:
		GameEvents.momentum_changed.emit(current, max_val, current / max_val)
		GameEvents.ui_update_momentum.emit(current, max_val)


func _on_charge_banked(entity_id: int, charges: int) -> void:
	if entity_id != _player_entity_id and entity_id != _partner_entity_id:
		return
	if _coop.is_coop():
		var m = ECS.get_component(entity_id, "momentum")
		var max_charges: int = m.charges_max if m else CoopSession.MAX_SHARED_CHARGES
		_coop.bank_charge(max_charges)
		_sync_shared_charges_to_players()
		return
	if entity_id == _player_entity_id:
		var momentum = ECS.get_component(entity_id, "momentum")
		var max_c: int = momentum.charges_max if momentum else charges
		GameEvents.charges_changed.emit(charges, max_c)


func _on_charge_spent(entity_id: int, charges: int) -> void:
	if entity_id != _player_entity_id and entity_id != _partner_entity_id:
		return
	if _coop.is_coop():
		_coop.spend_charge()
		_sync_shared_charges_to_players()
		return
	if entity_id == _player_entity_id:
		var momentum = ECS.get_component(entity_id, "momentum")
		var max_c: int = momentum.charges_max if momentum else charges
		GameEvents.charges_changed.emit(charges, max_c)


func _on_entity_broken(entity_id: int) -> void:
	if entity_id == _player_entity_id:
		GameEvents.momentum_broken.emit()
	elif entity_id != _partner_entity_id:
		if _gauntlet.active:
			_gauntlet.record_break()
		var breaker_slot: int = int(_last_attacker_slot.get(entity_id, 1))
		_coop.register_break(breaker_slot, entity_id)


func _on_entity_recovered(entity_id: int) -> void:
	if entity_id == _player_entity_id:
		GameEvents.momentum_recovered.emit()
	else:
		_coop.clear_break(entity_id)


func _on_echo_activated(_owner_id: int, _echo_entity_id: int) -> void:
	GameEvents.echo_activated.emit()
	print("Echo activated!")


func _on_echo_ended(_echo_entity_id: int) -> void:
	GameEvents.echo_ended.emit()


func _player_slot(entity_id: int) -> int:
	if entity_id == _player_entity_id:
		return 1
	if entity_id == _partner_entity_id:
		return 2
	return 0


func _on_parried(defender_id: int, attacker_id: int) -> void:
	if defender_id == _player_entity_id and _gauntlet.active:
		_gauntlet.record_parry()
	var slot := _player_slot(defender_id)
	if slot > 0:
		_last_attacker_slot[attacker_id] = slot
		var pos = ECS.get_component(defender_id, "position")
		if pos and _coop.register_parry(slot, Vector2(pos.x, pos.y), _coop_clock):
			_coop.bank_charge()
			_sync_shared_charges_to_players()
			GameEvents.ui_show_message.emit("LINKED DEFLECT!", 1.5)
	print("Parry!")


func _on_combat_attack_hit(attacker_id: int, target_id: int, _damage: int) -> void:
	var slot := _player_slot(attacker_id)
	if slot > 0:
		_last_attacker_slot[target_id] = slot
		if _coop.register_hit(slot, target_id, _coop_clock):
			var msys: MomentumSystem = ECS.get_system(MomentumSystem)
			if msys:
				msys.add_momentum(attacker_id, 10.0)


func _on_deathblow(attacker_id: int, target_id: int) -> void:
	var slot := _player_slot(attacker_id)
	if slot > 0 and _coop.is_deathblow_handoff(slot, target_id):
		var msys: MomentumSystem = ECS.get_system(MomentumSystem)
		if msys:
			msys.add_momentum(attacker_id, 25.0)
		GameEvents.ui_show_message.emit("DEATHBLOW HANDOFF!", 1.5)
	_coop.clear_break(target_id)


# =============================================================================
# SFX HANDLERS
# =============================================================================

func _on_sfx_attack_started(_eid: int, _atype: String) -> void:
	if _audio: _audio.play("slash")
func _on_sfx_attack_hit(_aid: int, _tid: int, _dmg: int) -> void:
	if _audio: _audio.play("hit")
func _on_sfx_parried(_d: int, _a: int) -> void:
	if _audio: _audio.play("parry")
func _on_sfx_blocked(_d: int, _a: int) -> void:
	if _audio: _audio.play("block")
func _on_sfx_entity_died(_eid: int) -> void:
	if _audio: _audio.play("death")
func _on_sfx_jumped(_eid: int) -> void:
	if _audio: _audio.play("jump")
func _on_sfx_dodge(_eid: int) -> void:
	if _audio: _audio.play("dodge")
func _on_sfx_echo(_eid: int, _echo: int) -> void:
	if _audio: _audio.play("echo")
func _on_sfx_projectile_hit(_pid: int, _tid: int) -> void:
	if _audio: _audio.play("hit_light")
