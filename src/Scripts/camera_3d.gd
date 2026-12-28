extends Camera3D

# 0 A.D.-style free RTS camera:
# - WASD pans relative to camera facing (not world axes)
# - Q / E raise and lower
# - Mouse wheel zooms
# - Middle-mouse drag rotates yaw (and optionally pitch with Shift)
# - Screen-edge scroll pans
# - Left-click selects, left-drag box-selects your units, Shift adds or removes
# - Right-click orders everything selected
# - V toggles first-person on your selected unit (WASD moves, mouse free for UI/build)

@export var pan_speed: float = 20.0
@export var fast_pan_multiplier: float = 2.0
@export var zoom_speed: float = 2.5
@export var rotate_speed: float = 0.25
@export var pitch_speed: float = 0.18
@export var edge_scroll_margin: float = 18.0
@export var edge_scroll_speed: float = 18.0
@export var min_height: float = 4.0
@export var max_height: float = 40.0
@export var min_pitch_deg: float = -80.0
@export var max_pitch_deg: float = -15.0
@export var enable_edge_scroll: bool = true
@export var fp_eye_height: float = 1.65
@export var fp_move_lookahead: float = 2.0
@export var fp_move_command_interval: float = 0.1

# Everything selected. More than one entry only ever means the local player's own units.
var selected_units: Array[CharacterBody3D] = []
# The one that builds and that V follows: the first villager, otherwise the first unit.
var selected_unit: CharacterBody3D = null
var selected_building: Node = null

# First-person view through the selected unit (toggle with V).
var _fp_mode: bool = false
var _fp_unit: CharacterBody3D = null
var _rts_saved_transform: Transform3D = Transform3D.IDENTITY
var _fp_move_cooldown: float = 0.0
var _fp_last_move_target: Vector3 = Vector3.ZERO

# Middle-mouse drag state for free look / rotate.
var _rotating: bool = false
var _last_mouse_pos: Vector2 = Vector2.ZERO

# Left-drag box selection. A drag shorter than the threshold is an ordinary click.
const SELECTION_BOX_SCRIPT := preload("res://src/UI/selection_box.gd")
const BOX_DRAG_THRESHOLD := 6.0 # pixels
const UNIT_CENTER := Vector3(0.0, 0.9, 0.0)
var _box_pressed: bool = false
var _box_start: Vector2 = Vector2.ZERO
var _selection_box: Control = null

# Villager foundation placement (chosen from the HUD build menu).
var _placing_building_id: String = ""
var _placement_ghost: Node3D = null

# Tiny Glade–style wall stroke (draw while LMB held).
var _wall_drawing: bool = false
var _wall_stroke_points: PackedVector3Array = PackedVector3Array()
var _wall_preview_mat: StandardMaterial3D = null


# Push selection into every PlayerHud in the scene (one HUD per local view).
func _notify_hud() -> void:
	get_tree().call_group("player_hud", "set_selection", selected_units, selected_building)
	get_tree().call_group("units", "on_selection_changed", selected_units)


# The single place selection changes. Pass units or a building / resource, or neither.
func _select(units: Array[CharacterBody3D], building: Node = null) -> void:
	if _fp_mode and (building != null or units.size() != 1 or units[0] != _fp_unit):
		_exit_first_person()
	selected_units = units
	selected_unit = null
	for unit in units:
		if selected_unit == null or (str(unit.unit_type) == "villager" and str(selected_unit.unit_type) != "villager"):
			selected_unit = unit
	selected_building = building
	cancel_building_placement()
	_notify_hud()


func _ready() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_selection_box = SELECTION_BOX_SCRIPT.new()
	layer.add_child(_selection_box)


func _notification(what: int) -> void:
	# The button release never arrives if the window loses focus mid-drag.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_cancel_box()


func _enter_tree() -> void:
	add_to_group("rts_camera")


# The scene places the camera to look at the middle of the map; keep that view, but over
# our own starting army.
func move_to_start(start: Vector3) -> void:
	global_position += Vector3(start.x, 0.0, start.z)
	_clamp_height()


# For saved matches: the view from above, even while looking through a unit's eyes.
func get_view() -> Transform3D:
	return _rts_saved_transform if _fp_mode else global_transform


func set_view(view: Transform3D) -> void:
	global_transform = view


