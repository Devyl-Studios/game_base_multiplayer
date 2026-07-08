extends Node

const PORT = 9000
const DISCOVERY_PORT = 9001
const MAX_PLAYERS = 2
const MAIN_SCENE := "res://src/Main.tscn"
const DISCOVERY_KEY := "DS_STRAT"
const DISCOVERY_INTERVAL := 1.0
const DISCOVERY_STALE_MS := 5000

signal lobby_roster_updated(roster: Array)
signal lobby_status_changed(message: String)
signal discovered_games_updated(games: Array)

var unit_spawner: MultiplayerSpawner = null
var connection_ip: String = "127.0.0.1"
var connection_port: int = PORT
var local_username: String = "Player"

var player_usernames: Dictionary = {} # peer_id -> display name (cosmetic only)

# LAN discovery uses a single UDP socket that switches roles:
#  - Responder (host): bound to DISCOVERY_PORT, answers queries with its game info.
#  - Querier (browser): bound to an ephemeral port, broadcasts queries and reads replies.
# This split lets two instances run on the SAME machine (only the host binds the fixed port).
var _discovery_socket: PacketPeerUDP = null
var _discovery_is_responder: bool = false
var _discovered_games: Dictionary = {} # "ip:port" -> game info
var _discovery_timestamps: Dictionary = {}
var _broadcast_port: int = PORT
var _discovery_timer: Timer
var _lobby_discovery_active: bool = false
var _last_emitted_games_json: String = ""


func _ready():
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)

	_discovery_timer = Timer.new()
	_discovery_timer.wait_time = 0.5
	_discovery_timer.timeout.connect(_poll_discovery)
	add_child(_discovery_timer)

	local_username = _load_saved_username()

	if "--server" in OS.get_cmdline_args():
		call_deferred("host_game")
	elif "--client" in OS.get_cmdline_args():
		call_deferred("join_game", "127.0.0.1")


func start_lobby_discovery() -> void:
	if _lobby_discovery_active:
		return
	_lobby_discovery_active = true
	# Drop stale entries from a previous session before browsing again.
	_discovered_games.clear()
	_discovery_timestamps.clear()
	_last_emitted_games_json = ""
	_start_discovery_listener()
	_discovery_timer.start()


func stop_lobby_discovery() -> void:
	_lobby_discovery_active = false
	_stop_discovery_broadcast()
	_close_discovery_socket()
	_discovered_games.clear()
	_discovery_timestamps.clear()
	_last_emitted_games_json = ""
	_discovery_timer.stop()
	discovered_games_updated.emit([])


func set_local_username(username: String) -> void:
	local_username = _sanitize_username(username)
	_save_username(local_username)
	_sync_local_username_to_lobby()


func set_connection_settings(ip: String, port: int) -> void:
	connection_ip = ip
	connection_port = port


func is_in_lobby() -> bool:
	# True only when fully connected in the lobby (not mid-connect, not in-match).
	return _is_peer_connected() and not _is_in_game()


# Peer object exists (may still be connecting).
func _has_peer() -> bool:
	return multiplayer.multiplayer_peer != null


# Peer exists AND the connection handshake is complete.
func _is_peer_connected() -> bool:
	if not _has_peer():
		return false
	return multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


# True when we are the connected host (peer 1). Never call is_server() without _is_peer_connected().
func _is_hosting() -> bool:
	if not _is_peer_connected():
		return false
	return multiplayer.is_server()


# Public helper for UI scripts.
func is_hosting() -> bool:
	return _is_hosting()


func get_discovered_games() -> Array:
	_prune_stale_games()
	var games: Array = []
	for key in _discovered_games.keys():
		var game: Dictionary = _discovered_games[key]
		# Don't show our own hosted session from the browse list.
		if is_in_lobby() and _is_hosting():
			if str(game.get("ip", "")) == _get_lan_ipv4() and int(game.get("port", 0)) == _broadcast_port:
				continue
		# Don't show full games or games we are already connected to.
		if int(game.get("players", 1)) >= int(game.get("max_players", MAX_PLAYERS)):
			continue
		if is_in_lobby() and not _is_hosting():
			if str(game.get("ip", "")) == connection_ip and int(game.get("port", 0)) == connection_port:
				continue
		games.append(game)
	games.sort_custom(func(a, b): return a.get("host_username", "") < b.get("host_username", ""))
	return games


func leave_lobby() -> void:
	# Full teardown when leaving the lobby scene (back to main menu).
	stop_lobby_discovery()
	disconnect_session()


