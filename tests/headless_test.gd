extends SceneTree

# Headless gameplay checks. Run one case at a time:
#   godot --headless --path . --fixed-fps 60 -s tests/headless_test.gd -- <case> [map_id]
# saves takes a third argument: the frame at which to save.
# Cases: pathing, combat, wall, corners, slope, economy, group, input, starts, siege, defeat, upgrades,
# farm, archer, counters, packs, menus, trees, forests, ground, saves, savefiles. Exit code 1 means a check failed.

var case := "pathing"
var map_id := "bumpy_hills"
var frame := 0
var failures := 0
var sim: Node
var state: Node
var loader: Node
var notes := {}


func _process(_delta: float) -> bool:
	frame += 1
	if frame == 3:
		root.size = Vector2i(1280, 720) # headless windows start at 64x64
		var args := OS.get_cmdline_user_args()
		if args.size() > 0: case = args[0]
		if args.size() > 1: map_id = args[1]
		sim = root.get_node("SimulationManager")
		state = root.get_node("PlayerState")
		root.get_node("MultiPlayerManager").prepare_single_player()
		root.get_node("MapCatalog").set_selected_map(map_id)
		change_scene_to_file("res://src/SinglePlayer.tscn")
	if frame < 60:
		return false
	loader = current_scene
	if frame == 60 and (sim == null or sim.get("resources_container") == null or not sim.has_method("server_receive_command")):
		print("FAILED: the match scene did not load, see script errors above")
		quit(1)
		return true
	var done: bool = call("_case_" + case, frame - 60)
	if done:
		print("%s/%s: %s" % [case, map_id, "PASS" if failures == 0 else "%d FAILED" % failures])
		quit(1 if failures > 0 else 0)
	return false


func check(label: String, ok: bool, detail = "") -> void:
	print("  %s %s %s" % ["ok  " if ok else "FAIL", label, detail])
	if not ok: failures += 1


func unit(id: String) -> Node3D:
	return sim.units_container.get_node_or_null(id)


func send(cmd: Dictionary) -> void:
	sim.server_receive_command(cmd)


func ground(x: float, z: float) -> Vector3:
	return Vector3(x, sim.get_ground_height(x, z), z)


# Multiplayer starting spots: far apart, on open ground, equally close to resources.
func _case_starts(_t: int) -> bool:
	var starts := [loader.get_start_position(0), loader.get_start_position(1)]
	var nav: RID = loader.get_world_3d().navigation_map
	var apart: float = starts[0].distance_to(starts[1])
	check("starts are outside aggro range", apart > 14.0, "%.1f m" % apart)
	var route := NavigationServer3D.map_get_path(nav, starts[0], starts[1], true)
	check("a path joins them", Vector2(route[-1].x - starts[1].x, route[-1].z - starts[1].z).length() < 0.5)
	for kind in ["wood", "food", "gold", "stone"]:
		var nearest := [INF, INF]
		for node in sim.resources_container.get_children():
			if node.resource_type != kind: continue
			for i in 2:
				nearest[i] = minf(nearest[i], Vector2(node.global_position.x - starts[i].x, node.global_position.z - starts[i].z).length())
		check("%s equally close" % kind, absf(nearest[0] - nearest[1]) < 0.1, "%.1f / %.1f m" % nearest)
	for i in 2:
		var room := 0
		for x in range(-8, 9, 2):
			for z in range(-8, 9, 2):
				if sim.get_placement_problem("town_hall", ground(starts[i].x + x, starts[i].z + z)) == "": room += 1
		check("start %d has room for a town hall" % i, room > 5, "%d spots" % room)
	return true


func place(type: String, owner: int, at: Vector3, complete := true) -> Node3D:
	return sim.spawn_building("%s_%d_%d" % [type, owner, sim.buildings_container.get_child_count()], type, owner, at, not complete)


# Soldiers knock down an enemy hall, a house and a wall; only then is the match won.
func _case_siege(t: int) -> bool:
	if t == 0:
		notes = {"ended": []}
		sim.match_ended.connect(func(winner, _left): notes.ended.append(winner))
		notes["hall"] = place("town_hall", -1, ground(8, -8))
		notes["site"] = place("house", -1, ground(-8, -8), false)
		var wall = sim.WALL_SCENE.instantiate()
		wall.name = "wall"
		sim.buildings_container.add_child(wall)
		wall.setup_from_points(StoneWallMesher.normalize_points([Vector3(-6, 0, 10), Vector3(0, 0, 10)]), -1, false, "stone_wall")
		notes["wall"] = wall
		loader.rebuild_navigation()
		for i in 5: sim.spawn_local_unit("k%d" % i, 1, "infantry", "iron_kingdom", ground(-4.0 + i * 2.0, 3.0) + Vector3.UP * 0.1)
		check("health set", notes.hall.health == 500.0 and notes.site.health == 40.0 and notes.wall.health == 240.0, [notes.hall.health, notes.site.health, notes.wall.health])
		for r in 3: unit("raider_%d" % r).apply_damage(999.0)
	if t == 60:
		check("hall keeps the enemy in the match", notes.ended.is_empty())
		var path := NavigationServer3D.map_get_path(loader.get_world_3d().navigation_map, ground(8, -2), ground(8, -14), true)
		check("hall blocks the way", path.size() > 2)
		send({"type": "ATTACK", "unit_ids": ["1_villager", "1_infantry"], "target_id": "wall"})
		send({"type": "ATTACK", "unit_ids": ["k0"], "target_id": str(notes.site.name)})
		send({"type": "ATTACK", "unit_ids": ["k1", "k2", "k3", "k4"], "target_id": str(notes.hall.name)})
	if t > 60:
		for key in ["hall", "site", "wall"]:
			if not notes.has(key + "_down") and (not is_instance_valid(notes[key]) or notes[key].is_dead):
				notes[key + "_down"] = t
				print("  %s down after %.1fs" % [key, (t - 60) / 60.0])
	var all_down: bool = notes.has("hall_down") and notes.has("site_down") and notes.has("wall_down")
	if t == 300:
		var hitting := ["k1", "k2", "k3", "k4"].filter(func(id): return unit(id)._swing_time >= 0.0).size()
		check("all four reach the hall", hitting == 4, hitting)
		check("villager hits the wall", unit("1_villager")._swing_time >= 0.0 and notes.wall.health < 240.0)
	if (all_down and t > maxi(maxi(notes.hall_down, notes.site_down), notes.wall_down) + 300) or t > 6000:
		check("all three destroyed", all_down)
		check("removed from the game", sim.buildings_container.get_child_count() == 0)
		check("freed after collapsing", not is_instance_valid(notes.hall))
		var path := NavigationServer3D.map_get_path(loader.get_world_3d().navigation_map, ground(8, -2), ground(8, -14), true)
		var walk := 0.0
		for i in range(1, path.size()): walk += Vector2(path[i].x - path[i - 1].x, path[i].z - path[i - 1].z).length()
		check("way is open again", walk < 12.5, "%.1f m" % walk)
		check("won exactly once", notes.ended == [1], notes.ended)
		var result = loader.get_node("PlayerHud").get_node_or_null("MatchResult")
		check("victory panel shown", result != null and result.find_child("Title", true, false).text == "Victory")
		var middle: Vector2 = result.get_child(0).get_global_rect().get_center()
		check("panel is centred", middle.distance_to(root.get_visible_rect().size * 0.5) < 5.0, middle)
		return true
	return false


# Losing every unit is survivable with a town hall, and final without one.
func _case_defeat(t: int) -> bool:
	if t == 0:
		notes = {"ended": [], "hall": place("town_hall", 1, ground(8, -8))}
		sim.match_ended.connect(func(winner, _left): notes.ended.append(winner))
		for id in ["1_villager", "1_infantry"]: unit(id).apply_damage(999.0)
	if t == 80:
		check("still in with a town hall", notes.ended.is_empty())
		notes.hall.apply_damage(9999.0)
	if t == 160:
		check("defeated without one", notes.ended == [-1], notes.ended)
		check("defeat panel shown", loader.get_node("PlayerHud/MatchResult").find_child("Title", true, false).text == "Defeat")
		return true
	return false


