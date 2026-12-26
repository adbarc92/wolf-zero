class_name BossGauntlet
extends RefCounted
## Run state and scoring for the Boss Gauntlet: all four campaign bosses, back to back.

## Campaign roster only (FR-GNT-009). Each enemy is [kind, position], the same shape arenas use.
const BOUTS := [
	{
		"name": "Bout 1: Crimson Ronin",
		"enemies": [["crimson_ronin", Vector2(960, 540)]],
	},
	{
		"name": "Bout 2: Oni Warlord",
		"enemies": [["oni_warlord", Vector2(1020, 540)], ["ronin_drone", Vector2(820, 540)]],
	},
	{
		"name": "Bout 3: Geisha Network",
		"enemies": [["geisha_network", Vector2(1000, 540)], ["shinobi_ghost", Vector2(780, 540)]],
	},
	{
		"name": "Bout 4: Iron Daimyo",
		"enemies": [["iron_daimyo", Vector2(1060, 540)]],
	},
]

## Seconds for a full clear. Each second under par scores SECOND_POINTS.
const PAR_TIME := 600.0
const SECOND_POINTS := 10.0
const PARRY_POINTS := 100
const BREAK_POINTS := 200
## One hit taken cancels one parry.
const HIT_PENALTY := 100
const RANK_S_SCORE := 7500
const RANK_A_SCORE := 5000
const RANK_B_SCORE := 2500

var active := false
var completed := false
## Index into BOUTS, and so also the number of bouts cleared.
var current_bout := 0
var elapsed_time := 0.0
var parries_landed := 0
var enemies_broken := 0
var hits_taken := 0


static func bouts() -> Array:
	return BOUTS.duplicate(true)


func start() -> void:
	active = true
	completed = false
	current_bout = 0
	elapsed_time = 0.0
	parries_landed = 0
	enemies_broken = 0
	hits_taken = 0


## HP is never restored between bouts (FR-GNT-004).
func heals_between_bouts() -> bool:
	return false


## Banked Charges carry into the next bout (FR-GNT-005).
func carries_charges() -> bool:
	return true


func tick(delta: float) -> void:
	if active:
		elapsed_time += delta


func record_parry() -> void:
	if active:
		parries_landed += 1


func record_break() -> void:
	if active:
		enemies_broken += 1


func record_hit_taken() -> void:
	if active:
		hits_taken += 1


## The bout being fought, or an empty Dictionary once every bout is cleared.
func current_bout_data() -> Dictionary:
	if current_bout >= BOUTS.size():
		return {}
	return BOUTS[current_bout].duplicate(true)


## Clears the current bout. HP and Charges come back exactly as given: no heal, no reset.
func advance_bout(current_hp: int, current_charges: int) -> Dictionary:
	if active:
		current_bout += 1
		if current_bout >= BOUTS.size():
			completed = true
			active = false
	return {"hp": current_hp, "charges": current_charges, "completed": completed}


## Losing all lives ends the run with no continue (FR-GNT-012).
func fail_run() -> void:
	active = false


@warning_ignore("shadowed_variable")
static func compute_score(elapsed_sec: float, parries: int, breaks: int, hits_taken: int) -> Dictionary:
	var clamped_time := maxf(0.0, elapsed_sec)
	var speed := roundi(maxf(0.0, PAR_TIME - clamped_time) * SECOND_POINTS)
	var style := parries * PARRY_POINTS + breaks * BREAK_POINTS - hits_taken * HIT_PENALTY
	var score := maxi(0, speed + style)
	# Never being hit is a perfect defence, even with nothing parried.
	var defence_ratio := 1.0
	if hits_taken > 0:
		defence_ratio = float(parries) / (parries + hits_taken)
	return {
		"score": score,
		"defence_ratio": defence_ratio,
		"rank": _rank_for(score),
		"time": clamped_time,
		"parries": parries,
		"breaks": breaks,
		"hits_taken": hits_taken,
	}


## Scores this run, in the same shape as compute_score().
## Speed only counts for a full clear; otherwise dying in seconds would earn a high rank.
func summary() -> Dictionary:
	var scored_time := elapsed_time if completed else PAR_TIME
	var result := compute_score(scored_time, parries_landed, enemies_broken, hits_taken)
	result["time"] = maxf(0.0, elapsed_time)
	return result


func format_clear_banner() -> String:
	var s := summary()
	return "GAUNTLET CLEAR  RANK %s  %d" % [s.rank, s.score]


func format_defeat_banner() -> String:
	var s := summary()
	return "GAUNTLET DEFEAT  BOUT %d/%d  RANK %s  %d" % [
		mini(current_bout + 1, BOUTS.size()), BOUTS.size(), s.rank, s.score
	]


static func _rank_for(score: int) -> String:
	if score >= RANK_S_SCORE:
		return "S"
	if score >= RANK_A_SCORE:
		return "A"
	if score >= RANK_B_SCORE:
		return "B"
	return "C"
