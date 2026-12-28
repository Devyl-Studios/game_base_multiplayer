extends Control

@onready var single_player_button: Button = $Button
@onready var load_button: Button = $LoadButton
@onready var multiplayer_button: Button = $Button2
@onready var settings_button: Button = $SettingsButton
@onready var map_option: OptionButton = $MapRow/MapOption

const SINGLE_PLAYER_SCENE := "res://src/SinglePlayer.tscn"
const SAVES_MENU := preload("res://src/UI/saves_menu.gd")
const LOBBY_SCENE := "res://src/multiplayer_lobby.tscn"
const SETTINGS_SCENE := "res://src/SettingsMenu.tscn"

var _map_ids: Array = []


func _ready() -> void:
	single_player_button.pressed.connect(_on_single_player_pressed)
	load_button.pressed.connect(_on_load_pressed)
	multiplayer_button.pressed.connect(_on_multiplayer_pressed)
	settings_button.pressed.connect(func(): get_tree().change_scene_to_file(SETTINGS_SCENE))
	_populate_map_options()
	map_option.item_selected.connect(_on_map_selected)


func _populate_map_options() -> void:
	map_option.clear()
	_map_ids.clear()
	var selected_index := 0
	var ids := MapCatalog.get_map_ids()
	for i in ids.size():
		var map_id: String = str(ids[i])
		var def := MapCatalog.get_map(map_id)
		_map_ids.append(map_id)
		map_option.add_item(str(def.get("display_name", map_id)), i)
		if map_id == MapCatalog.selected_map_id:
			selected_index = i
	map_option.select(selected_index)


func _on_map_selected(index: int) -> void:
	if index < 0 or index >= _map_ids.size():
		return
	MapCatalog.set_selected_map(str(_map_ids[index]))


func _on_single_player_pressed() -> void:
	# Clear any leftover lobby/ENet session so authority checks work offline.
	MultiPlayerManager.prepare_single_player()
	_on_map_selected(map_option.selected)
	get_tree().change_scene_to_file(SINGLE_PLAYER_SCENE)


func _on_load_pressed() -> void:
	var menu := SAVES_MENU.new(false, false)
	menu.picked.connect(func(path): menu.show_problem(SaveGames.continue_single_player(path)))
	add_child(menu)


func _on_multiplayer_pressed() -> void:
	_on_map_selected(map_option.selected)
	get_tree().change_scene_to_file(LOBBY_SCENE)