# Research the whole tree through real commands and check what it adds up to.
func _case_upgrades(t: int) -> bool:
	var techs = root.get_node("TechState")
	var catalog = root.get_node("TechCatalog")
	var ask := func(b, id): send({"type": "RESEARCH", "building_id": str(b.name), "tech_id": id, "owner_id": 1})
	if t == 0:
		for r in 3: unit("raider_%d" % r).apply_damage(999.0)
		notes = {"b": {}, "infantry_hp": unit("1_infantry").max_health, "damage": unit("1_infantry").attack_damage}
		notes.b["town_hall"] = place("town_hall", 1, ground(8, -8))
		check("blacksmith locked in the Dark Age", not root.get_node("BuildingCatalog").can_player_place("blacksmith", 1))
		ask.call(notes.b.town_hall, "feudal_age")
		ask.call(notes.b.town_hall, "wheelbarrow")
		ask.call(notes.b.town_hall, "forging")
	if t == 20:
		check("age and building rules hold", notes.b.town_hall.research_id == "" and state.get_resource(1, "food") == 200)
		notes["loom"] = t
		ask.call(notes.b.town_hall, "loom")
	if t == 40:
		check("loom started and paid", notes.b.town_hall.research_id == "loom" and state.get_resource(1, "gold") == 80)
		check("no effect before it finishes", unit("1_villager").max_health == 40.0)
		unit("1_villager").apply_damage(10.0)
	if t == 660:
		check("loom done in 10 s", techs.has_tech(1, "loom") and unit("1_villager").max_health == 55.0 and unit("1_villager").health == 45.0, unit("1_villager").health)
		for id in state.RESOURCE_IDS: state.add_resource(1, id, 100000)
		var i := 0
		for type in ["barracks", "blacksmith", "university", "archery_range", "stable"]:
			notes.b[type] = place(type, 1, ground(-14.0 + i * 7.0, 10))
			i += 1
		loader.rebuild_navigation()
	if t > 660:
		for type in notes.b:
			var b = notes.b[type]
			if b.research_id != "":
				b.research_ticks_left = mini(b.research_ticks_left, 5) # durations were checked with Loom
			elif t % 10 == 0:
				for id in techs.get_offered(1, type):
					if techs.get_problem(1, id) == "":
						ask.call(b, id)
						break
	if t > 660 and techs.get_count(1) == catalog.TECHS.size() or t > 4000:
		check("every upgrade researched", techs.get_count(1) == catalog.TECHS.size(), "%d of %d" % [techs.get_count(1), catalog.TECHS.size()])
		var soldier := unit("1_infantry")
		check("Imperial Age", techs.get_age_name(1) == "Imperial Age")
		check("infantry +30 health, +13 attack", soldier.max_health == notes.infantry_hp + 30.0 and soldier.attack_damage == notes.damage + 13.0, [soldier.max_health, soldier.attack_damage])
		check("infantry are Champions with armor", soldier.unit_display_name == "Champion" and soldier.armor == 6.0 and soldier.building_damage == 2.0, soldier.armor)
		check("squires", is_equal_approx(soldier.move_speed, 4.95))
		check("villagers carry more", unit("1_villager").carry_capacity == 18, unit("1_villager").carry_capacity)
		check("wood rate up 58%", is_equal_approx(techs.modify(1, "gather", "wood", 1.0), 1.584))
		check("town hall stronger", is_equal_approx(notes.b.town_hall.max_health, 605.0) and is_equal_approx(notes.b.town_hall.health, 605.0) and notes.b.town_hall.armor == 3.0)
		sim.spawn_local_unit("bow", 1, "archer", "iron_kingdom", ground(2, 4))
		sim.spawn_local_unit("rider", 1, "cavalry", "iron_kingdom", ground(4, 4))
		var bow := unit("bow")
		var rider := unit("rider")
		check("archers fully upgraded", [bow.unit_display_name, bow.max_health, bow.attack_damage, bow.attack_range, bow.armor, bow.pierce_armor] == ["Arbalester", 45.0, 11.0, 11.0, 3.0, 4.0] and is_equal_approx(bow.attack_interval, 1.36), [bow.max_health, bow.attack_damage, bow.attack_range, bow.armor, bow.pierce_armor, bow.attack_interval])
		check("cavalry fully upgraded", [rider.unit_display_name, rider.max_health, rider.attack_damage, rider.armor, rider.pierce_armor] == ["Paladin", 160.0, 18.0, 5.0, 7.0] and is_equal_approx(rider.move_speed, 7.92), [rider.max_health, rider.attack_damage, rider.armor, rider.pierce_armor, rider.move_speed])
		check("supplies cut the price", techs.get_unit_cost(1, "iron_kingdom", "infantry") == {"food": 45, "gold": 20}, techs.get_unit_cost(1, "iron_kingdom", "infantry"))
		check("other side unaffected", techs.modify(-1, "infantry", "attack_damage", 8.0) == 8.0)
		sim.spawn_local_unit("new", 1, "infantry", "iron_kingdom", ground(0, 4))
		check("new recruits have them too", unit("new").health == soldier.max_health)
		return true
	return false


# A villager and a soldier tour the map: hill top, both passes, all corners.
func _case_pathing(t: int) -> bool:
	var stops := [Vector2(27, -7), Vector2(9, -40), Vector2(-40, -40), Vector2(40, 20), Vector2(-9, 40), Vector2(-27, 7), Vector2(0, 0)]
	if t == 0:
		for i in 3: unit("raider_%d" % i).apply_damage(999.0)
		notes = {"stop": -1, "next": true, "off": 0.0, "steep": 0.0, "clips": {}, "legs": 0}
	if t < 30: return false
	var v := unit("1_villager")
	for u in [v, unit("1_infantry")]:
		notes.off = maxf(notes.off, absf(u.global_position.y - sim.get_ground_height(u.global_position.x, u.global_position.z)))
	notes.clips[v.model.current_clip()] = true
	if not v.is_moving() and not unit("1_infantry").is_moving() and (notes.next or t > notes.sent + 20):
		if not notes.next:
			var p: Vector2 = stops[notes.stop]
			for u in [v, unit("1_infantry")]:
				var miss := Vector2(u.global_position.x, u.global_position.z).distance_to(p)
				check("%s reached %s" % [u.name, p], miss < 1.2, "miss=%.2f y=%.2f after %.1fs" % [miss, u.global_position.y, (t - notes.sent) / 60.0])
		notes.next = false
		notes.stop += 1
		if notes.stop >= stops.size():
			check("feet stay on the ground", notes.off < 0.35, "worst gap %.2f m" % notes.off)
			check("run and idle clips played", notes.clips.has("Running_A") and notes.clips.has("Idle"), notes.clips.keys())
			return true
		notes.sent = t
		for id in ["1_villager", "1_infantry"]:
			send({"type": "MOVE", "unit_id": id, "target": ground(stops[notes.stop].x, stops[notes.stop].y)})
	if t > 14000:
		check("tour finished in time", false, "at stop %d" % notes.stop)
		return true
	return false


# Ordered attack through the pass; raiders fight back; corpses are cleaned up.
func _case_combat(t: int) -> bool:
	if t == 0:
		for i in 3:
			sim.spawn_local_unit("k%d" % i, 1, "infantry", "iron_kingdom", ground(-4.0 + i * 2.0, 3.0) + Vector3.UP * 0.1)
		notes = {"clips": {}, "pop": root.get_node("TownState").get_population_used(1)}
		check("population counts soldiers", notes.pop == 5, notes.pop)
	if t == 30:
		for i in 3:
			send({"type": "ATTACK", "unit_id": "k%d" % i, "target_id": "raider_%d" % i})
	for id in ["k0", "k1", "k2", "raider_0", "raider_1", "raider_2"]:
		var u := unit(id)
		if u != null:
			notes.clips[u.model.current_clip()] = true
			if id.begins_with("raider") and u.health < u.max_health: notes["hurt"] = true
			if id.begins_with("k") and u.health < u.max_health: notes["fought_back"] = true
	var alive := 0
	for i in 3:
		var r := unit("raider_%d" % i)
		if r != null and not r.is_dead: alive += 1
	if alive == 0 and not notes.has("won"):
		notes["won"] = t
		print("  raiders dead after %.1fs" % (t / 60.0))
	if (notes.has("won") and t == notes.won + 400) or t > 6000:
		check("raiders took damage", notes.has("hurt"))
		check("raiders fought back", notes.has("fought_back"))
		check("raiders all died", alive == 0, "alive=%d" % alive)
		check("corpses removed", unit("raider_0") == null and unit("raider_1") == null)
		for clip in ["Running_A", "1H_Melee_Attack_Slice_Diagonal", "Hit_A", "Death_A"]:
			check("clip played: " + clip, notes.clips.has(clip))
		return true
	return false


