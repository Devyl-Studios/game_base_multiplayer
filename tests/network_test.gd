extends SceneTree

# Two-process multiplayer check over localhost, in real time (about 40 s). Start both:
#   godot --headless --path . -s tests/network_test.gd -- host
#   godot --headless --path . -s tests/network_test.gd -- join
# The joining player drives the game with real mouse events: box select, group orders,
# building, training, gathering, fighting. Both sides print STATE lines at the same ticks;
# the lines must be identical. The joiner uses another model pack, which must not matter.

const DEFAULT_PORT := 9107 # override with a second argument to run several matches at once
const LAST_TICK := 2100
var role := ""
var port := DEFAULT_PORT
var finished_frame := -1
var frame := 0
var driving := false
var failed := false
var leave_early := false # host quits mid-match: the joiner must win and keep control
var result := []
var requested_start := false
var joined_id := 0
var joined_match_id := 0
var last_check := -1
var sim: Node
var net: Node
var state: Node
var cam: Camera3D


func _physics_process(_delta: float) -> bool:
	frame += 1
	if frame == 3:
		root.size = Vector2i(1280, 720) # headless windows start at 64x64
		var args := OS.get_cmdline_user_args()
		role = args[0]
		if args.size() > 1: port = int(args[1])
		leave_early = args.size() > 2 and args[2] == "leave"
		sim = root.get_node("SimulationManager")
		net = root.get_node("MultiPlayerManager")
		state = root.get_node("PlayerState")
		root.get_node("MapCatalog").set_selected_map("bumpy_hills")
		if role == "host": net.host_game(port)
		else: _use_other_models()
	if frame == 90 and role == "join": net.join_game("127.0.0.1", port)
	if frame < 200: return false
	if finished_frame >= 0:
		# Neither side may vanish before the other's last report: the joiner lingers a second
		# (it trails the host, so it finishes last), and the host waits for it to go.
		if role == "join":
			if frame > finished_frame + 60: quit(1 if failed else 0)
		elif root.multiplayer.get_peers().is_empty() or frame > finished_frame + 600: quit(1 if failed else 0)
		return false
	if role == "host" and not requested_start and frame > 260 and root.multiplayer.get_peers().size() == 1:
		requested_start = true
		joined_id = root.multiplayer.get_peers()[0]
		net.start_multiplayer_game()
	if role == "join" and net.is_network_active():
		joined_id = root.multiplayer.get_unique_id()
		joined_match_id = joined_id
	if current_scene == null or current_scene.scene_file_path != "res://src/Main.tscn":
		if frame > 1500:
			print("FAIL never entered the match")
			quit(1)
		return false
	cam = current_scene.get_node("Camera3D")
	cam.enable_edge_scroll = false
	if not driving:
		driving = true
		sim.tick_finished.connect(_script)
		sim.match_ended.connect(func(winner, left): result = [sim.current_tick, winner, left])
	# Freeze now and then, at different moments on each side, like a real machine under load.
	if frame % (23 if role == "join" else 211) == 0: OS.delay_msec(150 if role == "join" else 300)
	if sim.current_tick > LAST_TICK:
		print("%s: %s" % [role, "FAILED" if failed else "PASS"])
		finished_frame = frame
	return false


