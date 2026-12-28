extends StaticBody3D

# Harvestable map resource: tree, gold vein, stone outcrop or berry bush.
#
# MatchMapLoader spawns the same nodes with the same names on every peer, and
# villagers drain `amount` inside the deterministic tick, so nothing here is
# network-synced.
#
# Nodes sit on physics layer 2 only: camera rays hit them (so they can be clicked),
# but units (mask 1) walk through. The nav mesh is one uncarved quad, so a solid
# cluster of trees would trap villagers until obstacles are baked into navigation.

const KIND_TREE := "tree"
const KIND_GOLD := "gold_vein"
const KIND_STONE := "stone_outcrop"
const KIND_BERRIES := "berry_bush"

const KINDS := {
	KIND_TREE: {
		"display_name": "Tree",
		"resource": "wood",
		"amount": 400,
		"radius": 0.5,
		"minimap_color": Color(0.2, 0.5, 0.2),
	},
	KIND_GOLD: {
		"display_name": "Gold Vein",
		"resource": "gold",
		"amount": 800,
		"radius": 0.8,
		"minimap_color": Color(0.95, 0.8, 0.2),
	},
	KIND_STONE: {
		"display_name": "Stone Outcrop",
		"resource": "stone",
		"amount": 400,
		"radius": 0.8,
		"minimap_color": Color(0.65, 0.65, 0.68),
	},
	KIND_BERRIES: {
		"display_name": "Berry Bush",
		"resource": "food",
		"amount": 900,
		"radius": 0.6,
		"minimap_color": Color(0.85, 0.3, 0.4),
	},
}

const CLICK_LAYER := 2 # physics layer 2 (bit value)
const APPROACH_MARGIN := 0.1
const MIN_VISUAL_SCALE := 0.45

var kind: String = KIND_TREE
var resource_type: String = "wood"
var amount: int = 0
var max_amount: int = 0
var radius: float = 0.5

var _definition: Dictionary = {}
var _visual_root: Node3D = null


func setup(kind_id: String) -> void:
	kind = kind_id if KINDS.has(kind_id) else KIND_TREE
	_definition = KINDS[kind]
	resource_type = str(_definition.get("resource", "wood"))
	max_amount = int(_definition.get("amount", 100))
	amount = max_amount
	radius = float(_definition.get("radius", 0.5))

	add_to_group("resource_nodes")
	collision_layer = CLICK_LAYER
	collision_mask = 0
	_build_collision()
	_build_visuals()


func is_depleted() -> bool:
	return amount <= 0


# Removes up to `requested` units and returns how many were actually taken.
func take(requested: int) -> int:
	if requested <= 0 or amount <= 0:
		return 0
	var taken := mini(requested, amount)
	amount -= taken
	if amount <= 0:
		remove_from_group("resource_nodes")
		queue_free()
	else:
		_update_visual_scale()
	return taken


func get_minimap_color() -> Color:
	return _definition.get("minimap_color", Color.WHITE)


func get_horizontal_radius() -> float:
	return radius


func distance_from_edge(world_pos: Vector3) -> float:
	var to_center := global_position - world_pos
	to_center.y = 0.0
	return maxf(0.0, to_center.length() - radius)


# Stand-off point just outside the node, on the side facing the gatherer.
func get_approach_position(from_world_pos: Vector3) -> Vector3:
	var to_gatherer := from_world_pos - global_position
	to_gatherer.y = 0.0
	if to_gatherer.length_squared() < 0.01:
		to_gatherer = Vector3.FORWARD
	return global_position + to_gatherer.normalized() * (radius + APPROACH_MARGIN)


# Snapshot for the HUD when the node is selected (shares the building panel).
func get_vitals() -> Dictionary:
	return {
		"name": str(_definition.get("display_name", "Resource")),
		"class": "Resource",
		"status": "%s: %d / %d" % [resource_type.capitalize(), amount, max_amount],
		"owner_id": 0,
		"is_building": false,
		"is_resource": true,
		"is_complete": true,
		"resource_type": resource_type,
		"amount": amount,
		"max_amount": max_amount,
	}


func _build_collision() -> void:
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = 2.0
	var collider := CollisionShape3D.new()
	collider.name = "CollisionShape3D"
	collider.shape = shape
	collider.position = Vector3(0.0, 1.0, 0.0)
	add_child(collider)