# Enemies on opposite sides of a long wall: no hits through it, they walk around.
func _case_wall(t: int) -> bool:
	if t == 0:
		for r in 3:
			if unit("raider_%d" % r) != null: unit("raider_%d" % r).apply_damage(999.0)
		var wall = sim.WALL_SCENE.instantiate()
		wall.name = "w"
		sim.buildings_container.add_child(wall)
		wall.setup_from_points(StoneWallMesher.normalize_points([Vector3(-6, 0, -5), Vector3(6, 0, -5)]), 1, false, "stone_wall")
		loader.rebuild_navigation()
		unit("1_villager").set_movement_target(ground(-8, 8))
		unit("1_infantry").set_movement_target(ground(8, 8))
		sim.spawn_local_unit("a", 1, "infantry", "iron_kingdom", ground(0, -4.1) + Vector3.UP * 0.1)
		sim.spawn_local_unit("b", -1, "villager", "iron_kingdom", ground(0, -5.9) + Vector3.UP * 0.1)
		notes = {"max_x": 0.0, "min_wall_gap": INF}
	if t == 20:
		send({"type": "ATTACK", "unit_id": "a", "target_id": "b"})
	if t > 20:
		var a := unit("a")
		var b := unit("b")
		notes.max_x = maxf(notes.max_x, absf(a.global_position.x))
		if absf(a.global_position.x) < 6.0:
			notes.min_wall_gap = minf(notes.min_wall_gap, absf(a.global_position.z + 5.0))
		if b != null and b.health < b.max_health and not notes.has("first_hit"):
			notes["first_hit"] = t
			notes["went_round"] = notes.max_x > 5.9
		if (b == null or b.is_dead) or t > 2500:
			check("no damage through the wall", notes.get("went_round", false), "walked out to x=%.1f" % notes.max_x)
			check("target reached and killed", b == null or b.is_dead)
			check("never inside the wall", notes.min_wall_gap > 0.6, "closest %.2f m" % notes.min_wall_gap)
			return true
	return false


# Units cross back and forth around walls at awkward angles and a building.
func _case_corners(t: int) -> bool:
	if t == 0:
		for r in 3: unit("raider_%d" % r).apply_damage(999.0)
		var walls := [
			[Vector3(-4, 0, -10), Vector3(5, 0, -4)],
			[Vector3(10, 0, 4), Vector3(14, 0, 8), Vector3(10, 0, 12), Vector3(14, 0, 16)],
			[Vector3(22, 0, -12), Vector3(27, 0, -7), Vector3(34, 0, -8)],
		]
		for i in walls.size():
			var wall = sim.WALL_SCENE.instantiate()
			wall.name = "w%d" % i
			sim.buildings_container.add_child(wall)
			wall.setup_from_points(StoneWallMesher.normalize_points(walls[i]), 1, false, "stone_wall")
		place("town_hall", 1, ground(-8, 6))
		loader.rebuild_navigation()
		# Each pair of points straddles one obstacle; units go there and back.
		notes = {"pairs": [
			[Vector2(2, -9), Vector2(-1, -4)], [Vector2(-3, -12), Vector2(5, -2)],
			[Vector2(9, 8), Vector2(16, 10)], [Vector2(12, 2), Vector2(12, 18)],
			[Vector2(24, -5), Vector2(28, -12)], [Vector2(33, -5), Vector2(21, -14)],
			[Vector2(-8, 0), Vector2(-8, 12)], [Vector2(-13, 6), Vector2(-3, 6)],
		]}
		for i in notes.pairs.size():
			var p: Vector2 = notes.pairs[i][0]
			sim.spawn_local_unit("t%d" % i, 1, "infantry", "iron_kingdom", ground(p.x, p.y) + Vector3.UP * 0.1)
	for leg in 4:
		if t == 30 + leg * 420:
			for i in notes.pairs.size():
				var to: Vector2 = notes.pairs[i][1 - leg % 2]
				send({"type": "MOVE", "unit_id": "t%d" % i, "target": ground(to.x, to.y)})
		if t == 440 + leg * 420:
			for i in notes.pairs.size():
				var u := unit("t%d" % i)
				var miss := Vector2(u.global_position.x, u.global_position.z).distance_to(notes.pairs[i][1 - leg % 2])
				check("leg %d unit %d arrived" % [leg, i], miss < 1.0, "miss=%.2f" % miss)
	return t > 1710


# Steep ridge is unwalkable, paths use the pass, buildings refuse steep ground.
func _case_slope(t: int) -> bool:
	if t == 0:
		var path := NavigationServer3D.map_get_path(loader.get_world_3d().navigation_map, ground(-10, -22), ground(-10, -36), true)
		var used_pass := false
		for i in range(1, path.size()):
			var a := path[i - 1]
			var b := path[i]
			if (a.z > -29.0) != (b.z > -29.0):
				var x := lerpf(a.x, b.x, (-29.0 - a.z) / (b.z - a.z))
				used_pass = x > 4.0 and x < 14.0
				print("  crosses the ridge at x=%.1f" % x)
		check("path uses the pass", used_pass)
		check("house on clearing ok", sim.get_placement_problem("house", ground(5, 5)) == "", sim.get_placement_problem("house", ground(5, 5)))
		check("house on ridge refused", sim.get_placement_problem("house", ground(-10, -27.5)) != "", sim.get_placement_problem("house", ground(-10, -27.5)))
		check("house off map refused", sim.get_placement_problem("house", Vector3(47, 0, 0)) != "")
		var tree = sim.resources_container.get_node("tree_0")
		check("house on tree refused", sim.get_placement_problem("house", tree.global_position) != "")
		for node in sim.resources_container.get_children():
			var p: Vector3 = node.get_approach_position(Vector3.ZERO)
			var route := NavigationServer3D.map_get_path(loader.get_world_3d().navigation_map, ground(0, 0), p, true)
			var miss := Vector2(route[-1].x - p.x, route[-1].z - p.z).length()
			if miss > 0.6: check("%s reachable" % node.name, false, miss)
		check("all resources checked", true, sim.resources_container.get_child_count())
	if t == 1:
		# Crowd: ten units sent to one point must spread out, not stack or jam.
		for i in 10: sim.spawn_local_unit("c%d" % i, 1, "infantry", "iron_kingdom", ground(-9.0 + i * 2.0, 10.0) + Vector3.UP * 0.1)
	if t == 30:
		for i in 10: send({"type": "MOVE", "unit_id": "c%d" % i, "target": ground(20, -20)})
	if t == 1500:
		var closest := INF
		var farthest := 0.0
		var moving := 0
		for i in 10:
			var u := unit("c%d" % i)
			farthest = maxf(farthest, Vector2(u.global_position.x - 20.0, u.global_position.z + 20.0).length())
			if u.is_moving(): moving += 1
			for j in range(i + 1, 10): closest = minf(closest, u.global_position.distance_to(unit("c%d" % j).global_position))
		check("crowd arrived", farthest < 4.0, "farthest %.1f m" % farthest)
		check("crowd not stacked", closest > 0.4, "closest pair %.2f m" % closest)
		check("crowd settled", moving == 0, "%d still moving" % moving)
		return true
	return false


