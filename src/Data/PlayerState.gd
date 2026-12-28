extends Node

# Per-player economy (AoE-style resources) and amenities (Civ6-style happiness inputs).
# Stock only changes through add_resource (villager deposits) and spend (build / train
# costs), both called from the deterministic tick so every peer stays in agreement.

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

# HUD income rate = resources actually deposited over this many seconds.
const RATE_WINDOW_SEC := 30.0

const BASE_AMENITIES := 1
const AMENITIES_PER_TOWN_HALL := 2
const AMENITIES_PER_HOUSE := 1
const POP_PER_AMENITY_REQUIRED := 2

var _player_resources: Dictionary = {}
var _initialized_peers: Dictionary = {}
# peer_id -> resource_id -> Array of [sim_seconds, amount]. Display only, never sim state.
var _deposit_log: Dictionary = {}


func reset_all() -> void:
	_player_resources.clear()
	_initialized_peers.clear()
	_deposit_log.clear()


func get_save() -> Dictionary:
	return {"resources": _player_resources.duplicate(true), "deposits": _deposit_log.duplicate(true)}


func load_save(saved: Dictionary, owners: Dictionary) -> void:
	reset_all()
	_player_resources = SaveGames.with_new_owners(saved["resources"].duplicate(true), owners)
	_deposit_log = SaveGames.with_new_owners(saved["deposits"].duplicate(true), owners)
	for peer_id in _player_resources:
		_initialized_peers[peer_id] = true


func ensure_player(peer_id: int) -> void:
	if _initialized_peers.has(peer_id):
		return
	_initialized_peers[peer_id] = true
	_player_resources[peer_id] = STARTING_RESOURCES.duplicate()
	_deposit_log[peer_id] = {}


func get_resource(peer_id: int, resource_id: String) -> int:
	ensure_player(peer_id)
	return int(_player_resources[peer_id].get(resource_id, 0))


func add_resource(peer_id: int, resource_id: String, amount: int) -> void:
	if amount <= 0 or resource_id not in RESOURCE_IDS:
		return
	ensure_player(peer_id)
	_player_resources[peer_id][resource_id] = get_resource(peer_id, resource_id) + amount
	var entries: Array = _deposit_log[peer_id].get(resource_id, [])
	entries.append([_sim_seconds(), amount])
	_deposit_log[peer_id][resource_id] = entries


# cost is { resource_id: amount }. An empty cost is always affordable.
func can_afford(peer_id: int, cost: Dictionary) -> bool:
	ensure_player(peer_id)
	for resource_id in cost.keys():
		if get_resource(peer_id, str(resource_id)) < int(cost[resource_id]):
			return false
	return true


# Deducts the whole cost, or nothing at all when the player cannot afford it.
func spend(peer_id: int, cost: Dictionary) -> bool:
	if not can_afford(peer_id, cost):
		return false
	for resource_id in cost.keys():
		var key := str(resource_id)
		_player_resources[peer_id][key] = get_resource(peer_id, key) - int(cost[resource_id])
	return true


# "Not enough food (20 more), gold (5 more)", or "" if it can be paid.
func format_missing(peer_id: int, cost: Dictionary) -> String:
	var parts: Array[String] = []
	for resource_id in RESOURCE_IDS:
		var missing := int(cost.get(resource_id, 0)) - get_resource(peer_id, resource_id)
		if missing > 0:
			parts.append("%s (%d more)" % [resource_id, missing])
	return "Not enough " + ", ".join(parts) if not parts.is_empty() else ""


# "50 food, 20 gold" — fixed resource order so buttons read consistently.
func format_cost(cost: Dictionary) -> String:
	var parts: Array[String] = []
	for resource_id in RESOURCE_IDS:
		var amount := int(cost.get(resource_id, 0))
		if amount > 0:
			parts.append("%d %s" % [amount, resource_id])
	return ", ".join(parts)


# Match time elapsed, measured in simulation ticks rather than wall-clock time.
func _sim_seconds() -> float:
	return float(SimulationManager.current_tick) * SimulationManager.tick_rate


# Average deposited per second over the last RATE_WINDOW_SEC.
func get_resource_rate(peer_id: int, resource_id: String) -> float:
	ensure_player(peer_id)
	var entries: Array = _deposit_log[peer_id].get(resource_id, [])
	if entries.is_empty():
		return 0.0
	var cutoff := _sim_seconds() - RATE_WINDOW_SEC
	while not entries.is_empty() and float(entries[0][0]) < cutoff:
		entries.pop_front()
	var total := 0
	for entry in entries:
		total += int(entry[1])
	return float(total) / RATE_WINDOW_SEC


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
