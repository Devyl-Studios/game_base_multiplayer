extends Node

# Catalog of structures villagers can place as foundations and finish by touching.
# COMMON_BUILDINGS are available to every civilization; civ-specific IDs live in CivilizationCatalog.

const BUILDING_TALL_01 := "tall_building_01"

# Shared across all empires — consulted before any civilization-unique building IDs.
const COMMON_BUILDINGS: Array[String] = [
	BUILDING_TALL_01,
]

const BUILDINGS := {
	BUILDING_TALL_01: {
		"id": BUILDING_TALL_01,
		"display_name": "Tall Building",
		"description": "A tall civic structure.",
		"mesh_path": "res://src/assets/TallBuilding01.obj",
		"texture_path": "res://src/assets/TallBuilding01.png",
		"scale": Vector3(0.8, 0.8, 0.8),
		"buildable_by": ["villager"],
	},
}


func get_ids() -> Array:
	return BUILDINGS.keys()


func get_common_building_ids() -> Array:
	return COMMON_BUILDINGS.duplicate()


func get_building(building_id: String) -> Dictionary:
	if BUILDINGS.has(building_id):
		return BUILDINGS[building_id]
	return {}


func get_display_name(building_id: String) -> String:
	return str(get_building(building_id).get("display_name", "Building"))


# Resolve common + civ-unique IDs, then return defs this unit type can place.
func get_buildable_for_civ(civ_id: String, unit_type: String) -> Array:
	var building_ids: Array = CivilizationCatalog.get_available_building_ids(civ_id)
	var list: Array = []
	for building_id in building_ids:
		var def: Dictionary = get_building(str(building_id))
		if def.is_empty():
			continue
		var builders: Array = def.get("buildable_by", [])
		if unit_type in builders:
			list.append(def)
	return list


# Structures a given unit type can place (all civs — prefer get_buildable_for_civ).
func get_buildable_for_unit(unit_type: String) -> Array:
	var list: Array = []
	for building_id in BUILDINGS.keys():
		var def: Dictionary = BUILDINGS[building_id]
		var builders: Array = def.get("buildable_by", [])
		if unit_type in builders:
			list.append(def)
	list.sort_custom(func(a, b): return str(a.get("display_name", "")) < str(b.get("display_name", "")))
	return list
