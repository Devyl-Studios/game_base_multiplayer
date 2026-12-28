extends "res://src/Buildings/structure.gd"

# Freehand stone wall: polyline stored in points, mesh rebuilt via StoneWallMesher.

@onready var mesh_instance: MeshInstance3D = $MeshInstance3D

var _segment_shapes: Array[CollisionShape3D] = []

var points: PackedVector3Array = PackedVector3Array()
var _centroid: Vector3 = Vector3.ZERO
var _path_aabb: AABB = AABB()
var _horizontal_radius: float = 1.0

const APPROACH_MARGIN := 0.6
const GROUND_Y := StoneWallMesher.GROUND_Y


func setup_from_points(
	path_points: PackedVector3Array,
	peer_owner: int,
	as_foundation: bool = true,
	building_id: String = "stone_wall"
) -> void:
	building_type = building_id if building_id != "" else "stone_wall"
	owner_id = peer_owner
	is_complete = not as_foundation
	_definition = BuildingCatalog.get_building(building_type)
	points = StoneWallMesher.normalize_points(Array(path_points))
	add_to_group("buildings")
	# Ensure units (layer/mask 1) collide with this wall.
	collision_layer = 1
	collision_mask = 0
	_rebuild()
	_start_health()


func get_save() -> Dictionary:
	var saved := super()
	saved["points"] = points
	return saved


# A longer wall takes longer to knock down, within limits: it falls as one piece.
func _base_health() -> float:
	var length := StoneWallMesher.path_length(points)
	return clampf(length * float(_definition.get("health_per_metre", 40.0)), 120.0, 400.0)


func _health_bar_position() -> Vector3:
	return to_local(_centroid) + Vector3.UP * (float(_definition.get("wall_height", StoneWallMesher.DEFAULT_HEIGHT)) + 0.6)


# Walls have nothing to do each tick; buildings research here.
func deterministic_update(_tick_delta: float) -> void:
	pass


func complete_construction() -> void:
	if is_complete:
		return
	is_complete = true
	_apply_material()
	_finish_health()


func get_role() -> String:
	return str(_definition.get("role", BuildingCatalog.ROLE_WALL))


func is_town_hall() -> bool:
	return false


func is_house() -> bool:
	return false


func is_wall() -> bool:
	return true


func get_vitals() -> Dictionary:
	var display_name := str(_definition.get("display_name", "Stone Wall"))
	var status := "Complete" if is_complete else "Under construction"
	return {
		"name": display_name,
		"class": "Wall",
		"status": status,
		"owner_id": owner_id,
		"building_type": building_type,
		"is_complete": is_complete,
		"is_building": true,
		"is_town_hall": false,
		"is_house": false,
		"is_wall": true,
		"health": health,
		"max_health": max_health,
	}


func get_touch_position() -> Vector3:
	return _centroid if points.size() > 0 else global_position


func get_horizontal_radius() -> float:
	return _horizontal_radius


func get_approach_position(from_world_pos: Vector3, _stand_off: float = 0.0) -> Vector3:
	var nearest := _nearest_point_on_path(from_world_pos)
	var to_builder := from_world_pos - nearest
	to_builder.y = 0.0
	if to_builder.length_squared() < 0.01:
		to_builder = Vector3.FORWARD
	else:
		to_builder = to_builder.normalized()
	var width := float(_definition.get("wall_width", StoneWallMesher.DEFAULT_WIDTH))
	return nearest + to_builder * (width * 0.5 + APPROACH_MARGIN)


func distance_from_edge(world_pos: Vector3) -> float:
	var nearest := _nearest_point_on_path(world_pos)
	var width := float(_definition.get("wall_width", StoneWallMesher.DEFAULT_WIDTH))
	var d := Vector2(nearest.x - world_pos.x, nearest.z - world_pos.z).length()
	return maxf(0.0, d - width * 0.5)


