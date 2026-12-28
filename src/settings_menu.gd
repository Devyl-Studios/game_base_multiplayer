extends Control

# Settings screen: its own scene from the main menu, or an overlay on the Escape menu.

signal closed

const MENU_SCENE := "res://src/Menu1_Main.tscn"

var _pack_option: OptionButton
var _pack_note: Label
var _packs: Array = []


func _ready() -> void:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.1, 0.95)
	style.border_color = Color(0.72, 0.62, 0.32)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(28)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = 560
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)

	var title := Label.new()
	title.text = "Settings"
	title.add_theme_font_size_override("font_size", 28)
	box.add_child(title)

	_pack_option = OptionButton.new()
	_pack_option.item_selected.connect(_on_pack_selected)
	_add_row(box, "Models", _pack_option)
	_pack_note = Label.new()
	_pack_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pack_note.add_theme_font_size_override("font_size", 13)
	box.add_child(_pack_note)
	var pack_buttons := HBoxContainer.new()
	pack_buttons.add_theme_constant_override("separation", 10)
	box.add_child(pack_buttons)
	_add_button(pack_buttons, "Open packs folder", ModelPacks.open_user_folder)
	_add_button(pack_buttons, "Refresh list", _refresh_packs)

	var smoothing := OptionButton.new()
	for text in ["Off", "2x", "4x", "8x"]:
		smoothing.add_item(text)
	smoothing.select(GameSettings.anti_aliasing)
	smoothing.item_selected.connect(func(index): _change("anti_aliasing", index))
	_add_row(box, "Edge smoothing", smoothing)
	_add_row(box, "Shadows", _create_toggle("shadows"))
	_add_row(box, "Fullscreen", _create_toggle("fullscreen"))
	_add_button(box, "Back", _close)
	_list_packs()


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	if get_tree().current_scene == self:
		get_tree().change_scene_to_file(MENU_SCENE)
	else:
		closed.emit()
		queue_free()


# Looks again for packs, and reloads files the player may have edited.
func _refresh_packs() -> void:
	_list_packs()
	_on_pack_selected(_pack_option.selected)


func _list_packs() -> void:
	_packs = ModelPacks.get_packs()
	_pack_option.clear()
	for pack in _packs:
		_pack_option.add_item(pack["name"])
		if pack["id"] == GameSettings.model_pack:
			_pack_option.select(_pack_option.item_count - 1)
	_show_note()


func _on_pack_selected(index: int) -> void:
	GameSettings.set_model_pack(_packs[index]["id"])
	ModelPacks.refresh_match()
	_show_note()


func _show_note() -> void:
	var pack: Dictionary = _packs[_pack_option.selected]
	if pack["problem"] != "":
		_pack_note.text = "Problem: %s. The built-in model is used there." % pack["problem"]
		_pack_note.add_theme_color_override("font_color", Color(0.95, 0.5, 0.4))
	else:
		_pack_note.text = ("By %s. " % pack["author"] if pack["author"] != "" else "") + "Packs only change how things look, so your opponent can use another one."
		_pack_note.add_theme_color_override("font_color", Color(0.7, 0.68, 0.55))


func _change(key: String, value: Variant) -> void:
	GameSettings.set(key, value)
	GameSettings.apply()
	GameSettings.save()


func _create_toggle(key: String) -> CheckButton:
	var toggle := CheckButton.new()
	toggle.button_pressed = GameSettings.get(key)
	toggle.toggled.connect(func(on): _change(key, on))
	return toggle


func _add_row(parent: Control, text: String, control: Control) -> void:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	row.add_child(control)
	parent.add_child(row)


func _add_button(parent: Control, text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	parent.add_child(button)
