extends MultiplayerSpawner

func _init():
	# We assign a custom callable to handle initialization
	spawn_function = _custom_spawn

func _custom_spawn(data):
	var unit_scene = preload("res://src/Units/Unit.tscn")
	var unit = unit_scene.instantiate()

	# Stable name = peer id so every machine resolves the same unit for commands.
	unit.name = str(data.peer_id)
	unit.set_multiplayer_authority(data.peer_id)
	
	# 2. Use 'position' instead of 'global_position'
	# This sets the coordinates relative to the "Units" container
	unit.position = data.position 
	
	# 3. Assign your custom owner variable
	unit.owner_id = data.peer_id
	
	return unit
	
	