# Ground footprints for navigation baking: one quad per path segment (world space).
func get_nav_obstruction_outlines() -> Array:
	var outlines: Array = []
	var half_width := float(_definition.get("wall_width", StoneWallMesher.DEFAULT_WIDTH)) * 0.5
	for i in range(points.size() - 1):
		var a := points[i]
		var b := points[i + 1]
		var along := Vector3(b.x - a.x, 0.0, b.z - a.z)
		if along.length_squared() < 0.0001:
			continue
		along = along.normalized()
		var side := Vector3(-along.z, 0.0, along.x) * half_width
		# Extend each quad by the half width so consecutive segments overlap at bends.
		var back := a - along * half_width
		var front := b + along * half_width
		outlines.append(PackedVector3Array([back - side, front - side, front + side, back + side]))
	return outlines


func _rebuild() -> void:
	if mesh_instance == null:
		mesh_instance = get_node_or_null("MeshInstance3D") as MeshInstance3D

	var width := float(_definition.get("wall_width", StoneWallMesher.DEFAULT_WIDTH))
	var height := float(_definition.get("wall_height", StoneWallMesher.DEFAULT_HEIGHT))
	var spacing := float(_definition.get("sample_spacing", StoneWallMesher.DEFAULT_SPACING))
	var jitter_seed := int(hash(str(name)))

	# TODO(SDF): After map height sampling exists, refine visuals with SDF smooth
	# bricks while keeping these continuous segment colliders for blocking units.
	var built := StoneWallMesher.build(points, width, height, spacing, jitter_seed)
	var mesh: ArrayMesh = built.get("mesh")
	if mesh_instance != null:
		mesh_instance.mesh = mesh
		mesh_instance.position = Vector3.ZERO

	_path_aabb = built.get("aabb", AABB())
	_centroid = built.get("centroid", Vector3.ZERO)
	if _path_aabb.size.length() > 0.001:
		var ext := maxf(_path_aabb.size.x, _path_aabb.size.z) * 0.5
		_horizontal_radius = maxf(ext, width)
	else:
		_horizontal_radius = width

	if points.size() > 0:
		var origin := points[0]
		global_position = origin
		if mesh_instance != null and mesh != null:
			_shift_mesh_to_local(mesh, origin)
		_rebuild_colliders(built.get("colliders", []), origin)

	_apply_material()


func _shift_mesh_to_local(mesh: ArrayMesh, origin: Vector3) -> void:
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in verts.size():
		verts[i] = verts[i] - origin
	arrays[Mesh.ARRAY_VERTEX] = verts
	mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_path_aabb.position -= origin


func _rebuild_colliders(colliders: Array, origin: Vector3) -> void:
	for shape_node in _segment_shapes:
		shape_node.queue_free()
	_segment_shapes.clear()

	# Overlapping boxes along the path — solid blocker for CharacterBody3D units.
	# They must be direct children: a physics body ignores shapes nested any deeper.
	for entry in colliders:
		var shape_node := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = entry.get("size", Vector3(0.55, 1.2, 0.4))
		shape_node.shape = box
		var world_pos: Vector3 = entry.get("position", origin)
		shape_node.position = world_pos - origin
		shape_node.rotation = Vector3(0.0, float(entry.get("yaw", 0.0)), 0.0)
		add_child(shape_node)
		_segment_shapes.append(shape_node)


func _apply_material() -> void:
	if mesh_instance == null:
		return
	var mat := StandardMaterial3D.new()
	mat.roughness = 0.92
	if is_complete:
		mat.albedo_color = Color(0.55, 0.52, 0.48, 1.0)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	else:
		mat.albedo_color = Color(0.55, 0.75, 1.0, 0.45)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh_instance.material_override = mat


func _nearest_point_on_path(from_world_pos: Vector3) -> Vector3:
	if points.is_empty():
		return global_position
	var best := points[0]
	var best_d := INF
	for p in points:
		var d := Vector2(p.x - from_world_pos.x, p.z - from_world_pos.z).length_squared()
		if d < best_d:
			best_d = d
			best = p
	return best