# Close the network session only — used when re-hosting/re-joining from the same lobby screen.
func disconnect_session() -> void:
	_stop_discovery_broadcast()
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	unit_spawner = null
	player_usernames.clear()
	lobby_roster_updated.emit([])
	lobby_status_changed.emit("Disconnected")
	# Keep listening for LAN games if discovery is still active.
	_ensure_discovery_socket()
	if _lobby_discovery_active:
		_discovery_timer.start()


func start_multiplayer_game() -> void:
	if not _is_hosting():
		return
	stop_lobby_discovery()
	# Start every peer at tick 0 with a clean command buffer.
	SimulationManager.reset_match.rpc(0)
	_load_game_scene.rpc()


@rpc("authority", "call_local", "reliable")
func _load_game_scene() -> void:
	get_tree().change_scene_to_file(MAIN_SCENE)


func on_main_scene_ready() -> void:
	if not _is_hosting():
		return
	await get_tree().process_frame
	for peer_id in multiplayer.get_peers():
		_spawn_player_unit(peer_id, Vector3(randf_range(-2, 2), 2.0, randf_range(-2, 2)))


func host_game(port: int = PORT) -> void:
	# Allow re-hosting: disconnect first, then bind the port on the next frame.
	if multiplayer.multiplayer_peer != null:
		disconnect_session()
		call_deferred("_finish_host_game", port, 0)
		return
	_finish_host_game(port, 0)


func _finish_host_game(port: int, attempt: int) -> void:
	_broadcast_port = port
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PLAYERS)
	if err != OK:
		# The socket can linger right after disconnect; retry a few frames before giving up.
		if attempt < 3:
			call_deferred("_finish_host_game", port, attempt + 1)
			return
		lobby_status_changed.emit("Failed to host on port %d — port may already be in use" % port)
		printerr("host_game failed: ", error_string(err))
		return
	multiplayer.multiplayer_peer = peer
	player_usernames[1] = local_username
	print("Server Started")
	_start_discovery_broadcast(port)
	_refresh_lobby_roster()
	lobby_status_changed.emit("Hosting on port %d" % port)


func join_game(ip: String, port: int = PORT) -> void:
	if multiplayer.multiplayer_peer != null:
		disconnect_session()
		call_deferred("_finish_join_game", ip, port, 0)
		return
	_finish_join_game(ip, port, 0)


func _finish_join_game(ip: String, port: int, attempt: int) -> void:
	_stop_discovery_broadcast()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, port)
	if err != OK:
		# Retry briefly in case we just tore down a previous peer.
		if attempt < 3:
			call_deferred("_finish_join_game", ip, port, attempt + 1)
			return
		lobby_status_changed.emit("Failed to connect to %s:%d" % [ip, port])
		printerr("join_game failed: ", error_string(err))
		return
	multiplayer.multiplayer_peer = peer
	connection_ip = ip
	connection_port = port
	lobby_status_changed.emit("Connecting to %s:%d..." % [ip, port])


@rpc("any_peer", "call_remote", "reliable")
func register_username(peer_id: int, username: String) -> void:
	if not _is_hosting():
		return
	player_usernames[peer_id] = _sanitize_username(username)
	_refresh_lobby_roster()


@rpc("authority", "call_local", "reliable")
func sync_lobby_roster(roster: Array) -> void:
	lobby_roster_updated.emit(roster)


func _on_connection_failed() -> void:
	lobby_status_changed.emit("Connection failed")
	if _has_peer():
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	# Rebind discovery socket back to querier mode (no peer, so never responder).
	_ensure_discovery_socket()


func _on_connected_to_server() -> void:
	register_username.rpc_id(1, multiplayer.get_unique_id(), local_username)
	lobby_status_changed.emit("Connected to host")


func _refresh_lobby_roster() -> void:
	if not _is_hosting():
		return
	sync_lobby_roster.rpc(_build_roster())


func _build_roster() -> Array:
	var roster: Array = []
	roster.append({
		"peer_id": 1,
		"username": player_usernames.get(1, local_username),
		"is_host": true,
	})
	for peer_id in multiplayer.get_peers():
		roster.append({
			"peer_id": peer_id,
			"username": player_usernames.get(peer_id, "Player %d" % peer_id),
			"is_host": false,
		})
	return roster


func _sync_local_username_to_lobby() -> void:
	# Don't RPC while the client is still connecting — _on_connected_to_server handles that.
	if not _is_peer_connected():
		return
	if _is_hosting():
		player_usernames[1] = local_username
		_refresh_lobby_roster()
	else:
		register_username.rpc_id(1, multiplayer.get_unique_id(), local_username)


func _is_in_game() -> bool:
	var scene := get_tree().current_scene
	return scene != null and scene.scene_file_path == MAIN_SCENE


