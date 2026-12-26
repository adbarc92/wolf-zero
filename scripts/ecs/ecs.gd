extends Node
## ECS - Entity Component System Manager
##
## Core ECS implementation for Wolf-Zero. Manages entities, components, and systems.
## Entities are integer IDs, components are dictionaries, systems process entities.

signal entity_created(entity_id: int)
signal entity_destroyed(entity_id: int)
signal component_added(entity_id: int, component_type: String)
signal component_removed(entity_id: int, component_type: String)

const _EMPTY_ENTITIES: Array[int] = []
const _EMPTY_TABLE: Dictionary = {}

## Next available entity ID
var _next_entity_id: int = 0

## All active entity IDs as an O(1) set: { entity_id: true }
var _entity_set: Dictionary = {}

## Per-entity component index: { entity_id: { component_type: true } }
var _entity_components: Dictionary = {}

## Components stored as: { component_type: { entity_id: component_data } }
var _components: Dictionary = {}

## Immutable snapshot query caches, invalidated on component add/remove/destroy.
## Cached arrays are never mutated in place so mid-iteration edits stay safe.
var _single_query_cache: Dictionary = {}  # component_type -> Array[int]
var _pair_query_cache: Dictionary = {}    # c0 -> { c1 -> Array[int] }
var _multi_query_cache: Dictionary = {}   # joined_key -> Array[int]

## Registered systems in execution order
var _systems: Array[ECSSystem] = []
var _systems_by_script: Dictionary = {}   # GDScript -> ECSSystem

## Entity to node mapping (for hybrid approach with Godot nodes)
var _entity_nodes: Dictionary = {}  # entity_id -> Node

## Node to entity mapping
var _node_entities: Dictionary = {}  # Node -> entity_id


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE


func _exit_tree() -> void:
	clear_systems()
	clear_all()


func _physics_process(delta: float) -> void:
	for system in _systems:
		if system.enabled:
			system.process(delta)


# =============================================================================
# ENTITY MANAGEMENT
# =============================================================================

## Create a new entity and return its ID
func create_entity() -> int:
	var entity_id: int = _next_entity_id
	_next_entity_id += 1
	_entity_set[entity_id] = true
	_entity_components[entity_id] = {}
	entity_created.emit(entity_id)
	return entity_id


## Create an entity linked to a Godot node (hybrid approach)
func create_entity_with_node(node: Node) -> int:
	var entity_id: int = create_entity()
	_entity_nodes[entity_id] = node
	_node_entities[node] = entity_id
	return entity_id


## Destroy an entity and all its components
func destroy_entity(entity_id: int) -> void:
	if not _entity_set.has(entity_id):
		return

	# Remove only components actually owned by this entity.
	# Invalidate query caches and ownership BEFORE emitting component_removed
	# so synchronous listeners observe consistent ECS state.
	var owned: Variant = _entity_components.get(entity_id)
	if owned != null and not owned.is_empty():
		var types: Array = owned.keys()
		for component_type in types:
			var table: Variant = _components.get(component_type)
			if table != null and table.erase(entity_id):
				owned.erase(component_type)
				_single_query_cache.erase(component_type)
				_pair_query_cache.clear()
				_multi_query_cache.clear()
				component_removed.emit(entity_id, component_type)
	_entity_components.erase(entity_id)

	# Remove node mapping
	if _entity_nodes.has(entity_id):
		var node: Node = _entity_nodes[entity_id]
		_node_entities.erase(node)
		_entity_nodes.erase(entity_id)

	_entity_set.erase(entity_id)
	entity_destroyed.emit(entity_id)


## Check if entity exists (O(1))
func entity_exists(entity_id: int) -> bool:
	return _entity_set.has(entity_id)


## Get the node associated with an entity (if any)
func get_entity_node(entity_id: int) -> Node:
	var node: Variant = _entity_nodes.get(entity_id)
	if node != null and not is_instance_valid(node):
		_entity_nodes.erase(entity_id)
		return null
	return node


## Get the entity ID associated with a node (if any)
func get_node_entity(node: Node) -> int:
	return _node_entities.get(node, -1)


# =============================================================================
# COMPONENT MANAGEMENT
# =============================================================================

## Add a component to an entity
func add_component(entity_id: int, component_type: String, data: Dictionary = {}) -> Dictionary:
	if not _entity_set.has(entity_id):
		push_error("ECS: Cannot add component to non-existent entity %d" % entity_id)
		return {}

	var table: Variant = _components.get(component_type)
	if table == null:
		table = {}
		_components[component_type] = table

	var is_new: bool = not table.has(entity_id)
	table[entity_id] = data
	_entity_components[entity_id][component_type] = true
	if is_new:
		_single_query_cache.erase(component_type)
		_pair_query_cache.clear()
		_multi_query_cache.clear()
	component_added.emit(entity_id, component_type)
	return data


## Remove a component from an entity
func remove_component(entity_id: int, component_type: String) -> void:
	var table: Variant = _components.get(component_type)
	if table != null and table.erase(entity_id):
		var owned: Variant = _entity_components.get(entity_id)
		if owned != null:
			owned.erase(component_type)
		_single_query_cache.erase(component_type)
		_pair_query_cache.clear()
		_multi_query_cache.clear()
		component_removed.emit(entity_id, component_type)


## Get a component from an entity (returns null if not found)
func get_component(entity_id: int, component_type: String) -> Variant:
	var table: Variant = _components.get(component_type)
	if table != null:
		return table.get(entity_id)
	return null


## Direct read-only access to a component storage table (empty dict if unseen).
func get_component_table(component_type: String) -> Dictionary:
	return _components.get(component_type, _EMPTY_TABLE)


