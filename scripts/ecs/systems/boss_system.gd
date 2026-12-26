class_name BossSystem
extends ECSSystem
## Drives entities with a `boss` component: telegraph->attack->recover across
## health-banded phases, with a parry-driven stagger opening. Uses the combat
## weapon hitbox, plus projectiles for the patterns that fire them.

signal boss_phase_changed(entity_id: int, phase: int)

## Phase count for a boss that sets no `max_phases` of its own.
const PHASE_MAX := 2

## Gap between stacked shots: more than a shot's radius plus half a body (16 + 32),
## so a grounded player only has the lowest one to parry or block.
const SHOT_SPACING := 56.0


func _get_required_components() -> Array[String]:
	return ["boss", "position"]


## Phases split health into `max_phases` equal bands, the last phase at the bottom.
static func phase_for_hp(current: int, max_hp: int, max_phases: int = PHASE_MAX) -> int:
	if max_phases <= 1:
		return 1
	for p in range(max_phases, 1, -1):
		if current <= int(round(float(max_hp) * float(max_phases - p + 1) / float(max_phases))):
			return p
	return 1


## Health left on a boss whose `phase` a Deathblow has just ended: the top of the
## next phase band, or nothing at all when the phase being ended is the last one.
## Phase therefore stays a pure function of health and needs no extra bookkeeping.
static func deathblow_health(phase: int, max_hp: int, max_phases: int = PHASE_MAX) -> int:
	if phase >= max_phases:
		return 0
	return int(round(float(max_hp) * float(max_phases - phase) / float(max_phases)))

static func patterns_for_phase(phase: int) -> Array:
	if phase >= 2:
		return ["slash", "lunge", "combo", "perilous"]
	return ["slash"]

const _PATTERN_SPECS := {
	"lunge": {"telegraph": 0.6, "active": 0.3, "recover": 0.8, "damage": 26, "lunge": true},
	"combo": {"telegraph": 0.55, "active": 0.5, "recover": 0.6, "damage": 18, "lunge": false},
	"perilous": {
		"telegraph": 0.7, "active": 0.18, "recover": 0.9, "damage": 30, "lunge": true, "unblockable": true,
	},
	"fan_barrage": {
		"telegraph": 0.55, "active": 0.35, "recover": 0.75, "damage": 16, "lunge": false, "projectiles": 3,
	},
	"hologram_dash": {"telegraph": 0.45, "active": 0.28, "recover": 0.65, "damage": 22, "lunge": true},
	"shockwave": {
		"telegraph": 0.65, "active": 0.3, "recover": 0.85, "damage": 28, "lunge": false, "projectiles": 1,
	},
	"sky_cleave": {
		"telegraph": 0.75, "active": 0.20, "recover": 0.9, "damage": 34, "lunge": true, "unblockable": true,
	},
	"barrage": {
		"telegraph": 0.6, "active": 0.4, "recover": 0.8, "damage": 24, "lunge": false, "projectiles": 2,
	},
}

const _DEFAULT_PATTERN_SPEC := {
	"telegraph": 0.75, "active": 0.2, "recover": 0.85, "damage": 22, "lunge": false,
}


static func pattern_spec(name: String) -> Dictionary:
	return _PATTERN_SPECS.get(name, _DEFAULT_PATTERN_SPEC)


static func patterns_for(kind: String, phase: int) -> Array:
	var pool: Array = patterns_for_phase(phase)
	match kind:
		"oni_warlord":
			pool = ["perilous", "combo", "lunge", "slash"] if phase >= 2 else ["slash", "perilous", "lunge"]
		"geisha_network":
			pool = ["fan_barrage", "hologram_dash", "combo", "perilous"] if phase >= 2 else [
				"fan_barrage", "hologram_dash",
			]
		"iron_daimyo":
			if phase >= 3:
				pool = ["sky_cleave", "barrage", "perilous", "lunge"]
			elif phase == 2:
				pool = ["lunge", "shockwave", "combo", "perilous"]
			else:
				pool = ["slash", "shockwave"]
	return pool

static func pick_pattern(phase: int, tick: int) -> String:
	var pool := patterns_for_phase(phase)
	return pool[tick % pool.size()]


var _tick := 0

func _nearest_player_pos(pos: Dictionary, player_positions: Array) -> Variant:
	var n: int = player_positions.size()
	if n == 0:
		return null
	if n == 1:
		return player_positions[0]
	var best_pos: Variant = null
	var best_dist_sq: float = INF
	var px: float = pos.x
	var py: float = pos.y
	for ppos in player_positions:
		var dx: float = ppos.x - px
		var dy: float = ppos.y - py
		var d2: float = dx * dx + dy * dy
		if d2 < best_dist_sq:
			best_dist_sq = d2
			best_pos = ppos
	return best_pos


