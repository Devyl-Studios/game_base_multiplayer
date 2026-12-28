extends "res://src/Buildings/structure.gd"

# Foundation → completed structure. Villagers finish construction by walking into touch range.

@onready var mesh_instance: MeshInstance3D = $MeshInstance3D
@onready var collision_shape: CollisionShape3D = $CollisionShape3D

var _collision_half_extents: Vector3 = Vector3.ONE
const APPROACH_MARGIN := 0.6
const SKIRT_DEPTH := 2.0 # stone base below the floor, hides the gap on sloping ground
var _skirt: MeshInstance3D = null

# Upgrade being researched here, if any. Counted in ticks so every peer finishes together.
var research_id := ""
var research_ticks_left := 0
var research_ticks_total := 0


func setup(building_id: String, peer_owner: int, as_foundation: bool = true) -> void:
	building_type = building_id
	owner_id = peer_owner
	is_complete = not as_foundation
	_definition = BuildingCatalog.get_building(building_id)
	add_to_group("buildings")
	_apply_visuals()
	_start_health()


func complete_construction() -> void:
	if is_complete:
		return
	is_complete = true
	_apply_visuals()
	_finish_health()


# Called once per simulation tick on every peer.
func deterministic_update(_tick_delta: float) -> void:
	if research_id == "":
		return
	research_ticks_left -= 1
	if research_ticks_left <= 0:
		var finished := research_id
		research_id = ""
		TechState.complete(owner_id, finished)


func start_research(tech_id: String) -> void:
	research_id = tech_id
	research_ticks_total = int(round(float(TechCatalog.get_tech(tech_id)["time"]) / SimulationManager.tick_rate))
	research_ticks_left = research_ticks_total


func get_research_progress() -> float:
	return 1.0 - float(research_ticks_left) / maxi(research_ticks_total, 1) if research_id != "" else 0.0


func _health_bar_position() -> Vector3:
	return Vector3(collision_shape.position.x, collision_shape.position.y + _collision_half_extents.y + SKIRT_DEPTH * 0.5 + 0.6, collision_shape.position.z)


func get_role() -> String:
	return str(_definition.get("role", ""))


func is_town_hall() -> bool:
	return get_role() == BuildingCatalog.ROLE_TOWN_HALL


func is_house() -> bool:
	return get_role() == BuildingCatalog.ROLE_HOUSE


# Snapshot for the HUD when a building is selected.
func get_vitals() -> Dictionary:
	var display_name := str(_definition.get("display_name", "Building"))
	var role := get_role()
	var status := "Complete" if is_complete else "Under construction"
	var info := {
		"name": display_name,
		"class": role.replace("_", " ").capitalize(),
		"status": status,
		"owner_id": owner_id,
		"building_type": building_type,
		"is_complete": is_complete,
		"is_building": true,
		"is_town_hall": is_town_hall(),
		"is_house": is_house(),
		"health": health,
		"max_health": max_health,
	}

	if is_house():
		info["population_bonus"] = int(_definition.get("population_bonus", TownState.POP_PER_HOUSE))
	if is_town_hall() and is_complete:
		info["population_used"] = TownState.get_population_used(owner_id)
		info["population_cap"] = TownState.get_population_cap(owner_id)
	if is_complete:
		info["trainable_units"] = BuildingCatalog.get_trainable_units(building_type)

	return info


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


# Ground footprint(s) for navigation baking: one world-space rectangle outline.
func get_nav_obstruction_outlines() -> Array:
	var center := global_position
	if collision_shape != null:
		center += collision_shape.position
	var half := _collision_half_extents
	return [PackedVector3Array([
		Vector3(center.x - half.x, 0.0, center.z - half.z),
		Vector3(center.x + half.x, 0.0, center.z - half.z),
		Vector3(center.x + half.x, 0.0, center.z + half.z),
		Vector3(center.x - half.x, 0.0, center.z + half.z),
	])]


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
		mat.albedo_color = _definition.get("tint", Color.WHITE)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
	else:
		# Ghost / foundation look until a villager touches it.
		mat.albedo_color = Color(0.55, 0.75, 1.0, 0.45)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	mesh_instance.material_override = mat
	_update_collision()
	_update_skirt()


func _update_skirt() -> void:
	if collision_shape == null:
		return
	if _skirt == null:
		_skirt = MeshInstance3D.new()
		_skirt.mesh = BoxMesh.new()
		add_child(_skirt)
	(_skirt.mesh as BoxMesh).size = Vector3(_collision_half_extents.x * 2.0, SKIRT_DEPTH, _collision_half_extents.z * 2.0)
	_skirt.position = Vector3(collision_shape.position.x, 0.02 - SKIRT_DEPTH * 0.5, collision_shape.position.z)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.5, 0.47, 0.43)
	mat.roughness = 1.0
	_skirt.material_override = mat
	_skirt.visible = is_complete


func _update_collision() -> void:
	if collision_shape == null:
		collision_shape = get_node_or_null("CollisionShape3D") as CollisionShape3D
	if collision_shape == null or mesh_instance == null or mesh_instance.mesh == null:
		return

	var aabb := mesh_instance.mesh.get_aabb()
	var scaled_size := aabb.size * mesh_instance.scale
	var box := BoxShape3D.new()
	box.size = scaled_size + Vector3(0.0, SKIRT_DEPTH, 0.0)
	collision_shape.shape = box
	collision_shape.position = aabb.get_center() * mesh_instance.scale - Vector3(0.0, SKIRT_DEPTH * 0.5, 0.0)
	_collision_half_extents = scaled_size * 0.5
