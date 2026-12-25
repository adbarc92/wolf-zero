extends GutTest
## Regression tests for ECS O(1) query cache safety (Codex PR 3 review).

const ECSScript = preload("res://scripts/ecs/ecs.gd")

var _ecs


func before_each() -> void:
	_ecs = ECSScript.new()
	autofree(_ecs)


func test_destroy_entity_invalidates_caches_and_ownership_before_signal_emission() -> void:
	var e: int = _ecs.create_entity()
	_ecs.add_component(e, "position", Components.position(10, 20))
	_ecs.add_component(e, "velocity", Components.velocity())
	_ecs.add_component(e, "health", Components.health(50))

	# Warm single, pair, and multi-component caches.
	var pair_q: Array[String] = ["position", "velocity"]
	var tri_q: Array[String] = ["position", "velocity", "health"]
	assert_eq(_ecs.get_entities_with_all(pair_q), [e])
	assert_eq(_ecs.get_entities_with_all(tri_q), [e])

	var observed := {"stale_pair": false, "stale_tri": false, "stale_all": false}
	_ecs.component_removed.connect(func(eid: int, ctype: String) -> void:
		if ctype == "position":
			if _ecs.get_entities_with_all(pair_q).has(eid):
				observed.stale_pair = true
			if _ecs.get_entities_with_all(tri_q).has(eid):
				observed.stale_tri = true
			if _ecs.get_all_components(eid).has("position"):
				observed.stale_all = true
	)

	_ecs.destroy_entity(e)
	assert_false(observed.stale_pair, "pair cache invalidated before component_removed fires")
	assert_false(observed.stale_tri, "multi cache invalidated before component_removed fires")
	assert_false(observed.stale_all, "get_all_components excludes removed component during signal")


func test_cached_query_snapshots_are_read_only() -> void:
	var e: int = _ecs.create_entity()
	_ecs.add_component(e, "position", Components.position(0, 0))
	_ecs.add_component(e, "velocity", Components.velocity())
	_ecs.add_component(e, "health", Components.health(10))

	var single: Array[int] = _ecs.get_entities_with("position")
	var pair_q: Array[String] = ["position", "velocity"]
	var tri_q: Array[String] = ["position", "velocity", "health"]
	var pair: Array[int] = _ecs.get_entities_with_all(pair_q)
	var tri: Array[int] = _ecs.get_entities_with_all(tri_q)

	assert_true(single.is_read_only(), "single query snapshot is read-only")
	assert_true(pair.is_read_only(), "pair query snapshot is read-only")
	assert_true(tri.is_read_only(), "multi query snapshot is read-only")


func test_duplicate_system_scripts_preserve_first_instance_lookup() -> void:
	var first := MomentumSystem.new()
	var second := MomentumSystem.new()
	_ecs.register_system(first)
	_ecs.register_system(second)
	assert_eq(_ecs.get_system(MomentumSystem), first, "first registered instance wins lookup")

	_ecs.unregister_system(second)
	assert_eq(_ecs.get_system(MomentumSystem), first, "unregistering second keeps first discoverable")

	_ecs.unregister_system(first)
	assert_null(_ecs.get_system(MomentumSystem), "lookup clears after last instance removed")


func test_multi_query_cache_keys_do_not_collide_on_commas() -> void:
	var e1: int = _ecs.create_entity()
	_ecs.add_component(e1, "a,b", {})
	_ecs.add_component(e1, "c", {})
	_ecs.add_component(e1, "d", {})

	var e2: int = _ecs.create_entity()
	_ecs.add_component(e2, "a", {})
	_ecs.add_component(e2, "b,c", {})
	_ecs.add_component(e2, "d", {})

	var q1: Array[String] = ["a,b", "c", "d"]
	var q2: Array[String] = ["a", "b,c", "d"]
	assert_eq(_ecs.get_entities_with_all(q1), [e1], "first comma-containing query returns e1 only")
	assert_eq(_ecs.get_entities_with_all(q2), [e2], "second comma-containing query returns e2 only")
