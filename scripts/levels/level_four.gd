class_name LevelFour
extends Level
## Level four (Undergrid Canals). Geometry + arena data only; the flow helpers are
## inherited from Level.
##
## Difficulty intent: dense four- and five-enemy arenas split by wall-jump pillars
## (same 40x320 size as Level Two's), ending in an elite vanguard instead of a boss.
## All numbers are starting points and need on-device balance tuning.


func _init() -> void:
	spawn = Vector2(200, 540)
	floor_y = 600.0
	extent_x = 7000.0
	goal_x = 6750.0
	display_name = "Undergrid Canals"


## Solid geometry as rects [Vector2 center, Vector2 size]. The 40x320 rects are the
## wall-jump pillars; the rest are bridges.
func platforms() -> Array:
	return [
		[Vector2(extent_x / 2.0, floor_y + 16), Vector2(extent_x, 32)],
		[Vector2(700, 470), Vector2(280, 20)],
		[Vector2(1080, 390), Vector2(200, 20)],
		[Vector2(2200, 430), Vector2(40, 320)],
		[Vector2(2850, 460), Vector2(300, 20)],
		[Vector2(3240, 370), Vector2(200, 20)],
		[Vector2(3530, 430), Vector2(40, 320)],
		[Vector2(4350, 460), Vector2(300, 20)],
		[Vector2(5850, 430), Vector2(40, 320)],
	]


## Ordered arenas: trigger_x, checkpoint Vector2, enemy roster [ [type, Vector2], ... ].
## Perched enemies spawn 60 px above their platform, the same drop as the floor spawns.
func arenas() -> Array:
	return [
		{"trigger_x": 1300.0, "checkpoint": Vector2(1250, 540), "enemies": [
			["ronin_drone", Vector2(1500, 540)], ["cyber_ashigaru", Vector2(1650, 540)],
			["ronin_drone", Vector2(1800, 540)], ["shinobi_ghost", Vector2(1950, 540)]]},
		{"trigger_x": 2450.0, "checkpoint": Vector2(2400, 540), "enemies": [
			["ronin_drone", Vector2(2620, 540)], ["cyber_ashigaru", Vector2(2850, 390)],
			["oni_mech", Vector2(3070, 540)], ["tech_priest", Vector2(3200, 540)],
			["shinobi_ghost", Vector2(3350, 540)]]},
		{"trigger_x": 3800.0, "checkpoint": Vector2(3750, 540), "enemies": [
			["elite_oni", Vector2(3980, 540)], ["ronin_drone", Vector2(4120, 540)],
			["cyber_ashigaru", Vector2(4350, 390)], ["oni_mech", Vector2(4580, 540)],
			["ronin_drone", Vector2(4720, 540)]]},
		{"trigger_x": 4950.0, "checkpoint": Vector2(4900, 540), "enemies": [
			["shinobi_ghost", Vector2(5120, 540)], ["elite_oni", Vector2(5260, 540)],
			["cyber_ashigaru", Vector2(5400, 540)], ["tech_priest", Vector2(5530, 540)],
			["shinobi_ghost", Vector2(5650, 540)]]},
		{"trigger_x": 6100.0, "checkpoint": Vector2(6050, 540), "enemies": [
			["elite_oni", Vector2(6300, 540)], ["shinobi_ghost", Vector2(6400, 540)],
			["elite_oni", Vector2(6500, 540)], ["shinobi_ghost", Vector2(6600, 540)],
			["tech_priest", Vector2(6700, 540)]]},
	]
