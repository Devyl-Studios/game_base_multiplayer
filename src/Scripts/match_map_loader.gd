extends Node3D

# Loads the ground + navigation for the map chosen in MapCatalog.
# Flat Arena = original CSG pad. Bumpy Hills = generated heightfield.
# Terrain3D maps = instanced sculpt scenes.

@onready var navigation_region: NavigationRegion3D = $NavigationRegion3D

const FLAT_HALF := Vector2(10.5, 14.5)
const FLAT_NAV_Y := 1.0
# Must stay inside the centered Terrain3D seed (±128m).
const TERRAIN_NAV_HALF := 100.0
const TERRAIN_NAV_Y := 1.0

# Obstructions span the full height range so they cut through hills as well as flat ground.
const NAV_OBSTRUCTION_BOTTOM := -20.0
const NAV_OBSTRUCTION_HEIGHT := 60.0
# Steepest walkable ground. Units can climb a little more (MAX_CLIMB in SimulationManager), so
# they never get stuck on ground the path says is fine.
const NAV_MAX_SLOPE_DEG := 40.0

const HEIGHTFIELD_SCRIPT := preload("res://src/World/heightfield_terrain.gd")
const GROUND_PAINTER := preload("res://src/World/ground_painter.gd")
const HEIGHTFIELD_EDGE := 2.0
# Hostile camp behind the northern ridge: units must use the pass to reach it.
const RAIDER_CAMP := [Vector2(-6.0, -38.0), Vector2(-8.5, -39.5), Vector2(-3.5, -39.5)]

const RESOURCE_NODE_SCRIPT := preload("res://src/World/resource_node.gd")
# Top of the flat arena slab, and the seeded Terrain3D pad height.
const RESOURCE_SURFACE_Y := 0.5
# Resources are laid out in normalised map space and scaled by the playable half-size,
# capped so big terrain maps still start with resources within walking distance.
const RESOURCE_SPREAD_CAP := 28.0
const RESOURCE_SPREAD_FILL := 0.8
# Players start on the z axis, north and south, this far out in the same normalised space.
# The resource layout is point-symmetric, so both sides are equally far from everything.
const START_DISTANCE := 0.72
# Half of the layout; every entry is mirrored through the origin for the other side.
const RESOURCE_LAYOUT := {
	"tree": [ # the first of each home forest, the rest is filled in by _get_forest_points()
		Vector2(-0.92, -0.9), Vector2(-0.7, -0.96), Vector2(-0.96, -0.68),
		Vector2(-0.74, -0.74), Vector2(-0.5, -0.9), Vector2(-0.94, -0.46),
	],
	"berry_bush": [Vector2(0.86, -0.56), Vector2(0.68, -0.66), Vector2(0.9, -0.78)],
	"gold_vein": [Vector2(0.9, -0.16), Vector2(0.72, -0.04)],
	"stone_outcrop": [Vector2(0.28, -0.92), Vector2(0.46, -0.96)],
}

# Forests in metres: [centre x, centre z, radius], mirrored like the layout above. Those that
# do not fit on a map are left out. The home forest scales with the map instead.
const HOME_FOREST := Vector2(-0.84, -0.82) # in normalised map space
const HOME_FOREST_RADIUS := 7.0
const HOME_FOREST_MIN_RADIUS := 5.5
const OUTER_FORESTS := [Vector3(-39.0, -12.0, 6.5), Vector3(38.5, -25.0, 6.5)]
const TREE_SPACING := 1.9
const FOREST_MAX_SLOPE := 0.6 # rise over run; no trees on cliffs, where nobody could reach them


# Playable nav rectangle for the loaded map; rebuild_navigation() re-bakes from it.
var _nav_half := FLAT_HALF
var _nav_y := FLAT_NAV_Y
var _resource_spread := Vector2.ZERO # normalised map space -> metres
var _resource_spots: Array[Dictionary] = [] # { name, kind, position }, in order
var _heightfield: Node3D = null
var _terrain3d: Node3D = null
var _painter: GROUND_PAINTER = null # how the ground looks


