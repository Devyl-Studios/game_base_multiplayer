extends Node

# Development-era civilizations. Each fields a Villager + Infantry for now.
# Expand units / bonuses later without changing lobby sync (id stays the key).

const DEFAULT_CIV_ID := "iron_kingdom"
const UNIT_VILLAGER := "villager"
const UNIT_INFANTRY := "infantry"
const UNIT_ARCHER := "archer"
const UNIT_CAVALRY := "cavalry"
const UNIT_RAIDER := "raider" # hostile camp unit, not trainable

# Training price per unit type (shared by all civs for now).
const UNIT_COSTS := {
	UNIT_VILLAGER: {"food": 50},
	UNIT_INFANTRY: {"food": 60, "gold": 20},
	UNIT_ARCHER: {"wood": 25, "gold": 30},
	UNIT_CAVALRY: {"food": 70, "gold": 30},
}

# What sets a kind of unit apart, whatever its civilization. For the same price, infantry beats
# cavalry, cavalry beats archers and archers beat infantry.
#   attack_interval: seconds between attacks   ranged: shoots arrows instead of striking
#   bonus: extra damage by target unit type    spacing: room it takes up, in metres
#   height: of its body, for clicking          rank: place in a formation, 0 is the front
const DEFAULT_TRAITS := {
	"attack_interval": 1.3, "ranged": false, "bonus": {}, "spacing": 0.95, "height": 1.8, "rank": 0,
}
const UNIT_TRAITS := {
	UNIT_VILLAGER: {"rank": 2},
	UNIT_INFANTRY: {"bonus": {UNIT_CAVALRY: 6.0}},
	UNIT_ARCHER: {"ranged": true, "bonus": {UNIT_INFANTRY: 5.0}, "attack_interval": 1.6, "rank": 1},
	UNIT_CAVALRY: {"spacing": 1.5, "height": 2.6},
}

# id -> definition dictionary
const CIVILIZATIONS := {
	"iron_kingdom": {
		"id": "iron_kingdom",
		"name": "Iron Kingdom",
		"tagline": "Reliable builders of the old frontier.",
		"description": "A balanced developmental civilization. Steady production, no extreme strengths or weaknesses — ideal as the baseline while systems come online.",
		"strengths": ["Balanced economy", "Straightforward army"],
		"weaknesses": ["No specialty bonuses yet"],
		"starting_units": ["villager", "infantry"],
		"unique_buildings": [],
		"accent": Color(0.55, 0.55, 0.62),
	},
	"sunward_clans": {
		"id": "sunward_clans",
		"name": "Sunward Clans",
		"tagline": "Fast settlers under the open sky.",
		"description": "Mobile peoples who value speed and expansion. Planned bonuses around scout vision and villager move speed; for now they share the same basic unit kit.",
		"strengths": ["Mobility focus (planned)", "Early map control (planned)"],
		"weaknesses": ["Fragile late-game identity (WIP)"],
		"starting_units": ["villager", "infantry"],
		"unique_buildings": [],
		"accent": Color(0.9, 0.65, 0.25),
	},
	"verdant_concord": {
		"id": "verdant_concord",
		"name": "Verdant Concord",
		"tagline": "Guardians of wood, stone, and harvest.",
		"description": "A stewardship culture built around gathering and endurance. Future unique techs will lean into resources; currently they field the same basic units as everyone else.",
		"strengths": ["Resource focus (planned)", "Sustain bonuses (planned)"],
		"weaknesses": ["Military tech lag (planned)"],
		"starting_units": ["villager", "infantry"],
		"unique_buildings": [],
		"accent": Color(0.35, 0.7, 0.4),
	},
}


func get_ids() -> Array:
	return CIVILIZATIONS.keys()


func get_civ(civ_id: String) -> Dictionary:
	if CIVILIZATIONS.has(civ_id):
		return CIVILIZATIONS[civ_id]
	return CIVILIZATIONS[DEFAULT_CIV_ID]


func get_display_name(civ_id: String) -> String:
	return str(get_civ(civ_id).get("name", "Unknown"))


func is_valid(civ_id: String) -> bool:
	return CIVILIZATIONS.has(civ_id)


# Ordered list for OptionButton / ItemList population.
func get_sorted_list() -> Array:
	var list: Array = []
	for civ_id in CIVILIZATIONS.keys():
		list.append(CIVILIZATIONS[civ_id])
	list.sort_custom(func(a, b): return str(a.get("name", "")) < str(b.get("name", "")))
	return list


# Starting army for a civilization (dev: villager + infantry).
func get_starting_units(civ_id: String) -> Array:
	var civ := get_civ(civ_id)
	return civ.get("starting_units", [UNIT_VILLAGER, UNIT_INFANTRY])


# Building IDs this civilization may construct: common list first, then civ uniques.
func get_available_building_ids(civ_id: String) -> Array:
	var civ := get_civ(civ_id)
	var ordered: Array = []
	var seen: Dictionary = {}

	for building_id in BuildingCatalog.get_common_building_ids():
		var key := str(building_id)
		if seen.has(key):
			continue
		seen[key] = true
		ordered.append(key)

	for building_id in civ.get("unique_buildings", []):
		var key := str(building_id)
		if seen.has(key):
			continue
		seen[key] = true
		ordered.append(key)

	return ordered


