extends Control

# Lobby UI: username, manual IP/port, LAN browser, host/join, and host-only start.

@onready var username_input: LineEdit = $VBoxContainer/UsernameRow/UsernameInput
@onready var ip_input: LineEdit = $VBoxContainer/ConnectionRow/IpInput
@onready var port_input: LineEdit = $VBoxContainer/ConnectionRow/PortInput
@onready var host_button: Button = $VBoxContainer/ButtonsRow/HostButton
@onready var join_button: Button = $VBoxContainer/ButtonsRow/JoinButton
@onready var games_list: ItemList = $VBoxContainer/GamesList
@onready var join_selected_button: Button = $VBoxContainer/JoinSelectedButton
@onready var player_list: VBoxContainer = $VBoxContainer/PlayerList
@onready var start_button: Button = $VBoxContainer/StartButton
@onready var status_label: Label = $VBoxContainer/StatusLabel
@onready var back_button: Button = $VBoxContainer/BackButton

const MENU_SCENE := "res://src/Menu1_Main.tscn"

# Cached copy of the last LAN browse results (index matches GamesList rows).
var _discovered_games: Array = []
# Prevents text_changed handlers from firing during programmatic field updates.
var _suppress_field_signals: bool = false


func _ready() -> void:
	# Buttons must not steal Enter from the username field (prevents accidental host/join).
	host_button.focus_mode = Control.FOCUS_NONE
	join_button.focus_mode = Control.FOCUS_NONE
	join_selected_button.focus_mode = Control.FOCUS_NONE
	start_button.focus_mode = Control.FOCUS_NONE
	back_button.focus_mode = Control.FOCUS_NONE

	_set_fields_silently({
		"username": MultiPlayerManager.local_username,
		"ip": MultiPlayerManager.connection_ip,
		"port": str(MultiPlayerManager.connection_port),
	})

	username_input.focus_exited.connect(_on_username_focus_exited)
	username_input.text_submitted.connect(_on_username_submitted)
	ip_input.text_changed.connect(_on_connection_fields_changed)
	port_input.text_changed.connect(_on_connection_fields_changed)
	host_button.pressed.connect(_on_host_pressed)
	join_button.pressed.connect(_on_join_pressed)
	join_selected_button.pressed.connect(_on_join_selected_pressed)
	games_list.item_activated.connect(_on_game_activated)
	start_button.pressed.connect(_on_start_pressed)
	back_button.pressed.connect(_on_back_pressed)

	MultiPlayerManager.lobby_roster_updated.connect(_on_roster_updated)
	MultiPlayerManager.lobby_status_changed.connect(_on_status_changed)
	MultiPlayerManager.discovered_games_updated.connect(_on_discovered_games_updated)

	# Listen for LAN broadcasts while browsing (before and between sessions).
	MultiPlayerManager.start_lobby_discovery()
	_update_connection_ui()
	# Show any games already discovered before this scene loaded.
	_on_discovered_games_updated(MultiPlayerManager.get_discovered_games())


func _exit_tree() -> void:
	# Stop LAN polling when leaving the lobby scene entirely.
	if not MultiPlayerManager.is_in_lobby():
		MultiPlayerManager.stop_lobby_discovery()


func _unhandled_key_input(event: InputEvent) -> void:
	# Stop Enter/ui_accept from activating Host/Join while editing a text field.
	if not event.is_action_pressed("ui_accept"):
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit:
		get_viewport().set_input_as_handled()


func _set_fields_silently(values: Dictionary) -> void:
	_suppress_field_signals = true
	if values.has("username"):
		username_input.text = str(values["username"])
	if values.has("ip"):
		ip_input.text = str(values["ip"])
	if values.has("port"):
		port_input.text = str(values["port"])
	_suppress_field_signals = false


func _on_username_focus_exited() -> void:
	# Sync cosmetic username only when the player finishes editing the field.
	MultiPlayerManager.set_local_username(username_input.text)


func _on_username_submitted(new_text: String) -> void:
	# Enter confirms the name — must NOT activate Host/Join via default-button behaviour.
	username_input.text = new_text
	MultiPlayerManager.set_local_username(new_text)
	username_input.release_focus()


