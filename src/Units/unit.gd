extends CharacterBody3D

# Player-owned unit: movement is driven by SimulationManager's deterministic tick,
# not _physics_process. Visuals (walk animation) run locally from synced velocity.

const DEFAULT_MOVE_SPEED = 5.0
const GRAVITY = 9.8

const UNIT_TYPE_VILLAGER := "villager"
const UNIT_TYPE_INFANTRY := "infantry"

@export var owner_id: int
@export var civilization_id: String = "iron_kingdom"
@export var unit_type: String = UNIT_TYPE_VILLAGER

# --- AoE-style vitals (shown in the bottom HUD when selected) ---
@export var unit_display_name: String = "Villager"
@export var max_health: float = 40.0
@export var health: float = 40.0
@export var attack_damage: float = 3.0
@export var armor: float = 0.0
@export var pierce_armor: float = 0.0
@export var attack_range: float = 0.0
@export var move_speed: float = DEFAULT_MOVE_SPEED
@export var unit_class: String = "Civilian"

@onready var navigation_agent: NavigationAgent3D = $NavigationAgent3D
@onready var visuals: Node3D = $visuals
@onready var body_mesh: MeshInstance3D = $visuals/MeshInstance3D
@onready var direction_mesh: MeshInstance3D = $visuals/MeshInstance3D2
@onready var villager_model: Node3D = $visuals/Walking
@onready var nav_agent = $NavigationAgent3D

var target_position: Vector3
var grid_speed: float = 0.5 # Legacy; unused by current nav-based movement.

# Procedural meshes spawned at runtime for infantry role markers (spear / shield).
var _role_marker: MeshInstance3D = null
var _secondary_marker: MeshInstance3D = null

# --- Walk animation (Walking.fbx under visuals/Walking) ---
var _anim_player: AnimationPlayer = null
var _walk_anim_name: String = ""
var _is_playing_walk: bool = false
const WALK_ANIM_SPEED_THRESHOLD := 0.15

# --- Construction ---
# Build jobs come from explicit orders only (right-click building → BUILD, or PLACE_FOUNDATION).
var _build_target: Node3D = null
const BUILD_TOUCH_DISTANCE := 1.5 # metres from building edge to finish construction


func _ready():
	add_to_group("units") # SimulationManager calls deterministic_update on this group
	health = max_health
	_setup_walk_animation()
	_apply_role_visuals()
	call_deferred("_setup_navigation_agent")


func _setup_navigation_agent():
	await get_tree().physics_frame # nav map must exist before the agent can path
	nav_agent.set_velocity(Vector3.ZERO)


func _setup_walk_animation() -> void:
	if villager_model == null:
		return
	_anim_player = villager_model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if _anim_player == null:
		push_warning("Unit: no AnimationPlayer found under visuals/Walking")
		return

	var anim_names := _anim_player.get_animation_list()
	if anim_names.is_empty():
		push_warning("Unit: AnimationPlayer has no animations")
		return

	var source_anim_name := ""
	for anim_name in anim_names:
		if "walk" in String(anim_name).to_lower():
			source_anim_name = anim_name
			break
	if source_anim_name == "":
		source_anim_name = anim_names[0]

	_walk_anim_name = _prepare_in_place_walk_animation(source_anim_name)
	if _walk_anim_name == "":
		_walk_anim_name = source_anim_name

	# Sim tick is ~5 ms; advance animation on render frames so the cycle stays smooth.
	_anim_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE


# FBX imports are read-only — duplicate the clip, strip root motion, store in a local library.
func _prepare_in_place_walk_animation(anim_name: String) -> String:
	var source := _anim_player.get_animation(anim_name)
	if source == null:
		return ""

	var anim: Animation = source.duplicate(true) as Animation
	anim.loop_mode = Animation.LOOP_LINEAR
	_strip_root_motion(anim)

	const LOCAL_LIBRARY := "unit"
	const LOCAL_CLIP := "walk"
	var local_path := "%s/%s" % [LOCAL_LIBRARY, LOCAL_CLIP]

	if _anim_player.has_animation_library(LOCAL_LIBRARY):
		_anim_player.remove_animation_library(LOCAL_LIBRARY)

	var library := AnimationLibrary.new()
	library.add_animation(LOCAL_CLIP, anim)
	_anim_player.add_animation_library(LOCAL_LIBRARY, library)
	return local_path


# CharacterBody3D owns world movement; zero horizontal bone drift so loops don't snap.
func _strip_root_motion(anim: Animation) -> void:
	for track_idx in range(anim.get_track_count()):
		if anim.track_get_type(track_idx) != Animation.TYPE_POSITION_3D:
			continue
		for key_idx in range(anim.track_get_key_count(track_idx)):
			var pos: Vector3 = anim.track_get_key_value(track_idx, key_idx)
			anim.track_set_key_value(track_idx, key_idx, Vector3(0.0, pos.y, 0.0))


