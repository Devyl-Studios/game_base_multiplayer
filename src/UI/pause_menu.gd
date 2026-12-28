extends Control

# Escape menu. Pauses a single-player match; a multiplayer match keeps running behind it.

const MENU_SCENE := "res://src/Menu1_Main.tscn"
const SAVES_MENU := preload("res://src/UI/saves_menu.gd")
const SETTINGS_SCENE := preload("res://src/SettingsMenu.tscn")

var _panel: CenterContainer = null


func _ready() -> void:
	name = "PauseMenu"
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var online := MultiPlayerManager.is_network_active()
	get_tree().paused = not online

	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.0, 0.0, 0.45)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	_panel = CenterContainer.new()
	add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.1, 0.95)
	style.border_color = Color(0.72, 0.62, 0.32)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(28)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", style)
	_panel.add_child(frame)
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 260
	box.add_theme_constant_override("separation", 12)
	frame.add_child(box)

	var title := Label.new()
	title.text = "Menu" if online else "Paused"
	title.add_theme_font_size_override("font_size", 28)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	if online:
		var note := Label.new()
		note.text = "The match is still running"
		note.add_theme_font_size_override("font_size", 13)
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		box.add_child(note)
	_add_button(box, "Resume", queue_free)
	if SaveGames.get_problem() == "":
		_add_button(box, "Save game", _open_saves.bind(true))
	if not SaveGames.is_multiplayer_match(): # those are continued from the lobby
		_add_button(box, "Load game", _open_saves.bind(false))
	_add_button(box, "Settings", _open_settings)
	_add_button(box, "Leave match (you lose)" if online and not SimulationManager.match_over else "Main menu", _leave)
	_add_button(box, "Quit game", func(): get_tree().quit())


func _exit_tree() -> void:
	get_tree().paused = false


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		queue_free()


func _open_settings() -> void:
	_panel.visible = false
	var settings := SETTINGS_SCENE.instantiate()
	settings.closed.connect(func(): _panel.visible = true)
	add_child(settings)


func _open_saves(saving: bool) -> void:
	_panel.visible = false
	var menu := SAVES_MENU.new(saving, SaveGames.is_multiplayer_match())
	menu.closed.connect(func(): _panel.visible = true)
	menu.picked.connect(func(path): menu.show_problem(SaveGames.continue_single_player(path)))
	add_child(menu)


func _leave() -> void:
	MultiPlayerManager.leave_lobby()
	get_tree().change_scene_to_file(MENU_SCENE)


func _add_button(parent: Control, text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 40
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	parent.add_child(button)
