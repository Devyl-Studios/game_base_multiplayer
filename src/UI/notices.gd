extends VBoxContainer

# Short pop-up messages under the top bar: "Not enough wood (20 more)". Each fades by itself;
# repeating one brings it back to full strength instead of stacking copies.

const SHOW_SEC := 3.0
const FADE_SEC := 0.6
const MAX_NOTICES := 3

var _seconds_left: Dictionary = {} # panel -> seconds


func _ready() -> void:
	name = "Notices"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	alignment = BoxContainer.ALIGNMENT_BEGIN
	add_theme_constant_override("separation", 6)
	set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	offset_top = 64


func notify(text: String) -> void:
	for panel in _seconds_left:
		if panel.get_child(0).text == text:
			_seconds_left[panel] = SHOW_SEC
			_flash(panel)
			return
	if _seconds_left.size() >= MAX_NOTICES:
		_remove(_seconds_left.keys()[0])

	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.2, 0.06, 0.05, 0.92)
	style.border_color = Color(0.9, 0.42, 0.3)
	style.set_border_width_all(2)
	style.set_corner_radius_all(5)
	style.content_margin_left = 18
	style.content_margin_right = 18
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", style)
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 18)
	panel.add_child(label)
	add_child(panel)
	_seconds_left[panel] = SHOW_SEC
	_flash(panel)


func get_texts() -> Array:
	return _seconds_left.keys().map(func(panel): return panel.get_child(0).text)


func _process(delta: float) -> void:
	for panel in _seconds_left.keys():
		_seconds_left[panel] -= delta
		if _seconds_left[panel] <= 0.0:
			_remove(panel)
		else:
			panel.modulate.a = minf(1.0, _seconds_left[panel] / FADE_SEC)


func _flash(panel: Control) -> void:
	panel.self_modulate = Color(1.9, 1.7, 1.5)
	panel.create_tween().tween_property(panel, "self_modulate", Color.WHITE, 0.35)


func _remove(panel: Control) -> void:
	_seconds_left.erase(panel)
	remove_child(panel)
	panel.queue_free()