# Full loop: build town hall, gather each resource, pay for units and a wall.
func _case_economy(t: int) -> bool:
	if t == 0:
		send({"type": "PLACE_FOUNDATION", "unit_id": "1_villager", "building_type": "town_hall", "target": ground(-9, -9) if map_id == "bumpy_hills" else ground(3, -6)})
	if t == 600:
		var hall = sim.buildings_container.get_child(0) if sim.buildings_container.get_child_count() > 0 else null
		check("town hall finished", hall != null and hall.is_complete)
		if hall == null: return true
		check("cost paid", state.get_resource(1, "wood") == 100 and state.get_resource(1, "stone") == 100)
		send({"type": "TRAIN_UNIT", "building_id": str(hall.name), "unit_type": "villager", "owner_id": 1})
		send({"type": "TRAIN_UNIT", "building_id": str(hall.name), "unit_type": "infantry", "owner_id": 1})
		send({"type": "GATHER", "unit_id": "1_villager", "node_id": "tree_0"})
	if t == 630:
		notes["new"] = unit("1_villager_2")
		check("units trained", unit("1_villager_2") != null and unit("1_infantry_3") != null)
		check("trained units outside the hall", sim.buildings_container.get_child(0).get_horizontal_radius() < unit("1_villager_2").global_position.distance_to(sim.buildings_container.get_child(0).global_position))
		check("training paid", state.get_resource(1, "food") == 90 and state.get_resource(1, "gold") == 80)
		send({"type": "GATHER", "unit_id": "1_villager_2", "node_id": "berry_bush_0"})
		sim.resources_container.get_node("tree_0").amount = 4
		send({"type": "PLACE_WALL", "unit_id": "1_infantry", "points": []})
	if t == 4500:
		check("wood delivered", state.get_resource(1, "wood") > 100, state.get_resource(1, "wood"))
		check("food delivered", state.get_resource(1, "food") > 90, state.get_resource(1, "food"))
		check("moved on from empty tree", unit("1_villager").is_gathering())
		return true
	return false


# One group order: formation, matching pace, no slots across a wall, group attack.
func _case_group(t: int) -> bool:
	var ids := ["1_infantry", "g0", "g1", "g2", "g3", "g4", "1_villager", "v0"]
	if t == 0:
		for i in 5: sim.spawn_local_unit("g%d" % i, 1, "infantry", "iron_kingdom", ground(-4.0 + i * 2.0, 4.0) + Vector3.UP * 0.1)
		sim.spawn_local_unit("v0", 1, "villager", "iron_kingdom", ground(3, 6) + Vector3.UP * 0.1)
		var wall = sim.WALL_SCENE.instantiate()
		sim.buildings_container.add_child(wall)
		wall.setup_from_points(StoneWallMesher.normalize_points([Vector3(12, 0, 14.5), Vector3(28, 0, 14.5)]), 1, false, "stone_wall")
		loader.rebuild_navigation()
	if t == 30:
		send({"type": "MOVE", "unit_ids": ids + ["1_villager", "no_such_unit"], "target": ground(0, -16)})
	if t == 60:
		check("villagers match soldier pace", unit("v0").velocity.length() < 4.7, "%.2f m/s" % Vector2(unit("v0").velocity.x, unit("v0").velocity.z).length())
	if t == 480:
		_check_formation(ids, ground(0, -16), 0.9)
		check("soldiers in front", unit("g2").global_position.z < unit("v0").global_position.z - 0.5)
		send({"type": "MOVE", "unit_ids": ids, "target": ground(20, 13)})
	if t == 1300:
		var wrong_side := 0
		for id in ids:
			if unit(id).global_position.z > 14.5: wrong_side += 1
		check("nobody sent round the wall", wrong_side == 0, wrong_side)
		_check_formation(ids, ground(20, 13), 0.7)
		send({"type": "ATTACK", "unit_ids": ids, "target_id": "raider_0"})
	if t == 1310:
		check("whole group attacks", ids.all(func(id): return unit(id)._attack_target == unit("raider_0")))
		send({"type": "GATHER", "unit_ids": ["1_villager", "v0", "g0"], "node_id": "tree_0"})
	if t == 1320:
		check("villagers gather, soldier ignores it", unit("v0").is_gathering() and unit("1_villager").is_gathering() and not unit("g0").is_gathering())
		return true
	return false


func _check_formation(ids: Array, target: Vector3, min_gap: float) -> void:
	var farthest := 0.0
	var closest := INF
	var moving := 0
	for id in ids:
		var u := unit(id)
		farthest = maxf(farthest, Vector2(u.global_position.x - target.x, u.global_position.z - target.z).length())
		if u.is_moving(): moving += 1
		for other in ids:
			if other != id: closest = minf(closest, u.global_position.distance_to(unit(other).global_position))
	check("group arrived and settled", farthest < 4.0 and moving == 0, "farthest %.1f m, %d moving" % [farthest, moving])
	check("group keeps its spacing", closest > min_gap, "closest pair %.2f m" % closest)


func _mouse(button: int, pressed: bool, at: Vector2, shift := false) -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_SHIFT
	key.pressed = shift
	Input.parse_input_event(key)
	var motion := InputEventMouseMotion.new()
	motion.position = at
	motion.global_position = at
	Input.parse_input_event(motion)
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = at
	event.global_position = at
	Input.parse_input_event(event)
	Input.flush_buffered_events()


# Real mouse and keyboard events through the camera: box, Shift, orders, deaths.
func _case_input(t: int) -> bool:
	var cam = loader.get_node("Camera3D")
	var hud = loader.get_node("PlayerHud")
	var at := func(id): return cam.unproject_position(unit(id).global_position + Vector3.UP * 0.9)
	var names := func(): return cam.selected_units.map(func(u): return str(u.name))
	match t:
		0:
			cam.enable_edge_scroll = false
			sim.spawn_local_unit("s0", 1, "infantry", "iron_kingdom", ground(4, 0) + Vector3.UP * 0.1)
			sim.spawn_local_unit("far", 1, "infantry", "iron_kingdom", ground(-9, -3) + Vector3.UP * 0.1)
			sim.spawn_local_unit("enemy", -1, "villager", "iron_kingdom", ground(2.9, -1.5) + Vector3.UP * 0.1)
		20:
			notes["from"] = at.call("1_villager") + Vector2(-60, -90)
			notes["to"] = at.call("s0") + Vector2(60, 60)
			_mouse(MOUSE_BUTTON_LEFT, true, notes.from)
		22:
			check("no change until release", cam.selected_units.is_empty())
			_mouse(MOUSE_BUTTON_LEFT, false, notes.to)
		24:
			check("box picks own units only", names.call().size() == 3 and not "enemy" in names.call() and not "far" in names.call(), names.call())
			check("panel shows the group", hud.unit_name_label.text == "3 units", hud.unit_class_label.text)
			check("villager can build from a group", hud.build_menu.visible and cam.selected_unit.name == &"1_villager")
			_mouse(MOUSE_BUTTON_LEFT, true, at.call("far"), true)
			_mouse(MOUSE_BUTTON_LEFT, false, at.call("far"), true)
		26:
			check("shift-click adds", names.call().size() == 4)
			_mouse(MOUSE_BUTTON_LEFT, true, at.call("s0"), true)
			_mouse(MOUSE_BUTTON_LEFT, false, at.call("s0"), true)
		28:
			check("shift-click removes", names.call().size() == 3 and not "s0" in names.call())
			_mouse(MOUSE_BUTTON_LEFT, true, notes.from, true)
			_mouse(MOUSE_BUTTON_LEFT, false, notes.to, true)
		30:
			check("shift-box adds", names.call().size() == 4)
			_mouse(MOUSE_BUTTON_RIGHT, true, at.call("enemy"))
			_mouse(MOUSE_BUTTON_RIGHT, false, at.call("enemy"))
		40:
			check("right-click enemy: all attack", cam.selected_units.all(func(u): return u._attack_target == unit("enemy")))
			var spot: Vector2 = cam.unproject_position(ground(0, 5))
			notes["low"] = spot
			_mouse(MOUSE_BUTTON_RIGHT, true, spot)
			_mouse(MOUSE_BUTTON_RIGHT, false, spot)
		50:
			check("right-click ground: all move", cam.selected_units.all(func(u): return u.is_moving() and u._attack_target == null))
			unit("far").apply_damage(999.0)
		52:
			check("dead unit leaves the selection", names.call().size() == 3 and not "far" in names.call())
			var view: Vector2 = root.get_visible_rect().size
			notes["bare"] = Vector2(view.x * 0.7, view.y - 60.0)
			_mouse(MOUSE_BUTTON_LEFT, true, notes.bare)
			_mouse(MOUSE_BUTTON_LEFT, false, notes.bare)
		54:
			check("click beside the panel reaches the map", cam.selected_units.is_empty() or cam.selected_building != null)
			_mouse(MOUSE_BUTTON_LEFT, true, at.call("1_villager"))
			_mouse(MOUSE_BUTTON_LEFT, false, at.call("1_villager"))
		56:
			check("single click still selects one", names.call() == ["1_villager"], names.call())
			return true
	return false


