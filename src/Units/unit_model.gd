extends Node3D

# Visual side of a unit: rigged low-poly character (KayKit Adventurers, CC0), held gear,
# team ring and health bar. Purely cosmetic; unit.gd tells it what to show.

const CHARACTER_DIR := "res://src/assets/characters/"
const MODEL_SCALE := 0.85
const BLEND_SEC := 0.15
# Ground speed at which Running_A looks right at normal playback speed.
const RUN_CLIP_SPEED := 5.0

# "gear" lists the held items to keep; every other item in the character file is hidden.
const MODELS := {
	"villager": {
		"scene": "Rogue.glb",
		"gear": [],
		"hold": "axe_1handed.gltf",
	},
	"infantry": {
		"scene": "Knight.glb",
		"gear": ["1H_Sword", "Round_Shield", "Knight_Helmet", "Knight_Cape"],
	},
	"raider": {
		"scene": "Barbarian.glb",
		"gear": ["1H_Axe", "Barbarian_Round_Shield", "Barbarian_Hat"],
	},
}
const BODY_PARTS := ["Body", "Head", "ArmLeft", "ArmRight", "LegLeft", "LegRight"]

const CLIP_IDLE := "Idle"
const CLIP_RUN := "Running_A"
const CLIP_CHOP := "1H_Melee_Attack_Chop"
const CLIP_ATTACK := "1H_Melee_Attack_Slice_Diagonal"
const CLIP_PICK := "Interact"
const CLIP_HIT := "Hit_A"
const CLIP_DEATH := "Death_A"
const LOOPING_CLIPS := [CLIP_IDLE, CLIP_RUN, CLIP_CHOP, CLIP_PICK]

const HEALTH_BAR_SHADER := "
shader_type spatial;
render_mode unshaded, shadows_disabled, cull_disabled;
uniform float ratio = 1.0;
void vertex() {
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
}
void fragment() {
	vec3 full = mix(vec3(0.85, 0.2, 0.15), vec3(0.3, 0.8, 0.3), smoothstep(0.25, 0.65, ratio));
	ALBEDO = UV.x <= ratio ? full : vec3(0.08);
}"

var _character: Node3D = null
var _anim: AnimationPlayer = null
var _ring: MeshInstance3D = null
var _ring_material: StandardMaterial3D = null
var _team_color := Color.WHITE
var _health_bar: MeshInstance3D = null
var _health_ratio := 1.0
var _selected := false
var _one_shot_left := 0.0
var _dead := false


func setup(unit_type: String, team_color: Color) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_team_color = team_color
	_dead = false
	_one_shot_left = 0.0

	var def: Dictionary = MODELS.get(unit_type, MODELS["villager"])
	_character = (load(CHARACTER_DIR + str(def["scene"])) as PackedScene).instantiate()
	_character.scale = Vector3.ONE * MODEL_SCALE
	_character.rotation.y = PI # models face +Z, units face -Z
	add_child(_character)
	_equip(def)

	_anim = _character.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for clip in LOOPING_CLIPS:
		_anim.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_anim.play(CLIP_IDLE)

	_build_ring()
	_build_health_bar()
	set_selected(_selected)
	set_health_ratio(_health_ratio)


func _process(delta: float) -> void:
	_one_shot_left = maxf(0.0, _one_shot_left - delta)


# Continuous state. A one-shot (swing, flinch) finishes first unless the unit is running.
func show_activity(clip: String, ground_speed: float = 0.0) -> void:
	if _dead or _anim == null:
		return
	var running := clip == CLIP_RUN
	if _one_shot_left > 0.0 and not running:
		return
	_one_shot_left = 0.0
	if _anim.current_animation != clip:
		_anim.play(clip, BLEND_SEC)
	_anim.speed_scale = clampf(ground_speed / RUN_CLIP_SPEED, 0.5, 1.6) if running else 1.0


# Plays once, stretched to fit `duration` so the clip lines up with the simulation.
func play_once(clip: String, duration: float) -> void:
	if _dead or _anim == null:
		return
	_anim.stop(true)
	_anim.speed_scale = _anim.get_animation(clip).length / maxf(duration, 0.05)
	_anim.play(clip, BLEND_SEC)
	_one_shot_left = duration


func play_death() -> void:
	_dead = true
	_ring.visible = false
	_health_bar.visible = false
	_anim.speed_scale = 1.0
	_anim.play(CLIP_DEATH, BLEND_SEC)


func current_clip() -> String:
	return _anim.current_animation if _anim != null else ""


func set_selected(selected: bool) -> void:
	_selected = selected
	if _ring == null:
		return
	_ring.scale = Vector3(1.25, 1.0, 1.25) if selected else Vector3.ONE
	_ring_material.albedo_color = _team_color.lerp(Color.WHITE, 0.65) if selected else _team_color
	_refresh_health_bar()


func set_health_ratio(ratio: float) -> void:
	_health_ratio = ratio
	_refresh_health_bar()


# Lay the ring flat on whatever slope the unit is standing on.
func align_ring(world_normal: Vector3) -> void:
	if _ring == null:
		return
	var up := (global_transform.basis.inverse() * world_normal).normalized()
	_ring.quaternion = Quaternion(Vector3.UP, up)
	_ring.scale = Vector3(1.25, 1.0, 1.25) if _selected else Vector3.ONE


func _equip(def: Dictionary) -> void:
	var gear: Array = def.get("gear", [])
	for mesh in _character.find_children("*", "MeshInstance3D", true, false):
		var part := str(mesh.name)
		var is_body := BODY_PARTS.any(func(suffix): return part.ends_with("_" + suffix))
		mesh.visible = is_body or part in gear

	if def.has("hold"):
		var hand := _character.find_child("handslot_r", true, false)
		if hand != null:
			hand.add_child((load(CHARACTER_DIR + str(def["hold"])) as PackedScene).instantiate())


func _build_ring() -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = 0.48
	torus.outer_radius = 0.58
	torus.rings = 64
	torus.ring_segments = 12
	_ring_material = StandardMaterial3D.new()
	_ring_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring = MeshInstance3D.new()
	_ring.mesh = torus
	_ring.material_override = _ring_material
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.position.y = 0.06
	add_child(_ring)


func _build_health_bar() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(1.1, 0.13)
	var shader := Shader.new()
	shader.code = HEALTH_BAR_SHADER
	var mat := ShaderMaterial.new()
	mat.shader = shader
	_health_bar = MeshInstance3D.new()
	_health_bar.mesh = quad
	_health_bar.material_override = mat
	_health_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_health_bar.position.y = 2.3
	add_child(_health_bar)


func _refresh_health_bar() -> void:
	if _health_bar == null:
		return
	_health_bar.visible = not _dead and (_selected or _health_ratio < 0.999)
	(_health_bar.material_override as ShaderMaterial).set_shader_parameter("ratio", _health_ratio)
