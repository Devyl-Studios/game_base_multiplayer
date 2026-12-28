extends Node

const PORT = 9000
const DISCOVERY_PORT = 9001
const MAX_PLAYERS = 2
const START_UNIT_SPACING := 1.8
const MAIN_SCENE := "res://src/Main.tscn"
const DISCOVERY_KEY := "DS_STRAT"
const DISCOVERY_INTERVAL := 1.0
const DISCOVERY_STALE_MS := 5000

signal lobby_roster_updated(roster: Array)
signal lobby_status_changed(message: String)
signal discovered_games_updated(games: Array)

var connection_ip: String = "127.0.0.1"
var connection_port: int = PORT
var local_username: String = "Player"
# Plain default — do not call CivilizationCatalog here (member init can run before autoload is ready).
var local_civilization_id: String = "iron_kingdom"

# Our id in the current match. Kept after the connection drops, so our units stay ours.
var _match_peer_id := 1

var player_usernames: Dictionary = {} # peer_id -> display name (cosmetic only)
var player_civilizations: Dictionary = {} # peer_id -> civ id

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
	local_civilization_id = CivilizationCatalog.DEFAULT_CIV_ID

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


# Lobby civilization pick — cosmetic/gameplay flavor stored per peer.
func set_local_civilization(civ_id: String) -> void:
	if not CivilizationCatalog.is_valid(civ_id):
		civ_id = CivilizationCatalog.DEFAULT_CIV_ID
	local_civilization_id = civ_id
	_sync_local_civilization_to_lobby()


func get_civilization_for_peer(peer_id: int) -> String:
	if player_civilizations.has(peer_id):
		return str(player_civilizations[peer_id])
	if peer_id == get_local_peer_id():
		return local_civilization_id
	return CivilizationCatalog.DEFAULT_CIV_ID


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


# True when a live multiplayer session is connected (not offline / not a dead peer).
func is_network_active() -> bool:
	return _is_peer_connected()


# Offline / single-player, or connected host — this machine may apply sim / navigation.
# Avoid raw multiplayer.is_server(): inactive ENet peers make get_unique_id() return 0.
func is_offline_or_server() -> bool:
	if not _is_peer_connected():
		return true
	return multiplayer.is_server()


# Local peer id. Offline and broken/inactive peers fall back to host id 1.
func get_local_peer_id() -> int:
	if not _is_peer_connected():
		return _match_peer_id
	var id := multiplayer.get_unique_id()
	return id if id != 0 else 1


func remember_local_peer() -> void:
	_match_peer_id = get_local_peer_id()


# Safe replacement for Node.is_multiplayer_authority() (which errors when no peer is active).
func is_local_owner(node: Node) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	var owner_peer := 0
	if "owner_id" in node and int(node.owner_id) != 0:
		owner_peer = int(node.owner_id)
	else:
		owner_peer = node.get_multiplayer_authority()
	return owner_peer == get_local_peer_id()


# Tear down leftover network state before loading the single-player scene.
func prepare_single_player() -> void:
	stop_lobby_discovery()
	disconnect_session()
	SimulationManager.reset_match(0) # nothing carries over from the last match
	player_usernames[1] = local_username
	player_civilizations[1] = local_civilization_id


# Cosmetic display name for a peer. Falls back to "Player N" when unknown.
func get_username_for_peer(peer_id: int) -> String:
	if player_usernames.has(peer_id):
		return str(player_usernames[peer_id])
	if peer_id == get_local_peer_id():
		return local_username
	if peer_id == SimulationManager.HOSTILE_OWNER_ID:
		return "Raiders"
	return "Player %d" % peer_id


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
	SaveGames.clear_pending()
	_stop_discovery_broadcast()
	_match_peer_id = 1
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	player_usernames.clear()
	player_civilizations.clear()
	lobby_roster_updated.emit([])
	lobby_status_changed.emit("Disconnected")
	# Keep listening for LAN games if discovery is still active.
	_ensure_discovery_socket()
	if _lobby_discovery_active:
		_discovery_timer.start()


func start_multiplayer_game() -> void:
	if not _is_hosting():
		return
	if not SaveGames.pending.is_empty() and multiplayer.get_peers().size() != 1:
		lobby_status_changed.emit("A saved match needs both players")
		return
	stop_lobby_discovery()
	# Push latest cosmetic names again so mid-game HUD look-ups work on all peers.
	_refresh_lobby_roster()
	# All peers load the same map the host selected.
	sync_selected_map.rpc(MapCatalog.selected_map_id)
	# Clean slate at tick 0; the match starts once every peer reports its scene loaded.
	SimulationManager.reset_match.rpc(0)
	_load_game_scene.rpc()


# Host: tells the other player that the match continues a saved one.
func announce(message: String) -> void:
	lobby_status_changed.emit(message)
	if _is_hosting() and not multiplayer.get_peers().is_empty():
		_show_announcement.rpc(message)


@rpc("authority", "call_remote", "reliable")
func _show_announcement(message: String) -> void:
	lobby_status_changed.emit(message)


@rpc("authority", "call_local", "reliable")
func sync_selected_map(map_id: String) -> void:
	MapCatalog.set_selected_map(map_id)