func process(delta: float) -> void:
	var bosses: Array[int] = get_entities()
	if bosses.is_empty():
		return
	var pos_table: Dictionary = ecs.get_component_table("position")
	var dying_table: Dictionary = ecs.get_component_table("dying")
	var downed_table: Dictionary = ecs.get_component_table("downed")
	var player_positions: Array = []
	for pid in ecs.get_entities_with("tag_player"):
		if dying_table.has(pid) or downed_table.has(pid):
			continue
		var pp = pos_table.get(pid)
		if pp != null:
			player_positions.append(pp)

	for entity_id in bosses:
		if dying_table.has(entity_id):
			continue
		var boss = get_component(entity_id, "boss")
		var pos = pos_table[entity_id]
		var health = get_component(entity_id, "health")
		var weapon = get_component(entity_id, "weapon")
		var vel = get_component(entity_id, "velocity")
		var ppos: Variant = _nearest_player_pos(pos, player_positions)

		if health:
			var ph := phase_for_hp(health.current, health.max, boss.get("max_phases", PHASE_MAX))
			if ph != boss.phase:
				boss.phase = ph
				boss_phase_changed.emit(entity_id, ph)

		if ppos and boss.state != "attack":
			boss.facing = -1 if ppos.x < pos.x else 1
		var en = get_component(entity_id, "enemy")
		if en:
			en.facing = boss.facing

		if not boss.has("base_tint"):
			var s0 = get_component(entity_id, "sprite")
			boss["base_tint"] = (s0.modulate if s0 else Color(1, 1, 1, 1))

		var spr = get_component(entity_id, "sprite")
		if boss.state == "telegraph" and pattern_spec(boss.pattern).get("unblockable", false):
			if spr: spr.modulate = Color(1.6, 1.4, 0.4)
		else:
			if spr: spr.modulate = boss.base_tint

		if boss.staggered:
			if weapon:
				weapon.hitbox_active = false
				weapon.unblockable = false
			if vel: vel.x = 0.0
			boss.stagger_timer -= delta
			if boss.stagger_timer <= 0.0:
				boss.staggered = false
				boss.state = "idle"
				boss.state_timer = 0.4
			continue

		boss.state_timer -= delta
		match boss.state:
			"intro", "idle", "recover":
				if weapon:
					weapon.hitbox_active = false
					weapon.unblockable = false
				if vel: vel.x = 0.0
				if boss.state_timer <= 0.0:
					_tick += 1
					var pool := patterns_for(boss.get("kind", "crimson_ronin"), boss.phase)
					boss.pattern = pool[_tick % pool.size()]
					boss.state = "telegraph"
					boss.state_timer = pattern_spec(boss.pattern).telegraph
			"telegraph":
				if vel:
					vel.x = boss.facing * 60.0
				if boss.state_timer <= 0.0:
					var spec := pattern_spec(boss.pattern)
					var proj_count: int = int(spec.get("projectiles", 0))
					boss.state = "attack"
					boss.state_timer = spec.active
					if weapon:
						weapon.damage = int(spec.damage)
						weapon.is_attacking = true
						weapon.hitbox_active = proj_count <= 0
						weapon.attack_type = "enemy"
						weapon.unblockable = spec.get("unblockable", false)
					if vel:
						vel.x = boss.facing * 520.0 if spec.get("lunge", false) else 0.0
					if proj_count > 0:
						_fire_projectiles(entity_id, boss, spec)
			"attack":
				if boss.state_timer <= 0.0:
					if weapon:
						weapon.is_attacking = false
						weapon.hitbox_active = false
						weapon.unblockable = false
					boss.state = "recover"
					boss.state_timer = pattern_spec(boss.pattern).recover


## Fires a pattern's shots along the boss's facing. The lowest flies at a grounded
## player's height and the rest stack above it, so a volley also covers the jump.
## Each is an ordinary projectile entity, which ProjectileSystem moves and expires.
func _fire_projectiles(entity_id: int, boss: Dictionary, spec: Dictionary) -> void:
	if not ecs.get_system(ProjectileSystem):
		return
	var pos = get_component(entity_id, "position")
	var boss_node = ecs.get_entity_node(entity_id)
	var parent = boss_node.get_parent() if boss_node else null
	# A scaled-up boss stands with its centre above the player's, so drop by the gap.
	var ground_y: float = pos.y + (32.0 * (boss_node.scale.y - 1.0) if boss_node else 0.0)

	for i in int(spec.projectiles):
		var origin := Vector2(pos.x + boss.facing * 40.0, ground_y - i * SHOT_SPACING)
		var shot_node := Node2D.new()
		shot_node.position = origin
		var visual := ColorRect.new()
		visual.size = Vector2(28, 10)
		visual.position = -visual.size / 2.0
		visual.color = boss.base_tint
		shot_node.add_child(visual)
		if parent:
			parent.add_child(shot_node)

		var shot_id: int = ecs.create_entity_with_node(shot_node)
		ecs.add_component(shot_id, "position", Components.position(origin.x, origin.y))
		var shot := Components.projectile(int(spec.damage))
		shot.direction = boss.facing
		ecs.add_component(shot_id, "projectile", shot)
		ecs.add_component(shot_id, "tag_projectile", Components.tag_projectile())
