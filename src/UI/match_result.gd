extends CenterContainer

# Victory / defeat panel. The match keeps running behind it.

const MENU_SCENE := "res://src/Menu1_Main.tscn"


func show_result(winner_id: int, opponent_left: bool) -> void:
	var won := winner_id == MultiPlayerManager.get_local_peer_id()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.1, 0.94)
	style.border_color = Color(0.72, 0.62, 0.32)
	style.set_border_width_all(3)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(28)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	panel.add_child(box)

	var title := Label.new()
	title.name = "Title"
	title.text = "Draw" if winner_id == 0 else ("Victory" if won else "Defeat")
	title.add_theme_font_size_override("font_size", 44)
	title.add_theme_color_override("font_color", Color(0.95, 0.82, 0.4) if won else Color(0.95, 0.4, 0.35))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var reason := Label.new()
	if opponent_left:
		reason.text = "Your opponent left the match."
	elif winner_id == 0:
		reason.text = "Neither side has anyone left."
	elif won:
		reason.text = "The enemy has no units left and nowhere to train more."
	else:
		reason.text = "You have no units left and nowhere to train more."
	reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(reason)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)
	_add_button(buttons, "Keep playing" if won else "Keep watching", queue_free)
	_add_button(buttons, "Main menu", _leave)


func _add_button(parent: Control, text: String, action: Callable) -> void:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	parent.add_child(button)


func _leave() -> void:
	MultiPlayerManager.leave_lobby()
	get_tree().change_scene_to_file(MENU_SCENE)