func _build_visuals() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "Visuals"
	add_child(_visual_root)
	# Cosmetic variety only; derived from the name so every peer agrees.
	_visual_root.rotation.y = float(hash(str(name)) % 360) * (PI / 180.0)

	var entry := ModelPacks.get_entry("resources", kind)
	if not entry.is_empty():
		_build_model(entry)
		return
	match kind:
		KIND_GOLD:
			_build_rocks(Color(0.92, 0.76, 0.18), 0.35)
		KIND_STONE:
			_build_rocks(Color(0.58, 0.58, 0.6), 0.9)
		KIND_BERRIES:
			_build_berry_bush()
		_:
			_build_tree()


func refresh_model() -> void:
	_visual_root.free()
	_build_visuals()
	_update_visual_scale()


func _build_model(entry: Dictionary) -> void:
	var paths: Array = entry.get("models", [entry.get("model", "")])
	var model := ModelPacks.instantiate(paths[hash(str(name) + "model") % paths.size()])
	model.scale *= ModelPacks.number(entry, "scale", 1.0) * (0.9 + 0.2 * float(hash(str(name) + "size") % 100) / 100.0)
	_visual_root.add_child(model)
	var tint := ModelPacks.vector(entry, "tint")
	if tint == Vector3.ZERO:
		return
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		for surface in mesh.mesh.get_surface_count():
			var material: Material = mesh.get_active_material(surface)
			if material is BaseMaterial3D:
				material = material.duplicate()
				material.albedo_color = Color(tint.x, tint.y, tint.z)
				mesh.set_surface_override_material(surface, material)


func _build_tree() -> void:
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.12
	trunk.bottom_radius = 0.18
	trunk.height = 1.2
	_add_mesh(trunk, Color(0.4, 0.26, 0.13), Vector3(0.0, 0.6, 0.0))

	var canopy := CylinderMesh.new()
	canopy.top_radius = 0.0
	canopy.bottom_radius = 0.8
	canopy.height = 1.9
	_add_mesh(canopy, Color(0.16, 0.42, 0.18), Vector3(0.0, 2.0, 0.0))


func _build_rocks(color: Color, roughness: float) -> void:
	var chunks := [
		[Vector3(0.9, 0.7, 0.8), Vector3(0.0, 0.35, 0.0), Vector3(8.0, 20.0, 5.0)],
		[Vector3(0.55, 0.45, 0.5), Vector3(0.5, 0.22, 0.3), Vector3(-6.0, 50.0, 12.0)],
		[Vector3(0.45, 0.35, 0.45), Vector3(-0.45, 0.17, -0.3), Vector3(10.0, -30.0, -8.0)],
	]
	for chunk in chunks:
		var box := BoxMesh.new()
		box.size = chunk[0]
		var inst := _add_mesh(box, color, chunk[1], roughness)
		inst.rotation_degrees = chunk[2]


func _build_berry_bush() -> void:
	var bush := SphereMesh.new()
	bush.radius = 0.55
	bush.height = 0.9
	_add_mesh(bush, Color(0.2, 0.48, 0.2), Vector3(0.0, 0.42, 0.0))

	var berry_offsets := [
		Vector3(0.3, 0.7, 0.2),
		Vector3(-0.28, 0.66, 0.25),
		Vector3(0.05, 0.82, -0.2),
		Vector3(-0.2, 0.5, -0.42),
		Vector3(0.42, 0.45, -0.15),
	]
	for offset in berry_offsets:
		var berry := SphereMesh.new()
		berry.radius = 0.08
		berry.height = 0.16
		_add_mesh(berry, Color(0.85, 0.15, 0.25), offset)


func _add_mesh(mesh: Mesh, color: Color, offset: Vector3, roughness: float = 0.9) -> MeshInstance3D:
	var inst := MeshInstance3D.new()
	inst.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	inst.material_override = mat
	inst.position = offset
	_visual_root.add_child(inst)
	return inst


# Shrinks as it is harvested so remaining stock reads at a glance.
func _update_visual_scale() -> void:
	if _visual_root == null or max_amount <= 0:
		return
	var ratio := float(amount) / float(max_amount)
	_visual_root.scale = Vector3.ONE * lerpf(MIN_VISUAL_SCALE, 1.0, ratio)
