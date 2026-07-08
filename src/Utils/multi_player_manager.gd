extends Node

const PORT = 9000
const MAX_PLAYERS = 2
const MAIN_SCENE := "res://src/Main.tscn"

signal lobby_players_updated(player_ids: Array)
signal lobby_status_changed(message: String)

# Reference to your spawner (Assumes you use a MultiplayerSpawner node)
#@onready var unit_spawner = get_node("MultiplayerSpawner")
# Using a variable that we will assign later
var unit_spawner: MultiplayerSpawner = null
var connection_ip: String = "127.0.0.1"
var connection_port: int = PORT

# TODO: Use Dictionary for faster lookup
#var player_units: Dictionary = {} # {peer_id: unit_node}
#func _on_unit_spawned(unit_node, peer_id):
	#player_units[peer_id] = unit_node

func _ready():
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)

	# Use 'call_deferred' to wait until the current frame is over 
	# and the Main scene is fully loaded into the tree.
	if "--server" in OS.get_cmdline_args():
		call_deferred("host_game")
	elif "--client" in OS.get_cmdline_args():
		call_deferred("join_game", "127.0.0.1")



func _on_connection_failed() -> void:
	lobby_status_changed.emit("Connection failed")


func _on_connected_to_server() -> void:
	lobby_status_changed.emit("Connected to host")


func set_connection_settings(ip: String, port: int) -> void:
	connection_ip = ip
	connection_port = port


func is_in_lobby() -> bool:
	return multiplayer.multiplayer_peer != null and not _is_in_game()


func get_lobby_player_ids() -> Array:
	if multiplayer.multiplayer_peer == null:
		return []
	var players: Array = [1]
	if multiplayer.is_server():
		for peer_id in multiplayer.get_peers():
			players.append(peer_id)
	else:
		players.append(multiplayer.get_unique_id())
	return players


func leave_lobby() -> void:
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	unit_spawner = null
	lobby_players_updated.emit([])
	lobby_status_changed.emit("Disconnected")


func start_multiplayer_game() -> void:
	if not multiplayer.is_server():
		return
	_load_game_scene.rpc()


@rpc("authority", "call_local", "reliable")
func _load_game_scene() -> void:
	get_tree().change_scene_to_file(MAIN_SCENE)


func on_main_scene_ready() -> void:
	if not multiplayer.is_server():
		return
	await get_tree().process_frame
	for peer_id in multiplayer.get_peers():
		_spawn_player_unit(peer_id, Vector3(randf_range(-2, 2), 2.0, randf_range(-2, 2)))


func _is_in_game() -> bool:
	var scene := get_tree().current_scene
	return scene != null and scene.scene_file_path == MAIN_SCENE


func _refresh_lobby_players() -> void:
	if not multiplayer.is_server():
		return
	var players: Array = [1]
	for peer_id in multiplayer.get_peers():
		players.append(peer_id)
	update_lobby_players.rpc(players)


@rpc("authority", "call_local", "reliable")
func update_lobby_players(player_ids: Array) -> void:
	lobby_players_updated.emit(player_ids)


func _spawn_player_unit(p_id, pos : Vector3 = Vector3.ZERO):
	# Ensure we fetch the spawner if we don't have it yet
	if unit_spawner == null:
		unit_spawner = get_tree().root.find_child("MultiplayerSpawner", true, false)
	
	if unit_spawner:
		var spawn_data = {"peer_id": p_id, "position": pos}
		unit_spawner.spawn(spawn_data)
	else:
		printerr("CRITICAL: UnitSpawner not found in scene tree!")

func _unhandled_input(_event) -> void:
	if Input.is_key_pressed(KEY_F1):
		host_game()
	if Input.is_key_pressed(KEY_F2):
		join_game("127.0.0.1") # Connect to yourself


func host_game(port: int = PORT):
	if multiplayer.multiplayer_peer != null:
		return
	var peer = ENetMultiplayerPeer.new()
	peer.create_server(port, MAX_PLAYERS)
	multiplayer.multiplayer_peer = peer
	print("Server Started")
	_refresh_lobby_players()
	lobby_status_changed.emit("Hosting on port %d" % port)


func join_game(ip: String, port: int = PORT):
	if multiplayer.multiplayer_peer != null:
		return
	var peer = ENetMultiplayerPeer.new()
	peer.create_client(ip, port)
	multiplayer.multiplayer_peer = peer
	lobby_status_changed.emit("Connecting to %s:%d..." % [ip, port])

