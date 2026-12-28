extends Node3D

# Visual side of a unit: the character from the active model pack, held gear, an optional
# mount, team colours and health bar. Purely cosmetic; unit.gd tells it what to show.

const BLEND_SEC := 0.15

# What a unit can be seen doing. Model packs map these to the clips in their files.
const CLIP_IDLE := "idle"
const CLIP_RUN := "run"
const CLIP_WALK := "walk"
const CLIP_CHOP := "chop"
const CLIP_ATTACK := "attack"
const CLIP_PICK := "pick"
const CLIP_HIT := "hit"
const CLIP_DEATH := "death"
const WALK_BELOW := 2.2 # metres per second
const WALK_CLIP_SPEED := 1.6
const LOOPING_CLIPS := [CLIP_IDLE, CLIP_RUN, CLIP_WALK, CLIP_CHOP, CLIP_PICK]

# Bones that keep the riding pose while the upper body swings a weapon.
const RIDING_BONES := ["hips", "leg", "foot", "toe", "knee", "heel"]
const RIDE_LIBRARY := "ride"

# Team colours, matching the blue and red buildings.
const CLOTH_SHADER := preload("res://src/Units/team_cloth.gdshader")
const OWN_HUE := 0.59
const ENEMY_HUE := 0.0
static var _cloth_materials: Dictionary = {} # shared by all units with the same look

const HEALTH_BAR_SCRIPT := preload("res://src/UI/health_bar_3d.gd")
var _character: Node3D = null
var _anim: AnimationPlayer = null
var _clips: Dictionary = {}
var _run_speed := 5.0

var _mount: Node3D = null
var _mount_anim: AnimationPlayer = null
var _mount_clips: Dictionary = {}
var _mount_run_speed := 7.0
var _mount_skeleton: Skeleton3D = null
var _seat := Vector3.ZERO
var _seat_bone := -1
var _seat_rest_height := 0.0

var _health_bar: MeshInstance3D = null
var _health_ratio := 1.0
var _selected := false
var _one_shot_left := 0.0
var _dead := false


func setup(unit_type: String, own: bool) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_dead = false
	_one_shot_left = 0.0
	_mount = null
	_mount_anim = null

	var entry := ModelPacks.get_entry("units", unit_type)
	_character = _add_model(entry)
	_run_speed = ModelPacks.number(entry, "run_speed", 5.0)
	_clips = ModelPacks.dictionary(entry, "clips")
	_anim = _character.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_equip(entry)
	_paint_cloth(entry, OWN_HUE if own else ENEMY_HUE)
	_loop_clips(_anim, _clips)
	if entry.get("mount") is Dictionary:
		_add_mount(entry["mount"])

	_build_health_bar(ModelPacks.number(entry, "bar_height", 2.3))
	set_selected(_selected)
	set_health_ratio(_health_ratio)
	show_activity(CLIP_IDLE)


func _process(delta: float) -> void:
	_one_shot_left = maxf(0.0, _one_shot_left - delta)
	if _mount != null and not _dead:
		_character.position = _seat + Vector3.UP * _get_seat_bob()


# Continuous state. A one-shot (swing, flinch) finishes first unless the unit is running;
# a rider can do both at once.
func show_activity(clip: String, ground_speed: float = 0.0) -> void:
	if _dead:
		return
	var running := clip == CLIP_RUN
	if running and _mount == null and ground_speed < WALK_BELOW and _clips.has(CLIP_WALK):
		_one_shot_left = 0.0
		_play(_anim, _clips, CLIP_WALK, ground_speed / WALK_CLIP_SPEED)
		return
	if _mount != null:
		_play(_mount_anim, _mount_clips, clip if running else CLIP_IDLE, clampf(ground_speed / _mount_run_speed, 0.5, 1.6) if running else 1.0)
		if _one_shot_left <= 0.0:
			_play(_anim, _clips, CLIP_IDLE)
		return
	if _one_shot_left > 0.0 and not running:
		return
	_one_shot_left = 0.0
	_play(_anim, _clips, clip, clampf(ground_speed / _run_speed, 0.5, 1.6) if running else 1.0)


