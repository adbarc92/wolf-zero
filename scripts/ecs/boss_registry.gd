class_name BossRegistry
extends RefCounted
## Stat blocks for every boss, keyed by the kind string that arena rosters use.
##
## `final` marks a boss whose death clears the level. `max_phases` is how many
## equal health bands it fights through.

const _CONFIGS := {
	"crimson_ronin": {
		"name": "Crimson Ronin", "hp": 320, "tint": Color(1.0, 0.25, 0.25),
		"scale": 1.8, "dmg": 22, "max_phases": 2, "final": false,
	},
	"oni_warlord": {
		"name": "Oni Warlord", "hp": 480, "tint": Color(0.55, 0.4, 0.7),
		"scale": 2.3, "dmg": 28, "max_phases": 2, "final": true,
	},
	"geisha_network": {
		"name": "Geisha Network", "hp": 380, "tint": Color(0.95, 0.35, 0.85),
		"scale": 1.9, "dmg": 20, "max_phases": 2, "final": true,
	},
	"iron_daimyo": {
		"name": "Iron Daimyo", "hp": 600, "tint": Color(0.95, 0.78, 0.25),
		"scale": 2.5, "dmg": 32, "max_phases": 3, "final": true,
	},
}


static func is_boss(kind: String) -> bool:
	return _CONFIGS.has(kind)


## A copy of the config for `kind`, so callers can't edit the shared one. Unknown
## kinds get a generic boss.
static func get_config(kind: String) -> Dictionary:
	if is_boss(kind):
		return _CONFIGS[kind].duplicate()
	return {
		"name": "Boss", "hp": 320, "tint": Color.WHITE,
		"scale": 1.8, "dmg": 22, "max_phases": 2, "final": true,
	}


static func all_boss_kinds() -> Array[String]:
	return ["crimson_ronin", "oni_warlord", "geisha_network", "iron_daimyo"]