func on_unit_died(unit: Node3D) -> void:
	if _fp_unit == unit:
		_exit_first_person()
	if unit in selected_units:
		var remaining := selected_units.duplicate()
		remaining.erase(unit)
		if selected_unit == unit:
			_select(remaining)
		else: # keep any building placement the living builder has in progress
			selected_units = remaining
			_notify_hud()


func on_building_destroyed(building: Node) -> void:
	if selected_building == building:
		_select([] as Array[CharacterBody3D])


func _is_placing_wall() -> bool:
	return BuildingCatalog.is_wall(_placing_building_id)


func begin_building_placement(building_id: String) -> void:
	var builder := _fp_unit if _fp_mode and _fp_unit != null else selected_unit
	if builder == null or not MultiPlayerManager.is_local_owner(builder):
		return
	if not builder.has_method("get_buildable_buildings"):
		return
	_placing_building_id = building_id
	_wall_drawing = false
	_wall_stroke_points = PackedVector3Array()
	_ensure_placement_ghost()
	print("Placing foundation: ", building_id)


func cancel_building_placement() -> void:
	_placing_building_id = ""
	_wall_drawing = false
	_wall_stroke_points = PackedVector3Array()
	_clear_placement_ghost()


func _ensure_placement_ghost() -> void:
	_clear_placement_ghost()
	var def := BuildingCatalog.get_building(_placing_building_id)
	if def.is_empty():
		return

	_wall_preview_mat = StandardMaterial3D.new()
	_wall_preview_mat.albedo_color = Color(0.4, 0.85, 0.45, 0.45)
	_wall_preview_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_wall_preview_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	if _is_placing_wall():
		_placement_ghost = MeshInstance3D.new()
		_placement_ghost.material_override = _wall_preview_mat
		_placement_ghost.visible = false
	else:
		_placement_ghost = ModelPacks.create_building(_placing_building_id, true, BuildingCatalog.get_size(_placing_building_id))
		ModelPacks.override_material(_placement_ghost, _wall_preview_mat)

	get_tree().current_scene.add_child(_placement_ghost)


func _clear_placement_ghost() -> void:
	if _placement_ghost != null and is_instance_valid(_placement_ghost):
		_placement_ghost.queue_free()
	_placement_ghost = null
	_wall_preview_mat = null


func _update_placement_ghost() -> void:
	if _placement_ghost == null or not is_instance_valid(_placement_ghost):
		return
	if _is_placing_wall():
		if _wall_drawing:
			_remesh_wall_preview()
		return
	var result := _get_raycast_result(get_viewport().get_mouse_position())
	if result.is_empty():
		_placement_ghost.visible = false
		return
	_placement_ghost.visible = true
	_placement_ghost.global_position = SimulationManager.get_building_position(_placing_building_id, result.position)
	var blocked := SimulationManager.get_placement_problem(_placing_building_id, result.position) != ""
	_wall_preview_mat.albedo_color = Color(0.95, 0.3, 0.25, 0.5) if blocked else Color(0.4, 0.85, 0.45, 0.45)


func _remesh_wall_preview() -> void:
	if _placement_ghost == null or not is_instance_valid(_placement_ghost):
		return
	if _wall_stroke_points.size() < 2:
		_placement_ghost.visible = false
		return
	var def := BuildingCatalog.get_building(_placing_building_id)
	var width := float(def.get("wall_width", StoneWallMesher.DEFAULT_WIDTH))
	var height := float(def.get("wall_height", StoneWallMesher.DEFAULT_HEIGHT))
	var spacing := float(def.get("sample_spacing", StoneWallMesher.DEFAULT_SPACING))
	var built := StoneWallMesher.build(_wall_stroke_points, width, height, spacing, 0)
	var mesh: ArrayMesh = built.get("mesh")
	if mesh == null:
		_placement_ghost.visible = false
		return
	_placement_ghost.mesh = mesh
	_placement_ghost.global_position = Vector3.ZERO
	_placement_ghost.visible = true


func _append_wall_stroke_point(world_pos: Vector3) -> void:
	var def := BuildingCatalog.get_building(_placing_building_id)
	var spacing := float(def.get("sample_spacing", StoneWallMesher.DEFAULT_SPACING))
	var p := StoneWallMesher.flatten_point(world_pos)
	if _wall_stroke_points.is_empty():
		_wall_stroke_points.append(p)
		return
	var last: Vector3 = _wall_stroke_points[_wall_stroke_points.size() - 1]
	if Vector2(p.x - last.x, p.z - last.z).length() >= spacing * 0.85:
		_wall_stroke_points.append(p)
		_remesh_wall_preview()


