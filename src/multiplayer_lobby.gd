extends Control

@onready var ip_input: LineEdit = $VBoxContainer/ConnectionRow/IpInput
@onready var port_input: LineEdit = $VBoxContainer/ConnectionRow/PortInput
@onready var host_button: Button = $VBoxContainer/ButtonsRow/HostButton
@onready var join_button: Button = $VBoxContainer/ButtonsRow/JoinButton
@onready var player_list: VBoxContainer = $VBoxContainer/PlayerList
@onready var start_button: Button = $VBoxContainer/StartButton
@onready var status_label: Label = $VBoxContainer/StatusLabel
@onready var back_button: Button = $VBoxContainer/BackButton

const MENU_SCENE := "res://src/Menu1_Main.tscn"


func _ready() -> void:
	ip_input.text = MultiPlayerManager.connection_ip
	port_input.text = str(MultiPlayerManager.connection_port)

	host_button.pressed.connect(_on_host_pressed)
	join_button.pressed.connect(_on_join_pressed)
	start_button.pressed.connect(_on_start_pressed)
	back_button.pressed.connect(_on_back_pressed)

	MultiPlayerManager.lobby_players_updated.connect(_on_players_updated)
	MultiPlayerManager.lobby_status_changed.connect(_on_status_changed)

	_update_connection_buttons()
	_on_players_updated(MultiPlayerManager.get_lobby_player_ids())


func _on_host_pressed() -> void:
	_apply_connection_settings()
	MultiPlayerManager.host_game(_read_port())
	_set_lobby_mode(true)
	status_label.text = "Hosting — waiting for players..."


func _on_join_pressed() -> void:
	_apply_connection_settings()
	MultiPlayerManager.join_game(ip_input.text.strip_edges(), _read_port())
	_set_lobby_mode(false)
	status_label.text = "Connecting..."


func _on_start_pressed() -> void:
	MultiPlayerManager.start_multiplayer_game()


func _on_back_pressed() -> void:
	MultiPlayerManager.leave_lobby()
	get_tree().change_scene_to_file(MENU_SCENE)


func _on_players_updated(player_ids: Array) -> void:
	for child in player_list.get_children():
		child.queue_free()

	if player_ids.is_empty():
		var empty_label := Label.new()
		empty_label.text = "No players connected"
		player_list.add_child(empty_label)
		return

	for player_id in player_ids:
		var label := Label.new()
		var suffix := " (Host)" if int(player_id) == 1 else ""
		label.text = "Player %d%s" % [int(player_id), suffix]
		player_list.add_child(label)


func _on_status_changed(message: String) -> void:
	status_label.text = message


func _set_lobby_mode(is_host: bool) -> void:
	host_button.disabled = true
	join_button.disabled = true
	ip_input.editable = false
	port_input.editable = false
	start_button.visible = is_host


func _update_connection_buttons() -> void:
	var in_lobby := MultiPlayerManager.is_in_lobby()
	host_button.disabled = in_lobby
	join_button.disabled = in_lobby
	ip_input.editable = not in_lobby
	port_input.editable = not in_lobby
	start_button.visible = in_lobby and multiplayer.is_server()


func _apply_connection_settings() -> void:
	var ip := ip_input.text.strip_edges()
	if ip == "":
		ip = "127.0.0.1"
	MultiPlayerManager.set_connection_settings(ip, _read_port())


func _read_port() -> int:
	if port_input.text.is_valid_int():
		return int(port_input.text)
	return MultiPlayerManager.PORT