func _ready() -> void:
	add_to_group("match_map")
	SimulationManager.register_match_map(self)
	GameSettings.apply_to_light($DirectionalLight3D)
	_apply_selected_map()
	SaveGames.resume_offline()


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
		_spawn_resource_nodes(Vector2(TERRAIN_NAV_HALF, TERRAIN_NAV_HALF))
	elif kind == "heightfield":
		_load_heightfield(mount)
		_spawn_resource_nodes(_nav_half)
		_spawn_raider_camp()
	else:
		_load_flat_arena()
		_spawn_resource_nodes(FLAT_HALF)
	_add_daylight(mount)
	_painter.add_resources(SimulationManager.resources_container.get_children())


# Builds the same named nodes in the same order on every peer (no RNG, no network),
# so GATHER commands can refer to them by name.
func _spawn_resource_nodes(map_half: Vector2) -> void:
	var container := get_node_or_null("Resources") as Node3D
	if container == null:
		container = Node3D.new()
		container.name = "Resources"
		add_child(container)
	else:
		_clear_children(container)
	SimulationManager.register_resources_container(container)

	var spread := Vector2(
		minf(map_half.x, RESOURCE_SPREAD_CAP),
		minf(map_half.y, RESOURCE_SPREAD_CAP)) * RESOURCE_SPREAD_FILL

	_resource_spread = spread
	_resource_spots.clear()

	for kind_id in RESOURCE_LAYOUT.keys():
		var serial := 0
		var points: Array = RESOURCE_LAYOUT[kind_id].map(func(p): return p * spread)
		if kind_id == "tree":
			points.append_array(_get_forest_points(points, map_half))
		for point in points:
			for mirror in [1.0, -1.0]:
				var x: float = point.x * mirror
				var z: float = point.y * mirror
				_resource_spots.append({"name": "%s_%d" % [kind_id, serial], "kind": str(kind_id), "position": Vector3(x, get_ground_height(x, z), z)})
				serial += 1
				_add_resource_node(container, _resource_spots[-1])


func _add_resource_node(container: Node3D, spot: Dictionary) -> Node3D:
	var node: Node3D = RESOURCE_NODE_SCRIPT.new()
	node.name = spot["name"]
	container.add_child(node)
	node.position = spot["position"]
	node.setup(spot["kind"])
	return node


# amounts holds what is left, by name; anything not in it has been used up. Brings back what
# is missing here, in its old place in the order.
func restore_resources(amounts: Dictionary) -> void:
	var container := SimulationManager.resources_container
	var index := 0
	for spot in _resource_spots:
		var node := container.get_node_or_null(spot["name"])
		if node != null and node.is_queued_for_deletion():
			container.remove_child(node)
			node = null
		var left := int(amounts.get(spot["name"], 0))
		if left <= 0:
			if node != null:
				node.load_amount(0)
			continue
		if node == null:
			node = _add_resource_node(container, spot)
		node.load_amount(left)
		container.move_child(node, index)
		index += 1


