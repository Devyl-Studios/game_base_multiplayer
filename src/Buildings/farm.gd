extends "res://src/Buildings/building.gd"

# A field one villager works for food. Villagers treat it like any other resource node
# (resource_type, take, is_depleted, ...). When it runs out it is reseeded for wood; if the
# owner cannot pay, it lies fallow until a villager is sent to it again.
#
# It sits on the click layer only: units walk over it and paths ignore it.

const RESEED_COST := {"wood": 30}
const WORK_SPOTS: Array[Vector2] = [Vector2(0.45, 0.4), Vector2(-0.45, 0.4), Vector2(-0.45, -0.4), Vector2(0.45, -0.4)]
const DRAPE_CLEARANCE := 0.04

var resource_type := "food"
var amount := 0
var max_amount := 0
var _worker: Node3D = null


func setup(building_id: String, peer_owner: int, as_foundation: bool = true) -> void:
	super(building_id, peer_owner, as_foundation)
	amount = max_amount
	if is_complete:
		_apply_visuals() # again, now that there is a crop to show


func _load_stats() -> void:
	super()
	var old_max := max_amount
	max_amount = int(TechState.modify(owner_id, "farm", "food", float(_definition["food"])))
	if old_max > 0 and amount > 0: # an upgrade also helps the crop already growing
		amount += max_amount - old_max


func get_save() -> Dictionary:
	var saved := super()
	saved.merge({"amount": amount, "worker": SimulationManager.get_reference(_get_worker())})
	return saved


func load_save(saved: Dictionary) -> void:
	super(saved)
	SaveGames.copy_fields(self, saved, ["amount"])
	_apply_visuals()


func is_depleted() -> bool:
	return is_dead or not is_complete or amount <= 0


func take(requested: int) -> int:
	var taken := mini(requested, amount)
	amount -= taken
	if taken > 0 and amount <= 0 and not reseed():
		SimulationManager.order_failed.emit(owner_id, "A farm has run out. " + PlayerState.format_missing(owner_id, RESEED_COST))
		_apply_visuals()
	return taken


# Pays for a new crop. False if the owner cannot afford it.
func reseed() -> bool:
	if not is_complete or is_dead or not PlayerState.spend(owner_id, RESEED_COST):
		return false
	amount = max_amount
	_apply_visuals()
	return true


# One villager per farm. The claim ends by itself when that villager dies or moves on.
func is_free_for(unit: Node3D) -> bool:
	return _worker == unit or _get_worker() == null


func claim(unit: Node3D) -> void:
	_worker = unit


func _get_worker() -> Node3D:
	if not is_instance_valid(_worker) or _worker.is_dead or _worker._gather_node != self:
		_worker = null
	return _worker


# Farmers move around the field as they work.
func get_work_spot(step: int) -> Vector3:
	var spot := WORK_SPOTS[step % WORK_SPOTS.size()]
	return global_position + Vector3(spot.x * _half_size.x, 0.0, spot.y * _half_size.z)


# Villagers go to the middle of a farm to build or work it, not to its edge.
func distance_from_edge(world_pos: Vector3) -> float:
	return Vector2(world_pos.x - global_position.x, world_pos.z - global_position.z).length()


func get_approach_position(_from_world_pos: Vector3, _stand_off: float = 0.0) -> Vector3:
	return global_position


func get_vitals() -> Dictionary:
	var info := super()
	if is_complete:
		info["status"] = "Food: %d / %d" % [amount, max_amount] if amount > 0 else "Fallow. Send a villager to reseed it (%s)" % PlayerState.format_cost(RESEED_COST)
		if amount > 0 and _get_worker() == null:
			info["status"] += ". Needs a villager"
	return info


func _health_bar_position() -> Vector3:
	return Vector3.UP * 1.4


# Thin, and tall enough to be clicked on bumpy ground.
func _build_collision() -> void:
	var top := 0.0
	var bottom := 0.0
	for sample in SimulationManager.get_footprint_samples(building_type, global_position):
		top = maxf(top, sample.y - global_position.y)
		bottom = minf(bottom, sample.y - global_position.y)
	var box := BoxShape3D.new()
	box.size = Vector3(_half_size.x * 2.0, top - bottom + 0.4, _half_size.z * 2.0)
	collision_shape.shape = box
	collision_shape.position.y = (top + bottom) * 0.5


func _create_model() -> Node3D:
	var fallow := is_complete and amount <= 0
	var model := ModelPacks.create_building(building_type, MultiPlayerManager.is_local_owner(self), BuildingCatalog.get_size(building_type), "empty_model" if fallow else "model")
	_drape(model, Transform3D.IDENTITY)
	return model


# Bends the flat field over the ground below it.
func _drape(node: Node, to_farm: Transform3D) -> void:
	if node is MeshInstance3D and node.mesh != null:
		var draped := ArrayMesh.new()
		var to_model := to_farm.affine_inverse()
		for surface in node.mesh.get_surface_count():
			var arrays: Array = node.mesh.surface_get_arrays(surface)
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for i in points.size():
				var point := to_farm * points[i]
				point.y += SimulationManager.get_ground_height(global_position.x + point.x, global_position.z + point.z) - global_position.y + DRAPE_CLEARANCE
				points[i] = to_model * point
			arrays[Mesh.ARRAY_VERTEX] = points
			draped.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			draped.surface_set_material(surface, node.mesh.surface_get_material(surface))
		node.mesh = draped
	for child in node.get_children():
		if child is Node3D:
			_drape(child, to_farm * child.transform)