func _spawn_player_unit(p_id, pos: Vector3 = Vector3.ZERO) -> void:
	if unit_spawner == null:
		unit_spawner = get_tree().root.find_child("MultiplayerSpawner", true, false) as MultiplayerSpawner
	if unit_spawner:
		var spawn_data = {"peer_id": p_id, "position": pos}
		unit_spawner.spawn(spawn_data)
	else:
		printerr("CRITICAL: UnitSpawner not found in scene tree!")


func _unhandled_input(event: InputEvent) -> void:
	# Debug shortcuts only when no UI text field is focused (prevents accidents while typing).
	if event is InputEventKey and event.pressed and not _is_text_field_focused():
		if event.keycode == KEY_F1:
			host_game()
		elif event.keycode == KEY_F2:
			join_game("127.0.0.1")


func _is_text_field_focused() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	return focus is LineEdit


func _on_peer_connected(id: int) -> void:
	_refresh_lobby_roster()
	lobby_status_changed.emit("Player %d joined" % id)

	# Keep client ticks aligned with the host (lobby AND in-match).
	if _is_hosting():
		SimulationManager.sync_tick.rpc_id(id, id, SimulationManager.current_tick)

	if not _is_in_game():
		return

	if _is_hosting():
		if unit_spawner == null:
			unit_spawner = get_tree().root.find_child("MultiplayerSpawner", true, false) as MultiplayerSpawner
		if unit_spawner:
			var spawn_data = {
				"peer_id": id,
				"position": Vector3(randf_range(-2, 2), 2.0, randf_range(-2, 2))
			}
			unit_spawner.spawn(spawn_data)


func _on_peer_disconnected(id: int) -> void:
	print("Player disconnected: ", id)
	player_usernames.erase(id)
	_refresh_lobby_roster()
	lobby_status_changed.emit("Player %d left" % id)
	if not _is_in_game():
		return
	var unit = find_unit_by_owner(id)
	if unit:
		unit.queue_free()


func find_unit_by_owner(owner_id: int) -> Node:
	if SimulationManager.units_container == null:
		return null
	for unit in SimulationManager.units_container.get_children():
		if unit.get_multiplayer_authority() == owner_id:
			return unit
	return null


# --- LAN discovery (query / response) ---
# Host = responder bound to DISCOVERY_PORT; browsers = queriers on an ephemeral port.
# Because only the host binds the fixed port, two instances can run on one machine.

func _start_discovery_listener() -> void:
	_ensure_discovery_socket()


# (Re)bind the socket whenever the desired role changes (browser <-> host).
func _ensure_discovery_socket() -> void:
	if not _lobby_discovery_active:
		return

	# Peer must exist before is_server() — is_in_lobby() checks that first.
	var want_responder := is_in_lobby() and _is_hosting()
	# Socket already exists with the correct role — nothing to do.
	if _discovery_socket != null and want_responder == _discovery_is_responder:
		return

	if _discovery_socket:
		_discovery_socket.close()
		_discovery_socket = null

	var sock := PacketPeerUDP.new()
	# Broadcast must be enabled for querier packets (required on Windows).
	sock.set_broadcast_enabled(true)
	# Responder listens on the well-known port; querier uses any free port (0).
	var bind_port := DISCOVERY_PORT if want_responder else 0
	var err := sock.bind(bind_port, "0.0.0.0")
	if err != OK:
		push_warning("LAN discovery bind failed on port %d: %s" % [bind_port, error_string(err)])
		return

	_discovery_socket = sock
	_discovery_is_responder = want_responder


# Called when hosting starts; forces a rebind into responder mode.
func _start_discovery_broadcast(game_port: int) -> void:
	_broadcast_port = game_port
	_ensure_discovery_socket()


# Called when hosting stops; rebinds back into querier (browser) mode if needed.
func _stop_discovery_broadcast() -> void:
	_ensure_discovery_socket()


func _close_discovery_socket() -> void:
	if _discovery_socket:
		_discovery_socket.close()
		_discovery_socket = null
	_discovery_is_responder = false


func _get_lan_ipv4() -> String:
	# Pick the first non-loopback IPv4 address for other machines to connect to.
	for addr in IP.get_local_addresses():
		if "." in addr and not addr.begins_with("127."):
			return addr
	return "127.0.0.1"


func _get_broadcast_addresses() -> Array[String]:
	# Query every likely target: global, loopback (same PC), and each subnet's .255.
	var targets: Array[String] = ["255.255.255.255", "127.0.0.1"]
	for addr in IP.get_local_addresses():
		if "." in addr and not addr.begins_with("127."):
			var parts := addr.split(".")
			if parts.size() == 4:
				var subnet := "%s.%s.%s.255" % [parts[0], parts[1], parts[2]]
				if subnet not in targets:
					targets.append(subnet)
	return targets


