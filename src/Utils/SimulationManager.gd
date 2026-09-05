# Global/Singleton: SimulationManager.gd
extends Node

var current_tick: int = 0
var tick_rate: float = 0.005 # 10 ticks per second (100ms per turn)
var command_buffer: Dictionary = {} # tick_id -> Array of commands
var units_container: Node3D = null
var buildings_container: Node3D = null

const BUILDING_SCENE := preload("res://src/Buildings/Building.tscn")
const WALL_SCENE := preload("res://src/Buildings/WallPath.tscn")
const UNIT_SCENE := preload("res://src/Units/Unit.tscn")
const SPAWN_RING_RADIUS := 2.5
const SPAWN_SLOT_SPACING := 1.6
const SPAWN_Y := 3.0
var _next_building_serial: int = 1

func register_units_container(node: Node3D):
	units_container = node
	print("SimulationManager: Units container registered successfully!")


func register_buildings_container(node: Node3D) -> void:
	buildings_container = node
	print("SimulationManager: Buildings container registered successfully!")


@rpc("authority", "call_local", "reliable")
func reset_match(server_tick: int) -> void:
	current_tick = server_tick
	command_buffer.clear()
	_next_building_serial = 1
	PlayerState.reset_all()


func _ready():
	var timer = Timer.new()
	timer.wait_time = tick_rate
	timer.autostart = true
	timer.timeout.connect(_on_tick)
	add_child(timer)

func _on_tick():
	execute_tick(current_tick)
	current_tick += 1

func execute_tick(tick_id: int):
	var commands = command_buffer.get(tick_id, [])
	for cmd in commands:
		apply_command(cmd)
	get_tree().call_group("units", "deterministic_update", tick_rate)


func apply_command(cmd: Dictionary):
	if units_container == null:
		print("Error: Command received but no units_container registered!")
		return

	var cmd_type := str(cmd.get("type", "MOVE"))
	match cmd_type:
		"PLACE_FOUNDATION":
			_apply_place_foundation(cmd)
		"PLACE_WALL":
			_apply_place_wall(cmd)
		"BUILD":
			_apply_build_command(cmd)
		"TRAIN_UNIT":
			_apply_train_unit(cmd)
		"MOVE":
			var unit = _find_unit(str(cmd.unit_id))
			if unit:
				unit.set_movement_target(cmd.target)
			else:
				print("SimulationManager: unit not found for id ", cmd.unit_id)
		_:
			print("SimulationManager: unknown command type ", cmd_type)


func _apply_train_unit(cmd: Dictionary) -> void:
	if buildings_container == null or units_container == null:
		return

	var building := buildings_container.get_node_or_null(str(cmd.get("building_id", ""))) as Node3D
	if building == null or not bool(building.is_complete):
		return
	if not building.has_method("is_town_hall") or not building.is_town_hall():
		return

	var owner_peer := int(building.owner_id)
	var requester := int(cmd.get("owner_id", owner_peer))
	if requester != owner_peer:
		return

	if not TownState.can_train_unit(owner_peer):
		print("SimulationManager: population cap reached for peer ", owner_peer)
		return

	var unit_type := str(cmd.get("unit_type", ""))
	var trainable: Array = BuildingCatalog.get_trainable_units(str(building.building_type))
	if unit_type not in trainable:
		return

	var civ_id := MultiPlayerManager.get_civilization_for_peer(owner_peer)
	var spawn_pos := _find_spawn_position_near_building(building)
	_spawn_unit(owner_peer, unit_type, civ_id, spawn_pos)


func _find_spawn_position_near_building(building: Node3D) -> Vector3:
	var base_global := building.global_position + Vector3(SPAWN_RING_RADIUS, SPAWN_Y, 0.0)
	var min_sep := 1.4

	for slot in range(16):
		var ring_index := int(slot / 8.0)
		var angle_index := slot % 8
		var angle := (float(angle_index) / 8.0) * TAU
		var ring_offset := float(ring_index) * SPAWN_SLOT_SPACING
		var candidate_global := base_global + Vector3(cos(angle), 0.0, sin(angle)) * ring_offset
		if _is_spawn_clear(candidate_global, min_sep):
			if units_container != null:
				return units_container.to_local(candidate_global)
			return candidate_global

	if units_container != null:
		return units_container.to_local(base_global)
	return base_global


