extends Camera3D

# 0 A.D.-style free RTS camera:
# - WASD pans relative to camera facing (not world axes)
# - Q / E raise and lower
# - Mouse wheel zooms
# - Middle-mouse drag rotates yaw (and optionally pitch with Shift)
# - Screen-edge scroll pans
# Comments keep key behaviours easy to tweak later.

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

var selected_unit: CharacterBody3D = null

# Middle-mouse drag state for free look / rotate.
var _rotating: bool = false
var _last_mouse_pos: Vector2 = Vector2.ZERO


# Push selection into every PlayerHud in the scene (one HUD per local view).
func _notify_hud() -> void:
	get_tree().call_group("player_hud", "set_selected_unit", selected_unit)


func _process(delta: float) -> void:
	_handle_keyboard_pan(delta)
	if enable_edge_scroll and not _rotating:
		_handle_edge_scroll(delta)
	_clamp_height()


func _handle_keyboard_pan(delta: float) -> void:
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
	# Zoom with mouse wheel.
	if event is InputEventMouseButton and event.pressed:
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

		# LEFT CLICK: Select a unit
		if event.button_index == MOUSE_BUTTON_LEFT:
			_handle_selection(event.position)

		# RIGHT CLICK: Move the selected unit
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_handle_movement(event.position)

	if event is InputEventMouseButton and not event.pressed:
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
	global_position.y = clampf(global_position.y, min_height, max_height)


func _handle_selection(mouse_pos: Vector2) -> void:
	var result = _get_raycast_result(mouse_pos)
	# Dictionary access: result.collider
	if not result.is_empty() and result.collider is CharacterBody3D:
		var unit_hit = result.collider
		# Own units are selectable for orders; enemies can still be inspected in the HUD.
		selected_unit = unit_hit
		if unit_hit.is_multiplayer_authority():
			print("Selected my unit: ", selected_unit.name)
		else:
			print("Inspecting enemy unit: ", selected_unit.name)
	else:
		selected_unit = null
		print("Deselected")
	_notify_hud()


func _handle_movement(mouse_pos: Vector2) -> void:
	# Only issue orders for units we actually control.
	if selected_unit == null or not selected_unit.is_multiplayer_authority():
		return
	var result = _get_raycast_result(mouse_pos)
	if not result.is_empty():
		var cmd = {
			# Node name is unique per unit (e.g. "1_villager") — peer authority is shared by many units.
			"unit_id": str(selected_unit.name),
			"type": "MOVE",
			"target": result.position
		}
		# Send to server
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
		print("Result: ", result.position, "  Unit: ", selected_unit)
		return result
	return {}
