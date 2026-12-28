extends Node

# Per-player population cap from houses; unit count is current population usage.

const BASE_POPULATION_CAP := 5
const POP_PER_HOUSE := 5


func get_population_cap(owner_id: int) -> int:
	var houses := count_completed_buildings(owner_id, BuildingCatalog.ROLE_HOUSE)
	return BASE_POPULATION_CAP + houses * POP_PER_HOUSE


func get_population_used(owner_id: int) -> int:
	if SimulationManager.units_container == null:
		return 0
	var count := 0
	for unit in SimulationManager.units_container.get_children():
		if "owner_id" in unit and int(unit.owner_id) == owner_id and not unit.is_dead:
			count += 1
	return count


func can_train_unit(owner_id: int) -> bool:
	return get_population_used(owner_id) < get_population_cap(owner_id)


# Why this player cannot add one more unit (price aside), or "".
func get_population_problem(owner_id: int) -> String:
	if can_train_unit(owner_id):
		return ""
	return "Not enough houses (%d / %d people)" % [get_population_used(owner_id), get_population_cap(owner_id)]


# Out of the match: nobody left, and no finished building that could train anyone.
func is_eliminated(owner_id: int) -> bool:
	if get_population_used(owner_id) > 0:
		return false
	for building in get_tree().get_nodes_in_group("buildings"):
		if int(building.owner_id) == owner_id and building.is_complete and not BuildingCatalog.get_trainable_units(building.building_type).is_empty():
			return false
	return true


func player_has_town_hall(owner_id: int) -> bool:
	# Includes foundations — only one town hall may exist at a time.
	return count_buildings(owner_id, BuildingCatalog.ROLE_TOWN_HALL, false) > 0


func player_has_completed_town_hall(owner_id: int) -> bool:
	return count_buildings(owner_id, BuildingCatalog.ROLE_TOWN_HALL, true) > 0


func count_completed_buildings(owner_id: int, role: String) -> int:
	return count_buildings(owner_id, role, true)


func count_buildings(owner_id: int, role: String, completed_only: bool) -> int:
	if SimulationManager.buildings_container == null or role == "":
		return 0
	var total := 0
	for child in SimulationManager.buildings_container.get_children():
		if not ("owner_id" in child) or int(child.owner_id) != owner_id:
			continue
		var def := BuildingCatalog.get_building(str(child.building_type))
		if str(def.get("role", "")) != role:
			continue
		if completed_only and not bool(child.is_complete):
			continue
		total += 1
	return total
