extends MultiplayerSpawner

func _init():
	# We assign a custom callable to handle initialization
	spawn_function = _custom_spawn

func _custom_spawn(data):
	var unit_scene = preload("res://src/Units/Unit.tscn")
	var unit = unit_scene.instantiate()

	# Unique name per unit (e.g. "2_villager", "2_infantry") so multi-unit peers route correctly.
	var peer_id: int = int(data.peer_id)
	var unit_type := str(data.get("unit_type", CivilizationCatalog.UNIT_VILLAGER))
	var unit_id := str(data.get("unit_id", "%d_%s" % [peer_id, unit_type]))
	unit.name = unit_id
	unit.set_multiplayer_authority(peer_id)

	# Use 'position' instead of 'global_position'
	# This sets the coordinates relative to the "Units" container
	unit.position = data.position

	# Assign your custom owner variable
	unit.owner_id = peer_id

	# Apply civilization + role (villager / infantry) flavor.
	var civ_id := str(data.get("civ_id", CivilizationCatalog.DEFAULT_CIV_ID))
	if unit.has_method("apply_unit_definition"):
		unit.apply_unit_definition(civ_id, unit_type)
	elif unit.has_method("apply_civilization"):
		unit.apply_civilization(civ_id)

	return unit