func _script(tick: int) -> void:
	if leave_early:
		if role == "host" and tick == 200: quit(0)
		if role == "join" and not result.is_empty() and tick > int(result[0]) + 60 and finished_frame < 0:
			_check("wins when the host leaves", result[1] == joined_match_id and result[2] == true, result)
			var mine := _unit("%d_villager" % joined_match_id)
			_check("own units still ours", net.is_local_owner(mine))
			sim.server_receive_command({"type": "MOVE", "unit_ids": [str(mine.name)], "target": Vector3(5, 0, 10)})
			last_check = tick + 30
			result = [1000000, result[1], result[2]]
		if role == "join" and tick == last_check:
			_check("and still take orders", _unit("%d_villager" % joined_match_id).is_moving())
			print("join: %s" % ("FAILED" if failed else "PASS"))
			quit(1 if failed else 0)
		return
	if tick == 1950: # settle the match the same way on both sides
		for unit in sim.units_container.get_children():
			if unit.owner_id == 1 and not unit.is_dead: unit.apply_damage(9999.0)
	if tick == 2060:
		_check("both sides see the joiner win", result.size() == 3 and result[1] == joined_id and not result[2], result)
		var title = current_scene.get_node("PlayerHud/MatchResult").find_child("Title", true, false).text
		_check("result panel", title == ("Defeat" if role == "host" else "Victory"), title)
	if tick >= 300 and tick % 300 == 0: _report(tick)
	if role == "host":
		match tick:
			100:
				var view := cam.unproject_position(_unit("1_villager").global_position)
				_check("camera starts over our own army", root.get_visible_rect().grow(-150).has_point(view), view)
			700: _send({"type": "MOVE", "unit_ids": ["1_villager", "%d_villager" % joined_id], "target": Vector3(20, 0, 15)})
			710: _send({"type": "ATTACK", "unit_ids": ["1_infantry"], "target_id": str(sim.buildings_container.get_child(0).name)})
			720:
				var theirs := _unit("%d_villager" % joined_id) # may have fallen in the opening fight
				_check("host cannot move the other player's unit", theirs == null or not theirs.is_moving() or theirs._destination.x < 15.0)
		return

	var me := str(joined_id)
	match tick:
		100:
			var gap := _unit("1_villager").global_position.distance_to(_unit(me + "_villager").global_position)
			var view := cam.unproject_position(_unit(me + "_villager").global_position)
			_check("armies start apart and unhurt", gap > 25.0 and _unit("1_infantry").health == _unit("1_infantry").max_health, "%.1f m" % gap)
			_check("camera starts over our own army", root.get_visible_rect().grow(-150).has_point(view), view)
		120: # box select everything on screen: only our two units may be picked
			_mouse(MOUSE_BUTTON_LEFT, true, Vector2(20, 70))
		125:
			_mouse(MOUSE_BUTTON_LEFT, false, root.get_visible_rect().size - Vector2(200, 20))
		130:
			_check("box selects only own units", cam.selected_units.size() == 2 and cam.selected_units.all(func(u): return u.owner_id == joined_id), cam.selected_units.size())
			_click(MOUSE_BUTTON_RIGHT, Vector3(6, 0.5, 13))
		150:
			_check("group order moves both", _unit(me + "_villager").is_moving() and _unit(me + "_infantry").is_moving())
			_send({"type": "MOVE", "unit_id": "1_villager", "target": Vector3(20, 0, 20)})
		170:
			_check("cannot command the host's unit", not _unit("1_villager").is_moving())
		320:
			_send({"type": "PLACE_FOUNDATION", "unit_id": me + "_villager", "building_type": "town_hall", "target": Vector3(-9, 0, 12)})
		640:
			var hall = sim.buildings_container.get_child(0) if sim.buildings_container.get_child_count() > 0 else null
			_check("town hall built", hall != null and hall.is_complete)
			if hall != null:
				for type in ["infantry", "villager"]:
					_send({"type": "TRAIN_UNIT", "building_id": str(hall.name), "unit_type": type, "owner_id": joined_id})
		700:
			_check("trained units arrived", _unit(me + "_infantry_2") != null and _unit(me + "_villager_3") != null)
			for unit in _own():
				_check("%s has its model and owner" % unit.unit_type, unit.model.get_child_count() > 0 and unit.owner_id == joined_id)
			var ids := _own().filter(func(u): return u.unit_type == "villager").map(func(u): return str(u.name))
			_send({"type": "GATHER", "unit_ids": ids, "node_id": "berry_bush_1"})
		800:
			_send({"type": "RESEARCH", "building_id": str(sim.buildings_container.get_child(0).name), "tech_id": "loom", "owner_id": joined_id})
		1000:
			var ids := _own().filter(func(u): return u.unit_type == "infantry").map(func(u): return str(u.name))
			_check("two soldiers", ids.size() == 2)
			_send({"type": "ATTACK", "unit_ids": ids, "target_id": "1_villager"})
		2050:
			_check("loom finished", _own().filter(func(u): return u.unit_type == "villager").all(func(u): return u.max_health == 55.0))
			var hall = sim.buildings_container.get_child(0)
			_check("host's soldier damaged the hall", hall.health < hall.max_health, hall.health)
			_check("food was delivered", state.get_resource(joined_id, "food") > 90, state.get_resource(joined_id, "food"))
			_check("group attack killed the host's villager", _unit("1_villager") == null or _unit("1_villager").is_dead)


func _use_other_models() -> void:
	var dir := "user://model_packs/other"
	DirAccess.make_dir_recursive_absolute(dir)
	FileAccess.open(dir + "/other.glb", FileAccess.WRITE).store_buffer(FileAccess.get_file_as_bytes("res://src/assets/low_poly/units/horse.glb"))
	var units := {}
	var buildings := {}
	for id in ["villager", "infantry", "archer", "cavalry"]: units[id] = {"model": "other.glb", "scale": 0.3, "clips": {"idle": "Idle", "run": "Gallop"}}
	for id in ["town_hall", "archery_range", "stable", "farm", "house"]: buildings[id] = {"model": "other.glb", "fill": 0.4}
	FileAccess.open(dir + "/pack.json", FileAccess.WRITE).store_string(JSON.stringify({"name": "Other", "units": units, "buildings": buildings}))
	root.get_node("ModelPacks").use_pack("other")
	_check("joiner uses another model pack", root.get_node("ModelPacks").get_entry("units", "archer").get("model") == "other.glb")


func _unit(id: String) -> Node3D:
	return sim.units_container.get_node_or_null(id)


func _own() -> Array:
	return sim.units_container.get_children().filter(func(u): return u.owner_id == joined_id and not u.is_dead)


func _send(cmd: Dictionary) -> void:
	sim.server_receive_command.rpc(cmd)


func _check(label: String, ok: bool, detail = "") -> void:
	print("  %s %s %s" % ["ok  " if ok else "FAIL", label, detail])
	if not ok: failed = true


func _click(button: int, world: Vector3) -> void:
	_mouse(button, true, cam.unproject_position(world))
	_mouse(button, false, cam.unproject_position(world))


func _mouse(button: int, pressed: bool, at: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.position = at
	event.global_position = at
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _report(tick: int) -> void:
	var parts := []
	for unit in sim.units_container.get_children():
		if unit.is_dead: continue
		parts.append("%s hp=%d (%.5f, %.5f)" % [str(unit.name).replace(str(joined_id), "P2"), unit.health, unit.global_position.x, unit.global_position.z])
	for building in sim.buildings_container.get_children():
		parts.append("%s hp=%.3f research=%s/%d" % [building.building_type, building.health, building.research_id, building.research_ticks_left])
	parts.sort()
	for peer in [1, joined_id]:
		parts.append("res=%s" % str(state.RESOURCE_IDS.map(func(r): return state.get_resource(peer, r))))
	print("STATE %d %s" % [tick, " | ".join(parts)])
