extends StaticBody3D

# Foundation → completed structure. Villagers finish construction by walking into touch range.

@export var building_type: String = ""
@export var owner_id: int = 0
@export var is_complete: bool = false

@onready var mesh_instance: MeshInstance3D = $MeshInstance3D
@onready var collision_shape: CollisionShape3D = $CollisionShape3D

var _definition: Dictionary = {}
var _collision_half_extents: Vector3 = Vector3.ONE
const APPROACH_MARGIN := 0.6


func setup(building_id: String, peer_owner: int, as_foundation: bool = true) -> void:
	building_type = building_id
	owner_id = peer_owner
	is_complete = not as_foundation
	_definition = BuildingCatalog.get_building(building_id)
	add_to_group("buildings")
	_apply_visuals()


func complete_construction() -> void:
	if is_complete:
		return
	is_complete = true
	_apply_visuals()


func get_touch_position() -> Vector3:
	return global_position


func get_horizontal_radius() -> float:
	return maxf(_collision_half_extents.x, _collision_half_extents.z)


# Stand-off point just outside the collision shell, on the side facing the builder.
func get_approach_position(from_world_pos: Vector3, _stand_off: float = 0.0) -> Vector3:
	var to_builder := from_world_pos - global_position
	to_builder.y = 0.0
	if to_builder.length_squared() < 0.01:
		to_builder = Vector3.FORWARD
	to_builder = to_builder.normalized()

	return global_position + to_builder * (get_horizontal_radius() + APPROACH_MARGIN)


func _apply_visuals() -> void:
	if mesh_instance == null:
		mesh_instance = get_node_or_null("MeshInstance3D") as MeshInstance3D
	if mesh_instance == null:
		return

	var mesh_path := str(_definition.get("mesh_path", ""))
	if mesh_path != "" and ResourceLoader.exists(mesh_path):
		mesh_instance.mesh = load(mesh_path)

	var scale_v: Vector3 = _definition.get("scale", Vector3.ONE)
	mesh_instance.scale = scale_v

	var mat := StandardMaterial3D.new()
	mat.roughness = 0.85
	var texture_path := str(_definition.get("texture_path", ""))
	if texture_path != "" and ResourceLoader.exists(texture_path):
		mat.albedo_texture = load(texture_path)

	if is_complete:
		mat.albedo_color = Color(1, 1, 1, 1)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	else:
		# Ghost / foundation look until a villager touches it.
		mat.albedo_color = Color(0.55, 0.75, 1.0, 0.45)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	mesh_instance.material_override = mat
	_update_collision()


func _update_collision() -> void:
	if collision_shape == null:
		collision_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if collision_shape == null or mesh_instance == null or mesh_instance.mesh == null:
		return

	var aabb := mesh_instance.mesh.get_aabb()
	var scaled_size := aabb.size * mesh_instance.scale
	var box := BoxShape3D.new()
	box.size = scaled_size
	collision_shape.shape = box
	collision_shape.position = aabb.get_center() * mesh_instance.scale
	_collision_half_extents = scaled_size * 0.5
