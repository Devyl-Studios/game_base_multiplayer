extends Node

# Every upgrade, as data. Researched at a building; TechState tracks who has what and
# applies the effects.
#
# building: where it is researched     age: earliest age (0 Dark .. 3 Imperial)
# after: upgrade that must come first  needs: completed building role the player must own
# time: seconds                        effects: see TechState.modify()

const AGE_NAMES: Array[String] = ["Dark Age", "Feudal Age", "Castle Age", "Imperial Age"]
const AGE_TECHS: Array[String] = ["feudal_age", "castle_age", "imperial_age"]

const TECHS := {
	# --- Town Hall: ages ---
	"feudal_age": {"name": "Feudal Age", "building": "town_hall", "age": 0, "needs": "barracks",
		"cost": {"food": 200}, "time": 30.0, "effects": [],
		"description": "Unlocks the Blacksmith and Feudal upgrades."},
	"castle_age": {"name": "Castle Age", "building": "town_hall", "age": 1, "after": "feudal_age", "needs": "blacksmith",
		"cost": {"food": 320, "gold": 80}, "time": 40.0, "effects": [],
		"description": "Unlocks the University and Castle upgrades."},
	"imperial_age": {"name": "Imperial Age", "building": "town_hall", "age": 2, "after": "castle_age", "needs": "university",
		"cost": {"food": 400, "gold": 320}, "time": 50.0, "effects": [],
		"description": "Unlocks the final upgrades."},

	# --- Town Hall: villagers and gathering ---
	"loom": {"name": "Loom", "building": "town_hall", "age": 0,
		"cost": {"gold": 20}, "time": 10.0,
		"effects": [["villager", "max_health", "add", 15.0], ["villager", "armor", "add", 1.0], ["villager", "pierce_armor", "add", 2.0]],
		"description": "Villagers +15 health, +1 armor, +2 pierce armor."},
	"wheelbarrow": {"name": "Wheelbarrow", "building": "town_hall", "age": 1,
		"cost": {"food": 70, "wood": 20}, "time": 25.0,
		"effects": [["villager", "move_speed", "mul", 1.1], ["villager", "carry_capacity", "mul", 1.25]],
		"description": "Villagers move 10% faster and carry 25% more."},
	"hand_cart": {"name": "Hand Cart", "building": "town_hall", "age": 2, "after": "wheelbarrow",
		"cost": {"food": 120, "wood": 80}, "time": 30.0,
		"effects": [["villager", "move_speed", "mul", 1.1], ["villager", "carry_capacity", "mul", 1.5]],
		"description": "Villagers move 10% faster and carry 50% more."},
	"double_bit_axe": {"name": "Double-Bit Axe", "building": "town_hall", "age": 1,
		"cost": {"food": 40, "wood": 20}, "time": 15.0, "effects": [["gather", "wood", "mul", 1.2]],
		"description": "Wood gathered 20% faster."},
	"bow_saw": {"name": "Bow Saw", "building": "town_hall", "age": 2, "after": "double_bit_axe",
		"cost": {"food": 60, "wood": 40}, "time": 20.0, "effects": [["gather", "wood", "mul", 1.2]],
		"description": "Wood gathered 20% faster."},
	"two_man_saw": {"name": "Two-Man Saw", "building": "town_hall", "age": 3, "after": "bow_saw",
		"cost": {"food": 120, "wood": 80}, "time": 30.0, "effects": [["gather", "wood", "mul", 1.1]],
		"description": "Wood gathered 10% faster."},
	"horse_collar": {"name": "Horse Collar", "building": "town_hall", "age": 1,
		"cost": {"food": 30, "wood": 30}, "time": 12.0, "effects": [["gather", "food", "mul", 1.15]],
		"description": "Food gathered 15% faster."},
	"heavy_plow": {"name": "Heavy Plow", "building": "town_hall", "age": 2, "after": "horse_collar",
		"cost": {"food": 50, "wood": 50}, "time": 18.0, "effects": [["gather", "food", "mul", 1.15]],
		"description": "Food gathered 15% faster."},
	"crop_rotation": {"name": "Crop Rotation", "building": "town_hall", "age": 3, "after": "heavy_plow",
		"cost": {"food": 100, "wood": 100}, "time": 25.0, "effects": [["gather", "food", "mul", 1.15]],
		"description": "Food gathered 15% faster."},
	"gold_mining": {"name": "Gold Mining", "building": "town_hall", "age": 1,
		"cost": {"food": 40, "wood": 30}, "time": 15.0, "effects": [["gather", "gold", "mul", 1.15]],
		"description": "Gold gathered 15% faster."},
	"gold_shaft_mining": {"name": "Gold Shaft Mining", "building": "town_hall", "age": 2, "after": "gold_mining",
		"cost": {"food": 80, "wood": 60}, "time": 25.0, "effects": [["gather", "gold", "mul", 1.15]],
		"description": "Gold gathered 15% faster."},
	"stone_mining": {"name": "Stone Mining", "building": "town_hall", "age": 1,
		"cost": {"food": 40, "wood": 30}, "time": 15.0, "effects": [["gather", "stone", "mul", 1.15]],
		"description": "Stone gathered 15% faster."},
	"stone_shaft_mining": {"name": "Stone Shaft Mining", "building": "town_hall", "age": 2, "after": "stone_mining",
		"cost": {"food": 80, "wood": 60}, "time": 25.0, "effects": [["gather", "stone", "mul", 1.15]],
		"description": "Stone gathered 15% faster."},

	# --- Barracks: the infantry line ---
	"man_at_arms": {"name": "Man-at-Arms", "building": "barracks", "age": 1,
		"cost": {"food": 40, "gold": 16}, "time": 20.0,
		"effects": [["infantry", "max_health", "add", 5.0], ["infantry", "attack_damage", "add", 2.0], ["infantry", "unit_display_name", "set", "Man-at-Arms"]],
		"description": "Infantry +5 health, +2 attack."},
	"long_swordsman": {"name": "Long Swordsman", "building": "barracks", "age": 2, "after": "man_at_arms",
		"cost": {"food": 80, "gold": 26}, "time": 25.0,
		"effects": [["infantry", "max_health", "add", 15.0], ["infantry", "attack_damage", "add", 3.0], ["infantry", "unit_display_name", "set", "Long Swordsman"]],
		"description": "Infantry +15 health, +3 attack."},
	"two_handed_swordsman": {"name": "Two-Handed Swordsman", "building": "barracks", "age": 3, "after": "long_swordsman",
		"cost": {"food": 120, "gold": 40}, "time": 30.0,
		"effects": [["infantry", "attack_damage", "add", 3.0], ["infantry", "unit_display_name", "set", "Two-Handed Swordsman"]],
		"description": "Infantry +3 attack."},
	"champion": {"name": "Champion", "building": "barracks", "age": 3, "after": "two_handed_swordsman",
		"cost": {"food": 300, "gold": 140}, "time": 40.0,
		"effects": [["infantry", "max_health", "add", 10.0], ["infantry", "attack_damage", "add", 1.0], ["infantry", "armor", "add", 1.0], ["infantry", "unit_display_name", "set", "Champion"]],
		"description": "Infantry +10 health, +1 attack, +1 armor."},
	"supplies": {"name": "Supplies", "building": "barracks", "age": 1,
		"cost": {"food": 30, "gold": 30}, "time": 15.0, "effects": [["infantry", "cost_food", "add", -15.0]],
		"description": "Infantry cost 15 less food."},
	"arson": {"name": "Arson", "building": "barracks", "age": 1,
		"cost": {"food": 60, "gold": 20}, "time": 15.0, "effects": [["infantry", "building_damage", "add", 2.0]],
		"description": "Infantry +2 attack against buildings."},
	"squires": {"name": "Squires", "building": "barracks", "age": 2,
		"cost": {"food": 40}, "time": 20.0, "effects": [["infantry", "move_speed", "mul", 1.1]],
		"description": "Infantry move 10% faster."},

	# --- Blacksmith ---
	"forging": {"name": "Forging", "building": "blacksmith", "age": 1,
		"cost": {"food": 60}, "time": 20.0, "effects": [["infantry", "attack_damage", "add", 1.0]],
		"description": "Infantry +1 attack."},
	"iron_casting": {"name": "Iron Casting", "building": "blacksmith", "age": 2, "after": "forging",
		"cost": {"food": 90, "gold": 50}, "time": 25.0, "effects": [["infantry", "attack_damage", "add", 1.0]],
		"description": "Infantry +1 attack."},
	"blast_furnace": {"name": "Blast Furnace", "building": "blacksmith", "age": 3, "after": "iron_casting",
		"cost": {"food": 110, "gold": 90}, "time": 30.0, "effects": [["infantry", "attack_damage", "add", 2.0]],
		"description": "Infantry +2 attack."},
	"scale_mail": {"name": "Scale Mail", "building": "blacksmith", "age": 1,
		"cost": {"food": 40}, "time": 18.0,
		"effects": [["infantry", "armor", "add", 1.0], ["infantry", "pierce_armor", "add", 1.0]],
		"description": "Infantry +1 armor, +1 pierce armor."},
	"chain_mail": {"name": "Chain Mail", "building": "blacksmith", "age": 2, "after": "scale_mail",
		"cost": {"food": 80, "gold": 40}, "time": 22.0,
		"effects": [["infantry", "armor", "add", 1.0], ["infantry", "pierce_armor", "add", 1.0]],
		"description": "Infantry +1 armor, +1 pierce armor."},
	"plate_mail": {"name": "Plate Mail", "building": "blacksmith", "age": 3, "after": "chain_mail",
		"cost": {"food": 120, "gold": 60}, "time": 28.0,
		"effects": [["infantry", "armor", "add", 1.0], ["infantry", "pierce_armor", "add", 2.0]],
		"description": "Infantry +1 armor, +2 pierce armor."},

	# --- University ---
	"masonry": {"name": "Masonry", "building": "university", "age": 2,
		"cost": {"food": 60, "wood": 70}, "time": 20.0,
		"effects": [["building", "max_health", "mul", 1.1], ["building", "armor", "add", 1.0]],
		"description": "Buildings and walls +10% health, +1 armor."},
	"fortified_wall": {"name": "Fortified Wall", "building": "university", "age": 2,
		"cost": {"food": 80, "wood": 40}, "time": 20.0, "effects": [["wall", "max_health", "mul", 1.6]],
		"description": "Walls +60% health."},
	"architecture": {"name": "Architecture", "building": "university", "age": 3, "after": "masonry",
		"cost": {"food": 120, "wood": 80}, "time": 30.0,
		"effects": [["building", "max_health", "mul", 1.1], ["building", "armor", "add", 1.0]],
		"description": "Buildings and walls +10% health, +1 armor."},
}


func get_tech(tech_id: String) -> Dictionary:
	return TECHS.get(tech_id, {})