func _begin_wall_stroke(mouse_pos: Vector2) -> void:
	var result := _get_raycast_result(mouse_pos)
	if result.is_empty():
		return
	_wall_drawing = true
	_wall_stroke_points = PackedVector3Array()
	_append_wall_stroke_point(result.position)
	_remesh_wall_preview()


func _finish_wall_stroke() -> void:
	if not _wall_drawing:
		return
	_wall_drawing = false
	var path_len := StoneWallMesher.path_length(_wall_stroke_points)
	if _wall_stroke_points.size() < 2 or path_len < StoneWallMesher.MIN_PATH_LENGTH:
		_wall_stroke_points = PackedVector3Array()
		if _placement_ghost != null:
			_placement_ghost.visible = false
		get_tree().call_group("player_hud", "notify", "Wall too short: drag to draw it")
		return

	var builder := _fp_unit if _fp_mode and _fp_unit != null else selected_unit
	if builder == null or not MultiPlayerManager.is_local_owner(builder):
		_wall_stroke_points = PackedVector3Array()
		cancel_building_placement()
		return

	_send_command({
		"unit_id": str(builder.name),
		"type": "PLACE_WALL",
		"building_type": _placing_building_id,
		"points": StoneWallMesher.points_to_array(_wall_stroke_points),
	})
	_wall_stroke_points = PackedVector3Array()
	cancel_building_placement()


func _process(delta: float) -> void:
	if _fp_mode:
		_fp_move_cooldown = maxf(_fp_move_cooldown - delta, 0.0)
		_update_first_person_view()
		_handle_first_person_movement()
		if _placing_building_id != "":
			if _wall_drawing:
				_sample_wall_stroke_at_cursor()
			else:
				_update_placement_ghost()
		return

	_update_box()
	_handle_keyboard_pan(delta)
	if enable_edge_scroll and not _rotating and not _selection_box.visible:
		_handle_edge_scroll(delta)
	_clamp_height()
	if _placing_building_id != "":
		if _wall_drawing:
			_sample_wall_stroke_at_cursor()
		else:
			_update_placement_ghost()


func _sample_wall_stroke_at_cursor() -> void:
	var result := _get_raycast_result(get_viewport().get_mouse_position())
	if result.is_empty():
		return
	_append_wall_stroke_point(result.position)

func _handle_keyboard_pan(delta: float) -> void:
	if get_viewport().gui_get_focus_owner() is LineEdit: # typing the name of a saved match
		return
	# Input vectors: x = right-left, y = back-forward (matches project input map).
	var input_vector := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var vertical_input := Input.get_axis("move_down", "move_up")

	# Pan along the camera's horizontal facing, not world +X/+Z.
	var forward := -global_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		forward = Vector3.FORWARD
	else:
		forward = forward.normalized()
	var right := global_transform.basis.x
	right.y = 0.0
	right = right.normalized()

	var move := (right * input_vector.x) + (forward * -input_vector.y)
	move.y = vertical_input

	var speed := pan_speed
	# Hold Shift for a faster 0 A.D.-style strategic pan.
	if Input.is_key_pressed(KEY_SHIFT):
		speed *= fast_pan_multiplier

	global_position += move * speed * delta


