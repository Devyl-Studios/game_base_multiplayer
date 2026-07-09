# Global/Singleton: SimulationManager.gd
extends Node

var current_tick: int = 0
var tick_rate: float = 0.005 # 10 ticks per second (100ms per turn)
var command_buffer: Dictionary = {} # tick_id -> Array of commands
var units_container: Node3D = null

func register_units_container(node: Node3D):
	units_container = node
	print("SimulationManager: Units container registered successfully!")


# Called by the host when a match starts — aligns ticks and clears stale commands on every peer.
@rpc("authority", "call_local", "reliable")
func reset_match(server_tick: int) -> void:
	current_tick = server_tick
	command_buffer.clear()
	
	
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
	var unit = _find_unit(str(cmd.unit_id))
	if unit:
		unit.set_movement_target(cmd.target)
	else:
		print("SimulationManager: unit not found for id ", cmd.unit_id)


func _find_unit(unit_id: String) -> Node:
	# Prefer exact node name (e.g. "2_infantry") — peers own multiple units.
	var unit = units_container.get_node_or_null(unit_id)
	if unit:
		return unit
	# Legacy fallback: old clients sent peer authority as unit_id.
	for child in units_container.get_children():
		if str(child.get("owner_id")) == unit_id:
			return child
		if str(child.get_multiplayer_authority()) == unit_id:
			return child
	return null


@rpc("any_peer", "call_local", "reliable")
func server_receive_command(cmd):
	# call_local is required so host-issued commands execute on the host too.
	if not MultiPlayerManager.is_hosting():
		return
	cmd["tick"] = current_tick + 5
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