# Plays once, stretched to fit `duration` so the clip lines up with the simulation.
func play_once(clip: String, duration: float) -> void:
	var clip_name := str(_clips.get(clip, ""))
	if _dead or _anim == null or not _anim.has_animation(clip_name):
		return
	_anim.stop(true)
	_anim.speed_scale = _anim.get_animation(clip_name).length / maxf(duration, 0.05)
	_anim.play(clip_name, BLEND_SEC)
	_one_shot_left = duration


func play_death() -> void:
	_dead = true
	_health_bar.visible = false
	_play(_anim, _clips, CLIP_DEATH)
	if _mount != null:
		_play(_mount_anim, _mount_clips, CLIP_DEATH)
		var fall := create_tween()
		fall.tween_property(_character, "position", Vector3(0.9, 0.0, 0.0), 0.45).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)


# Name of the clip in the model file, as mapped by the pack.
func current_clip() -> String:
	return _anim.current_animation if _anim != null else ""


func set_selected(selected: bool) -> void:
	_selected = selected
	_refresh_health_bar()


func set_health_ratio(ratio: float) -> void:
	_health_ratio = ratio
	_refresh_health_bar()


func _play(player: AnimationPlayer, clips: Dictionary, clip: String, speed := 1.0) -> void:
	var clip_name := str(clips.get(clip, ""))
	if player == null or not player.has_animation(clip_name):
		return
	if player.current_animation != clip_name:
		player.play(clip_name, BLEND_SEC)
	player.speed_scale = speed


func _add_model(entry: Dictionary) -> Node3D:
	var model := ModelPacks.instantiate(entry.get("model", ""))
	if model == null:
		model = Node3D.new()
	model.scale *= ModelPacks.number(entry, "scale", 1.0)
	model.rotation_degrees.y = ModelPacks.number(entry, "turn", 180.0) # units face -Z
	add_child(model)
	return model


func _loop_clips(player: AnimationPlayer, clips: Dictionary) -> void:
	if player == null:
		return
	for clip in LOOPING_CLIPS:
		if player.has_animation(str(clips.get(clip, ""))):
			player.get_animation(str(clips[clip])).loop_mode = Animation.LOOP_LINEAR


func _equip(entry: Dictionary) -> void:
	if entry.get("show") is Array:
		for mesh in _character.find_children("*", "MeshInstance3D", true, false):
			mesh.visible = entry["show"].any(func(pattern): return str(mesh.name).match(str(pattern)))
	var hold := ModelPacks.dictionary(entry, "hold")
	if not hold.is_empty():
		var hand := _character.find_child(str(hold.get("bone", "")), true, false)
		var item := ModelPacks.instantiate(hold.get("model", ""))
		if hand != null and item != null:
			hand.add_child(item)


func _paint_cloth(entry: Dictionary, team_hue: float) -> void:
	var parts: Array = entry["team_parts"] if entry.get("team_parts") is Array else []
	if parts.is_empty() and not entry.has("cloth_hue"):
		return
	for mesh in _character.find_children("*", "MeshInstance3D", true, false):
		var whole := parts.any(func(pattern): return str(mesh.name).match(str(pattern)))
		if mesh.mesh == null or not (whole or entry.has("cloth_hue")):
			continue
		for surface in mesh.mesh.get_surface_count():
			var source := mesh.get_active_material(surface) as BaseMaterial3D
			if source == null or source.albedo_texture == null:
				continue
			var key := [source, team_hue, whole]
			if not _cloth_materials.has(key):
				var material := ShaderMaterial.new()
				material.shader = CLOTH_SHADER
				material.set_shader_parameter("albedo_texture", source.albedo_texture)
				material.set_shader_parameter("albedo", source.albedo_color)
				material.set_shader_parameter("roughness", source.roughness)
				material.set_shader_parameter("cloth_hue", ModelPacks.number(entry, "cloth_hue", 0.0) / 360.0)
				material.set_shader_parameter("team_hue", team_hue)
				material.set_shader_parameter("paint_all", whole)
				_cloth_materials[key] = material
			mesh.set_surface_override_material(surface, _cloth_materials[key])


# --- Riding ---