func _handle_edge_scroll(delta: float) -> void:
	# Don't edge-pan while the cursor is over any HUD / UI control.
	var hovered := get_viewport().gui_get_hovered_control()
	if hovered != null:
		return

	var viewport_size := get_viewport().get_visible_rect().size
	var mouse := get_viewport().get_mouse_position()
	if mouse.x < 0.0 or mouse.y < 0.0 or mouse.x > viewport_size.x or mouse.y > viewport_size.y:
		return

	var edge := Vector2.ZERO
	if mouse.x <= edge_scroll_margin:
		edge.x -= 1.0
	elif mouse.x >= viewport_size.x - edge_scroll_margin:
		edge.x += 1.0
	if mouse.y <= edge_scroll_margin:
		edge.y -= 1.0
	elif mouse.y >= viewport_size.y - edge_scroll_margin:
		edge.y += 1.0

	if edge == Vector2.ZERO:
		return

	var forward := -global_transform.basis.z
	forward.y = 0.0
	forward = forward.normalized()
	var right := global_transform.basis.x
	right.y = 0.0
	right = right.normalized()

	# Screen top scrolls "forward" into the map; bottom scrolls back toward camera.
	var move := (right * edge.x) + (forward * -edge.y)
	global_position += move * edge_scroll_speed * delta


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_V or event.is_action("toggle_first_person"):
			_toggle_first_person()
			get_viewport().set_input_as_handled()
			return
		if _fp_mode and event.keycode == KEY_ESCAPE:
			_exit_first_person()
			get_viewport().set_input_as_handled()
			return

	# Cancel foundation placement with Escape / right-click.
	if _placing_building_id != "" and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		cancel_building_placement()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel"):
		_cancel_box()
		_rotating = false
		get_tree().call_group("player_hud", "open_pause_menu")
		get_viewport().set_input_as_handled()
		return

	# Zoom with mouse wheel.
	if event is InputEventMouseButton and event.pressed:
		if _fp_mode and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_MIDDLE]:
			get_viewport().set_input_as_handled()
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(-zoom_speed)
			get_viewport().set_input_as_handled()
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(zoom_speed)
			get_viewport().set_input_as_handled()
			return

		# Middle mouse starts free rotate.
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			_rotating = true
			_last_mouse_pos = event.position
			get_viewport().set_input_as_handled()
			return

		# LEFT CLICK: place foundation, start wall stroke, or select a unit
		if event.button_index == MOUSE_BUTTON_LEFT:
			if _placing_building_id != "":
				if _is_placing_wall():
					_begin_wall_stroke(event.position)
				else:
					_handle_foundation_placement(event.position)
			else:
				_box_pressed = true
				_box_start = event.position

		# RIGHT CLICK: cancel placement, or move the selected unit
		if event.button_index == MOUSE_BUTTON_RIGHT:
			if _placing_building_id != "":
				cancel_building_placement()
				get_viewport().set_input_as_handled()
				return
			_handle_movement(event.position)

	if event is InputEventMouseButton and not event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT and _box_pressed:
			_finish_box(event.position)
			get_viewport().set_input_as_handled()
			return
		if event.button_index == MOUSE_BUTTON_LEFT and _wall_drawing:
			_finish_wall_stroke()
			get_viewport().set_input_as_handled()
			return
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			_rotating = false
			get_viewport().set_input_as_handled()
			return

	if event is InputEventMouseMotion and _rotating:
		var motion := event as InputEventMouseMotion
		# Yaw around world up; pitch around local right (Shift+MMB for pitch).
		rotate_y(-motion.relative.x * rotate_speed * 0.01)
		if Input.is_key_pressed(KEY_SHIFT):
			_adjust_pitch(-motion.relative.y * pitch_speed * 0.01)
		else:
			# Mild pitch without Shift so the camera feels freer, still clamped.
			_adjust_pitch(-motion.relative.y * pitch_speed * 0.006)
		_last_mouse_pos = motion.position
		get_viewport().set_input_as_handled()


func _zoom(amount: float) -> void:
	# Dolly along the look direction so zoom feels like 0 A.D., not just height change.
	var look := -global_transform.basis.z.normalized()
	global_position += look * -amount
	_clamp_height()


func _adjust_pitch(delta_rad: float) -> void:
	var euler := rotation
	euler.x = clampf(euler.x + delta_rad, deg_to_rad(min_pitch_deg), deg_to_rad(max_pitch_deg))
	rotation = euler


func _clamp_height() -> void:
	if _fp_mode:
		return
	# Relative to the ground below, so zooming in over a hill never dips under it.
	var ground := SimulationManager.get_ground_height(global_position.x, global_position.z)
	global_position.y = clampf(global_position.y, ground + min_height, ground + max_height)


func _toggle_first_person() -> void:
	if _fp_mode:
		_exit_first_person()
		return
	if selected_unit == null or not is_instance_valid(selected_unit):
		return
	if not MultiPlayerManager.is_local_owner(selected_unit):
		return
	_enter_first_person(selected_unit)


