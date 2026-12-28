extends Node3D

const UNIT_SCENE := preload("res://src/Units/Unit.tscn")


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	SimulationManager.register_units_container(self)
	if MultiPlayerManager.is_network_active() or not SaveGames.pending.is_empty():
		# Every army, the host's included, arrives with SimulationManager.begin_match, or
		# with the saved match.
		var placeholder := get_node_or_null("Unit")
		if placeholder != null:
			remove_child(placeholder)
			placeholder.queue_free()
	else:
		SimulationManager.register_player(1)
		_setup_host_starting_army()
	if get_tree().current_scene and get_tree().current_scene.scene_file_path == MultiPlayerManager.MAIN_SCENE:
		MultiPlayerManager.on_main_scene_ready()


func _setup_host_starting_army() -> void:
	var civ_id := MultiPlayerManager.get_civilization_for_peer(1)
	var starting: Array = CivilizationCatalog.get_starting_units(civ_id)
	var base_pos := Vector3(0, 3, 0)
	var existing := get_node_or_null("Unit")

	for i in starting.size():
		var unit_type := str(starting[i])
		var unit_name := "1_%s" % unit_type
		var unit: Node3D
		if i == 0 and existing != null:
			unit = existing
		else:
			unit = UNIT_SCENE.instantiate()
			add_child(unit)

		unit.name = unit_name
		unit.owner_id = 1
		unit.set_multiplayer_authority(1)
		unit.position = base_pos + Vector3(float(i) * 1.8, 0.0, 0.0)
		if unit.has_method("apply_unit_definition"):
			unit.apply_unit_definition(civ_id, unit_type)
		elif unit.has_method("apply_civilization"):
			unit.apply_civilization(civ_id)
