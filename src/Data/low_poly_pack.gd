extends RefCounted

# The built-in look of the game, in the same format as a user pack's pack.json (see
# ModelPacks.README). Anything a user pack leaves out comes from here.

const CHARACTERS := "res://src/assets/characters/"
const DIR := "res://src/assets/low_poly/"
const TREES := "res://src/assets/trees/"
const BODY := ["*_Body", "*_Head", "*_ArmLeft", "*_ArmRight", "*_LegLeft", "*_LegRight"]
const FIGHTER_CLIPS := {
	"idle": "Idle", "run": "Running_A", "walk": "Walking_A", "attack": "1H_Melee_Attack_Slice_Diagonal",
	"chop": "1H_Melee_Attack_Chop", "pick": "Interact", "hit": "Hit_A", "death": "Death_A",
}

static var PACK := {
	"name": "Low Poly (built in)",
	"author": "KayKit, Quaternius",
	"units": {
		"villager": {
			"model": CHARACTERS + "Rogue.glb", "cloth_hue": 160, "scale": 0.85, "show": BODY + ["Rogue_Cape"], "clips": FIGHTER_CLIPS,
			"hold": {"bone": "handslot_r", "model": CHARACTERS + "axe_1handed.gltf"},
		},
		"infantry": {
			"model": CHARACTERS + "Knight.glb", "cloth_hue": 348, "team_parts": ["Knight_Helmet", "*_Shield"], "scale": 0.85, "clips": FIGHTER_CLIPS,
			"show": BODY + ["1H_Sword", "Round_Shield", "Knight_Helmet", "Knight_Cape"],
		},
		"archer": {
			"model": DIR + "units/Rogue_Hooded.glb", "cloth_hue": 160, "scale": 0.85,
			"show": BODY + ["Rogue_Head_Hooded", "Rogue_Cape", "2H_Crossbow"],
			"clips": {
				"idle": "Idle", "run": "Running_A", "walk": "Walking_A", "attack": "2H_Ranged_Shoot",
				"hit": "Hit_A", "death": "Death_A",
			},
		},
		"cavalry": {
			"model": CHARACTERS + "Knight.glb", "cloth_hue": 348, "team_parts": ["Knight_Helmet", "*_Shield"], "scale": 0.72, "clips": FIGHTER_CLIPS,
			"show": BODY + ["1H_Sword", "Badge_Shield", "Knight_Helmet", "Knight_Cape"],
			"bar_height": 2.9,
			"mount": {
				"model": DIR + "units/horse.glb", "scale": 0.42, "run_speed": 7.5,
				"clips": {"idle": "Idle", "run": "Gallop", "hit": "Idle_HitReact_Left", "death": "Death"},
				"ride_clip": "Sit_Chair_Idle", "seat": [0.0, 0.85, 0.12], "seat_bone": "Torso2", "leg_spread": 28.0,
			},
		},
		"raider": {
			"model": CHARACTERS + "Barbarian.glb", "scale": 0.85, "clips": FIGHTER_CLIPS,
			"show": BODY + ["1H_Axe", "Barbarian_Round_Shield", "Barbarian_Hat"],
		},
	},
	"buildings": {
		"town_hall": {"model": DIR + "buildings/building_castle_blue.gltf", "enemy_model": DIR + "buildings/building_castle_red.gltf"},
		"house": {"model": DIR + "buildings/building_home_B_blue.gltf", "enemy_model": DIR + "buildings/building_home_B_red.gltf"},
		"barracks": {"model": DIR + "buildings/building_barracks_blue.gltf", "enemy_model": DIR + "buildings/building_barracks_red.gltf"},
		"blacksmith": {"model": DIR + "buildings/building_blacksmith_blue.gltf", "enemy_model": DIR + "buildings/building_blacksmith_red.gltf"},
		"university": {"model": DIR + "buildings/building_church_blue.gltf", "enemy_model": DIR + "buildings/building_church_red.gltf"},
		"archery_range": {"model": DIR + "buildings/building_archeryrange_blue.gltf", "enemy_model": DIR + "buildings/building_archeryrange_red.gltf"},
		"stable": {
			"model": DIR + "buildings/building_market_blue.gltf", "enemy_model": DIR + "buildings/building_market_red.gltf",
			"fill": 0.8, "offset": [-0.45, 0.0, -0.2],
			"extras": [{"model": DIR + "units/horse.glb", "scale": 0.4, "offset": [1.6, 0.0, 0.2], "clip": "Idle_Headlow"}],
		},
		"farm": {"model": DIR + "buildings/field_crop.glb", "empty_model": DIR + "buildings/field_fallow.glb", "offset": [0.0, -0.08, 0.0]},
	},
	"resources": {
		"tree": {
			"models": [
				[TREES + "fir_a.gltf", TREES + "fir_b.gltf", TREES + "pine_a.gltf", TREES + "pine_b.gltf",
					TREES + "pine_c.gltf", TREES + "fir_c.gltf", TREES + "young_fir.gltf", TREES + "young_pine.gltf"],
				[TREES + "leafy.gltf", TREES + "leafy.gltf", TREES + "olive.gltf", TREES + "gnarled_a.gltf"],
				[TREES + "jacaranda.gltf", TREES + "gnarled_b.gltf", TREES + "bush.gltf", TREES + "quiver.gltf"],
			],
			"sink": 0.2,
			"stump": TREES + "stump.gltf",
			"log": TREES + "log.gltf",
		},
		"stone_outcrop": {"models": [DIR + "nature/rock_single_E.gltf"], "scale": 4.2},
		"gold_vein": {"models": [DIR + "nature/rock_single_E.gltf"], "scale": 4.2, "tint": [0.95, 0.74, 0.2]},
	},
	"projectiles": {
		"arrow": {"model": DIR + "units/arrow.gltf", "scale": 1.1},
	},
}