func _on_connection_fields_changed(_new_text: String) -> void:
	if _suppress_field_signals:
		return
	# IP/port only — username is synced separately on focus exit.
	_apply_connection_settings()


func _on_host_pressed() -> void:
	_apply_connection_settings()
	MultiPlayerManager.set_local_username(username_input.text)
	MultiPlayerManager.host_game(_read_port())
	_update_connection_ui()


func _on_join_pressed() -> void:
	_apply_connection_settings()
	MultiPlayerManager.set_local_username(username_input.text)
	var ip := ip_input.text.strip_edges()
	if ip == "":
		ip = "127.0.0.1"
	MultiPlayerManager.join_game(ip, _read_port())
	_update_connection_ui()


func _on_join_selected_pressed() -> void:
	var index := games_list.get_selected_items()
	if index.is_empty():
		status_label.text = "Select a game from the list first"
		return
	_join_discovered_game(index[0])


func _on_game_activated(index: int) -> void:
	# Double-click a LAN row to join that game.
	_join_discovered_game(index)


func _join_discovered_game(index: int) -> void:
	if index < 0 or index >= _discovered_games.size():
		return
	var game: Dictionary = _discovered_games[index]
	# Fill manual fields without triggering connection side-effects mid-join.
	_set_fields_silently({
		"ip": str(game.get("ip", "127.0.0.1")),
		"port": str(game.get("port", MultiPlayerManager.PORT)),
	})
	_apply_connection_settings()
	MultiPlayerManager.set_local_username(username_input.text)
	MultiPlayerManager.join_game(str(game.get("ip", "127.0.0.1")), int(game.get("port", MultiPlayerManager.PORT)))
	_update_connection_ui()


func _on_start_pressed() -> void:
	# Host-only: load the match scene on all connected peers.
	MultiPlayerManager.start_multiplayer_game()


func _on_back_pressed() -> void:
	MultiPlayerManager.leave_lobby()
	get_tree().change_scene_to_file(MENU_SCENE)


func _on_roster_updated(roster: Array) -> void:
	for child in player_list.get_children():
		child.queue_free()

	if roster.is_empty():
		var empty_label := Label.new()
		empty_label.text = "No players connected"
		player_list.add_child(empty_label)
		return

	for entry in roster:
		var label := Label.new()
		var peer_id: int = int(entry.get("peer_id", 0))
		var username: String = str(entry.get("username", "Player"))
		var host_tag := " [Host]" if entry.get("is_host", false) else ""
		# Username is cosmetic; peer_id is the real system player number.
		label.text = "%s — Player %d%s" % [username, peer_id, host_tag]
		player_list.add_child(label)


func _on_discovered_games_updated(games: Array) -> void:
	_discovered_games = games
	games_list.clear()
	if games.is_empty():
		games_list.add_item("No games found on LAN...")
		games_list.set_item_disabled(0, true)
		return

	for game in games:
		var line := "%s  (%d/%d)  %s:%d" % [
			str(game.get("host_username", "Unknown")),
			int(game.get("players", 1)),
			int(game.get("max_players", 2)),
			str(game.get("ip", "")),
			int(game.get("port", MultiPlayerManager.PORT)),
		]
		games_list.add_item(line)


func _on_status_changed(message: String) -> void:
	status_label.text = message
	_update_connection_ui()


func _update_connection_ui() -> void:
	# Host / Join stay enabled so the user can reconnect with new IP/port without leaving the lobby.
	host_button.disabled = false
	join_button.disabled = false
	join_selected_button.disabled = false

	# Only the host sees Start once fully connected.
	start_button.visible = MultiPlayerManager.is_hosting()


func _apply_connection_settings() -> void:
	var ip := ip_input.text.strip_edges()
	if ip == "":
		ip = "127.0.0.1"
	MultiPlayerManager.set_connection_settings(ip, _read_port())


func _read_port() -> int:
	if port_input.text.is_valid_int():
		return int(port_input.text)
	return MultiPlayerManager.PORT