# Build a farm, work it, run it dry, reseed it. One farmer per farm; nobody walks around it.
func _case_farm(t: int) -> bool:
	var farms := func(): return sim.buildings_container.get_children().filter(func(b): return b.building_type == "farm")
	if t == 0:
		for r in 3: unit("raider_%d" % r).apply_damage(999.0)
		check("no farm without a town hall", not root.get_node("BuildingCatalog").can_player_place("farm", 1))
		place("town_hall", 1, ground(-8, -4))
		loader.rebuild_navigation()
		sim.spawn_local_unit("v0", 1, "villager", "iron_kingdom", ground(3, 6) + Vector3.UP * 0.1)
		sim.spawn_local_unit("v1", 1, "villager", "iron_kingdom", ground(5, 6) + Vector3.UP * 0.1)
	if t == 10:
		send({"type": "PLACE_FOUNDATION", "unit_id": "v0", "building_type": "farm", "target": ground(-3, 3)})
		send({"type": "PLACE_FOUNDATION", "unit_id": "v1", "building_type": "farm", "target": ground(-7, 3)})
	if t == 20:
		check("two foundations, 60 wood", farms.call().size() == 2 and state.get_resource(1, "wood") == 140, farms.call().size())
		check("farms may not overlap", sim.get_placement_problem("farm", ground(-4, 3)) == "overlaps a building")
	if t == 400:
		check("built and worked without another order", farms.call().all(func(f): return f.is_complete and f.amount < 250) and unit("v0").is_gathering() and unit("v1").is_gathering())
		send({"type": "GATHER", "unit_id": "1_villager", "node_id": str(farms.call()[0].name)})
		var path := NavigationServer3D.map_get_path(loader.get_world_3d().navigation_map, ground(-3, 7), ground(-3, -1), true)
		check("paths go straight across", path.size() == 2 or absf(path[1].x + 3.0) < 0.5, path.size())
	if t == 420:
		check("no third farmer on two farms", not unit("1_villager").is_gathering())
		unit("v1").set_movement_target(ground(6, 6))
		send({"type": "GATHER", "unit_id": "1_villager", "node_id": str(farms.call()[0].name)})
	if t == 440:
		check("sent to the free one instead", unit("1_villager")._gather_node == farms.call()[1])
	if t == 1900:
		check("food delivered", state.get_resource(1, "food") > 200, state.get_resource(1, "food"))
		notes["wood"] = state.get_resource(1, "wood")
		farms.call()[0].amount = 1
		root.get_node("TechState").complete(1, "horse_collar")
		check("horse collar adds to the crop", farms.call()[0].amount == 76 and farms.call()[0].max_amount == 325)
		farms.call()[0].amount = 1
	if t == 3200:
		check("reseeded for wood", state.get_resource(1, "wood") == notes.wood - 30 and farms.call()[0].amount > 250, [state.get_resource(1, "wood"), farms.call()[0].amount])
		check("same farmer still on it", unit("v0")._gather_node == farms.call()[0])
		state.spend(1, {"wood": state.get_resource(1, "wood")})
		farms.call()[0].amount = 1
	if t == 4500:
		check("fallow without wood, farmer stops", farms.call()[0].is_depleted() and not unit("v0").is_gathering())
		state.add_resource(1, "wood", 40)
		send({"type": "GATHER", "unit_id": "v0", "node_id": str(farms.call()[0].name)})
	if t == 4510:
		check("sending a villager reseeds it", farms.call()[0].amount == 325 and state.get_resource(1, "wood") == 10 and unit("v0").is_gathering())
		var enemy := place("farm", -1, ground(4, -4))
		send({"type": "GATHER", "unit_id": "v1", "node_id": str(enemy.name)})
		notes["enemy"] = enemy
	if t == 4530:
		check("enemy farms are off limits", not unit("v1").is_gathering())
		send({"type": "ATTACK", "unit_ids": ["1_infantry", "1_villager"], "target_id": str(notes.enemy.name)})
	if t > 4530 and (not is_instance_valid(notes.enemy) or notes.enemy.is_dead) or t > 6500:
		check("but can be destroyed", t < 6500, "%.1f s" % ((t - 4530) / 60.0))
		return true
	return false


# Arrows: over walls, not through buildings or ridges, slowed by pierce armor.
func _case_archer(t: int) -> bool:
	if t == 0:
		for r in 3: unit("raider_%d" % r).apply_damage(999.0)
		var wall = sim.WALL_SCENE.instantiate()
		sim.buildings_container.add_child(wall)
		wall.setup_from_points(StoneWallMesher.normalize_points([Vector3(-6, 0, -5), Vector3(6, 0, -5)]), 1, false, "stone_wall")
		notes = {"house": place("house", -1, ground(14, 6)), "clips": {}}
		loader.rebuild_navigation()
		sim.spawn_local_unit("a", 1, "archer", "iron_kingdom", ground(0, -2) + Vector3.UP * 0.1)
		sim.spawn_local_unit("b", -1, "villager", "iron_kingdom", ground(0, -6) + Vector3.UP * 0.1)
		sim.spawn_local_unit("c", 1, "archer", "iron_kingdom", ground(14, 9) + Vector3.UP * 0.1)
		sim.spawn_local_unit("d", -1, "villager", "iron_kingdom", ground(14, 3) + Vector3.UP * 0.1)
	if t == 15:
		notes["from"] = unit("a").global_position
		check("house blocks the shot", not unit("c")._can_hit(unit("d"), 0.0))
		check("wall does not", unit("a")._can_hit(unit("b"), 0.0))
	if t > 15 and t < 200:
		if unit("a").model.current_clip() != "": notes.clips[unit("a").model.current_clip()] = true
		if unit("a")._swing_landed and not notes.has("loosed"): notes["loosed"] = t
		if unit("b").health < 40.0 and not notes.has("hit"):
			notes["hit"] = t
			check("arrow does 5 damage on arrival", unit("b").health == 35.0 and t - notes.loosed > 5, "%d ticks in flight" % (t - notes.loosed))
	if t == 200:
		var shooter := unit("a")
		shooter._swing_time = 0.5
		shooter._swing_landed = true
		shooter.set_movement_target(shooter.global_position)
		check("moving does not reset the reload", shooter._swing_time == 0.5)
		shooter.assign_attack_task(unit("b"))
		check("stood still to shoot", unit("a").global_position.distance_to(notes.from) < 0.3)
		check("shooting clip played", notes.clips.has("2H_Ranged_Shoot"), notes.clips.keys())
		check("moved round the house for a shot", unit("d").health < 40.0, unit("d").health)
	if t == 900:
		check("target killed", unit("b") == null or unit("b").is_dead)
		unit("1_infantry").set_movement_target(ground(-20, 0))
		send({"type": "ATTACK", "unit_ids": ["a", "c"], "target_id": str(notes.house.name)})
	if t == 1700:
		check("arrows only scratch buildings", notes.house.health < 200.0 and notes.house.health > 180.0, notes.house.health)
		sim.spawn_local_unit("k", -1, "cavalry", "iron_kingdom", ground(0, 9))
		var before: float = unit("k").health
		unit("k").take_hit(5.0, null, true)
		check("pierce armor counts against arrows", unit("k").health == before - 3.0)
		unit("k").apply_damage(999.0)
		unit("a").set_movement_target(ground(-10, -24))
		sim.spawn_local_unit("r", -1, "villager", "iron_kingdom", ground(-10, -33))
	if t == 2700:
		var gap: float = unit("a").global_position.distance_to(unit("r").global_position)
		unit("a").attack_range = 30.0
		check("a ridge blocks the shot", not unit("a")._can_hit(unit("r"), 0.0), "%.1f m apart" % gap)
		return true
	return false


