extends Node

# Player preferences: saved in user://settings.cfg, applied at startup and on change.
# Visual only. Nothing here may influence the simulation.

const PATH := "user://settings.cfg"
const ANTI_ALIASING := [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_8X]

var model_pack := "low_poly"
var anti_aliasing := 2 # index into ANTI_ALIASING
var shadows := true
var fullscreen := false


func _ready() -> void:
	var file := ConfigFile.new()
	if file.load(PATH) == OK:
		model_pack = str(file.get_value("graphics", "model_pack", model_pack))
		anti_aliasing = clampi(int(file.get_value("graphics", "anti_aliasing", anti_aliasing)), 0, ANTI_ALIASING.size() - 1)
		shadows = bool(file.get_value("graphics", "shadows", shadows))
		fullscreen = bool(file.get_value("graphics", "fullscreen", fullscreen))
	ModelPacks.use_pack(model_pack)
	apply()


func save() -> void:
	var file := ConfigFile.new()
	for key in ["model_pack", "anti_aliasing", "shadows", "fullscreen"]:
		file.set_value("graphics", key, get(key))
	file.save(PATH)


func set_model_pack(id: String) -> void:
	model_pack = id
	ModelPacks.use_pack(id)
	save()


func apply() -> void:
	get_tree().root.msaa_3d = ANTI_ALIASING[anti_aliasing]
	get_tree().root.msaa_2d = ANTI_ALIASING[anti_aliasing]
	for light in get_tree().get_nodes_in_group("sun"):
		apply_to_light(light)
	var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	var is_fullscreen := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	if fullscreen != is_fullscreen: # leaves a maximised window alone
		DisplayServer.window_set_mode(mode)


# Called by the match scene for its sun.
func apply_to_light(light: DirectionalLight3D) -> void:
	light.add_to_group("sun")
	light.shadow_enabled = shadows
	light.directional_shadow_max_distance = 70.0
