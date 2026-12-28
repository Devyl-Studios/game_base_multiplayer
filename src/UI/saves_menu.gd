extends Control

# List of saved matches, over whatever screen opened it: to save the running match, or to
# pick one to load.

signal closed
signal picked(path: String) # loading only; the opener decides what to do with it

const LIST_SIZE := Vector2(620, 260)

var saving := false
var online := false # which kind of match to list
var _saves: Array = []
var _list: ItemList
var _name_input: LineEdit
var _message: Label
var _confirm_button: Button
var _delete_button: Button
var _asked := "" # the action that a second press on the same button will confirm


func _init(for_saving: bool, multiplayer_matches: bool) -> void:
	saving = for_saving
	online = multiplayer_matches


func _ready() -> void:
	name = "SavesMenu"
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.1, 0.97)
	style.border_color = Color(0.72, 0.62, 0.32)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(28)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	panel.add_child(box)

	var title := Label.new()
	title.text = "Save game" if saving else ("Continue a multiplayer match" if online else "Load game")
	title.add_theme_font_size_override("font_size", 28)
	box.add_child(title)
	_list = ItemList.new()
	_list.custom_minimum_size = LIST_SIZE
	_list.item_selected.connect(_on_selected)
	_list.item_activated.connect(func(_index): _confirm())
	box.add_child(_list)
	if saving:
		_name_input = LineEdit.new()
		_name_input.max_length = SaveGames.MAX_NAME
		_name_input.placeholder_text = "Name"
		_name_input.text = _suggest_name()
		_name_input.text_changed.connect(func(_text): _refresh_buttons())
		_name_input.text_submitted.connect(func(_text): _confirm())
		box.add_child(_name_input)
	_message = Label.new()
	_message.custom_minimum_size.x = LIST_SIZE.x
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.add_theme_color_override("font_color", Color(0.95, 0.5, 0.4))
	box.add_child(_message)

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)
	_confirm_button = _add_button(buttons, _confirm)
	_delete_button = _add_button(buttons, _delete)
	_add_button(buttons, close).text = "Back"
	_refresh()


func close() -> void:
	closed.emit()
	queue_free()


func show_problem(text: String) -> void:
	_message.text = text


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


func _refresh() -> void:
	_saves = SaveGames.get_list(online)
	_list.clear()
	for save in _saves:
		_list.add_item(_describe(save))
		if save["problem"] != "":
			_list.set_item_custom_fg_color(_list.item_count - 1, Color(1.0, 1.0, 1.0, 0.4))
	if _saves.is_empty():
		_list.add_item("No saved matches yet", null, false)
	_refresh_buttons()


func _describe(save: Dictionary) -> String:
	if save["problem"] != "":
		return "%s    (%s)" % [save["name"], save["problem"]]
	var zone := int(Time.get_time_zone_from_system()["bias"]) * 60
	var when := Time.get_datetime_string_from_unix_time(save["saved_at"] + zone, true).left(16)
	var parts := [save["name"], str(MapCatalog.get_map(save["map_id"])["display_name"]).trim_suffix(" (default)"), "%s played" % _clock(save["seconds"]), when]
	if online:
		parts.insert(1, " and ".join(save["players"].map(func(player): return str(player))))
	return "    ".join(parts)


func _clock(seconds: int) -> String:
	return "%d:%02d" % [seconds / 60, seconds % 60]


func _suggest_name() -> String:
	var minutes := int(SimulationManager.current_tick * SimulationManager.tick_rate / 60.0)
	return "%s, %d min" % [str(MapCatalog.get_selected_map()["display_name"]).trim_suffix(" (default)"), minutes]


func _get_selected() -> Dictionary:
	var rows := _list.get_selected_items()
	return _saves[rows[0]] if not rows.is_empty() and rows[0] < _saves.size() else {}


func _on_selected(_index: int) -> void:
	if saving:
		_name_input.text = _get_selected()["name"]
	_refresh_buttons()


func _refresh_buttons() -> void:
	_asked = ""
	_message.text = ""
	var selected := _get_selected()
	_confirm_button.text = "Save" if saving else "Load"
	_confirm_button.disabled = _name_input.text.strip_edges() == "" if saving else selected.is_empty() or selected["problem"] != ""
	_delete_button.text = "Delete"
	_delete_button.disabled = selected.is_empty()


func _confirm() -> void:
	if _confirm_button.disabled:
		return
	if not saving:
		picked.emit(_get_selected()["path"])
		return
	if FileAccess.file_exists(SaveGames.get_path_for(_name_input.text)) and _asked != "overwrite":
		_refresh_buttons()
		_asked = "overwrite"
		_confirm_button.text = "Replace the old one?"
		return
	var problem := SaveGames.save(_name_input.text)
	if problem != "":
		show_problem(problem)
		return
	get_tree().call_group("player_hud", "notify", "Game saved")
	close()


func _delete() -> void:
	if _asked != "delete":
		_refresh_buttons()
		_asked = "delete"
		_delete_button.text = "Really delete?"
		return
	SaveGames.delete(_get_selected()["path"])
	_refresh()


func _add_button(parent: Control, action: Callable) -> Button:
	var button := Button.new()
	button.custom_minimum_size = Vector2(120, 40)
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	parent.add_child(button)
	return button
