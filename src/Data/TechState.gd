extends Node

# Which upgrades each player has, and what they change. Written only from the simulation
# tick, so every peer agrees. A building carries its own research in progress; if it is
# destroyed, that research is lost with it.

var _researched: Dictionary = {} # owner_id -> { tech_id: true }


func reset_all() -> void:
	_researched.clear()


func get_save() -> Dictionary:
	return _researched.duplicate(true)


func load_save(saved: Dictionary, owners: Dictionary) -> void:
	_researched = SaveGames.with_new_owners(saved.duplicate(true), owners)


func has_tech(owner_id: int, tech_id: String) -> bool:
	return _researched.get(owner_id, {}).has(tech_id)


func get_count(owner_id: int) -> int:
	return _researched.get(owner_id, {}).size()


func get_age(owner_id: int) -> int:
	var age := 0
	for tech_id in TechCatalog.AGE_TECHS:
		if has_tech(owner_id, tech_id):
			age += 1
	return age


func get_age_name(owner_id: int) -> String:
	return TechCatalog.AGE_NAMES[get_age(owner_id)]


# A value with the owner's upgrades applied. Effects are [target, stat, "add"|"mul"|"set",
# amount], always applied in catalog order, never in the order they were researched.
func modify(owner_id: int, target: String, stat: String, value: Variant) -> Variant:
	var known: Dictionary = _researched.get(owner_id, {})
	if known.is_empty():
		return value
	for tech_id in TechCatalog.TECHS:
		if not known.has(tech_id):
			continue
		for effect in TechCatalog.TECHS[tech_id]["effects"]:
			if effect[0] != target or effect[1] != stat:
				continue
			match effect[2]:
				"add": value += effect[3]
				"mul": value *= effect[3]
				"set": value = effect[3]
	return value


func get_unit_cost(owner_id: int, civ_id: String, unit_type: String) -> Dictionary:
	var cost := CivilizationCatalog.get_unit_cost(civ_id, unit_type).duplicate()
	for resource_id in cost:
		cost[resource_id] = maxi(0, int(modify(owner_id, unit_type, "cost_" + str(resource_id), float(cost[resource_id]))))
	return cost


# Upgrades to offer at this kind of building: not done yet, and the previous step is.
func get_offered(owner_id: int, building_type: String) -> Array:
	var offered: Array = []
	for tech_id in TechCatalog.TECHS:
		var tech: Dictionary = TechCatalog.TECHS[tech_id]
		if tech["building"] != building_type or has_tech(owner_id, tech_id):
			continue
		if tech.has("after") and not has_tech(owner_id, tech["after"]):
			continue
		offered.append(tech_id)
	return offered


# Why this upgrade cannot be started now (price aside), or "".
func get_problem(owner_id: int, tech_id: String) -> String:
	var tech := TechCatalog.get_tech(tech_id)
	if tech.is_empty() or has_tech(owner_id, tech_id):
		return "Not available"
	if tech.has("after") and not has_tech(owner_id, tech["after"]):
		return "Needs %s" % TechCatalog.get_tech(tech["after"])["name"]
	if get_age(owner_id) < int(tech["age"]):
		return "Needs %s" % TechCatalog.AGE_NAMES[tech["age"]]
	if tech.has("needs") and TownState.count_completed_buildings(owner_id, tech["needs"]) == 0:
		return "Needs a %s" % str(tech["needs"]).capitalize()
	for building in get_tree().get_nodes_in_group("buildings"):
		if int(building.owner_id) == owner_id and building.get("research_id") == tech_id:
			return "Already in progress"
	return ""


func complete(owner_id: int, tech_id: String) -> void:
	if not _researched.has(owner_id):
		_researched[owner_id] = {}
	_researched[owner_id][tech_id] = true
	for group in ["units", "buildings"]:
		for node in get_tree().get_nodes_in_group(group):
			if int(node.owner_id) == owner_id:
				node.refresh_stats()