func _poll_discovery() -> void:
	if not _lobby_discovery_active:
		return

	_ensure_discovery_socket()
	if _discovery_socket == null:
		return

	var list_changed := false
	if _discovery_is_responder:
		# Host: reply to any incoming discovery queries.
		_answer_incoming_queries()
	else:
		# Browser: send out a query, then read any host replies.
		_send_query_broadcast()
		list_changed = _read_query_responses()

	if _prune_stale_games():
		list_changed = true
	if list_changed:
		_emit_discovered_games()


# Host side: read query packets and reply directly to each sender.
func _answer_incoming_queries() -> void:
	# Only answer when we are a real, connected host — never when just browsing.
	if not _is_hosting():
		return
	while _discovery_socket.get_available_packet_count() > 0:
		var raw := _discovery_socket.get_packet()
		var from_ip := _discovery_socket.get_packet_ip()
		var from_port := _discovery_socket.get_packet_port()
		var parsed = JSON.parse_string(raw.get_string_from_utf8())
		if typeof(parsed) != TYPE_DICTIONARY:
			continue
		if parsed.get("q", "") != DISCOVERY_KEY:
			continue

		var reply := {
			"game": DISCOVERY_KEY,
			"port": _broadcast_port,
			"host_ip": _get_lan_ipv4(),
			"host_username": player_usernames.get(1, local_username),
			"players": multiplayer.get_peers().size() + 1,
			"max_players": MAX_PLAYERS,
		}
		# Reply straight back to the querier's address/port.
		_discovery_socket.set_dest_address(from_ip, from_port)
		_discovery_socket.put_packet(JSON.stringify(reply).to_utf8_buffer())


# Browser side: broadcast a "who is hosting?" query to all targets.
func _send_query_broadcast() -> void:
	var query := JSON.stringify({"q": DISCOVERY_KEY}).to_utf8_buffer()
	for target in _get_broadcast_addresses():
		_discovery_socket.set_dest_address(target, DISCOVERY_PORT)
		_discovery_socket.put_packet(query)


# Browser side: read host replies and update the discovered-games list.
func _read_query_responses() -> bool:
	var changed := false
	while _discovery_socket.get_available_packet_count() > 0:
		var raw := _discovery_socket.get_packet()
		var sender_ip := _discovery_socket.get_packet_ip()
		var parsed = JSON.parse_string(raw.get_string_from_utf8())
		if typeof(parsed) != TYPE_DICTIONARY:
			continue
		if parsed.get("game", "") != DISCOVERY_KEY:
			continue

		var game_port: int = int(parsed.get("port", PORT))
		# Prefer the IP the host advertises; fall back to the UDP sender address.
		var host_ip := str(parsed.get("host_ip", sender_ip))
		if host_ip == "127.0.0.1" and sender_ip != "127.0.0.1":
			host_ip = sender_ip

		var key := "%s:%d" % [host_ip, game_port]
		_discovered_games[key] = {
			"ip": host_ip,
			"port": game_port,
			"host_username": str(parsed.get("host_username", "Unknown")),
			"players": int(parsed.get("players", 1)),
			"max_players": int(parsed.get("max_players", MAX_PLAYERS)),
		}
		_discovery_timestamps[key] = Time.get_ticks_msec()
		changed = true
	return changed


func _emit_discovered_games() -> void:
	var games := get_discovered_games()
	var snapshot := JSON.stringify(games)
	# Avoid spamming the UI if nothing changed.
	if snapshot == _last_emitted_games_json:
		return
	_last_emitted_games_json = snapshot
	discovered_games_updated.emit(games)


func _prune_stale_games() -> bool:
	var now := Time.get_ticks_msec()
	var removed := false
	for key in _discovery_timestamps.keys():
		if now - int(_discovery_timestamps[key]) > DISCOVERY_STALE_MS:
			_discovered_games.erase(key)
			_discovery_timestamps.erase(key)
			removed = true
	return removed


func _sanitize_username(username: String) -> String:
	var trimmed := username.strip_edges()
	if trimmed.is_empty():
		return "Player"
	return trimmed.substr(0, 24)


func _load_saved_username() -> String:
	# Per-process file so two editor instances on one PC don't fight over the same name.
	var path := "user://username_%d.txt" % OS.get_process_id()
	if not FileAccess.file_exists(path):
		return "Player"
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return "Player"
	return _sanitize_username(file.get_as_text())


func _save_username(username: String) -> void:
	var path := "user://username_%d.txt" % OS.get_process_id()
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file:
		file.store_string(username)
