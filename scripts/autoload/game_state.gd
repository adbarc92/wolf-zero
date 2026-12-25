extends Node
## Global game state manager
##
## Tracks current game state, mission progress, player stats, and save data.

# =============================================================================
# ENUMS
# =============================================================================

enum State {
	MENU,
	PLAYING,
	PAUSED,
	CUTSCENE,
	GAME_OVER,
	VICTORY,
	LOADING,
}

# =============================================================================
# SIGNALS
# =============================================================================

signal state_changed(new_state: State, old_state: State)

# =============================================================================
# STATE
# =============================================================================

var current_state: State = State.MENU:
	set(value):
		if value != current_state:
			var old = current_state
			current_state = value
			state_changed.emit(current_state, old)

## Current level id (see Levels registry). Drives which Level main.gd loads.
var current_level_id: String = "level_one"

## Current checkpoint in mission
var current_checkpoint: int = 0

const MAX_LIVES := 3
var lives: int = 3

## Player entity ID (set by player spawner)
var player_entity_id: int = -1

## Is this a solo game or co-op
var is_solo: bool = true

## Active gameplay mode ("campaign" or "gauntlet")
var active_mode: String = "campaign"

## Boss Gauntlet unlock + local leaderboard (FR-GNT-011 / FR-GNT-014)
const GAUNTLET_LEADERBOARD_MAX := 10
var gauntlet_unlocked: bool = false
var gauntlet_leaderboard: Array = []

# =============================================================================
# PLAYER PROGRESSION (Saved)
# =============================================================================

var player_data: Dictionary = {
	"level": 1,
	"xp": 0,
	"xp_to_next": 100,
	"skill_points": 0,

	# Currency
	"neon_yen": 0,
	"echo_fragments": 0,
	"legacy_tokens": 0,

	# Unlocked abilities
	"has_dash": false,
	"has_grapple": false,
	"has_air_dash": false,

	# First-run onboarding (Lane D): set true once tutorial prompts have shown.
	"tutorial_seen": false,

	# Echo upgrades
	"echo_record_time": 3.0,
	"echo_cooldown": 8.0,
	"echo_duration": 3.0,
	"echo_solid": false,
	"echo_dual": false,

	# Unlocked weapons
	"weapons": ["plasma_katana"],
	"equipped_weapon": "plasma_katana",

	# Weapon upgrades: weapon_name -> tier (1-5)
	"weapon_tiers": {
		"plasma_katana": 1,
	},

	# Skills: skill_id -> unlocked
	"skills_blade": {},
	"skills_shadow": {},
	"skills_echo": {},
}

## Settings
var settings: Dictionary = {
	"master_volume": 1.0,
	"music_volume": 0.8,
	"sfx_volume": 1.0,
	"haptic_feedback": true,
	"gesture_sensitivity": 1.0,
	"control_scheme": "buttons",  # "buttons" (canonical on-screen controls) or "gesture" (legacy)
	"colorblind_mode": "none",  # "none", "protanopia", "deuteranopia", "tritanopia"
	"screen_shake": true,
}

# =============================================================================
# SAVE/LOAD
# =============================================================================

const SAVE_PATH = "user://save_data.json"


func to_save_dict() -> Dictionary:
	return {
		"player_data": player_data.duplicate(true),
		"settings": settings.duplicate(true),
		"current_level_id": current_level_id,
		"current_checkpoint": current_checkpoint,
		"gauntlet_unlocked": gauntlet_unlocked,
		"gauntlet_leaderboard": gauntlet_leaderboard.duplicate(true),
	}


func apply_save_dict(save_data: Dictionary) -> void:
	if save_data.has("player_data") and save_data.player_data is Dictionary:
		_merge_dict(player_data, save_data.player_data)
	if save_data.has("settings") and save_data.settings is Dictionary:
		_merge_dict(settings, save_data.settings)
	if save_data.has("current_level_id"):
		current_level_id = str(save_data.current_level_id)
	if save_data.has("current_checkpoint"):
		current_checkpoint = int(save_data.current_checkpoint)
	if save_data.has("gauntlet_unlocked"):
		gauntlet_unlocked = bool(save_data.gauntlet_unlocked)
	if save_data.has("gauntlet_leaderboard") and save_data.gauntlet_leaderboard is Array:
		gauntlet_leaderboard = []
		for entry in save_data.gauntlet_leaderboard:
			if entry is Dictionary:
				gauntlet_leaderboard.append(entry.duplicate(true))


