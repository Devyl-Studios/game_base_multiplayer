# Global/Singleton: SimulationManager.gd
extends Node

var current_tick: int = 0
var tick_rate: float = 0.005 # 10 ticks per second (100ms per turn)
var command_buffer: Dictionary = {} # tick_id -> Array of commands
var units_container: Node3D = null
var buildings_container: Node3D = null

const BUILDING_SCENE := preload("res://src/Buildings/Building.tscn")
var _next_building_serial: int = 1

func register_units_container(node: Node3D):
	units_container = node
	print("SimulationManager: Units container registered successfully!")


func register_buildings_container(node: Node3D) -> void:
	buildings_container = node
	print("SimulationManager: Buildings container registered successfully!")


# Called by the host when a match starts — aligns ticks and clears stale commands on every peer.
@rpc("authority", "call_local", "reliable")
func reset_match(server_tick: int) -> void:
	current_tick = server_tick
	command_buffer.clear()
	_next_building_serial = 1


func _ready():
	var timer = Timer.new()
	timer.wait_time = tick_rate
	timer.autostart = true
	timer.timeout.connect(_on_tick)
	add_child(timer)

func _on_tick():
	# 1. Check if we have commands for the current tick from ALL players
	# In a real game, if someone is lagging, we WAIT here (The "Lock")
	execute_tick(current_tick)
	current_tick += 1

func execute_tick(tick_id: int):
	# 1. Dispatch commands for this tick
	var commands = command_buffer.get(tick_id, [])
	for cmd in commands:
		apply_command(cmd)

	# 2. Run physics for all units
	# We pass tick_rate as the 'fake' delta to keep movement speed consistent
	get_tree().call_group("units", "deterministic_update", tick_rate)


func apply_command(cmd: Dictionary):
	if units_container == null:
		print("Error: Command received but no units_container registered!")
		return

	var cmd_type := str(cmd.get("type", "MOVE"))
	match cmd_type:
		"PLACE_FOUNDATION":
			_apply_place_foundation(cmd)
		"BUILD":
			_apply_build_command(cmd)
		"MOVE":
			var unit = _find_unit(str(cmd.unit_id))
			if unit:
				unit.set_movement_target(cmd.target)
			else:
				print("SimulationManager: unit not found for id ", cmd.unit_id)
		_:
			print("SimulationManager: unknown command type ", cmd_type)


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

	var target: Vector3 = cmd.get("target", Vector3.ZERO)
	var owner_peer := int(unit.owner_id) if int(unit.owner_id) != 0 else unit.get_multiplayer_authority()
	var building_name := str(cmd.get("building_id", "b_%d" % current_tick))

	var building = BUILDING_SCENE.instantiate()
	building.name = building_name
	buildings_container.add_child(building)
	building.global_position = Vector3(target.x, 0.5, target.z)
	if building.has_method("setup"):
		building.setup(building_type, owner_peer, true)

	# Send the villager to touch the foundation and finish it.
	if unit.has_method("assign_build_task"):
		unit.assign_build_task(building)
	else:
		unit.set_movement_target(building.global_position)


func _find_unit(unit_id: String) -> Node:
	# Prefer exact node name (e.g. "2_infantry") — peers own multiple units.
	var unit = units_container.get_node_or_null(unit_id)
	if unit:
		return unit
	# Legacy fallback: old clients sent peer authority as unit_id.
	for child in units_container.get_children():
		if "owner_id" in child and str(child.owner_id) == unit_id:
			return child
		if str(child.get_multiplayer_authority()) == unit_id:
			return child
	return null


@rpc("any_peer", "call_local", "reliable")
func server_receive_command(cmd):
	# call_local is required so host-issued commands execute on the host too.
	# Offline / no peer: treat the local machine as the authority.
	var offline := multiplayer.multiplayer_peer == null
	if not offline and not MultiPlayerManager.is_hosting():
		return
	cmd["tick"] = current_tick + 5
	if not cmd.has("building_id") and str(cmd.get("type", "")) == "PLACE_FOUNDATION":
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
