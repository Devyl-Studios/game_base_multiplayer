extends Node3D

# Loads the ground + navigation for the map chosen in MapCatalog.
# Flat Arena = original CSG pad. Terrain3D maps = instanced sculpt scenes.

@onready var navigation_region: NavigationRegion3D = $NavigationRegion3D

const FLAT_HALF := Vector2(10.5, 14.5)
const FLAT_NAV_Y := 1.0
# Must stay inside the centered Terrain3D seed (±128m).
const TERRAIN_NAV_HALF := 100.0
const TERRAIN_NAV_Y := 1.0


func _ready() -> void:
	_apply_selected_map()


func _apply_selected_map() -> void:
	var def := MapCatalog.get_selected_map()
	var kind := str(def.get("kind", "flat"))

	# Clear previous ground under the navigation region / map mount.
	_clear_children(navigation_region)
	var mount := get_node_or_null("MapMount") as Node3D
	if mount == null:
		mount = Node3D.new()
		mount.name = "MapMount"
		add_child(mount)
		move_child(mount, 0)
	else:
		_clear_children(mount)

	if kind == "terrain3d":
		_load_terrain_map(def, mount)
	else:
		_load_flat_arena()


func _load_flat_arena() -> void:
	var csg := CSGBox3D.new()
	csg.name = "CSGBox3D"
	csg.use_collision = true
	csg.size = Vector3(FLAT_HALF.x * 2.0, 1.0, FLAT_HALF.y * 2.0)
	navigation_region.add_child(csg)
	_set_flat_navigation_mesh(FLAT_HALF.x, FLAT_HALF.y, FLAT_NAV_Y)

	# Minimap expects the classic arena size.
	call_deferred("_notify_hud_map_size", FLAT_HALF)


func _load_terrain_map(def: Dictionary, mount: Node3D) -> void:
	var scene_path := str(def.get("scene_path", ""))
	if scene_path == "" or not ResourceLoader.exists(scene_path):
		push_warning("MatchMapLoader: terrain map missing, falling back to flat arena")
		MapCatalog.set_selected_map(MapCatalog.MAP_FLAT_ARENA)
		_load_flat_arena()
		return

	var packed: PackedScene = load(scene_path)
	var terrain_root := packed.instantiate()
	mount.add_child(terrain_root)

	# Terrain maps: large flat nav covering the seeded region until we bake real height nav.
	_set_flat_navigation_mesh(TERRAIN_NAV_HALF, TERRAIN_NAV_HALF, TERRAIN_NAV_Y)
	call_deferred("_notify_hud_map_size", Vector2(TERRAIN_NAV_HALF, TERRAIN_NAV_HALF))


func _notify_hud_map_size(half: Vector2) -> void:
	get_tree().call_group("player_hud", "set_map_half_size", half)


func _set_flat_navigation_mesh(half_x: float, half_z: float, y: float) -> void:
	var nav := NavigationMesh.new()
	nav.vertices = PackedVector3Array([
		Vector3(-half_x, y, -half_z),
		Vector3(-half_x, y, half_z),
		Vector3(half_x, y, half_z),
		Vector3(half_x, y, -half_z),
	])
	nav.polygons = [PackedInt32Array([3, 2, 0]), PackedInt32Array([0, 2, 1])]
	navigation_region.navigation_mesh = nav


func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