func _add_mount(entry: Dictionary) -> void:
	_mount = _add_model(entry)
	_mount_anim = _mount.find_child("AnimationPlayer", true, false) as AnimationPlayer
	_mount_clips = ModelPacks.dictionary(entry, "clips")
	_mount_run_speed = ModelPacks.number(entry, "run_speed", 7.0)
	_loop_clips(_mount_anim, _mount_clips)

	_seat = ModelPacks.vector(entry, "seat")
	_character.position = _seat
	_mount_skeleton = _mount.find_child("Skeleton3D", true, false) as Skeleton3D
	_seat_bone = _mount_skeleton.find_bone(str(entry.get("seat_bone", ""))) if _mount_skeleton != null else -1
	if _seat_bone >= 0:
		_seat_rest_height = _get_bone_height(_mount_skeleton.get_bone_global_rest(_seat_bone))
	_build_riding_clips(str(entry.get("ride_clip", "")), ModelPacks.number(entry, "leg_spread", 0.0))


# The rider follows the horse's back up and down.
func _get_seat_bob() -> float:
	if _seat_bone < 0:
		return 0.0
	return _get_bone_height(_mount_skeleton.get_bone_global_pose(_seat_bone)) - _seat_rest_height


func _get_bone_height(pose: Transform3D) -> float:
	return (global_transform.affine_inverse() * _mount_skeleton.global_transform * pose.origin).y


# Turns the character's ordinary clips into seated ones: legs from the riding pose, the rest
# from the clip. The library is shared by all riders of the same model.
func _build_riding_clips(ride_clip: String, leg_spread: float) -> void:
	if _anim == null or not _anim.has_animation(ride_clip):
		return
	_clips = _clips.duplicate()
	if not _anim.has_animation_library(RIDE_LIBRARY):
		var pose := _anim.get_animation(ride_clip)
		var library := AnimationLibrary.new()
		var idle := pose.duplicate() as Animation
		idle.loop_mode = Animation.LOOP_LINEAR
		_spread_legs(idle, leg_spread)
		library.add_animation(CLIP_IDLE, idle)
		for clip in [CLIP_ATTACK, CLIP_HIT]:
			if not _anim.has_animation(str(_clips.get(clip, ""))):
				continue
			var seated := _anim.get_animation(str(_clips[clip])).duplicate() as Animation
			for track in range(seated.get_track_count() - 1, -1, -1):
				if _is_riding_track(seated, track):
					seated.remove_track(track)
			for track in pose.get_track_count():
				if _is_riding_track(pose, track):
					pose.copy_track(track, seated)
			_spread_legs(seated, leg_spread)
			library.add_animation(clip, seated)
		_anim.add_animation_library(RIDE_LIBRARY, library)
	for clip in [CLIP_IDLE, CLIP_ATTACK, CLIP_HIT]:
		if _anim.has_animation(RIDE_LIBRARY + "/" + clip):
			_clips[clip] = RIDE_LIBRARY + "/" + clip


func _is_riding_track(animation: Animation, track: int) -> bool:
	var bone := str(animation.track_get_path(track).get_concatenated_subnames()).to_lower()
	return RIDING_BONES.any(func(part): return bone.contains(part))


# Chair pose to saddle pose: swing the thighs outwards around the direction of travel.
func _spread_legs(animation: Animation, degrees: float) -> void:
	for track in animation.get_track_count():
		var bone := str(animation.track_get_path(track).get_concatenated_subnames()).to_lower()
		if not bone.begins_with("upperleg") or animation.track_get_type(track) != Animation.TYPE_ROTATION_3D:
			continue
		var side := 1.0 if bone.ends_with("l") else -1.0
		var swing := Quaternion(Vector3.UP, deg_to_rad(degrees) * side)
		for key in animation.track_get_key_count(track):
			animation.track_set_key_value(track, key, swing * animation.track_get_key_value(track, key))


# --- Health bar ---

func _build_health_bar(height: float) -> void:
	_health_bar = HEALTH_BAR_SCRIPT.new()
	_health_bar.position.y = height
	add_child(_health_bar)


func _refresh_health_bar() -> void:
	if _health_bar == null:
		return
	_health_bar.visible = not _dead and (_selected or _health_ratio < 0.999)
	_health_bar.set_ratio(_health_ratio)