# Where the trees of one half of the map go, in metres. A slightly shuffled grid with ragged
# edges; the shuffling comes from hashes of whole numbers, so it is the same for every peer.
func _get_forest_points(taken: Array, map_half: Vector2) -> Array:
	var limit := map_half - Vector2.ONE * 1.5
	var home := HOME_FOREST * _resource_spread
	var forests := [Vector3(home.x, home.y, clampf(_resource_spread.x * 0.42, HOME_FOREST_MIN_RADIUS, HOME_FOREST_RADIUS))]
	for forest in OUTER_FORESTS:
		if absf(forest.x) + forest.z <= map_half.x and absf(forest.y) + forest.z <= map_half.y:
			forests.append(forest)

	var points: Array = []
	for forest in forests:
		var reach := ceili(forest.z / TREE_SPACING) + 1
		for row in range(-reach, reach + 1):
			for column in range(-reach, reach + 1):
				var cell := Vector3i(column, row, int(forest.x))
				var shift := Vector2(hash(cell) % 100 - 50, hash(cell + Vector3i(0, 0, 1000)) % 100 - 50) * 0.008
				var offset := Vector2(column + 0.5 * absi(row % 2), row * 0.87) * TREE_SPACING + shift
				var point := Vector2(forest.x, forest.y) + offset
				if offset.length() > forest.z - float(hash(cell + Vector3i(0, 0, 2000)) % 100) * 0.018:
					continue
				if absf(point.x) > limit.x or absf(point.y) > limit.y:
					continue
				if taken.any(func(other): return other.distance_to(point) < TREE_SPACING * 0.75):
					continue
				if _is_steep(point) or _is_steep(-point):
					continue
				points.append(point)
	return points


func _is_steep(point: Vector2) -> bool:
	var here := get_ground_height(point.x, point.y)
	for step in [Vector2(1.5, 0.0), Vector2(-1.5, 0.0), Vector2(0.0, 1.5), Vector2(0.0, -1.5)]:
		if absf(get_ground_height(point.x + step.x, point.y + step.y) - here) > 1.5 * FOREST_MAX_SLOPE:
			return true
	return false


func _load_heightfield(mount: Node3D) -> void:
	_heightfield = HEIGHTFIELD_SCRIPT.new()
	_heightfield.name = "Heightfield"
	_painter = GROUND_PAINTER.new(HEIGHTFIELD_SCRIPT.HALF_SIZE)
	_heightfield.material = _painter.create_material()
	mount.add_child(_heightfield)
	_nav_half = Vector2.ONE * (float(HEIGHTFIELD_SCRIPT.HALF_SIZE) - HEIGHTFIELD_EDGE)
	rebuild_navigation()
	call_deferred("_notify_hud_map_size", _nav_half)

	var camera := get_node_or_null("Camera3D") as Camera3D
	if camera != null:
		camera.position = Vector3(0.0, 15.0, 15.0)
		camera.rotation_degrees = Vector3(-45.0, 0.0, 0.0)


# Sky colour plus soft fill light, so slopes facing away from the sun stay readable.
func _add_daylight(mount: Node3D) -> void:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.6, 0.74, 0.86)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.75, 0.82, 0.95)
	environment.ambient_light_energy = 0.45
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	mount.add_child(world_environment)


# Something to fight while there is no AI opponent. Single-player only for now.
func _spawn_raider_camp() -> void:
	if MultiPlayerManager.is_network_active() or not SaveGames.pending.is_empty():
		return
	SimulationManager.register_player(SimulationManager.HOSTILE_OWNER_ID)
	for i in RAIDER_CAMP.size():
		var spot: Vector2 = RAIDER_CAMP[i]
		SimulationManager.spawn_local_unit(
			"raider_%d" % i, SimulationManager.HOSTILE_OWNER_ID, CivilizationCatalog.UNIT_RAIDER,
			CivilizationCatalog.DEFAULT_CIV_ID, Vector3(spot.x, get_ground_height(spot.x, spot.y) + 0.1, spot.y))


func _load_flat_arena() -> void:
	var csg := CSGBox3D.new()
	csg.name = "CSGBox3D"
	csg.use_collision = true
	csg.size = Vector3(FLAT_HALF.x * 2.0, 1.0, FLAT_HALF.y * 2.0)
	_painter = GROUND_PAINTER.new(FLAT_HALF.y)
	csg.material = _painter.create_material()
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
	if terrain_root.has_method("get_surface_height"):
		_terrain3d = terrain_root
	_painter = GROUND_PAINTER.new(TERRAIN_NAV_HALF)
	if terrain_root.is_class("Terrain3D"):
		_painter.apply_to_terrain3d(terrain_root)

	# Terrain maps: large flat nav covering the seeded region until we bake real height nav.
	_set_flat_navigation_mesh(TERRAIN_NAV_HALF, TERRAIN_NAV_HALF, TERRAIN_NAV_Y)
	call_deferred("_notify_hud_map_size", Vector2(TERRAIN_NAV_HALF, TERRAIN_NAV_HALF))


