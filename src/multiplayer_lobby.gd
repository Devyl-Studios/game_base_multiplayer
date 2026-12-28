extends Control

# Lobby UI: username, civilization pick + details, host/join, LAN browser, start.

@onready var username_input: LineEdit = $HBox/VBoxContainer/UsernameRow/UsernameInput
@onready var civ_option: OptionButton = $HBox/VBoxContainer/CivRow/CivOption
@onready var map_option: OptionButton = $HBox/VBoxContainer/MapRow/MapOption
@onready var civ_details_title: Label = $HBox/CivDetailsPanel/CivDetailsMargin/CivDetailsVBox/CivDetailsTitle
@onready var civ_details_tagline: Label = $HBox/CivDetailsPanel/CivDetailsMargin/CivDetailsVBox/CivDetailsTagline
@onready var civ_details_body: RichTextLabel = $HBox/CivDetailsPanel/CivDetailsMargin/CivDetailsVBox/CivDetailsBody
@onready var ip_input: LineEdit = $HBox/VBoxContainer/ConnectionRow/IpInput
@onready var port_input: LineEdit = $HBox/VBoxContainer/ConnectionRow/PortInput
@onready var host_button: Button = $HBox/VBoxContainer/ButtonsRow/HostButton
@onready var join_button: Button = $HBox/VBoxContainer/ButtonsRow/JoinButton
@onready var games_list: ItemList = $HBox/VBoxContainer/GamesList
@onready var join_selected_button: Button = $HBox/VBoxContainer/JoinSelectedButton
@onready var player_list: VBoxContainer = $HBox/VBoxContainer/PlayerList
@onready var start_button: Button = $HBox/VBoxContainer/StartButton
@onready var continue_button: Button = $HBox/VBoxContainer/ContinueButton
@onready var status_label: Label = $HBox/VBoxContainer/StatusLabel
@onready var back_button: Button = $HBox/VBoxContainer/BackButton

const SAVES_MENU := preload("res://src/UI/saves_menu.gd")
const MENU_SCENE := "res://src/Menu1_Main.tscn"

# Cached copy of the last LAN browse results (index matches GamesList rows).
var _discovered_games: Array = []
# Prevents text_changed handlers from firing during programmatic field updates.
var _suppress_field_signals: bool = false
# OptionButton index -> civ id
var _civ_ids: Array = []
var _map_ids: Array = []


func _ready() -> void:
	# Buttons must not steal Enter from the username field (prevents accidental host/join).
	host_button.focus_mode = Control.FOCUS_NONE
	join_button.focus_mode = Control.FOCUS_NONE
	join_selected_button.focus_mode = Control.FOCUS_NONE
	start_button.focus_mode = Control.FOCUS_NONE
	continue_button.focus_mode = Control.FOCUS_NONE
	back_button.focus_mode = Control.FOCUS_NONE

	_populate_civilization_options()
	_populate_map_options()

	_set_fields_silently({
		"username": MultiPlayerManager.local_username,
		"ip": MultiPlayerManager.connection_ip,
		"port": str(MultiPlayerManager.connection_port),
	})

	username_input.focus_exited.connect(_on_username_focus_exited)
	username_input.text_submitted.connect(_on_username_submitted)
	civ_option.item_selected.connect(_on_civ_selected)
	map_option.item_selected.connect(_on_map_selected)
	ip_input.text_changed.connect(_on_connection_fields_changed)
	port_input.text_changed.connect(_on_connection_fields_changed)
	host_button.pressed.connect(_on_host_pressed)
	join_button.pressed.connect(_on_join_pressed)
	join_selected_button.pressed.connect(_on_join_selected_pressed)
	games_list.item_activated.connect(_on_game_activated)
	start_button.pressed.connect(_on_start_pressed)
	continue_button.pressed.connect(_on_continue_pressed)
	back_button.pressed.connect(_on_back_pressed)

	MultiPlayerManager.lobby_roster_updated.connect(_on_roster_updated)
	MultiPlayerManager.lobby_status_changed.connect(_on_status_changed)
	MultiPlayerManager.discovered_games_updated.connect(_on_discovered_games_updated)

	# Listen for LAN broadcasts while browsing (before and between sessions).
	MultiPlayerManager.start_lobby_discovery()
	_update_connection_ui()
	# Show any games already discovered before this scene loaded.
	_on_discovered_games_updated(MultiPlayerManager.get_discovered_games())
	_update_civ_details(MultiPlayerManager.local_civilization_id)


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


func _populate_civilization_options() -> void:
	civ_option.clear()
	_civ_ids.clear()
	var selected_index := 0
	var list := CivilizationCatalog.get_sorted_list()
	for i in list.size():
		var civ: Dictionary = list[i]
		var civ_id := str(civ.get("id", ""))
		_civ_ids.append(civ_id)
		civ_option.add_item(str(civ.get("name", civ_id)), i)
		if civ_id == MultiPlayerManager.local_civilization_id:
			selected_index = i
	civ_option.select(selected_index)


