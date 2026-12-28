extends "res://src/Buildings/structure.gd"

# Foundation → completed structure. Villagers finish construction by walking into touch range.

@onready var collision_shape: CollisionShape3D = $CollisionShape3D

var _half_size := Vector3.ONE
var _visual: Node3D = null
const APPROACH_MARGIN := 0.6
const SKIRT_DEPTH := 2.0 # stone base below the floor, hides the gap on sloping ground

# Upgrade being researched here, if any. Counted in ticks so every peer finishes together.
var research_id := ""
var research_ticks_left := 0
var research_ticks_total := 0


func setup(building_id: String, peer_owner: int, as_foundation: bool = true) -> void:
	building_type = building_id
	owner_id = peer_owner
	is_complete = not as_foundation
	_definition = BuildingCatalog.get_building(building_id)
	_half_size = BuildingCatalog.get_size(building_id) * 0.5
	add_to_group("buildings")
	_build_collision()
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


func get_save() -> Dictionary:
	var saved := super()
	saved.merge({"position": global_position, "research_id": research_id, "research_ticks_left": research_ticks_left,
		"research_ticks_total": research_ticks_total})
	return saved


func load_save(saved: Dictionary) -> void:
	super(saved)
	SaveGames.copy_fields(self, saved, ["research_id", "research_ticks_left", "research_ticks_total"])


func start_research(tech_id: String) -> void:
	research_id = tech_id
	research_ticks_total = int(round(float(TechCatalog.get_tech(tech_id)["time"]) / SimulationManager.tick_rate))
	research_ticks_left = research_ticks_total


func get_research_progress() -> float:
	return 1.0 - float(research_ticks_left) / maxi(research_ticks_total, 1) if research_id != "" else 0.0


func _health_bar_position() -> Vector3:
	return Vector3.UP * (_half_size.y * 2.0 + 0.6)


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
	return maxf(_half_size.x, _half_size.z)


# Stand-off point just outside the collision shell, on the side facing the builder.
func get_approach_position(from_world_pos: Vector3, _stand_off: float = 0.0) -> Vector3:
	var to_builder := from_world_pos - global_position
	to_builder.y = 0.0
	if to_builder.length_squared() < 0.01:
		to_builder = Vector3.FORWARD
	to_builder = to_builder.normalized()

	return global_position + to_builder * (get_horizontal_radius() + APPROACH_MARGIN)


# One world-space rectangle.
func get_footprint_outlines() -> Array:
	var center := global_position
	var half := _half_size
	return [PackedVector3Array([
		Vector3(center.x - half.x, 0.0, center.z - half.z),
		Vector3(center.x + half.x, 0.0, center.z - half.z),
		Vector3(center.x + half.x, 0.0, center.z + half.z),
		Vector3(center.x - half.x, 0.0, center.z + half.z),
	])]


# What paths have to go around.
func get_nav_obstruction_outlines() -> Array:
	return [] if BuildingCatalog.is_walkable(building_type) else get_footprint_outlines()


# From the catalog, never from the model: players may be using different model packs.
func _build_collision() -> void:
	var box := BoxShape3D.new()
	box.size = _half_size * 2.0 + Vector3(0.0, SKIRT_DEPTH, 0.0)
	collision_shape.shape = box
	collision_shape.position.y = _half_size.y - SKIRT_DEPTH * 0.5


func _apply_visuals() -> void:
	if _visual != null:
		_visual.queue_free()
	_visual = _create_model()
	add_child(_visual)
	if not is_complete: # see-through until a villager gets to it
		var ghost := StandardMaterial3D.new()
		ghost.albedo_color = Color(0.55, 0.75, 1.0, 0.45)
		ghost.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ghost.cull_mode = BaseMaterial3D.CULL_DISABLED
		ModelPacks.override_material(_visual, ghost)
	elif not BuildingCatalog.is_walkable(building_type):
		_visual.add_child(_create_skirt())


func refresh_model() -> void:
	_apply_visuals()


func _create_model() -> Node3D:
	return ModelPacks.create_building(building_type, MultiPlayerManager.is_local_owner(self), BuildingCatalog.get_size(building_type))


func _create_skirt() -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = Vector3(_half_size.x * 2.0, SKIRT_DEPTH, _half_size.z * 2.0)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.5, 0.47, 0.43)
	material.roughness = 1.0
	var skirt := MeshInstance3D.new()
	skirt.mesh = box
	skirt.position.y = 0.02 - SKIRT_DEPTH * 0.5
	skirt.material_override = material
	return skirt
