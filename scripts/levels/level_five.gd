class_name LevelFive
extends Level
## Level five (Shogunate Conduit). Geometry + arena data only; the flow helpers are
## inherited from Level.
##
## Difficulty intent: Crimson Ronin returns as the mid-boss, then a five-deck climb
## drops the player into the Oni Warlord backed by an elite_oni. All numbers are
## starting points and need on-device balance tuning.


func _init() -> void:
	spawn = Vector2(200, 540)
	floor_y = 600.0
	extent_x = 7200.0
	goal_x = 6950.0
	display_name = "Shogunate Conduit"


## Solid geometry as rects [Vector2 center, Vector2 size]. Every deck is higher than the
## last: the first four are a jump from the floor, the rest chain up from the fourth.
func platforms() -> Array:
	return [
		[Vector2(extent_x / 2.0, floor_y + 16), Vector2(extent_x, 32)],
		[Vector2(700, 470), Vector2(240, 20)],
		[Vector2(1700, 465), Vector2(240, 20)],
		[Vector2(2850, 460), Vector2(240, 20)],
		[Vector2(4800, 450), Vector2(200, 20)],
		[Vector2(5080, 395), Vector2(200, 20)],
		[Vector2(5360, 340), Vector2(200, 20)],
		[Vector2(5640, 285), Vector2(200, 20)],
		[Vector2(5920, 230), Vector2(200, 20)],
	]


## Ordered arenas: trigger_x, checkpoint Vector2, enemy roster [ [type, Vector2], ... ].
## Perched enemies spawn 60 px above their platform, the same drop as the floor spawns.
func arenas() -> Array:
	return [
		{"trigger_x": 1250.0, "checkpoint": Vector2(1200, 540), "enemies": [
			["ronin_drone", Vector2(1400, 540)], ["shinobi_ghost", Vector2(1520, 540)],
			["cyber_ashigaru", Vector2(1700, 395)], ["oni_mech", Vector2(1900, 540)],
			["ronin_drone", Vector2(2050, 540)]]},
		{"trigger_x": 2400.0, "checkpoint": Vector2(2350, 540), "enemies": [
			["shinobi_ghost", Vector2(2550, 540)], ["elite_oni", Vector2(2670, 540)],
			["cyber_ashigaru", Vector2(2850, 390)], ["tech_priest", Vector2(3050, 540)],
			["shinobi_ghost", Vector2(3180, 540)]]},
		{"trigger_x": 3550.0, "checkpoint": Vector2(3500, 540), "enemies": [
			["crimson_ronin", Vector2(3900, 540)]]},
		{"trigger_x": 4500.0, "checkpoint": Vector2(4450, 540), "enemies": [
			["oni_mech", Vector2(4640, 540)], ["cyber_ashigaru", Vector2(4800, 380)],
			["elite_oni", Vector2(4980, 540)], ["tech_priest", Vector2(5200, 540)],
			["elite_oni", Vector2(5400, 540)]]},
		{"trigger_x": 6200.0, "checkpoint": Vector2(6150, 540), "enemies": [
			["oni_warlord", Vector2(6600, 540)], ["elite_oni", Vector2(6450, 540)]]},
	]