# Stats for a specific unit type under a civilization, traits included.
func get_unit_stats(civ_id: String, unit_type: String) -> Dictionary:
	var stats := _get_base_stats(civ_id, unit_type)
	stats.merge(UNIT_TRAITS.get(unit_type, {}))
	stats.merge(DEFAULT_TRAITS)
	return stats


func get_formation_rank(unit_type: String) -> int:
	return int(UNIT_TRAITS.get(unit_type, {}).get("rank", DEFAULT_TRAITS["rank"]))


func _get_base_stats(civ_id: String, unit_type: String) -> Dictionary:
	var civ := get_civ(civ_id)
	var civ_name := str(civ.get("name", "Kingdom"))
	var accent: Color = civ.get("accent", Color.WHITE)

	if unit_type == UNIT_RAIDER:
		return {
			"unit_display_name": "Raider",
			"unit_class": "Infantry",
			"max_health": 45.0,
			"attack_damage": 6.0,
			"armor": 0.0,
			"pierce_armor": 0.0,
			"attack_range": 0.6,
			"move_speed": 4.4,
			"accent": Color(0.8, 0.25, 0.2),
		}
	if unit_type == UNIT_INFANTRY:
		return _infantry_stats(civ_id, civ_name, accent)
	if unit_type == UNIT_ARCHER:
		return _archer_stats(civ_id, accent)
	if unit_type == UNIT_CAVALRY:
		return _cavalry_stats(civ_id, accent)
	return _villager_stats(civ_id, civ_name, accent)


# civ_id is accepted so civ-specific discounts can slot in later.
func get_unit_cost(_civ_id: String, unit_type: String) -> Dictionary:
	return UNIT_COSTS.get(unit_type, {})


# Backwards-compatible alias used by older call sites.
func get_villager_stats(civ_id: String) -> Dictionary:
	return get_unit_stats(civ_id, UNIT_VILLAGER)


func _villager_stats(civ_id: String, civ_name: String, accent: Color) -> Dictionary:
	match civ_id:
		"sunward_clans":
			return {
				"unit_display_name": "%s Villager" % civ_name,
				"unit_class": "Civilian",
				"max_health": 38.0,
				"attack_damage": 3.0,
				"armor": 0.0,
				"pierce_armor": 0.0,
				"attack_range": 0.0,
				"move_speed": 5.8,
				"accent": accent,
			}
		"verdant_concord":
			return {
				"unit_display_name": "%s Villager" % civ_name,
				"unit_class": "Civilian",
				"max_health": 45.0,
				"attack_damage": 2.0,
				"armor": 1.0,
				"pierce_armor": 0.0,
				"attack_range": 0.0,
				"move_speed": 4.6,
				"accent": accent,
			}
		_:
			return {
				"unit_display_name": "%s Villager" % civ_name,
				"unit_class": "Civilian",
				"max_health": 40.0,
				"attack_damage": 3.0,
				"armor": 0.0,
				"pierce_armor": 0.0,
				"attack_range": 0.0,
				"move_speed": 5.0,
				"accent": accent,
			}


func _infantry_stats(civ_id: String, civ_name: String, accent: Color) -> Dictionary:
	match civ_id:
		"sunward_clans":
			return {
				"unit_display_name": "%s Skirmisher" % civ_name,
				"unit_class": "Infantry",
				"max_health": 55.0,
				"attack_damage": 7.0,
				"armor": 1.0,
				"pierce_armor": 0.0,
				"attack_range": 1.0,
				"move_speed": 5.5,
				"accent": accent,
			}
		"verdant_concord":
			return {
				"unit_display_name": "%s Warden" % civ_name,
				"unit_class": "Infantry",
				"max_health": 70.0,
				"attack_damage": 6.0,
				"armor": 2.0,
				"pierce_armor": 1.0,
				"attack_range": 1.0,
				"move_speed": 4.2,
				"accent": accent,
			}
		_:
			return {
				"unit_display_name": "%s Soldier" % civ_name,
				"unit_class": "Infantry",
				"max_health": 65.0,
				"attack_damage": 8.0,
				"armor": 2.0,
				"pierce_armor": 0.0,
				"attack_range": 1.0,
				"move_speed": 4.5,
				"accent": accent,
			}


# Same leanings as the infantry: Sunward quicker and frailer, Verdant slower and tougher.
func _archer_stats(civ_id: String, accent: Color) -> Dictionary:
	var stats := {
		"unit_display_name": "Archer",
		"unit_class": "Archer",
		"max_health": 35.0,
		"attack_damage": 5.0,
		"armor": 0.0,
		"pierce_armor": 0.0,
		"attack_range": 7.0,
		"move_speed": 5.0,
		"accent": accent,
	}
	match civ_id:
		"sunward_clans":
			stats.merge({"max_health": 32.0, "move_speed": 5.4}, true)
		"verdant_concord":
			stats.merge({"max_health": 40.0, "move_speed": 4.5}, true)
	return stats


func _cavalry_stats(civ_id: String, accent: Color) -> Dictionary:
	var stats := {
		"unit_display_name": "Scout Cavalry",
		"unit_class": "Cavalry",
		"max_health": 75.0,
		"attack_damage": 7.0,
		"armor": 1.0,
		"pierce_armor": 2.0,
		"attack_range": 1.0,
		"move_speed": 7.2,
		"accent": accent,
	}
	match civ_id:
		"sunward_clans":
			stats.merge({"max_health": 68.0, "move_speed": 7.8}, true)
		"verdant_concord":
			stats.merge({"max_health": 82.0, "move_speed": 6.8}, true)
	return stats