func _on_peer_connected(id):
	_refresh_lobby_players()
	lobby_status_changed.emit("Player %d joined" % id)

	if not _is_in_game():
		return

	if multiplayer.is_server():
		SimulationManager.sync_tick.rpc_id(id, id, SimulationManager.current_tick)
		# Safety check: make sure the world is loaded and spawner is found
		if unit_spawner == null:
			# Find it in the current scene tree
			unit_spawner = get_tree().root.find_child("MultiplayerSpawner", true, false)
		
		if unit_spawner:
			var spawn_data = {
				"peer_id": id,
				"position": Vector3(randf_range(-2, 2), 2.0, randf_range(-2, 2))
			}
			#
			#var spawn_data1 = {
				#"peer_id": id,
				#"position": Vector3(randf_range(-2, 2), 3.0, randf_range(-2, 2))
			#}
			#var spawn_data2 = {
				#"peer_id": id,
				#"position": Vector3(randf_range(-2, 2), 4.0, randf_range(-2, 2))
			#}
			#var spawn_data3 = {
				#"peer_id": id,
				#"position": Vector3(randf_range(-2, 2), 2.0, randf_range(-2, 2))
			#}
			#
			#var spawn_data4 = {
				#"peer_id": id,
				#"position": Vector3(randf_range(-2, 2), 3.0, randf_range(-2, 2))
			#}
			#
			#var spawn_data5 = {
				#"peer_id": id,
				#"position": Vector3(randf_range(-2, 2), 4.0, randf_range(-2, 2))
			#}
			#var spawn_data6 = {
				#"peer_id": id,
				#"position": Vector3(randf_range(-2, 2), 5.0, randf_range(-2, 2))
			#}
			#var spawn_data7 = {
				#"peer_id": id,
				#"position": Vector3(randf_range(-2, 2), 6.0, randf_range(-2, 2))
			#}
			#var spawn_data8 = {
				#"peer_id": id,
				#"position": Vector3(randf_range(-2, 2), 7.0, randf_range(-2, 2))
			#}
			#var spawn_data9 = {
				#"peer_id": id,
				#"position": Vector3(randf_range(-2, 2), 8.0, randf_range(-2, 2))
			#}
			#var spawn_data10 = {
				#"peer_id": id,
				#"position": Vector3(randf_range(-2, 2), 9.0, randf_range(-2, 2))
			#}
			#var spawn_data11 = {
				#"peer_id": id,
				#"position": Vector3(randf_range(-2, 2), 10.0, randf_range(-2, 2))
			#}
			#var spawn_data12 = {
				#"peer_id": id,
				#"position": Vector3(randf_range(-2, 2), 12.0, randf_range(-2, 2))
			#}
			#var spawn_data13 = {
				#"peer_id": id,
				#"position": Vector3(randf_range(-2, 2), 13.0, randf_range(-2, 2))
			#}
			#var spawn_data14 = {
				#"peer_id": id,
				#"position": Vector3(randf_range(-2, 2), 14.0, randf_range(-2, 2))
			#}
			#var spawn_data15 = {
				#"peer_id": id,
				#"position": Vector3(randf_range(-2, 2), 15.0, randf_range(-2, 2))
			#}
			#var spawn_data16 = {
				#"peer_id": id,
				#"position": Vector3(randf_range(-2, 2), 16.0, randf_range(-2, 2))
			#}
			
			print(spawn_data)
			unit_spawner.spawn(spawn_data)
			#unit_spawner.spawn(spawn_data1)
			#unit_spawner.spawn(spawn_data2)
			#unit_spawner.spawn(spawn_data3)
			#unit_spawner.spawn(spawn_data4)
			#unit_spawner.spawn(spawn_data5)
			#unit_spawner.spawn(spawn_data6)
			#unit_spawner.spawn(spawn_data7)
			#unit_spawner.spawn(spawn_data8)
			#unit_spawner.spawn(spawn_data9)
			#unit_spawner.spawn(spawn_data10)
			#unit_spawner.spawn(spawn_data11)
			#unit_spawner.spawn(spawn_data12)
			#unit_spawner.spawn(spawn_data13)
			#unit_spawner.spawn(spawn_data14)
			#unit_spawner.spawn(spawn_data15)
			#unit_spawner.spawn(spawn_data16)




func find_unit_by_owner(owner_id: int) -> Node:
	# Optimization: Consider using a Dictionary {owner_id: node_path} 
	# instead of looping every time (O(1) vs O(N))
	for unit in get_node("/root/MultiPlayerManager").get_children():
		if unit.get_multiplayer_authority() == owner_id:
			return unit
	return null

func _on_peer_disconnected(id: int):
	print("Player disconnected: ", id)
	_refresh_lobby_players()
	lobby_status_changed.emit("Player %d left" % id)

	if not _is_in_game():
		return

	# Logic for handling a player leaving (e.g., deleting their units)
	var unit = find_unit_by_owner(id)
	if unit:
		unit.queue_free()