@rpc("authority", "call_local", "reliable")
func _load_game_scene() -> void:
	get_tree().change_scene_to_file(MAIN_SCENE)


func on_main_scene_ready() -> void:
	if not _is_peer_connected():
		return
	# The map finishes loading after the units container; give physics a step with it too.
	await get_tree().physics_frame
	await get_tree().physics_frame
	if _is_peer_connected():
		SimulationManager.report_loaded.rpc_id(1)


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
	player_civilizations[1] = local_civilization_id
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


@rpc("any_peer", "call_remote", "reliable")
func register_civilization(peer_id: int, civ_id: String) -> void:
	if not _is_hosting():
		return
	if not CivilizationCatalog.is_valid(civ_id):
		civ_id = CivilizationCatalog.DEFAULT_CIV_ID
	player_civilizations[peer_id] = civ_id
	_refresh_lobby_roster()


@rpc("authority", "call_local", "reliable")
func sync_lobby_roster(roster: Array) -> void:
	# Keep local copies of names + civs so HUDs / spawn work on clients too.
	for entry in roster:
		var peer_id: int = int(entry.get("peer_id", 0))
		if peer_id == 0:
			continue
		player_usernames[peer_id] = str(entry.get("username", "Player"))
		var civ_id := str(entry.get("civilization_id", CivilizationCatalog.DEFAULT_CIV_ID))
		if not CivilizationCatalog.is_valid(civ_id):
			civ_id = CivilizationCatalog.DEFAULT_CIV_ID
		player_civilizations[peer_id] = civ_id
	lobby_roster_updated.emit(roster)


func _on_connection_failed() -> void:
	lobby_status_changed.emit("Connection failed")
	if _has_peer():
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	# Rebind discovery socket back to querier mode (no peer, so never responder).
	_ensure_discovery_socket()


func _on_connected_to_server() -> void:
	# Register both cosmetic name and civilization with the host.
	register_username.rpc_id(1, multiplayer.get_unique_id(), local_username)
	register_civilization.rpc_id(1, multiplayer.get_unique_id(), local_civilization_id)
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
		"civilization_id": player_civilizations.get(1, local_civilization_id),
		"is_host": true,
	})
	for peer_id in multiplayer.get_peers():
		roster.append({
			"peer_id": peer_id,
			"username": player_usernames.get(peer_id, "Player %d" % peer_id),
			"civilization_id": player_civilizations.get(peer_id, CivilizationCatalog.DEFAULT_CIV_ID),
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


func _sync_local_civilization_to_lobby() -> void:
	if not _is_peer_connected():
		return
	if _is_hosting():
		player_civilizations[1] = local_civilization_id
		_refresh_lobby_roster()
	else:
		register_civilization.rpc_id(1, multiplayer.get_unique_id(), local_civilization_id)


func _is_in_game() -> bool:
	var scene := get_tree().current_scene
	return scene != null and scene.scene_file_path == MAIN_SCENE


# Host only: every player's starting army, each on their own side of the map.
func build_starting_units() -> Array:
	var spawns: Array = []
	var peers := [1]
	peers.append_array(multiplayer.get_peers())
	for slot in peers.size():
		var peer_id: int = peers[slot]
		var origin: Vector3 = SimulationManager.match_map.get_start_position(slot)
		var civ_id := get_civilization_for_peer(peer_id)
		var starting: Array = CivilizationCatalog.get_starting_units(civ_id)
		for i in starting.size():
			var unit_type := str(starting[i])
			var x := origin.x + (i - (starting.size() - 1) * 0.5) * START_UNIT_SPACING
			spawns.append({
				"peer_id": peer_id,
				"unit_type": unit_type,
				"unit_id": "%d_%s" % [peer_id, unit_type],
				"position": Vector3(x, SimulationManager.get_ground_height(x, origin.z) + 0.5, origin.z),
				"civ_id": civ_id,
			})
	return spawns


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
	# A running match cannot be joined: the newcomer would miss everything that has happened.
	# Dropped through the multiplayer API, so the host also stops sending to them at once.
	if _is_hosting() and _is_in_game():
		(multiplayer as SceneMultiplayer).disconnect_peer.call_deferred(id)
		return
	_refresh_lobby_roster()
	lobby_status_changed.emit("Player %d joined" % id)


func _on_peer_disconnected(id: int) -> void:
	print("Player disconnected: ", id)
	player_usernames.erase(id)
	player_civilizations.erase(id)
	_refresh_lobby_roster()
	lobby_status_changed.emit("Player %d left" % id)
	if not _is_in_game():
		return
	# Free every unit owned by the disconnected peer (villager + infantry, …).
	for unit in find_units_by_owner(id):
		unit.queue_free()
	SimulationManager.forfeit(id)


func find_unit_by_owner(owner_id: int) -> Node:
	var units := find_units_by_owner(owner_id)
	return units[0] if units.size() > 0 else null


func find_units_by_owner(owner_id: int) -> Array:
	var found: Array = []
	if SimulationManager.units_container == null:
		return found
	for unit in SimulationManager.units_container.get_children():
		if unit.get_multiplayer_authority() == owner_id:
			found.append(unit)
	return found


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
