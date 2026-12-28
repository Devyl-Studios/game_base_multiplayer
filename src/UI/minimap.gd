extends Control

# Circular RTS minimap: terrain disk + coloured unit dots.
# Ally / self = cyan, others = red. Selected unit gets a white ring.
# Orientation matches the main camera view: near = bottom of minimap, far = top.

@export var map_half_size: Vector2 = Vector2(10.5, 14.5)
@export var self_color: Color = Color(0.35, 0.85, 1.0, 1.0)
@export var enemy_color: Color = Color(0.95, 0.25, 0.2, 1.0)
@export var terrain_color: Color = Color(0.18, 0.28, 0.16, 1.0)
@export var border_color: Color = Color(0.75, 0.7, 0.45, 1.0)

var selected_units: Array[CharacterBody3D] = []


func _draw() -> void:
	var size_v := size
	var center := size_v * 0.5
	var radius: float = minf(size_v.x, size_v.y) * 0.5 - 2.0

	# Circular terrain plate.
	draw_circle(center, radius, terrain_color)
	# Soft concentric ring for AoE-style depth.
	draw_arc(center, radius * 0.66, 0.0, TAU, 48, Color(0.12, 0.2, 0.1, 0.6), 1.5, true)
	draw_arc(center, radius, 0.0, TAU, 64, border_color, 3.0, true)

	# Resource nodes first so unit dots draw on top of them.
	for resource_node in get_tree().get_nodes_in_group("resource_nodes"):
		if not is_instance_valid(resource_node) or not (resource_node is Node3D):
			continue
		var res_pos := _world_to_minimap((resource_node as Node3D).global_position, center, radius)
		if res_pos.distance_to(center) > radius - 2.0:
			continue
		var res_color: Color = resource_node.get_minimap_color()
		draw_rect(Rect2(res_pos - Vector2(2, 2), Vector2(4, 4)), res_color)

	# Buildings as squares in their owner's colour.
	for building in get_tree().get_nodes_in_group("buildings"):
		var building_pos := _world_to_minimap(building.get_touch_position(), center, radius)
		if building_pos.distance_to(center) > radius - 2.0:
			continue
		var half := 2.0 if building.get_role() in [BuildingCatalog.ROLE_WALL, BuildingCatalog.ROLE_FARM] else 4.0
		var building_color := self_color if int(building.owner_id) == _get_local_peer_id() else enemy_color
		draw_rect(Rect2(building_pos - Vector2.ONE * half, Vector2.ONE * half * 2.0), building_color.darkened(0.25))

	# Clip unit dots to the circle by only drawing ones inside the radius.
	var local_id := _get_local_peer_id()
	for unit in get_tree().get_nodes_in_group("units"):
		if not is_instance_valid(unit) or not (unit is Node3D):
			continue
		var node3d := unit as Node3D
		var pos2 := _world_to_minimap(node3d.global_position, center, radius)
		if pos2.distance_to(center) > radius - 2.0:
			continue

		var owner_id := unit.get_multiplayer_authority()
		if "owner_id" in unit:
			owner_id = int(unit.owner_id)
		var color := self_color if owner_id == local_id else enemy_color
		# Circle = villager / civilian; diamond = soldier so roles read at a glance.
		var unit_type := str(unit.get("unit_type")) if "unit_type" in unit else "villager"
		if unit_type != "villager":
			_draw_diamond(pos2, 5.0, color)
		else:
			draw_circle(pos2, 4.0, color)

		if unit in selected_units:
			draw_arc(pos2, 7.0, 0.0, TAU, 24, Color.WHITE, 2.0, true)

	# Camera center marker.
	var camera := get_viewport().get_camera_3d()
	if camera:
		var cam_pos := _world_to_minimap(camera.global_position, center, radius)
		if cam_pos.distance_to(center) <= radius:
			draw_rect(Rect2(cam_pos - Vector2(3, 3), Vector2(6, 6)), Color(1, 1, 0.7, 0.9), false, 1.5)


func _draw_diamond(center: Vector2, half: float, color: Color) -> void:
	var points := PackedVector2Array([
		center + Vector2(0, -half),
		center + Vector2(half, 0),
		center + Vector2(0, half),
		center + Vector2(-half, 0),
	])
	draw_colored_polygon(points, color)


func _world_to_minimap(world_pos: Vector3, center: Vector2, radius: float) -> Vector2:
	# Map world XZ into the circle.
	# Godot UI Y grows downward, so +world Z (near the default camera) → bottom of minimap.
	var nx: float = clampf(world_pos.x / map_half_size.x, -1.0, 1.0)
	var nz: float = clampf(world_pos.z / map_half_size.y, -1.0, 1.0)
	return center + Vector2(nx, nz) * (radius * 0.92)


func _get_local_peer_id() -> int:
	return MultiPlayerManager.get_local_peer_id()


func _gui_input(event: InputEvent) -> void:
	# Left-click on minimap pans the main camera toward that world position.
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var camera := get_viewport().get_camera_3d()
		if camera == null:
			return
		var size_v := size
		var center := size_v * 0.5
		var radius: float = minf(size_v.x, size_v.y) * 0.5 - 2.0
		var local_pos: Vector2 = event.position
		if local_pos.distance_to(center) > radius:
			return
		var offset := (local_pos - center) / (radius * 0.92)
		# Match _world_to_minimap: UI +Y maps to world +Z (no flip).
		var world := Vector3(offset.x * map_half_size.x, camera.global_position.y, offset.y * map_half_size.y)
		camera.global_position = Vector3(world.x, camera.global_position.y, world.z)