func _enter_first_person(unit: CharacterBody3D) -> void:
	_fp_mode = true
	_fp_unit = unit
	_rts_saved_transform = global_transform
	_fp_last_move_target = unit.global_position
	_cancel_box()
	_select([unit] as Array[CharacterBody3D])
	_update_first_person_view()


func _exit_first_person() -> void:
	if not _fp_mode:
		return
	_fp_mode = false
	_fp_unit = null
	_fp_move_cooldown = 0.0
	global_transform = _rts_saved_transform
	_rotating = false


func _update_first_person_view() -> void:
	if _fp_unit == null or not is_instance_valid(_fp_unit):
		_exit_first_person()
		return

	global_position = _fp_unit.global_position + Vector3(0.0, fp_eye_height, 0.0)
	rotation = Vector3(0.0, _fp_unit.global_rotation.y, 0.0)


func _handle_first_person_movement() -> void:
	if _fp_unit == null or not is_instance_valid(_fp_unit):
		return
	if not MultiPlayerManager.is_local_owner(_fp_unit):
		return

	var input_vector := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	if input_vector.length_squared() < 0.01:
		return

	var forward := -global_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		forward = Vector3.FORWARD
	else:
		forward = forward.normalized()
	var right := global_transform.basis.x
	right.y = 0.0
	right = right.normalized()

	var move_dir := (right * input_vector.x) + (forward * -input_vector.y)
	if move_dir.length_squared() < 0.0001:
		return
	move_dir = move_dir.normalized()

	var target := _fp_unit.global_position + move_dir * fp_move_lookahead
	target.y = _fp_unit.global_position.y

	if _fp_move_cooldown > 0.0 and _fp_last_move_target.distance_to(target) < 0.75:
		return

	_fp_move_cooldown = fp_move_command_interval
	_fp_last_move_target = target
	_send_command({
		"unit_id": str(_fp_unit.name),
		"type": "MOVE",
		"target": target,
	})


func _update_box() -> void:
	if not _box_pressed:
		return
	var mouse := get_viewport().get_mouse_position()
	if _selection_box.visible or mouse.distance_to(_box_start) >= BOX_DRAG_THRESHOLD:
		_selection_box.show_rect(Rect2(_box_start, mouse - _box_start).abs())


func _cancel_box() -> void:
	_box_pressed = false
	if _selection_box != null:
		_selection_box.visible = false


func _finish_box(mouse_pos: Vector2) -> void:
	_cancel_box()
	var adding := Input.is_key_pressed(KEY_SHIFT)
	if _fp_mode or mouse_pos.distance_to(_box_start) < BOX_DRAG_THRESHOLD:
		_handle_selection(mouse_pos, adding)
		return

	var units := _own_selection() if adding else ([] as Array[CharacterBody3D])
	for unit in _own_units_in_rect(Rect2(_box_start, mouse_pos - _box_start).abs()):
		if unit not in units:
			units.append(unit)
	_select(units)


func _own_units_in_rect(rect: Rect2) -> Array[CharacterBody3D]:
	var found: Array[CharacterBody3D] = []
	for unit in get_tree().get_nodes_in_group("units"):
		if not MultiPlayerManager.is_local_owner(unit):
			continue
		var center: Vector3 = unit.global_position + UNIT_CENTER
		if not is_position_behind(center) and rect.has_point(unproject_position(center)):
			found.append(unit)
	return found


# Selected units the local player may command (an inspected enemy is not one).
func _own_selection() -> Array[CharacterBody3D]:
	var own: Array[CharacterBody3D] = []
	for unit in selected_units:
		if MultiPlayerManager.is_local_owner(unit):
			own.append(unit)
	return own


func _handle_selection(mouse_pos: Vector2, adding: bool = false) -> void:
	var nothing: Array[CharacterBody3D] = []
	var result := _get_raycast_result(mouse_pos)
	var collider: Object = result.get("collider")

	var unit := collider as CharacterBody3D
	if unit != null:
		if adding and MultiPlayerManager.is_local_owner(unit):
			var units := _own_selection()
			if unit in units:
				units.erase(unit)
			else:
				units.append(unit)
			_select(units)
		else:
			_select([unit] as Array[CharacterBody3D])
		return
	if adding:
		return # a missed Shift-click should not throw the group away

	# Resource nodes share the building panel so remaining stock can be inspected.
	var building := _resolve_building_from_collider(collider)
	if building == null:
		building = _resolve_resource_node_from_collider(collider)
	_select(nothing, building)


