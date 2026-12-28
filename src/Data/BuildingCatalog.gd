extends Node

# COMMON_BUILDINGS are shared by all civs; civ uniques append via CivilizationCatalog.
# Roles drive placement rules, training, and population bonuses.

const BUILDING_TOWN_HALL := "town_hall"
const BUILDING_HOUSE := "house"
const BUILDING_STONE_WALL := "stone_wall"
const BUILDING_BARRACKS := "barracks"
const BUILDING_BLACKSMITH := "blacksmith"
const BUILDING_UNIVERSITY := "university"
const BUILDING_FARM := "farm"
const BUILDING_ARCHERY_RANGE := "archery_range"
const BUILDING_STABLE := "stable"

const ROLE_TOWN_HALL := "town_hall"
const ROLE_HOUSE := "house"
const ROLE_WALL := "wall"
const ROLE_BARRACKS := "barracks"
const ROLE_BLACKSMITH := "blacksmith"
const ROLE_UNIVERSITY := "university"
const ROLE_FARM := "farm"
const ROLE_ARCHERY_RANGE := "archery_range"
const ROLE_STABLE := "stable"

const COMMON_BUILDINGS: Array[String] = [
	BUILDING_TOWN_HALL,
	BUILDING_HOUSE,
	BUILDING_FARM,
	BUILDING_STONE_WALL,
	BUILDING_BARRACKS,
	BUILDING_ARCHERY_RANGE,
	BUILDING_STABLE,
	BUILDING_BLACKSMITH,
	BUILDING_UNIVERSITY,
]

# size: width, height, depth in metres. It decides collision, paths and placement, so it is
# a game rule; what a building looks like is up to the model pack (see ModelPacks).
const BUILDINGS := {
	BUILDING_TOWN_HALL: {
		"id": BUILDING_TOWN_HALL,
		"display_name": "Town Hall",
		"description": "Civic centre. Trains new villagers and soldiers.",
		"role": ROLE_TOWN_HALL,
		"size": Vector3(3.4, 6.8, 3.9),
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
		"size": Vector3(1.9, 3.0, 2.4),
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
	BUILDING_BARRACKS: {
		"id": BUILDING_BARRACKS,
		"display_name": "Barracks",
		"description": "Trains infantry and upgrades them. Needed for the Feudal Age.",
		"role": ROLE_BARRACKS,
		"size": Vector3(3.2, 3.6, 3.5),
		"buildable_by": ["villager"],
		"trains": ["infantry"],
		"requires_town_hall": true,
		"cost": {"wood": 70},
		"health": 400.0,
		"armor": 1.0,
	},
	BUILDING_FARM: {
		"id": BUILDING_FARM,
		"display_name": "Farm",
		"description": "Endless food for one villager. Reseeds itself for wood when used up.",
		"role": ROLE_FARM,
		"size": Vector3(3.2, 0.4, 3.6),
		"walkable": true,
		"food": 250,
		"buildable_by": ["villager"],
		"requires_town_hall": true,
		"cost": {"wood": 30},
		"health": 100.0,
		"armor": 0.0,
	},
	BUILDING_ARCHERY_RANGE: {
		"id": BUILDING_ARCHERY_RANGE,
		"display_name": "Archery Range",
		"description": "Trains archers, who shoot over walls. Strong at a distance, weak up close.",
		"role": ROLE_ARCHERY_RANGE,
		"size": Vector3(3.3, 3.6, 3.1),
		"buildable_by": ["villager"],
		"trains": ["archer"],
		"requires_town_hall": true,
		"needs": ROLE_BARRACKS,
		"age": 1,
		"cost": {"wood": 80},
		"health": 380.0,
		"armor": 1.0,
	},
	BUILDING_STABLE: {
		"id": BUILDING_STABLE,
		"display_name": "Stable",
		"description": "Trains cavalry: fast, hard to shoot, beaten by infantry.",
		"role": ROLE_STABLE,
		"size": Vector3(4.6, 2.4, 3.2),
		"buildable_by": ["villager"],
		"trains": ["cavalry"],
		"requires_town_hall": true,
		"needs": ROLE_BARRACKS,
		"age": 1,
		"cost": {"wood": 80},
		"health": 380.0,
		"armor": 1.0,
	},
	BUILDING_BLACKSMITH: {
		"id": BUILDING_BLACKSMITH,
		"display_name": "Blacksmith",
		"description": "Better weapons and armor for every soldier. Needed for the Castle Age.",
		"role": ROLE_BLACKSMITH,
		"size": Vector3(3.0, 2.3, 2.9),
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
		"size": Vector3(2.7, 4.3, 3.0),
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


func get_size(building_id: String) -> Vector3:
	return get_building(building_id).get("size", Vector3.ONE)


# Units walk over it: no collision with them and no detour in their paths.
func is_walkable(building_id: String) -> bool:
	return bool(get_building(building_id).get("walkable", false))


# XZ rectangle the building covers, relative to where it is placed.
func get_footprint(building_id: String) -> Rect2:
	var size := get_size(building_id)
	return Rect2(-size.x * 0.5, -size.z * 0.5, size.x, size.z)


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
	return get_place_problem(building_id, owner_id) == ""


# What this player still needs before placing it (price aside), or "".
func get_place_problem(building_id: String, owner_id: int) -> String:
	var def := get_building(building_id)
	if def.is_empty():
		return "Not available"
	if str(def.get("role", "")) == ROLE_TOWN_HALL:
		return "You already have one" if TownState.player_has_town_hall(owner_id) else ""
	if bool(def.get("requires_town_hall", false)) and not TownState.player_has_completed_town_hall(owner_id):
		return "Needs a finished Town Hall"
	if TechState.get_age(owner_id) < int(def.get("age", 0)):
		return "Needs %s" % TechCatalog.AGE_NAMES[def["age"]]
	if def.has("needs") and TownState.count_completed_buildings(owner_id, def["needs"]) == 0:
		return "Needs a %s" % str(def["needs"]).capitalize()
	return ""


func get_trainable_units(building_id: String) -> Array:
	var def := get_building(building_id)
	return def.get("trains", [])


# Everything this unit type could ever build, whether or not the player can place it yet
# (see get_place_problem). A second town hall is left out: that is never possible.
func get_buildable_for_civ(civ_id: String, unit_type: String, owner_id: int) -> Array:
	var list: Array = []
	for building_id in CivilizationCatalog.get_available_building_ids(civ_id):
		var def: Dictionary = get_building(str(building_id))
		if def.is_empty() or unit_type not in def.get("buildable_by", []):
			continue
		if def["role"] == ROLE_TOWN_HALL and TownState.player_has_town_hall(owner_id):
			continue
		list.append(def)
	return list
