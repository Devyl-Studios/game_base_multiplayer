extends Node

# COMMON_BUILDINGS are shared by all civs; civ uniques append via CivilizationCatalog.
# Roles drive placement rules, training, and population bonuses.

const BUILDING_TOWN_HALL := "town_hall"
const BUILDING_HOUSE := "house"
const BUILDING_STONE_WALL := "stone_wall"
const BUILDING_BARRACKS := "barracks"
const BUILDING_BLACKSMITH := "blacksmith"
const BUILDING_UNIVERSITY := "university"

const ROLE_TOWN_HALL := "town_hall"
const ROLE_HOUSE := "house"
const ROLE_WALL := "wall"
const ROLE_BARRACKS := "barracks"
const ROLE_BLACKSMITH := "blacksmith"
const ROLE_UNIVERSITY := "university"

const COMMON_BUILDINGS: Array[String] = [
	BUILDING_TOWN_HALL,
	BUILDING_HOUSE,
	BUILDING_STONE_WALL,
	BUILDING_BARRACKS,
	BUILDING_BLACKSMITH,
	BUILDING_UNIVERSITY,
]

const BUILDINGS := {
	BUILDING_TOWN_HALL: {
		"id": BUILDING_TOWN_HALL,
		"display_name": "Town Hall",
		"description": "Civic centre. Trains new villagers and soldiers.",
		"role": ROLE_TOWN_HALL,
		"mesh_path": "res://src/assets/TallBuilding01.obj",
		"texture_path": "res://src/assets/TallBuilding01.png",
		"scale": Vector3(0.8, 0.8, 0.8),
		"buildable_by": ["villager"],
		"trains": ["villager", "infantry"],
		"cost": {"wood": 100, "stone": 50},
		"health": 500.0,
		"armor": 1.0,
		"is_dropoff": true,
	},
	BUILDING_HOUSE: {
		"id": BUILDING_HOUSE,
		"display_name": "House",
		"description": "Housing for your people. Increases population cap.",
		"role": ROLE_HOUSE,
		"mesh_path": "res://src/assets/TinyBuilding01.obj",
		"texture_path": "res://src/assets/TinyBuilding01.png",
		"scale": Vector3(0.8, 0.8, 0.8),
		"buildable_by": ["villager"],
		"population_bonus": TownState.POP_PER_HOUSE,
		"requires_town_hall": true,
		"cost": {"wood": 30},
		"health": 200.0,
		"armor": 0.0,
	},
	BUILDING_STONE_WALL: {
		"id": BUILDING_STONE_WALL,
		"display_name": "Stone Wall",
		"description": "Drag to draw a freehand stone wall.",
		"role": ROLE_WALL,
		"procedural": "stone_wall",
		"wall_width": 0.55,
		"wall_height": 1.2,
		"sample_spacing": 0.35,
		"buildable_by": ["villager"],
		"requires_town_hall": true,
		"cost_per_metre": {"stone": 2},
		"health_per_metre": 40.0,
		"armor": 2.0,
	},
	# No models of their own yet: the two we have, resized and tinted.
	BUILDING_BARRACKS: {
		"id": BUILDING_BARRACKS,
		"display_name": "Barracks",
		"description": "Trains infantry and upgrades them. Needed for the Feudal Age.",
		"role": ROLE_BARRACKS,
		"mesh_path": "res://src/assets/TinyBuilding01.obj",
		"texture_path": "res://src/assets/TinyBuilding01.png",
		"scale": Vector3(1.1, 1.0, 1.1),
		"tint": Color(0.95, 0.6, 0.5),
		"buildable_by": ["villager"],
		"trains": ["infantry"],
		"requires_town_hall": true,
		"cost": {"wood": 70},
		"health": 400.0,
		"armor": 1.0,
	},
	BUILDING_BLACKSMITH: {
		"id": BUILDING_BLACKSMITH,
		"display_name": "Blacksmith",
		"description": "Improves infantry attack and armor. Needed for the Castle Age.",
		"role": ROLE_BLACKSMITH,
		"mesh_path": "res://src/assets/TinyBuilding01.obj",
		"texture_path": "res://src/assets/TinyBuilding01.png",
		"scale": Vector3(0.9, 0.9, 0.9),
		"tint": Color(0.5, 0.5, 0.55),
		"buildable_by": ["villager"],
		"requires_town_hall": true,
		"age": 1,
		"cost": {"wood": 80},
		"health": 350.0,
		"armor": 1.0,
	},
	BUILDING_UNIVERSITY: {
		"id": BUILDING_UNIVERSITY,
		"display_name": "University",
		"description": "Strengthens buildings and walls. Needed for the Imperial Age.",
		"role": ROLE_UNIVERSITY,
		"mesh_path": "res://src/assets/TallBuilding01.obj",
		"texture_path": "res://src/assets/TallBuilding01.png",
		"scale": Vector3(0.65, 0.6, 0.65),
		"tint": Color(0.6, 0.75, 1.0),
		"buildable_by": ["villager"],
		"requires_town_hall": true,
		"age": 2,
		"cost": {"wood": 100, "stone": 30},
		"health": 400.0,
		"armor": 1.0,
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


func get_role(building_id: String) -> String:
	return str(get_building(building_id).get("role", ""))


func is_wall(building_id: String) -> bool:
	return get_role(building_id) == ROLE_WALL


# XZ rectangle the building covers, relative to where it is placed.
func get_footprint(building_id: String) -> Rect2:
	var def := get_building(building_id)
	var mesh := load(str(def.get("mesh_path", ""))) as Mesh if def.has("mesh_path") else null
	if mesh == null:
		return Rect2(-0.5, -0.5, 1.0, 1.0)
	var size: Vector3 = def.get("scale", Vector3.ONE)
	var aabb := mesh.get_aabb()
	return Rect2(aabb.position.x * size.x, aabb.position.z * size.z, aabb.size.x * size.x, aabb.size.z * size.z)


# Flat price paid when the foundation is placed.
func get_cost(building_id: String) -> Dictionary:
	return get_building(building_id).get("cost", {})


# Walls are priced by drawn length, rounded up per resource.
func get_wall_cost(building_id: String, length_metres: float) -> Dictionary:
	var per_metre: Dictionary = get_building(building_id).get("cost_per_metre", {})
	var cost := {}
	for resource_id in per_metre.keys():
		cost[resource_id] = int(ceil(float(per_metre[resource_id]) * maxf(length_metres, 0.0)))
	return cost


# Villagers deposit carried resources at completed buildings flagged as drop-offs.
func is_dropoff(building_id: String) -> bool:
	return bool(get_building(building_id).get("is_dropoff", false))


# Whether this player may place this building type right now.
func can_player_place(building_id: String, owner_id: int) -> bool:
	var def := get_building(building_id)
	if def.is_empty():
		return false

	if TechState.get_age(owner_id) < int(def.get("age", 0)):
		return false
	var role := str(def.get("role", ""))
	if role == ROLE_TOWN_HALL:
		return not TownState.player_has_town_hall(owner_id)
	if bool(def.get("requires_town_hall", false)):
		return TownState.player_has_completed_town_hall(owner_id)
	return true


func get_trainable_units(building_id: String) -> Array:
	var def := get_building(building_id)
	return def.get("trains", [])


# Resolve common + civ-unique IDs, filter by unit type and placement rules.
func get_buildable_for_civ(civ_id: String, unit_type: String, owner_id: int) -> Array:
	var building_ids: Array = CivilizationCatalog.get_available_building_ids(civ_id)
	var list: Array = []
	for building_id in building_ids:
		var id := str(building_id)
		if not can_player_place(id, owner_id):
			continue
		var def: Dictionary = get_building(id)
		if def.is_empty():
			continue
		var builders: Array = def.get("buildable_by", [])
		if unit_type in builders:
			list.append(def)
	return list
