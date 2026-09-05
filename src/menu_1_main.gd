extends Control

@onready var single_player_button: Button = $Button
@onready var multiplayer_button: Button = $Button2

const SINGLE_PLAYER_SCENE := "res://src/SinglePlayer.tscn"
const LOBBY_SCENE := "res://src/multiplayer_lobby.tscn"


func _ready() -> void:
	single_player_button.pressed.connect(_on_single_player_pressed)
	multiplayer_button.pressed.connect(_on_multiplayer_pressed)


func _on_single_player_pressed() -> void:
	# Clear any leftover lobby/ENet session so authority checks work offline.
	MultiPlayerManager.prepare_single_player()
	get_tree().change_scene_to_file(SINGLE_PLAYER_SCENE)


func _on_multiplayer_pressed() -> void:
	get_tree().change_scene_to_file(LOBBY_SCENE)