# For about the same price: infantry > cavalry > archers > infantry.
func _case_counters(t: int) -> bool:
	const FIGHTS := [["infantry", "cavalry"], ["cavalry", "archer"], ["archer", "infantry"]]
	const COUNTS := [[6, 5], [5, 9], [7, 5]] # 480 / 500, 500 / 495, 385 / 400 resources
	if t == 0:
		for r in 3: unit("raider_%d" % r).apply_damage(999.0)
		for id in ["1_infantry", "1_villager"]: unit(id).set_movement_target(ground(-38, 0))
		notes = {"fight": -1, "until": 60}
	if t < 60: return false
	var alive := func(side): return sim.units_container.get_children().filter(func(u): return str(u.name).begins_with("f%d_%s" % [notes.fight, side]) and not u.is_dead)
	if notes.fight >= 0:
		var a: Array = alive.call("a")
		var b: Array = alive.call("b")
		if a.is_empty() or b.is_empty() or t > notes.until:
			check("%s beat %s" % FIGHTS[notes.fight], b.is_empty() and not a.is_empty(), "%d left to %d after %.0f s" % [a.size(), b.size(), (t - notes.start) / 60.0])
			for u in a + b: u.apply_damage(9999.0)
			if notes.fight == 2: return true
			notes.until = 0
	if notes.fight < 0 or notes.until == 0:
		notes.fight += 1
		notes.start = t
		notes.until = t + 3000
		for side in 2:
			var count: int = COUNTS[notes.fight][side]
			for i in count:
				sim.spawn_local_unit("f%d_%s%d" % [notes.fight, "ab"[side], i], [1, -1][side], FIGHTS[notes.fight][side], "iron_kingdom", ground((i - count * 0.5) * 1.6, [-3, -11][side]) + Vector3.UP * 0.1)
		for side in 2:
			for i in COUNTS[notes.fight][side]:
				unit("f%d_%s%d" % [notes.fight, "ab"[side], i]).assign_attack_task(unit("f%d_%s%d" % [notes.fight, "ba"[side], i % COUNTS[notes.fight][1 - side]]))
	return false


# User model packs: used where they work, ignored where they do not, never outside their folder.
func _case_packs(t: int) -> bool:
	if t > 0: return false
	var packs = root.get_node("ModelPacks")
	write_test_pack("good", {
		"name": "Test Pack", "author": "Tester",
		"units": {"infantry": {"model": "soldier.glb", "scale": 1.0, "clips": {"idle": "Idle", "run": "Running_B"}}},
		"buildings": {"house": {"model": "soldier.glb"}, "town_hall": {"model": "missing.glb"}, "stable": "nonsense"},
		"resources": {"tree": {"models": ["../../secret.glb"]}, "gold_vein": {"models": ["res://src/assets/low_poly/units/horse.glb"]}},
	})
	DirAccess.make_dir_recursive_absolute("user://model_packs/broken")
	FileAccess.open("user://model_packs/broken/pack.json", FileAccess.WRITE).store_string("{ oops")
	var listed := {}
	for pack in packs.get_packs(): listed[pack.id] = pack
	check("packs listed", listed.has("low_poly") and listed.has("good") and listed["good"].name == "Test Pack", listed.keys())
	check("built-in pack is fine", listed["low_poly"].problem == "")
	check("broken pack explained", listed["broken"].problem.contains("line 1"), listed["broken"].problem)
	check("bad entry explained", listed["good"].problem != "", listed["good"].problem)

	var size_before: Vector3 = place("house", 1, ground(6, 6)).collision_shape.shape.size
	packs.use_pack("good")
	check("own model used", packs.get_entry("units", "infantry").get("model") == "soldier.glb")
	for wanted in [["buildings", "town_hall"], ["buildings", "stable"], ["resources", "tree"], ["resources", "gold_vein"], ["units", "archer"]]:
		check("built-in %s instead" % wanted[1], packs.get_entry(wanted[0], wanted[1]) == packs.BUILT_IN.PACK[wanted[0]][wanted[1]])
	sim.spawn_local_unit("s", 1, "infantry", "iron_kingdom", ground(2, 2))
	check("animations mapped", unit("s").model.current_clip() == "Idle")
	unit("s").model.show_activity("attack") # not in the pack: must not complain
	unit("s").model.show_activity("run", 5.0)
	check("run clip mapped", unit("s").model.current_clip() == "Running_B")
	check("rules do not depend on the pack", place("house", 1, ground(12, 6)).collision_shape.shape.size == size_before)
	packs.use_pack("broken")
	check("broken pack falls back", packs.get_entry("units", "infantry") == packs.BUILT_IN.PACK["units"]["infantry"])
	packs.use_pack("low_poly")
	return true


func write_test_pack(id: String, definition: Dictionary) -> void:
	var dir := "user://model_packs/" + id
	DirAccess.make_dir_recursive_absolute(dir)
	FileAccess.open(dir + "/soldier.glb", FileAccess.WRITE).store_buffer(FileAccess.get_file_as_bytes("res://src/assets/characters/Barbarian.glb"))
	FileAccess.open(dir + "/pack.json", FileAccess.WRITE).store_string(JSON.stringify(definition))


func _key(code: int) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
	Input.flush_buffered_events()


# Forests are mirrored for fairness, leave other resources free, and every tree can be reached.
func _case_forests(_t: int) -> bool:
	var trees: Array = sim.resources_container.get_children().filter(func(n): return n.kind == "tree")
	var others: Array = sim.resources_container.get_children().filter(func(n): return n.kind != "tree")
	var flat := func(n): return Vector2(n.global_position.x, n.global_position.z)
	check("enough trees", trees.size() >= (24 if map_id == "flat_arena" else 150), trees.size())
	var lonely := 0
	for i in range(0, trees.size(), 2):
		if flat.call(trees[i]).distance_to(-flat.call(trees[i + 1])) > 0.001: lonely += 1
	check("both halves are the same", trees.size() % 2 == 0 and lonely == 0, lonely)
	var closest := INF
	var crowded := INF
	for tree in trees:
		for other in others: closest = minf(closest, flat.call(tree).distance_to(flat.call(other)))
		for other in trees:
			if other != tree: crowded = minf(crowded, flat.call(tree).distance_to(flat.call(other)))
	check("no tree on top of another resource", closest > 1.3, "%.2f m" % closest)
	check("trees have room", crowded > 1.0, "%.2f m" % crowded)
	var nav: RID = loader.get_world_3d().navigation_map
	var unreachable := 0
	for tree in trees:
		var at: Vector3 = tree.global_position
		var route := NavigationServer3D.map_get_path(nav, ground(0, 0), at, true)
		if route.is_empty() or Vector2(route[-1].x - at.x, route[-1].z - at.z).length() > 1.0: unreachable += 1
	check("every tree can be reached", unreachable == 0, unreachable)
	return true


# What is drawn is what units stand on, and it shows where trees and buildings are.
func _case_ground(_t: int) -> bool:
	var painter = loader._painter
	var strength := func(channel: int, at: Vector3) -> int:
		var cell := Vector2i(((Vector2(at.x, at.z) / painter._half + Vector2.ONE) * 0.5 * painter.MASK_SIZE).floor())
		return painter._mask[(cell.y * painter.MASK_SIZE + cell.x) * 3 + channel]
	if loader._heightfield != null:
		var points: PackedVector3Array = loader._heightfield.get_node("Surface").mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var off := 0
		for point in points:
			if absf(point.y - sim.get_ground_height(point.x, point.z)) > 0.01: off += 1
		check("drawn surface matches the ground", points.size() > 4000 and off == 0, off)
	var trees: Array = sim.resources_container.get_children().filter(func(n): return n.kind == "tree")
	check("forest floor under every tree", trees.all(func(n): return strength.call(0, n.position) > 200))
	check("grass in the open", strength.call(0, ground(0, 0)) == 0 and strength.call(1, ground(0, 0)) == 0)
	place("house", 1, ground(0, 0))
	check("nothing painted before the map changes", strength.call(1, ground(0, 0)) == 0)
	loader.rebuild_navigation()
	check("bare earth around a building", strength.call(1, ground(0, 0)) == 255)
	return true


