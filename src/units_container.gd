extends Node3D


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	SimulationManager.register_units_container(self)
	# The scene-placed unit is the host's unit (peer 1)
	var host_unit = get_node_or_null("Unit")
	if host_unit:
		host_unit.name = "1"
		host_unit.owner_id = 1
		host_unit.set_multiplayer_authority(1)
	if get_tree().current_scene and get_tree().current_scene.scene_file_path == MultiPlayerManager.MAIN_SCENE:
		MultiPlayerManager.on_main_scene_ready()
