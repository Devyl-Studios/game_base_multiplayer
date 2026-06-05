extends Node

const PORT = 9000
const MAX_PLAYERS = 2

# Reference to your spawner (Assumes you use a MultiplayerSpawner node)
#@onready var unit_spawner = get_node("MultiplayerSpawner")
# Using a variable that we will assign later
var unit_spawner: MultiplayerSpawner = null

# TODO: Use Dictionary for faster lookup
#var player_units: Dictionary = {} # {peer_id: unit_node}
#func _on_unit_spawned(unit_node, peer_id):
	#player_units[peer_id] = unit_node

func _ready():
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)

	# Use 'call_deferred' to wait until the current frame is over 
	# and the Main scene is fully loaded into the tree.
	if "--server" in OS.get_cmdline_args():
		call_deferred("host_game")
	elif "--client" in OS.get_cmdline_args():
		call_deferred("join_game", "127.0.0.1")



func _spawn_player_unit(p_id, pos : Vector3 = Vector3.ZERO):
	# Ensure we fetch the spawner if we don't have it yet
	if unit_spawner == null:
		unit_spawner = get_tree().root.find_child("UnitSpawner", true, false)
	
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


func host_game():
	var peer = ENetMultiplayerPeer.new()
	peer.create_server(PORT, MAX_PLAYERS)
	multiplayer.multiplayer_peer = peer
	print("Server Started")
	
	# Even here, give the scene one frame to settle so find_child works
	await get_tree().process_frame 
	# Spawn 5 units at different positions
	_spawn_player_unit(1, Vector3(-4, 2, -4))


func join_game(ip: String):
	var peer = ENetMultiplayerPeer.new()
	peer.create_client(ip, PORT)
	multiplayer.multiplayer_peer = peer

func _on_peer_connected(id):
	if multiplayer.is_server():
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
	# Logic for handling a player leaving (e.g., deleting their units)
	var unit = find_unit_by_owner(id)
	if unit:
		unit.queue_free()
