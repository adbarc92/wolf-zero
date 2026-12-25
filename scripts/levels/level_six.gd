class_name LevelSix
extends Level
## Level six (Daimyo Tower), the final level. Geometry + arena data only; the flow
## helpers are inherited from Level.
##
## Difficulty intent: five-enemy arenas fought across up to three platform heights,
## ending with the Iron Daimyo. The boss arena's three platforms stay clear of the
## boss's spawn point. All numbers are starting points and need on-device balance tuning.


func _init() -> void:
	spawn = Vector2(200, 540)
	floor_y = 600.0
	extent_x = 7600.0
	goal_x = 7350.0
	display_name = "Daimyo Tower"


## Solid geometry as rects [Vector2 center, Vector2 size]. The last three are the boss arena.
func platforms() -> Array:
	return [
		[Vector2(extent_x / 2.0, floor_y + 16), Vector2(extent_x, 32)],
		[Vector2(1300, 460), Vector2(240, 20)],
		[Vector2(2550, 460), Vector2(220, 20)],
		[Vector2(2830, 370), Vector2(180, 20)],
		[Vector2(3950, 460), Vector2(260, 20)],
		[Vector2(5250, 460), Vector2(220, 20)],
		[Vector2(5530, 370), Vector2(180, 20)],
		[Vector2(5800, 280), Vector2(160, 20)],
		[Vector2(6690, 450), Vector2(180, 20)],
		[Vector2(6920, 360), Vector2(160, 20)],
		[Vector2(7190, 450), Vector2(140, 20)],
	]


## Ordered arenas: trigger_x, checkpoint Vector2, enemy roster [ [type, Vector2], ... ].
## Perched enemies spawn 60 px above their platform, the same drop as the floor spawns.
func arenas() -> Array:
	return [
		{"trigger_x": 950.0, "checkpoint": Vector2(900, 540), "enemies": [
			["ronin_drone", Vector2(1100, 540)], ["cyber_ashigaru", Vector2(1300, 390)],
			["oni_mech", Vector2(1500, 540)], ["shinobi_ghost", Vector2(1650, 540)],
			["ronin_drone", Vector2(1800, 540)]]},
		{"trigger_x": 2200.0, "checkpoint": Vector2(2150, 540), "enemies": [
			["shinobi_ghost", Vector2(2350, 540)], ["cyber_ashigaru", Vector2(2550, 390)],
			["elite_oni", Vector2(2740, 540)], ["tech_priest", Vector2(2900, 540)],
			["oni_mech", Vector2(3050, 540)]]},
		{"trigger_x": 3500.0, "checkpoint": Vector2(3450, 540), "enemies": [
			["shinobi_ghost", Vector2(3640, 540)], ["elite_oni", Vector2(3760, 540)],
			["cyber_ashigaru", Vector2(3950, 390)], ["tech_priest", Vector2(4150, 540)],
			["shinobi_ghost", Vector2(4280, 540)]]},
		{"trigger_x": 4900.0, "checkpoint": Vector2(4850, 540), "enemies": [
			["oni_mech", Vector2(5060, 540)], ["cyber_ashigaru", Vector2(5250, 390)],
			["elite_oni", Vector2(5430, 540)], ["tech_priest", Vector2(5600, 540)],
			["elite_oni", Vector2(5750, 540)]]},
		{"trigger_x": 6600.0, "checkpoint": Vector2(6550, 540), "enemies": [
			["iron_daimyo", Vector2(7050, 540)]]},
	]