func _is_spawn_clear(pos: Vector3, min_sep: float) -> bool:
	if units_container == null:
		return true
	for child in units_container.get_children():
		var unit := child as Node3D
		if unit == null:
			continue
		var flat := Vector2(unit.global_position.x - pos.x, unit.global_position.z - pos.z)
		if flat.length() < min_sep:
			return false
	return true


func _spawn_unit(owner_peer: int, unit_type: String, civ_id: String, position: Vector3) -> void:
	var unit_id := _generate_unit_id(owner_peer, unit_type)
	var spawn_data := {
		"peer_id": owner_peer,
		"unit_type": unit_type,
		"unit_id": unit_id,
		"position": position,
		"civ_id": civ_id,
	}

	var spawner := get_tree().root.find_child("MultiplayerSpawner", true, false) as MultiplayerSpawner
	if spawner != null and MultiPlayerManager.is_network_active():
		spawner.spawn(spawn_data)
		return

	var unit = UNIT_SCENE.instantiate()
	unit.name = unit_id
	unit.owner_id = owner_peer
	unit.set_multiplayer_authority(owner_peer)
	unit.position = position
	units_container.add_child(unit)
	if unit.has_method("apply_unit_definition"):
		unit.apply_unit_definition(civ_id, unit_type)


func _generate_unit_id(owner_peer: int, unit_type: String) -> String:
	var base := "%d_%s" % [owner_peer, unit_type]
	if units_container.get_node_or_null(base) == null:
		return base
	var serial := 2
	while units_container.get_node_or_null("%s_%d" % [base, serial]) != null:
		serial += 1
	return "%s_%d" % [base, serial]


func _apply_build_command(cmd: Dictionary) -> void:
	var unit = _find_unit(str(cmd.get("unit_id", "")))
	if unit == null:
		print("SimulationManager: builder unit not found for id ", cmd.get("unit_id", ""))
		return

	if str(unit.unit_type) != CivilizationCatalog.UNIT_VILLAGER:
		return

	if buildings_container == null:
		print("SimulationManager: no buildings_container registered!")
		return

	var building = buildings_container.get_node_or_null(str(cmd.get("building_id", "")))
	if building == null:
		print("SimulationManager: building not found for id ", cmd.get("building_id", ""))
		return

	if bool(building.is_complete):
		return

	var owner_peer := int(unit.owner_id) if int(unit.owner_id) != 0 else unit.get_multiplayer_authority()
	if int(building.owner_id) != owner_peer:
		return

	if unit.has_method("assign_build_task"):
		unit.assign_build_task(building)
	else:
		unit.set_movement_target(building.global_position)


func _apply_place_foundation(cmd: Dictionary) -> void:
	if buildings_container == null:
		print("SimulationManager: no buildings_container registered!")
		return

	var unit = _find_unit(str(cmd.get("unit_id", "")))
	if unit == null:
		print("SimulationManager: builder unit not found for id ", cmd.get("unit_id", ""))
		return

	var building_type := str(cmd.get("building_type", ""))
	if BuildingCatalog.get_building(building_type).is_empty():
		print("SimulationManager: unknown building_type ", building_type)
		return

	var civ_id := str(unit.civilization_id) if unit.civilization_id != "" else CivilizationCatalog.DEFAULT_CIV_ID
	var allowed_ids: Array = CivilizationCatalog.get_available_building_ids(civ_id)
	if str(building_type) not in allowed_ids:
		print("SimulationManager: building ", building_type, " not available to civ ", civ_id)
		return

	var owner_peer := int(unit.owner_id) if int(unit.owner_id) != 0 else unit.get_multiplayer_authority()
	if not BuildingCatalog.can_player_place(building_type, owner_peer):
		print("SimulationManager: cannot place ", building_type, " for peer ", owner_peer)
		return

	var target: Vector3 = cmd.get("target", Vector3.ZERO)
	var building_name := str(cmd.get("building_id", "b_%d" % current_tick))

	var building = BUILDING_SCENE.instantiate()
	building.name = building_name
	buildings_container.add_child(building)
	building.global_position = Vector3(target.x, 0.5, target.z)
	if building.has_method("setup"):
		building.setup(building_type, owner_peer, true)

	if unit.has_method("assign_build_task"):
		unit.assign_build_task(building)
	else:
		unit.set_movement_target(building.global_position)