## Check if entity has a component
func has_component(entity_id: int, component_type: String) -> bool:
	var table: Variant = _components.get(component_type)
	return table != null and table.has(entity_id)


## Check if entity has all specified components
func has_components(entity_id: int, component_types: Array[String]) -> bool:
	for component_type in component_types:
		var table: Variant = _components.get(component_type)
		if table == null or not table.has(entity_id):
			return false
	return true


## Get all entities with a specific component (read-only cached snapshot)
func get_entities_with(component_type: String) -> Array[int]:
	var cached: Variant = _single_query_cache.get(component_type)
	if cached != null:
		return cached
	var table: Variant = _components.get(component_type)
	if table == null or table.is_empty():
		return _EMPTY_ENTITIES
	var result: Array[int] = []
	result.assign(table.keys())
	result.make_read_only()
	_single_query_cache[component_type] = result
	return result


## Get all entities with ALL specified components (read-only cached, smallest-table-first)
func get_entities_with_all(component_types: Array[String]) -> Array[int]:
	var count: int = component_types.size()
	if count == 0:
		return _EMPTY_ENTITIES
	if count == 1:
		return get_entities_with(component_types[0])
	if count == 2:
		return _get_entities_with_pair(component_types[0], component_types[1])

	var cached: Variant = _multi_query_cache.get(component_types)
	if cached != null:
		return cached

	var key: Array[String] = component_types.duplicate()
	key.make_read_only()

	# Pick the smallest component table as the scan driver.
	var tables: Array = []
	var smallest_idx: int = 0
	var smallest_size: int = 2147483647
	for i in range(count):
		var t: Variant = _components.get(component_types[i])
		if t == null or t.is_empty():
			_multi_query_cache[key] = _EMPTY_ENTITIES
			return _EMPTY_ENTITIES
		tables.append(t)
		var sz: int = t.size()
		if sz < smallest_size:
			smallest_size = sz
			smallest_idx = i

	var driver: Dictionary = tables[smallest_idx]
	var result: Array[int] = []
	for eid in driver.keys():
		var ok := true
		for i in range(count):
			if i != smallest_idx and not tables[i].has(eid):
				ok = false
				break
		if ok:
			result.append(eid)

	result.make_read_only()
	_multi_query_cache[key] = result
	return result


func _get_entities_with_pair(c0: String, c1: String) -> Array[int]:
	var inner: Variant = _pair_query_cache.get(c0)
	if inner != null:
		var hit: Variant = inner.get(c1)
		if hit != null:
			return hit
	else:
		inner = {}
		_pair_query_cache[c0] = inner

	var t0: Variant = _components.get(c0)
	var t1: Variant = _components.get(c1)
	if t0 == null or t1 == null or t0.is_empty() or t1.is_empty():
		inner[c1] = _EMPTY_ENTITIES
		return _EMPTY_ENTITIES

	var small: Dictionary = t0 if t0.size() <= t1.size() else t1
	var large: Dictionary = t1 if small == t0 else t0
	var result: Array[int] = []
	for eid in small.keys():
		if large.has(eid):
			result.append(eid)
	result.make_read_only()
	inner[c1] = result
	return result


## Get all components for an entity
func get_all_components(entity_id: int) -> Dictionary:
	var result: Dictionary = {}
	var owned: Dictionary = _entity_components.get(entity_id, _EMPTY_TABLE)
	for component_type in owned.keys():
		result[component_type] = _components[component_type][entity_id]
	return result


# =============================================================================
# SYSTEM MANAGEMENT
# =============================================================================

## Register a system (order matters - systems execute in registration order)
func register_system(system: ECSSystem) -> void:
	system.ecs = self
	_systems.append(system)
	var script: Variant = system.get_script()
	if not _systems_by_script.has(script):
		_systems_by_script[script] = system
	system._on_registered()


## Unregister a system
func unregister_system(system: ECSSystem) -> void:
	system._on_unregistered()
	system.ecs = null
	_systems.erase(system)
	var script: Variant = system.get_script()
	if _systems_by_script.get(script) == system:
		_systems_by_script.erase(script)
		for remaining in _systems:
			if remaining.get_script() == script:
				_systems_by_script[script] = remaining
				break


## Unregister every registered system (releases cached SpriteFrames / resources on exit)
func clear_systems() -> void:
	var copy: Array[ECSSystem] = _systems.duplicate()
	_systems.clear()
	_systems_by_script.clear()
	for system in copy:
		system._on_unregistered()
		system.ecs = null


## Get a registered system by type (O(1))
func get_system(system_class: GDScript) -> ECSSystem:
	return _systems_by_script.get(system_class, null)


## Enable/disable a system
func set_system_enabled(system_class: GDScript, enabled: bool) -> void:
	var system = get_system(system_class)
	if system:
		system.enabled = enabled


# =============================================================================
# UTILITY
# =============================================================================

## Clear all entities and components (useful for scene transitions)
func clear_all() -> void:
	for entity_id in _entity_set.keys():
		destroy_entity(entity_id)
	_entity_set.clear()
	_entity_components.clear()
	_components.clear()
	_single_query_cache.clear()
	_pair_query_cache.clear()
	_multi_query_cache.clear()
	_entity_nodes.clear()
	_node_entities.clear()
	_next_entity_id = 0


## Get debug info
func get_debug_info() -> Dictionary:
	return {
		"entity_count": _entity_set.size(),
		"component_types": _components.keys(),
		"system_count": _systems.size(),
		"systems": _systems.map(func(s): return s.get_script().resource_path.get_file())
	}