func unlock_gauntlet() -> void:
	gauntlet_unlocked = true


func record_gauntlet_run(entry: Dictionary) -> void:
	gauntlet_leaderboard.append(entry.duplicate(true))
	gauntlet_leaderboard.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa: int = int(a.get("score", 0))
		var sb: int = int(b.get("score", 0))
		if sa != sb:
			return sa > sb
		return float(a.get("time", INF)) < float(b.get("time", INF))
	)
	if gauntlet_leaderboard.size() > GAUNTLET_LEADERBOARD_MAX:
		gauntlet_leaderboard.resize(GAUNTLET_LEADERBOARD_MAX)


func save_game() -> void:
	var save_data := to_save_dict()

	var file = FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(save_data, "\t"))
		file.close()
		print("Game saved successfully")
	else:
		push_error("Failed to save game: " + str(FileAccess.get_open_error()))


func load_game() -> bool:
	if not FileAccess.file_exists(SAVE_PATH):
		print("No save file found")
		return false

	var file = FileAccess.open(SAVE_PATH, FileAccess.READ)
	if not file:
		push_error("Failed to open save file")
		return false

	var json_string = file.get_as_text()
	file.close()

	var json = JSON.new()
	var error = json.parse(json_string)
	if error != OK:
		push_error("Failed to parse save file: " + json.get_error_message())
		return false

	var save_data = json.get_data()
	if save_data is Dictionary:
		apply_save_dict(save_data)

	print("Game loaded successfully")
	return true


func _merge_dict(target: Dictionary, source: Dictionary) -> void:
	for key in source:
		if target.has(key):
			target[key] = source[key]


# =============================================================================
# PROGRESSION
# =============================================================================

func add_xp(amount: int) -> void:
	player_data.xp += amount

	while player_data.xp >= player_data.xp_to_next and player_data.level < 30:
		player_data.xp -= player_data.xp_to_next
		player_data.level += 1
		player_data.skill_points += 1
		player_data.xp_to_next = _calculate_xp_to_next(player_data.level)


func _calculate_xp_to_next(level: int) -> int:
	# XP curve: each level needs more XP
	return 100 + (level * 50)


func add_currency(currency_type: String, amount: int) -> void:
	match currency_type:
		"neon_yen":
			player_data.neon_yen += amount
		"echo_fragments":
			player_data.echo_fragments += amount
		"legacy_tokens":
			player_data.legacy_tokens += amount


func unlock_ability(ability: String) -> void:
	match ability:
		"dash":
			player_data.has_dash = true
		"grapple":
			player_data.has_grapple = true
		"air_dash":
			player_data.has_air_dash = true


func unlock_weapon(weapon_id: String) -> void:
	if weapon_id not in player_data.weapons:
		player_data.weapons.append(weapon_id)
		player_data.weapon_tiers[weapon_id] = 1


func upgrade_weapon(weapon_id: String) -> bool:
	if weapon_id not in player_data.weapon_tiers:
		return false
	if player_data.weapon_tiers[weapon_id] >= 5:
		return false

	player_data.weapon_tiers[weapon_id] += 1
	return true


# =============================================================================
# GAME FLOW
# =============================================================================

func begin_run() -> void:
	lives = MAX_LIVES
	current_checkpoint = 0
	current_state = State.PLAYING

## Consume a life on death. Returns true if the run is now over (defeat).
func lose_life() -> bool:
	lives = max(0, lives - 1)
	if lives <= 0:
		current_state = State.GAME_OVER
		return true
	return false

func win_run() -> void:
	current_state = State.VICTORY


func pause_game() -> void:
	if current_state == State.PLAYING:
		current_state = State.PAUSED
		get_tree().paused = true
		GameEvents.game_paused.emit()


func resume_game() -> void:
	if current_state == State.PAUSED:
		current_state = State.PLAYING
		get_tree().paused = false
		GameEvents.game_resumed.emit()


func return_to_menu() -> void:
	get_tree().paused = false
	current_state = State.MENU
	# Load menu scene


func _ready() -> void:
	load_game()