func _handle_foundation_placement(mouse_pos: Vector2) -> void:
	var builder := _fp_unit if _fp_mode and _fp_unit != null else selected_unit
	if builder == null or not MultiPlayerManager.is_local_owner(builder):
		cancel_building_placement()
		return
	var result = _get_raycast_result(mouse_pos)
	if result.is_empty():
		return
	var problem := SimulationManager.get_placement_problem(_placing_building_id, result.position)
	if problem != "":
		get_tree().call_group("player_hud", "notify", problem.left(1).to_upper() + problem.substr(1))
		return # ghost is red: keep it active so another spot can be picked

	var cmd = {
		"unit_id": str(builder.name),
		"type": "PLACE_FOUNDATION",
		"building_type": _placing_building_id,
		"target": result.position,
	}
	_send_command(cmd)
	cancel_building_placement()


# Right-click: every selected unit that can do the job does it, the rest walk there.
func _handle_movement(mouse_pos: Vector2) -> void:
	var movers := _own_selection()
	if movers.is_empty():
		return
	var result := _get_raycast_result(mouse_pos)
	if result.is_empty():
		return

	var enemy := result.collider as CharacterBody3D
	if enemy != null and not MultiPlayerManager.is_local_owner(enemy):
		_send_group_command(movers, {"type": "ATTACK", "target_id": str(enemy.name)})
		return

	var workers: Array[CharacterBody3D] = []
	var others: Array[CharacterBody3D] = []
	var building := _resolve_building_from_collider(result.collider)
	if building != null and not MultiPlayerManager.is_local_owner(building):
		_send_group_command(movers, {"type": "ATTACK", "target_id": str(building.name)})
		return
	var resource_node := _resolve_resource_node_from_collider(result.collider)
	if building != null and building.is_complete and SimulationManager.is_farm(building):
		resource_node = building
	for unit in movers:
		var can_work := _can_villager_build(unit, building) \
			or (resource_node != null and str(unit.unit_type) == "villager")
		(workers if can_work else others).append(unit)

	if resource_node != null:
		_send_group_command(workers, {"type": "GATHER", "node_id": str(resource_node.name)})
	else:
		_send_group_command(workers, {"type": "BUILD", "building_id": str(building.name) if building != null else ""})
	_send_group_command(others, {"type": "MOVE", "target": result.position})


# One command for the whole group, so every peer plans the same formation on one tick.
func _send_group_command(units: Array[CharacterBody3D], cmd: Dictionary) -> void:
	if units.is_empty():
		return
	cmd["unit_ids"] = units.map(func(unit): return str(unit.name))
	_send_command(cmd)


func _resolve_resource_node_from_collider(collider: Object) -> Node:
	var node := collider as Node
	while node != null:
		if node.is_in_group("resource_nodes"):
			return node
		node = node.get_parent()
	return null


func _can_villager_build(unit: Node, building: Node) -> bool:
	if unit == null or building == null:
		return false
	if str(unit.unit_type) != "villager":
		return false
	if bool(building.is_complete):
		return false

	var owner_peer := int(unit.owner_id) if int(unit.owner_id) != 0 else unit.get_multiplayer_authority()
	return int(building.owner_id) == owner_peer


func _resolve_building_from_collider(collider: Object) -> Node:
	var node := collider as Node
	while node != null:
		if node.is_in_group("buildings"):
			return node
		node = node.get_parent()
	return null


# Routes through RPC when networked; calls locally when offline.
func _send_command(cmd: Dictionary) -> void:
	if not MultiPlayerManager.is_network_active():
		SimulationManager.server_receive_command(cmd)
	else:
		SimulationManager.server_receive_command.rpc(cmd)


# Change the return type from Vector3 to Dictionary (or Variant)
func _get_raycast_result(mouse_pos: Vector2) -> Dictionary:
	var space_state = get_world_3d().direct_space_state
	var from = project_ray_origin(mouse_pos)
	var to = from + project_ray_normal(mouse_pos) * 1000.0

	var query = PhysicsRayQueryParameters3D.create(from, to)
	var result = space_state.intersect_ray(query)

	# Return the whole dict so we can see WHAT we hit, not just WHERE
	if result:
		return result
	return {}