func _update_walk_animation() -> void:
	if _anim_player == null or _walk_anim_name == "" or not villager_model.visible:
		return

	var horizontal_speed := Vector3(velocity.x, 0.0, velocity.z).length()
	var should_walk := horizontal_speed > WALK_ANIM_SPEED_THRESHOLD \
		and not navigation_agent.is_navigation_finished()

	if should_walk:
		var anim_base := move_speed if move_speed > 0.0 else DEFAULT_MOVE_SPEED
		_anim_player.speed_scale = clampf(horizontal_speed / anim_base, 0.6, 1.4)
		if not _is_playing_walk or _anim_player.current_animation != _walk_anim_name:
			_anim_player.play(_walk_anim_name)
			_is_playing_walk = true
	elif _is_playing_walk:
		_anim_player.stop(true) # keep_state avoids bind-pose pop when stopping
		_is_playing_walk = false


# Called once per simulation tick on every peer — must stay deterministic.
func deterministic_update(tick_delta: float):
	navigation_agent.set_velocity(velocity)

	var move_velocity = Vector3.ZERO
	if not navigation_agent.is_navigation_finished():
		var next_p = navigation_agent.get_next_path_position()
		var dir = global_position.direction_to(next_p)
		move_velocity = Vector3(dir.x, 0, dir.z) * move_speed
		handle_rotation(tick_delta)

	if not is_on_floor():
		velocity.y -= GRAVITY * tick_delta
	else:
		velocity.y = -0.1 # small downward bias keeps is_on_floor() stable

	velocity.x = move_velocity.x
	velocity.z = move_velocity.z
	move_and_slide()

	_update_walk_animation() # visual only; not part of sim state
	_try_complete_build()


# Standard move order — clears any build job so the villager is free to go elsewhere.
func set_movement_target(target: Vector3):
	_build_target = null
	nav_agent.target_position = target


# Sent after PLACE_FOUNDATION or BUILD commands — path to the building shell, not its centre.
func assign_build_task(building: Node3D) -> void:
	_build_target = building
	if building != null and is_instance_valid(building):
		if building.has_method("get_approach_position"):
			nav_agent.target_position = building.get_approach_position(global_position)
		else:
			nav_agent.target_position = building.global_position


func _get_unit_owner_peer() -> int:
	if owner_id != 0:
		return owner_id
	return get_multiplayer_authority()


func _is_owned_incomplete_foundation(building: Node) -> bool:
	if building == null or not is_instance_valid(building):
		return false
	if not ("is_complete" in building) or bool(building.is_complete):
		return false
	if not ("owner_id" in building):
		return false
	return int(building.owner_id) == _get_unit_owner_peer()


# Horizontal distance from a world point to the building's outer footprint (not its pivot).
func _distance_to_building_edge(building: Node3D, world_pos: Vector3) -> float:
	if building.has_method("distance_from_edge"):
		return float(building.distance_from_edge(world_pos))

	var center: Vector3 = building.global_position
	if building.has_method("get_touch_position"):
		center = building.get_touch_position()
	var to_center: Vector3 = center - world_pos
	to_center.y = 0.0
	var radius := 0.0
	if building.has_method("get_horizontal_radius"):
		radius = building.get_horizontal_radius()
	return maxf(0.0, to_center.length() - radius)


# Finish construction only for an explicitly assigned target (BUILD / PLACE_FOUNDATION).
func _try_complete_build() -> void:
	if unit_type != UNIT_TYPE_VILLAGER:
		return

	var building := _build_target
	if building == null or not is_instance_valid(building) or not _is_owned_incomplete_foundation(building):
		_build_target = null
		return

	if _distance_to_building_edge(building, global_position) > BUILD_TOUCH_DISTANCE:
		return

	if building.has_method("complete_construction"):
		building.complete_construction()
	_build_target = null
	nav_agent.target_position = global_position


func apply_damage(amount: float) -> void:
	health = clampf(health - amount, 0.0, max_health)


func get_health_ratio() -> float:
	if max_health <= 0.0:
		return 0.0
	return health / max_health


func get_vitals() -> Dictionary:
	return {
		"name": unit_display_name,
		"class": unit_class,
		"health": health,
		"max_health": max_health,
		"attack": attack_damage,
		"armor": armor,
		"pierce_armor": pierce_armor,
		"attack_range": attack_range,
		"move_speed": move_speed,
		"owner_id": owner_id,
		"civilization_id": civilization_id,
		"civilization": CivilizationCatalog.get_display_name(civilization_id),
		"unit_type": unit_type,
		"can_build": unit_type == UNIT_TYPE_VILLAGER,
	}


func get_buildable_buildings() -> Array:
	if unit_type != UNIT_TYPE_VILLAGER:
		return []
	var owner_peer := owner_id if owner_id != 0 else get_multiplayer_authority()
	return BuildingCatalog.get_buildable_for_civ(civilization_id, unit_type, owner_peer)