func _notify_hud_map_size(half: Vector2) -> void:
	get_tree().call_group("player_hud", "set_map_half_size", half)


func _set_flat_navigation_mesh(half_x: float, half_z: float, y: float) -> void:
	_nav_half = Vector2(half_x, half_z)
	_nav_y = y
	rebuild_navigation()


# Bakes the walkable ground minus every building / wall footprint, so paths route
# around structures instead of pushing units into them. SimulationManager calls this
# on every peer whenever a foundation or wall is placed.
func rebuild_navigation() -> void:
	var source := NavigationMeshSourceGeometryData3D.new()
	if _heightfield != null:
		source.add_faces(_heightfield.get_faces(), Transform3D.IDENTITY)
	else:
		var a := Vector3(-_nav_half.x, _nav_y, -_nav_half.y)
		var b := Vector3(-_nav_half.x, _nav_y, _nav_half.y)
		var c := Vector3(_nav_half.x, _nav_y, _nav_half.y)
		var d := Vector3(_nav_half.x, _nav_y, -_nav_half.y)
		source.add_faces(PackedVector3Array([d, c, a, a, c, b]), Transform3D.IDENTITY)

	for building in get_tree().get_nodes_in_group("buildings"):
		if not is_instance_valid(building) or building.is_queued_for_deletion():
			continue
		if not building.has_method("get_nav_obstruction_outlines"):
			continue
		for outline in building.get_nav_obstruction_outlines():
			# carve = false: the bake also keeps the agent radius clear around the footprint.
			source.add_projected_obstruction(outline, NAV_OBSTRUCTION_BOTTOM, NAV_OBSTRUCTION_HEIGHT, false)

	SimulationManager.refresh_obstacles()
	if _painter != null:
		_painter.add_buildings(get_tree().get_nodes_in_group("buildings"))

	var nav := NavigationMesh.new()
	nav.agent_max_slope = NAV_MAX_SLOPE_DEG
	nav.agent_max_climb = 0.5
	# Path outlines may cut a corner by edge_max_error cells (0.25 m each). Radius minus
	# that must stay above the unit's 0.4 m body, or units snag on wall ends.
	nav.agent_radius = 0.75
	nav.edge_max_error = 1.3
	NavigationServer3D.bake_from_source_geometry_data(nav, source)
	navigation_region.navigation_mesh = nav

	# Apply it now rather than on a background thread: every peer must path on the same
	# mesh from the same tick.
	var map := get_world_3d().navigation_map
	NavigationServer3D.map_set_use_async_iterations(map, false)
	NavigationServer3D.region_set_use_async_iterations(navigation_region.get_rid(), false)
	NavigationServer3D.map_force_update(map)
	get_tree().call_group("units", "on_navigation_changed")


# Ground surface height at a world position, for placing things on uneven maps.
func get_ground_height(x: float, z: float) -> float:
	if _heightfield != null:
		return _heightfield.get_height(x, z)
	if _terrain3d != null and is_instance_valid(_terrain3d):
		return _terrain3d.get_surface_height(Vector3(x, 0.0, z))
	return RESOURCE_SURFACE_Y


# Where a player's army starts in a multiplayer match: slot 0 north, slot 1 south.
func get_start_position(slot: int) -> Vector3:
	var z := START_DISTANCE * _resource_spread.y * (-1.0 if slot % 2 == 0 else 1.0)
	return Vector3(0.0, get_ground_height(0.0, z), z)


func get_playable_half() -> Vector2:
	return _nav_half


func _clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
