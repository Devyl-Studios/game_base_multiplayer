extends Node

# Per-player economy (AoE-style resources) and amenities (Civ6-style happiness inputs).
# Income is a placeholder until dedicated gather / trade systems exist.

const RESOURCE_FOOD := "food"
const RESOURCE_WOOD := "wood"
const RESOURCE_GOLD := "gold"
const RESOURCE_STONE := "stone"

const RESOURCE_IDS: Array[String] = [
	RESOURCE_FOOD,
	RESOURCE_WOOD,
	RESOURCE_GOLD,
	RESOURCE_STONE,
]

const STARTING_RESOURCES := {
	RESOURCE_FOOD: 200,
	RESOURCE_WOOD: 200,
	RESOURCE_GOLD: 100,
	RESOURCE_STONE: 150,
}

# Passive income per villager per second (gather simulation placeholder).
const VILLAGER_INCOME_PER_SEC := {
	RESOURCE_FOOD: 0.18,
	RESOURCE_WOOD: 0.14,
	RESOURCE_GOLD: 0.06,
	RESOURCE_STONE: 0.05,
}

const BASE_AMENITIES := 1
const AMENITIES_PER_TOWN_HALL := 2
const AMENITIES_PER_HOUSE := 1
const POP_PER_AMENITY_REQUIRED := 2

var _player_resources: Dictionary = {}
var _initialized_peers: Dictionary = {}
var _income_remainder: Dictionary = {}


func _ready() -> void:
	var timer := Timer.new()
	timer.wait_time = 1.0
	timer.autostart = true
	timer.timeout.connect(_on_income_tick)
	add_child(timer)


func reset_all() -> void:
	_player_resources.clear()
	_initialized_peers.clear()
	_income_remainder.clear()


func ensure_player(peer_id: int) -> void:
	if _initialized_peers.has(peer_id):
		return
	_initialized_peers[peer_id] = true
	_player_resources[peer_id] = STARTING_RESOURCES.duplicate()
	_income_remainder[peer_id] = {}


func get_resource(peer_id: int, resource_id: String) -> int:
	ensure_player(peer_id)
	return int(_player_resources[peer_id].get(resource_id, 0))


func get_resource_rate(peer_id: int, resource_id: String) -> float:
	ensure_player(peer_id)
	var villagers := _count_units(peer_id, CivilizationCatalog.UNIT_VILLAGER)
	var per_villager := float(VILLAGER_INCOME_PER_SEC.get(resource_id, 0.0))
	var rate := villagers * per_villager
	if TownState.player_has_completed_town_hall(peer_id):
		rate += per_villager * 0.5
	return rate


func get_amenities_provided(peer_id: int) -> int:
	var total := BASE_AMENITIES
	total += TownState.count_completed_buildings(peer_id, BuildingCatalog.ROLE_TOWN_HALL) * AMENITIES_PER_TOWN_HALL
	total += TownState.count_completed_buildings(peer_id, BuildingCatalog.ROLE_HOUSE) * AMENITIES_PER_HOUSE
	return total


func get_amenities_required(peer_id: int) -> int:
	var pop := TownState.get_population_used(peer_id)
	if pop <= 0:
		return 0
	return int(ceil(float(pop) / float(POP_PER_AMENITY_REQUIRED)))


func get_amenities_balance(peer_id: int) -> int:
	return get_amenities_provided(peer_id) - get_amenities_required(peer_id)


func get_happiness_label(peer_id: int) -> String:
	var balance := get_amenities_balance(peer_id)
	if balance >= 2:
		return "Ecstatic"
	if balance >= 1:
		return "Happy"
	if balance >= 0:
		return "Content"
	if balance >= -1:
		return "Displeased"
	return "Unhappy"


func get_top_bar_snapshot(peer_id: int) -> Dictionary:
	ensure_player(peer_id)
	var resources := {}
	var rates := {}
	for resource_id in RESOURCE_IDS:
		resources[resource_id] = get_resource(peer_id, resource_id)
		rates[resource_id] = get_resource_rate(peer_id, resource_id)

	var amenities_provided := get_amenities_provided(peer_id)
	var amenities_required := get_amenities_required(peer_id)

	return {
		"resources": resources,
		"rates": rates,
		"population_used": TownState.get_population_used(peer_id),
		"population_cap": TownState.get_population_cap(peer_id),
		"amenities_provided": amenities_provided,
		"amenities_required": amenities_required,
		"amenities_balance": amenities_provided - amenities_required,
		"happiness": get_happiness_label(peer_id),
	}


func _on_income_tick() -> void:
	for peer_id in _initialized_peers.keys():
		_apply_income(int(peer_id))


func _apply_income(peer_id: int) -> void:
	ensure_player(peer_id)
	for resource_id in RESOURCE_IDS:
		var rate := get_resource_rate(peer_id, resource_id)
		var remainder := float(_income_remainder[peer_id].get(resource_id, 0.0)) + rate
		var whole := int(floor(remainder))
		if whole > 0:
			_player_resources[peer_id][resource_id] = get_resource(peer_id, resource_id) + whole
			remainder -= float(whole)
		_income_remainder[peer_id][resource_id] = remainder


func _count_units(peer_id: int, unit_type: String) -> int:
	if SimulationManager.units_container == null:
		return 0
	var total := 0
	for unit in SimulationManager.units_container.get_children():
		if not ("owner_id" in unit) or int(unit.owner_id) != peer_id:
			continue
		if str(unit.unit_type) == unit_type:
			total += 1
	return total
