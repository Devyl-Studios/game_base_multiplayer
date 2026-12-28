extends RefCounted

# A few numbers that sum up a match, one per part of it, for telling whether two machines
# still agree. Leaves out what may differ: anything that is only for show, and what only the
# host keeps count of.
#
# Positions are compared to the centimetre. Different processors may round the last digit
# differently, and that alone is no reason to replace anything.

const POSITION_STEP := 0.01
const HEALTH_STEP := 0.1


static func take() -> Dictionary:
	var units: Array = []
	for unit in SimulationManager.units_container.get_children():
		if unit.is_dead:
			continue
		var at: Vector3 = unit.global_position
		units.append([str(unit.name), unit.owner_id, unit.unit_type, roundi(at.x / POSITION_STEP), roundi(at.z / POSITION_STEP),
			roundi(unit.health / HEALTH_STEP), unit._gather_state, unit._carry_type, unit._carry_amount])
	var buildings: Array = []
	for building in SimulationManager.buildings_container.get_children():
		buildings.append([str(building.name), building.owner_id, building.building_type, building.is_complete,
			roundi(building.health / HEALTH_STEP), str(building.get("research_id")), int(building.get("research_ticks_left")) if "research_ticks_left" in building else 0,
			int(building.get("amount")) if "amount" in building else 0])
	var nodes: Array = []
	for node in SimulationManager.resources_container.get_children():
		if not node.is_depleted():
			nodes.append([str(node.name), node.amount])
	var players: Array = []
	for id in SimulationManager.get_players():
		var techs: Array = TechState.get_save().get(id, {}).keys()
		techs.sort()
		players.append([id, PlayerState.RESOURCE_IDS.map(func(resource): return PlayerState.get_resource(id, resource)), techs])
	return {"units": hash(units), "buildings": hash(buildings), "resources": hash(nodes), "players": hash(players)}
