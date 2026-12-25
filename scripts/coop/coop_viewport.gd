class_name CoopViewport
extends RefCounted
## Builds and updates an independent Camera2D SubViewport overlay for Player 2 (ADR 0002).

var layer: CanvasLayer
var camera: Camera2D


func attach(host: Node, world: World2D, initial_pos: Vector2, level: Level) -> void:
	detach()
	layer = CanvasLayer.new()
	layer.name = "P2CameraLayer"
	layer.layer = 50
	var container := SubViewportContainer.new()
	container.name = "P2ViewportContainer"
	container.stretch = true
	container.anchor_left = 0.68
	container.anchor_right = 0.99
	container.anchor_top = 0.02
	container.anchor_bottom = 0.34
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sv := SubViewport.new()
	sv.name = "P2SubViewport"
	sv.world_2d = world
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	sv.size = Vector2i(396, 230)
	var cam := Camera2D.new()
	cam.name = "P2Camera2D"
	cam.position = Vector2(initial_pos.x, level.floor_y - 120)
	cam.limit_left = 0
	cam.limit_right = int(level.extent_x)
	cam.limit_top = -400
	cam.limit_bottom = int(level.floor_y) + 120
	cam.enabled = true
	sv.add_child(cam)
	container.add_child(sv)
	layer.add_child(container)
	host.add_child(layer)
	camera = cam


func update_target(target_pos: Vector2, floor_y: float) -> void:
	if camera:
		camera.position = Vector2(target_pos.x, floor_y - 120)


func detach() -> void:
	camera = null
	if layer:
		layer.queue_free()
		layer = null
