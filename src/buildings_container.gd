extends Node3D

# Holds placed foundations / completed buildings for the match.


func _ready() -> void:
	SimulationManager.register_buildings_container(self)