func _apply_place_wall(cmd: Dictionary) -> void:
	if buildings_container == null:
		print("SimulationManager: no buildings_container registered!")
		return

	var unit = _find_unit(str(cmd.get("unit_id", "")))
	if unit == null:
		print("SimulationManager: builder unit not found for id ", cmd.get("unit_id", ""))
		return

	if str(unit.unit_type) != CivilizationCatalog.UNIT_VILLAGER:
		return

	var building_type := str(cmd.get("building_type", BuildingCatalog.BUILDING_STONE_WALL))
	if not BuildingCatalog.is_wall(building_type):
		print("SimulationManager: not a wall type ", building_type)
		return
	if BuildingCatalog.get_building(building_type).is_empty():
		print("SimulationManager: unknown building_type ", building_type)
		return

	var civ_id := str(unit.civilization_id) if unit.civilization_id != "" else CivilizationCatalog.DEFAULT_CIV_ID
	var allowed_ids: Array = CivilizationCatalog.get_available_building_ids(civ_id)
	if str(building_type) not in allowed_ids:
		print("SimulationManager: building ", building_type, " not available to civ ", civ_id)
		return

	var owner_peer := int(unit.owner_id) if int(unit.owner_id) != 0 else unit.get_multiplayer_authority()
	if not BuildingCatalog.can_player_place(building_type, owner_peer):
		print("SimulationManager: cannot place ", building_type, " for peer ", owner_peer)
		return

	var points := StoneWallMesher.normalize_points(cmd.get("points", []))
	if points.size() < 2 or StoneWallMesher.path_length(points) < StoneWallMesher.MIN_PATH_LENGTH:
		print("SimulationManager: wall path too short")
		return

	var building_name := str(cmd.get("building_id", "b_%d" % current_tick))
	var wall = WALL_SCENE.instantiate()
	wall.name = building_name
	buildings_container.add_child(wall)
	if wall.has_method("setup_from_points"):
		wall.setup_from_points(points, owner_peer, true, building_type)

	if unit.has_method("assign_build_task"):
		unit.assign_build_task(wall)
	else:
		unit.set_movement_target(wall.get_touch_position() if wall.has_method("get_touch_position") else wall.global_position)


func _find_unit(unit_id: String) -> Node:
	var unit = units_container.get_node_or_null(unit_id)
	if unit:
		return unit
	for child in units_container.get_children():
		if "owner_id" in child and str(child.owner_id) == unit_id:
			return child
		if str(child.get_multiplayer_authority()) == unit_id:
			return child
	return null


@rpc("any_peer", "call_local", "reliable")
func server_receive_command(cmd):
	var offline := not MultiPlayerManager.is_network_active()
	if not offline and not MultiPlayerManager.is_hosting():
		return
	cmd["tick"] = current_tick + 5
	var cmd_type := str(cmd.get("type", ""))
	if not cmd.has("building_id") and cmd_type in ["PLACE_FOUNDATION", "PLACE_WALL"]:
		cmd["building_id"] = "b_%d_%d" % [current_tick, _next_building_serial]
		_next_building_serial += 1
	if offline:
		broadcast_command(cmd)
	else:
		broadcast_command.rpc(cmd)


@rpc("authority", "call_remote", "reliable")
func sync_tick(_peer_id: int, server_tick: int) -> void:
	current_tick = server_tick


@rpc("authority", "call_local", "reliable")
func broadcast_command(cmd):
	var tick = cmd.tick
	if not command_buffer.has(tick):
		command_buffer[tick] = []
	command_buffer[tick].append(cmd)
