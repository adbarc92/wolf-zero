class_name LevelThree
extends Level
## Level three (Rust Pagodas). Geometry + arena data only; the flow helpers are
## inherited from Level.
##
## Difficulty intent: three tiered pagodas perch cyber_ashigaru above the ground
## roster, then the level opens out for the Geisha Network boss. All numbers are
## starting points and need on-device balance tuning.


func _init() -> void:
	spawn = Vector2(200, 540)
	floor_y = 600.0
	extent_x = 6800.0
	goal_x = 6550.0
	display_name = "Rust Pagodas"


## Solid geometry as rects [Vector2 center, Vector2 size]. Tiers narrow as they rise.
func platforms() -> Array:
	return [
		[Vector2(extent_x / 2.0, floor_y + 16), Vector2(extent_x, 32)],
		[Vector2(650, 470), Vector2(200, 20)],
		[Vector2(900, 385), Vector2(160, 20)],
		[Vector2(1150, 470), Vector2(200, 20)],
		[Vector2(2750, 470), Vector2(200, 20)],
		[Vector2(3000, 385), Vector2(160, 20)],
		[Vector2(3250, 300), Vector2(120, 20)],
		[Vector2(4950, 470), Vector2(200, 20)],
		[Vector2(5200, 385), Vector2(160, 20)],
	]


## Ordered arenas: trigger_x, checkpoint Vector2, enemy roster [ [type, Vector2], ... ].
## Perched enemies spawn 60 px above their platform, the same drop as the floor spawns.
func arenas() -> Array:
	return [
		{"trigger_x": 1400.0, "checkpoint": Vector2(1350, 540), "enemies": [
			["ronin_drone", Vector2(1650, 540)], ["shinobi_ghost", Vector2(1800, 540)],
			["ronin_drone", Vector2(1950, 540)], ["cyber_ashigaru", Vector2(2100, 540)]]},
		{"trigger_x": 2450.0, "checkpoint": Vector2(2400, 540), "enemies": [
			["ronin_drone", Vector2(2600, 540)], ["cyber_ashigaru", Vector2(2750, 400)],
			["tech_priest", Vector2(2950, 540)], ["oni_mech", Vector2(3150, 540)],
			["shinobi_ghost", Vector2(3350, 540)]]},
		{"trigger_x": 3700.0, "checkpoint": Vector2(3650, 540), "enemies": [
			["ronin_drone", Vector2(3900, 540)], ["elite_oni", Vector2(4050, 540)],
			["cyber_ashigaru", Vector2(4200, 540)], ["tech_priest", Vector2(4350, 540)]]},
		{"trigger_x": 4650.0, "checkpoint": Vector2(4600, 540), "enemies": [
			["shinobi_ghost", Vector2(4800, 540)], ["cyber_ashigaru", Vector2(4950, 400)],
			["elite_oni", Vector2(5150, 540)], ["oni_mech", Vector2(5350, 540)],
			["shinobi_ghost", Vector2(5500, 540)]]},
		{"trigger_x": 5950.0, "checkpoint": Vector2(5900, 540), "enemies": [
			["geisha_network", Vector2(6300, 540)]]},
	]