func _populate_map_options() -> void:
	map_option.clear()
	_map_ids.clear()
	var selected_index := 0
	var ids := MapCatalog.get_map_ids()
	for i in ids.size():
		var map_id := str(ids[i])
		_map_ids.append(map_id)
		var def := MapCatalog.get_map(map_id)
		map_option.add_item(str(def.get("display_name", map_id)), i)
		if map_id == MapCatalog.selected_map_id:
			selected_index = i
	map_option.select(selected_index)


func _on_map_selected(index: int) -> void:
	if index < 0 or index >= _map_ids.size():
		return
	# Host chooses the match map; clients still see the list but only host selection is used at Start.
	MapCatalog.set_selected_map(str(_map_ids[index]))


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


func _on_civ_selected(index: int) -> void:
	if index < 0 or index >= _civ_ids.size():
		return
	var civ_id: String = str(_civ_ids[index])
	MultiPlayerManager.set_local_civilization(civ_id)
	_update_civ_details(civ_id)


func _update_civ_details(civ_id: String) -> void:
	var civ := CivilizationCatalog.get_civ(civ_id)
	civ_details_title.text = str(civ.get("name", "Civilization"))
	civ_details_tagline.text = str(civ.get("tagline", ""))
	var strengths: Array = civ.get("strengths", [])
	var weaknesses: Array = civ.get("weaknesses", [])
	var units: Array = civ.get("starting_units", [])
	var body := "[b]Overview[/b]\n%s\n\n" % str(civ.get("description", ""))
	body += "[b]Strengths[/b]\n"
	for s in strengths:
		body += "• %s\n" % str(s)
	body += "\n[b]Weaknesses[/b]\n"
	for w in weaknesses:
		body += "• %s\n" % str(w)
	body += "\n[b]Starting units (dev)[/b]\n"
	for u in units:
		body += "• %s\n" % str(u).capitalize()
	body += "\n[i]Dev kit: each civ starts with a Villager (tool) and Infantry (spear + shield).[/i]"
	civ_details_body.text = body


func _on_connection_fields_changed(_new_text: String) -> void:
	if _suppress_field_signals:
		return
	# IP/port only — username is synced separately on focus exit.
	_apply_connection_settings()


func _on_host_pressed() -> void:
	_apply_connection_settings()
	MultiPlayerManager.set_local_username(username_input.text)
	MultiPlayerManager.set_local_civilization(_selected_civ_id())
	MultiPlayerManager.host_game(_read_port())
	_update_connection_ui()


func _on_join_pressed() -> void:
	_apply_connection_settings()
	MultiPlayerManager.set_local_username(username_input.text)
	MultiPlayerManager.set_local_civilization(_selected_civ_id())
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
	MultiPlayerManager.set_local_civilization(_selected_civ_id())
	MultiPlayerManager.join_game(str(game.get("ip", "127.0.0.1")), int(game.get("port", MultiPlayerManager.PORT)))
	_update_connection_ui()


func _on_start_pressed() -> void:
	# Host-only: load the match scene on all connected peers.
	MultiPlayerManager.start_multiplayer_game()


# Picks the saved match that Start will continue; pressed again, goes back to a new match.
func _on_continue_pressed() -> void:
	if not SaveGames.pending.is_empty():
		SaveGames.clear_pending()
		_on_map_selected(map_option.selected)
		MultiPlayerManager.announce("Starting a new match")
		return
	var menu := SAVES_MENU.new(false, true)
	menu.picked.connect(func(path):
		var problem: String = SaveGames.choose_for_lobby(path)
		if problem != "":
			menu.show_problem(problem)
			return
		menu.close()
		MultiPlayerManager.announce("Continuing the saved match \"%s\". Civilizations stay as they were." % SaveGames.pending_name))
	add_child(menu)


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
		var civ_id: String = str(entry.get("civilization_id", CivilizationCatalog.DEFAULT_CIV_ID))
		var civ_name := CivilizationCatalog.get_display_name(civ_id)
		var host_tag := " [Host]" if entry.get("is_host", false) else ""
		# Username is cosmetic; peer_id is the real system player number.
		label.text = "%s — %s — Player %d%s" % [username, civ_name, peer_id, host_tag]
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

	# Only the host sees Start once fully connected; host also picks the map.
	var hosting := MultiPlayerManager.is_hosting()
	var continuing := not SaveGames.pending.is_empty()
	start_button.visible = hosting
	start_button.text = "Continue Saved Match" if continuing else "Start Game"
	continue_button.visible = hosting
	continue_button.text = "Start a New Match Instead" if continuing else "Continue a Saved Match..."
	map_option.disabled = MultiPlayerManager.is_in_lobby() and not hosting or continuing


func _apply_connection_settings() -> void:
	var ip := ip_input.text.strip_edges()
	if ip == "":
		ip = "127.0.0.1"
	MultiPlayerManager.set_connection_settings(ip, _read_port())


func _selected_civ_id() -> String:
	var index := civ_option.selected
	if index < 0 or index >= _civ_ids.size():
		return CivilizationCatalog.DEFAULT_CIV_ID
	return str(_civ_ids[index])


func _read_port() -> int:
	if port_input.text.is_valid_int():
		return int(port_input.text)
	return MultiPlayerManager.PORT