func apply_unit_definition(civ_id: String, type_id: String) -> void:
	civilization_id = civ_id
	unit_type = type_id if type_id != "" else UNIT_TYPE_VILLAGER
	var stats := CivilizationCatalog.get_unit_stats(civ_id, unit_type)
	unit_display_name = str(stats.get("unit_display_name", unit_display_name))
	unit_class = str(stats.get("unit_class", unit_class))
	max_health = float(stats.get("max_health", max_health))
	attack_damage = float(stats.get("attack_damage", attack_damage))
	armor = float(stats.get("armor", armor))
	pierce_armor = float(stats.get("pierce_armor", pierce_armor))
	attack_range = float(stats.get("attack_range", attack_range))
	move_speed = float(stats.get("move_speed", DEFAULT_MOVE_SPEED))
	health = max_health
	_apply_role_visuals()


func apply_civilization(civ_id: String) -> void:
	apply_unit_definition(civ_id, unit_type)


func _apply_role_visuals() -> void:
	if visuals == null:
		return
	_clear_role_markers()

	var is_infantry := unit_type == UNIT_TYPE_INFANTRY

	if villager_model:
		villager_model.visible = not is_infantry
	if body_mesh:
		body_mesh.visible = is_infantry
	if direction_mesh:
		direction_mesh.visible = is_infantry

	if body_mesh:
		var mat := StandardMaterial3D.new()
		mat.roughness = 0.85
		if is_infantry:
			mat.albedo_color = Color(0.28, 0.32, 0.4)
			body_mesh.scale = Vector3(1.15, 1.05, 1.15)
		else:
			mat.albedo_color = Color(0.55, 0.42, 0.28)
			body_mesh.scale = Vector3(1.0, 1.0, 1.0)
		body_mesh.material_override = mat

	if is_infantry:
		_build_infantry_markers()


func _clear_role_markers() -> void:
	if _role_marker and is_instance_valid(_role_marker):
		_role_marker.queue_free()
	if _secondary_marker and is_instance_valid(_secondary_marker):
		_secondary_marker.queue_free()
	_role_marker = null
	_secondary_marker = null


func _build_villager_markers() -> void:
	_role_marker = MeshInstance3D.new()
	var pole := CylinderMesh.new()
	pole.top_radius = 0.04
	pole.bottom_radius = 0.04
	pole.height = 0.9
	_role_marker.mesh = pole
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.28, 0.12)
	_role_marker.material_override = mat
	_role_marker.position = Vector3(0.35, 1.15, 0.05)
	_role_marker.rotation_degrees = Vector3(0, 0, 55)
	visuals.add_child(_role_marker)

	_secondary_marker = MeshInstance3D.new()
	var head := BoxMesh.new()
	head.size = Vector3(0.18, 0.18, 0.18)
	_secondary_marker.mesh = head
	var head_mat := StandardMaterial3D.new()
	head_mat.albedo_color = Color(0.5, 0.5, 0.52)
	_secondary_marker.material_override = head_mat
	_secondary_marker.position = Vector3(0.7, 1.4, 0.05)
	visuals.add_child(_secondary_marker)


func _build_infantry_markers() -> void:
	_role_marker = MeshInstance3D.new()
	var spear := CylinderMesh.new()
	spear.top_radius = 0.03
	spear.bottom_radius = 0.035
	spear.height = 1.6
	_role_marker.mesh = spear
	var spear_mat := StandardMaterial3D.new()
	spear_mat.albedo_color = Color(0.65, 0.65, 0.7)
	_role_marker.material_override = spear_mat
	_role_marker.position = Vector3(0.4, 1.3, 0.0)
	_role_marker.rotation_degrees = Vector3(8, 0, 12)
	visuals.add_child(_role_marker)

	var tip := MeshInstance3D.new()
	var tip_mesh := PrismMesh.new()
	tip_mesh.size = Vector3(0.12, 0.25, 0.08)
	tip.mesh = tip_mesh
	var tip_mat := StandardMaterial3D.new()
	tip_mat.albedo_color = Color(0.8, 0.82, 0.9)
	tip.material_override = tip_mat
	tip.position = Vector3(0.0, 0.9, 0.0)
	_role_marker.add_child(tip)

	_secondary_marker = MeshInstance3D.new()
	var shield := CylinderMesh.new()
	shield.top_radius = 0.28
	shield.bottom_radius = 0.28
	shield.height = 0.08
	_secondary_marker.mesh = shield
	var shield_mat := StandardMaterial3D.new()
	shield_mat.albedo_color = Color(0.35, 0.2, 0.15)
	_secondary_marker.material_override = shield_mat
	_secondary_marker.position = Vector3(-0.38, 1.05, 0.15)
	_secondary_marker.rotation_degrees = Vector3(90, 0, 25)
	visuals.add_child(_secondary_marker)


func handle_rotation(delta: float):
	var horizontal_velocity = Vector3(velocity.x, 0, velocity.z)

	if horizontal_velocity.length() > 0.1:
		var target_dir = horizontal_velocity.normalized()
		var target_basis = Basis.looking_at(target_dir)
		basis = basis.slerp(target_basis, 10.0 * delta).orthonormalized()


# Avoidance callback — only the server applies this path; clients follow synced position.
func _on_navigation_agent_3d_velocity_computed(safe_velocity: Vector3) -> void:
	if not MultiPlayerManager.is_offline_or_server():
		return

	velocity.x = safe_velocity.x
	velocity.z = safe_velocity.z
	move_and_slide()
	_update_walk_animation()