# Everything at one moment that must be the same again, as lines of text.
func _describe_match() -> PackedStringArray:
	var state: Dictionary = root.get_node("SaveGames").capture()
	state.erase("camera")
	var lines := PackedStringArray()
	for section in state:
		if state[section] is Array:
			for entry in state[section]:
				for key in entry: lines.append("%s %s %s = %s" % [section, entry.name, key, var_to_str(entry[key])])
		else:
			for key in state[section] if state[section] is Dictionary else []: lines.append("%s %s = %s" % [section, key, var_to_str(state[section][key])])
	return lines


# Plays on from a saved moment, then loads it and plays the same stretch again. Any
# difference is something that was not saved.
func _case_saves(t: int) -> bool:
	const PLAY_ON := 1200
	var args := OS.get_cmdline_user_args()
	var save_at := int(args[2]) if args.size() > 2 else 420 # any moment has to work
	var saves = root.get_node("SaveGames")
	if t == 0:
		notes = {"runs": [], "orders": 0}
		place("town_hall", 1, ground(8, -8)).name = "hall"
		place("barracks", 1, ground(-8, -8)).name = "barracks"
		place("house", 1, ground(14, 2)).name = "house"
		place("archery_range", 1, ground(-14, 2)).name = "range"
		place("farm", 1, ground(6, 6)).name = "farm"
		place("house", -1, ground(-6, 10)).name = "enemy"
		sim.spawn_wall("wall", "stone_wall", -1, StoneWallMesher.normalize_points([Vector3(-2, 0, 14), Vector3(5, 0, 14)]), false)
		loader.rebuild_navigation()
		root.get_node("TechState").complete(1, "loom")
		for i in 6: sim.spawn_local_unit("v%d" % i, 1, "villager", "iron_kingdom", ground(i * 1.5 - 4, 0) + Vector3.UP * 0.1)
		for i in 3: sim.spawn_local_unit("a%d" % i, 1, "archer", "iron_kingdom", ground(i * 2 - 8, 4) + Vector3.UP * 0.1)
		for i in 2: sim.spawn_local_unit("e%d" % i, -1, "infantry", "iron_kingdom", ground(i * 2 - 8, 16) + Vector3.UP * 0.1)
		for id in ["food", "wood", "gold", "stone"]: state.add_resource(1, id, 1500)
		sim.resources_container.get_node("tree_0").take(40)
		sim.resources_container.get_node("tree_2").take(1000)
		send({"type": "GATHER", "unit_ids": ["v0", "v1"], "node_id": "tree_0"})
		send({"type": "GATHER", "unit_ids": ["v2"], "node_id": "farm"})
		send({"type": "GATHER", "unit_ids": ["v3"], "node_id": "gold_vein_0"})
		send({"type": "ATTACK", "unit_ids": ["v4"], "target_id": "wall"})
		send({"type": "ATTACK", "unit_ids": ["1_infantry"], "target_id": "enemy"})
		send({"type": "RESEARCH", "building_id": "hall", "tech_id": "feudal_age", "owner_id": 1})
		sim.tick_finished.connect(func(ticks):
			if ticks == notes.get("save_tick", -100000) + 100:
				notes.orders += 1
				send({"type": "TRAIN_UNIT", "building_id": "hall", "unit_type": "villager", "owner_id": 1})
				send({"type": "PLACE_FOUNDATION", "unit_id": "v5", "building_type": "house", "target": ground(0, -14)})
				send({"type": "MOVE", "unit_ids": ["a0", "a1", "v4"], "target": ground(4, -4)})
			if ticks == notes.get("save_tick", -100000) + PLAY_ON: notes.runs.append(_describe_match()))
	if t == save_at - 2: # one order still on its way when the match is saved
		send({"type": "MOVE", "unit_ids": ["v5"], "target": ground(12, 8)})
	if t == save_at:
		notes.arrows = sim._arrows.size()
		notes.before = _describe_match()
		notes.save_tick = sim.current_tick
		var took := Time.get_ticks_msec()
		var problem: String = saves.save("Test match")
		check("saved", problem == "", problem)
		print("  saving took %d ms" % (Time.get_ticks_msec() - took))
	if notes.runs.size() == 1 and not notes.has("loaded_at"):
		notes.loaded_at = t
		var problem: String = saves.continue_single_player(saves.get_path_for("Test match"))
		check("loading starts", problem == "", problem)
	if notes.has("loaded_at") and t == notes.loaded_at + 3 and sim.is_running():
		check("back at the saved moment", absi(sim.current_tick - notes.save_tick) <= 3, sim.current_tick - notes.save_tick)
		check("felled tree is a log, a used up one a stump", sim.resources_container.get_node("tree_0")._log != null and sim.resources_container.get_node_or_null("tree_2") == null)
		check("raiders are not doubled", sim.units_container.get_children().filter(func(u): return str(u.name).begins_with("raider")).size() <= 3)
	if notes.runs.size() == 2:
		check("the test gave its orders both times", notes.orders == 2)
		var differences: Array = Array(notes.runs[0]).filter(func(line): return not line in notes.runs[1])
		check("both runs end the same", differences.is_empty() and notes.runs[0].size() == notes.runs[1].size(), "%d of %d values differ" % [differences.size(), notes.runs[0].size()])
		for line in differences.slice(0, 25): print("     ", line.left(200))
		var moved: Array = Array(notes.before).filter(func(line): return not line in notes.runs[0])
		check("and a lot happened meanwhile", moved.size() > 50, "%d values changed, %d arrows in the air when saved" % [moved.size(), notes.arrows])
		return true
	if t > 5000:
		check("finished in time", false, [notes.runs.size(), sim.current_tick])
		return true
	return false


# Broken, foreign and missing files are refused; the menus save, replace, load and delete.
func _case_savefiles(t: int) -> bool:
	var saves = root.get_node("SaveGames")
	var hud = loader.get_node_or_null("PlayerHud")
	var button := func(menu, text): return menu.find_children("*", "Button", true, false).filter(func(b): return b.text == text)[0]
	match t:
		0:
			check("saved", saves.save("Good: one?") == "")
			var path: String = saves.get_path_for("Good: one?")
			check("safe file name", FileAccess.file_exists(path) and path.get_file().is_valid_filename(), path)
			check("stays in its folder", saves.get_path_for("../../x").get_base_dir() == "user://saves", saves.get_path_for("../../x"))
			check("needs a name", saves.save("  ") != "")
			var bytes := FileAccess.get_file_as_bytes(path)
			print("  file size %d KB" % (bytes.size() / 1024))
			var spoiled := bytes.duplicate()
			spoiled[-20] = spoiled[-20] ^ 255
			var files := {"cut": bytes.slice(0, bytes.size() - 50), "short": bytes.slice(0, 40), "spoiled": spoiled, "empty": PackedByteArray(), "foreign": "hello, this is a text file, not a match".to_utf8_buffer()}
			for id in files:
				FileAccess.open(saves.get_path_for(id), FileAccess.WRITE).store_buffer(files[id])
				check("refuses: " + id, saves.continue_single_player(saves.get_path_for(id)) != "", saves.read(saves.get_path_for(id)).problem)
			check("refuses a missing file", saves.continue_single_player("user://saves/none.save") != "")
			check("nothing pending", saves.pending.is_empty() and sim.is_running())
			check("single-player saves are not offered in the lobby", saves.get_list(true).all(func(s): return s.problem != "") and saves.get_list(false).size() == 6)
			for id in files: saves.delete(saves.get_path_for(id))
			unit("1_villager").apply_damage(7.0)
			hud.open_pause_menu()
			button.call(hud.get_node("PauseMenu"), "Save game").pressed.emit()
		3:
			var menu = hud.get_node("PauseMenu/SavesMenu")
			check("lists the old one", menu._list.item_count == 1 and menu._list.get_item_text(0).contains("Bumpy Hills"), menu._list.get_item_text(0))
			menu._list.select(0)
			menu._on_selected(0)
			button.call(menu, "Save").pressed.emit()
			check("asks before replacing", hud.get_node("PauseMenu").has_node("SavesMenu") and menu._confirm_button.text == "Replace the old one?")
			menu._confirm_button.pressed.emit()
		6:
			check("saved and closed", not hud.has_node("PauseMenu/SavesMenu") and hud.get_node("PauseMenu")._panel.visible and "Game saved" in hud._notices.get_texts())
			button.call(hud.get_node("PauseMenu"), "Load game").pressed.emit()
			unit("1_infantry").apply_damage(9999.0)
		9:
			var menu = hud.get_node("PauseMenu/SavesMenu")
			check("nothing to load until one is picked", menu._confirm_button.disabled)
			menu._list.select(0)
			menu._on_selected(0)
			menu._confirm_button.pressed.emit()
		30:
			check("match is back and runs", not paused and sim.is_running() and sim.current_tick > 5 and not hud.has_node("PauseMenu"), sim.current_tick)
			check("as it was saved", unit("1_infantry") != null and not unit("1_infantry").is_dead and unit("1_villager").health == unit("1_villager").max_health - 7.0)
			check("starts with one army", sim.units_container.get_child_count() == 5, sim.units_container.get_child_count())
			sim.current_tick = saves.AUTOSAVE_TICKS - 1
		32:
			check("saves by itself every few minutes", FileAccess.file_exists(saves.get_path_for(saves.AUTOSAVE_NAME)))
			saves.delete(saves.get_path_for(saves.AUTOSAVE_NAME))
			hud.open_pause_menu()
			hud.get_node("PauseMenu")._leave()
		40:
			current_scene.load_button.pressed.emit()
			var menu = current_scene.get_node("SavesMenu")
			menu._list.select(0)
			menu._on_selected(0)
			menu._delete_button.pressed.emit()
			check("asks before deleting", saves.get_list(false).size() == 1)
			menu._delete_button.pressed.emit()
			check("deleted", saves.get_list(false).is_empty() and menu._confirm_button.disabled)
			return true
	return false


