class_name CoopSession
extends RefCounted
## Rules for ad-hoc local co-op (ADR 0002): roster, shared Charges, partner verbs and revives.
## Slots are player numbers; slot 1 is playing from the start.

## Seconds within which two players' hits or parries count as linked.
const LINK_WINDOW := 0.5
## How close two parries must be, in pixels, to make a Linked Deflect.
const DEFLECT_RANGE := 300.0
const DOWNED_DURATION := 10.0
const REVIVE_DURATION := 3.0
const MAX_SHARED_CHARGES := 3

var shared_charges: int = 0

## Slot -> last known position. A slot is playing if and only if it has an entry here.
var _positions := {1: Vector2.ZERO}
## Target id -> latest unlinked hit on it, as {slot, time}.
var _armed_hits := {}
## Latest unlinked parry, as {slot, pos, time}.
var _armed_parry := {}
## Target id -> slot that Broke it.
var _broken_by := {}
## Slot -> {left, channel}: seconds until bleed-out, and seconds of unbroken revive so far.
var _downed := {}


func is_coop() -> bool:
	return player_count() > 1


func player_count() -> int:
	return _positions.size()


## Returns false if that slot is already playing.
func drop_in(slot: int, spawn_pos: Vector2) -> bool:
	if _positions.has(slot):
		return false
	_positions[slot] = spawn_pos
	return true


## Falls back to solo play (FR-COP-011). The last player left cannot drop out.
func drop_out(slot: int) -> void:
	if not is_coop():
		return
	_positions.erase(slot)
	_downed.erase(slot)


## Ignores slots that are not playing, so a late update cannot bring back a player who left.
func update_player_pos(slot: int, pos: Vector2) -> void:
	if _positions.has(slot):
		_positions[slot] = pos


## Each camera follows only its own player, so partners are never leashed together (ADR 0002).
func camera_target_for(slot: int) -> Vector2:
	return _positions.get(slot, Vector2.ZERO)


func bank_charge(max_charges: int = MAX_SHARED_CHARGES) -> bool:
	if shared_charges >= max_charges:
		return false
	shared_charges += 1
	return true


func spend_charge() -> bool:
	if shared_charges <= 0:
		return false
	shared_charges -= 1
	return true


## True when this hit completes a Linked Attack: a partner just hit the same target.
func register_hit(slot: int, target_id: int, now: float) -> bool:
	if _is_linked(_armed_hits.get(target_id, {}), slot, now):
		_armed_hits.erase(target_id)
		return true
	_armed_hits[target_id] = {"slot": slot, "time": now}
	return false


## True when this parry completes a Linked Deflect: a partner just parried nearby.
func register_parry(slot: int, pos: Vector2, now: float) -> bool:
	if _is_linked(_armed_parry, slot, now) and pos.distance_to(_armed_parry.pos) <= DEFLECT_RANGE:
		_armed_parry = {}
		return true
	_armed_parry = {"slot": slot, "pos": pos, "time": now}
	return false


func register_break(slot: int, target_id: int) -> void:
	_broken_by[target_id] = slot


func clear_break(target_id: int) -> void:
	_broken_by.erase(target_id)


## True when the finisher is not the player who Broke the target.
func is_deathblow_handoff(finisher_slot: int, target_id: int) -> bool:
	return is_coop() and _broken_by.get(target_id, finisher_slot) != finisher_slot


## Starts the bleed-out clock. Marking a player who is already down does not restart it.
func mark_downed(slot: int) -> void:
	if _positions.has(slot) and not is_downed(slot):
		_downed[slot] = {"left": DOWNED_DURATION, "channel": 0.0}


func is_downed(slot: int) -> bool:
	return _downed.has(slot)


## Seconds until the player bleeds out, or 0.0 if they are not down.
func downed_timer(slot: int) -> float:
	return _downed[slot].left if is_downed(slot) else 0.0


## Advances a downed player by delta. in_range and holding describe the partner reviving them.
## Breaking off restarts the channel, and the bleed-out clock keeps running throughout.
## "revived" and "bled_out" are returned once; the player is no longer downed after either.
func tick_revive(slot: int, delta: float, in_range: bool, holding: bool) -> String:
	if not is_downed(slot):
		return "standing"
	var channeling := in_range and holding
	var state: Dictionary = _downed[slot]
	var time_to_bleed: float = state.left
	var time_to_revive: float = REVIVE_DURATION - state.channel
	if channeling and time_to_revive <= delta and time_to_revive <= time_to_bleed:
		_downed.erase(slot)
		return "revived"
	state.left -= delta
	if state.left <= 0.0:
		_downed.erase(slot)
		return "bled_out"
	state.channel = state.channel + delta if channeling else 0.0
	return "channeling" if channeling else "downed"


## True if a partner armed this within LINK_WINDOW. Solo play never links.
func _is_linked(armed: Dictionary, slot: int, now: float) -> bool:
	if not is_coop() or armed.is_empty() or armed.slot == slot:
		return false
	return absf(now - armed.time) <= LINK_WINDOW