# Felling is only for show: the wood counts the same, and stumps are no resource.
func _case_trees(t: int) -> bool:
	if t == 0:
		var trees: Array = sim.resources_container.get_children().filter(func(n): return n.kind == "tree")
		notes.count = sim.resources_container.get_child_count()
		notes.tree = trees[0]
		notes.other = trees[1]
		notes.tree.take(5)
		check("first blows leave it standing", not notes.tree._is_felled)
		check("wood taken", notes.tree.take(35) == 35 and notes.tree.amount == 60, notes.tree.amount)
		check("tree comes down", notes.tree._is_felled and notes.tree._stump != null)
		check("the others stand", not notes.other._is_felled)
	if t == 240:
		check("lies there as a log", notes.tree._log != null and notes.tree._visual_root.get_child_count() == 1)
		check("stump is not among the resources", sim.resources_container.get_child_count() == notes.count)
		notes.tree.refresh_model()
		check("still a log after changing the model pack", notes.tree._log != null and notes.tree._stump != null)
		notes.stump = notes.tree._stump
		check("gives the rest of its wood", notes.tree.take(1000) == 60)
	if t == 250:
		check("log gone, stump left", not is_instance_valid(notes.tree) and is_instance_valid(notes.stump))
		return true
	return false


# Escape menu, pop-ups for orders that fail, and no rings.
func _case_menus(t: int) -> bool:
	var hud = loader.get_node_or_null("PlayerHud")
	var cam = loader.get_node_or_null("Camera3D")
	var press := func(container, label) -> String: # what pops up when this button is clicked
		for panel in hud._notices._seconds_left.keys(): hud._notices._remove(panel)
		for button in container.get_children():
			if button.text.begins_with(label) and not button.is_queued_for_deletion():
				button.pressed.emit()
				return "; ".join(hud._notices.get_texts())
		return "no such button"
	var nobody: Array[CharacterBody3D] = []
	match t:
		0:
			cam.enable_edge_scroll = false
			for r in 3: unit("raider_%d" % r).apply_damage(999.0)
			var v := unit("1_villager")
			check("no rings, no bar until selected", v.model.find_children("*", "MeshInstance3D", true, false).all(func(m): return not m.mesh is TorusMesh) and not v.model._health_bar.visible)
			cam._select([v] as Array[CharacterBody3D])
			check("selected shows the health bar", v.model._health_bar.visible)
			check("nothing pops up unasked", hud._notices.get_texts().is_empty())
			check("house needs a town hall", press.call(hud.build_buttons, "House") == "Needs a finished Town Hall")
			_key(KEY_ESCAPE)
		3:
			check("escape opens the menu and pauses", hud.has_node("PauseMenu") and paused)
			notes["tick"] = sim.current_tick
		20:
			check("match stands still", sim.current_tick == notes.tick)
			hud.get_node("PauseMenu")._open_settings()
			_key(KEY_ESCAPE)
		23:
			check("escape in settings returns to the menu", hud.has_node("PauseMenu") and hud.get_node("PauseMenu")._panel.visible)
			_key(KEY_ESCAPE)
		26:
			check("escape resumes", not hud.has_node("PauseMenu") and not paused)
			place("town_hall", 1, ground(8, -8)).name = "hall"
			state.spend(1, {"food": 180})
			cam._select(nobody, sim.buildings_container.get_node("hall"))
			var said: String = press.call(hud.train_buttons, "Iron Kingdom Villager")
			check("no food for a villager", said == "Not enough food (30 more)", said)
			said = press.call(hud._research_buttons, "Feudal Age")
			check("age needs a barracks", said == "Needs a Barracks", said)
			place("barracks", 1, ground(14, -2)).name = "barracks"
			said = press.call(hud._research_buttons, "Feudal Age")
			check("then food", said == "Not enough food (180 more)", said)
			for i in 3: sim.spawn_local_unit("p%d" % i, 1, "villager", "iron_kingdom", ground(i * 2, 6))
			state.add_resource(1, "food", 5000)
			said = press.call(hud.train_buttons, "Iron Kingdom Villager")
			check("not enough houses", said == "Not enough houses (5 / 5 people)", said)
			said = press.call(hud._research_buttons, "Loom")
			check("working buttons say nothing", said == "", said)
		33:
			check("and do their job", sim.buildings_container.get_node("hall").research_id == "loom")
			cam._select([unit("1_villager")] as Array[CharacterBody3D])
			var said: String = press.call(hud.build_buttons, "Blacksmith")
			check("locked building names the age", said == "Needs Feudal Age", said)
			cam._handle_foundation_placement(Vector2.ZERO)
			press.call(hud.build_buttons, "House")
			check("house can be placed", cam._placing_building_id == "house")
			cam._handle_foundation_placement(cam.unproject_position(sim.buildings_container.get_node("hall").global_position))
			check("blocked spot explained, still placing", hud._notices.get_texts() == ["Overlaps a building"] and cam._placing_building_id == "house", hud._notices.get_texts())
			_key(KEY_ESCAPE)
			state.spend(1, {"wood": state.get_resource(1, "wood")})
			send({"type": "PLACE_FOUNDATION", "unit_id": "1_villager", "building_type": "house", "target": ground(-8, -8)})
			send({"type": "TRAIN_UNIT", "building_id": "hall", "unit_type": "villager", "owner_id": 1})
		45:
			check("escape cancels placing first", cam._placing_building_id == "" and not hud.has_node("PauseMenu"))
			check("orders refused later are explained too", "Not enough wood (30 more)" in hud._notices.get_texts() and "Not enough houses (5 / 5 people)" in hud._notices.get_texts(), hud._notices.get_texts())
			sim.order_failed.emit(-1, "enemy business")
			for i in 5: hud.notify("Not enough wood (30 more)")
			check("no copies, nothing about the enemy", hud._notices.get_texts().count("Not enough wood (30 more)") == 1 and not "enemy business" in hud._notices.get_texts())
			root.get_node("ModelPacks").refresh_match()
		240:
			check("messages fade away", hud._notices.get_texts().is_empty())
			_key(KEY_ESCAPE)
		243:
			hud.get_node("PauseMenu")._leave()
			return false
		248:
			check("main menu, not left paused", current_scene.scene_file_path == "res://src/Menu1_Main.tscn" and not paused)
			return true
	return false
