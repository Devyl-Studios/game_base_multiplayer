extends Node

# Saved matches: everything the simulation needs to carry on, taken between two ticks. Each
# unit, building and resource describes itself (get_save / load_save); this puts the parts
# together, reads and writes the files, and starts a match from one.
#
# Every peer has the whole match, so either player can save a multiplayer match, and either
# can host it again later. The host sends the saved match to the other player.
#
# File: a line of text, a header (enough to list it), then the compressed match. It holds
# plain values only, never objects, so a file from somebody else cannot run anything.

# Raise it when older files can no longer be loaded: when a saved field changes meaning, or
# when the resources of a map are laid out differently.
const VERSION := 1
const MAGIC := "DS STRAT SAVED MATCH"
const DIR := "user://saves"
const EXTENSION := "save"
const AUTOSAVE_NAME := "Autosave"
const AUTOSAVE_NAME_ONLINE := "Autosave (multiplayer)"
const AUTOSAVE_TICKS := 3 * 60 * 60 # every three minutes
const MAX_NAME := 60
const MAX_BYTES := 64 * 1024 * 1024
const HEADER := {"map_id": TYPE_STRING, "multiplayer": TYPE_BOOL, "seconds": TYPE_INT, "saved_at": TYPE_INT,
	"players": TYPE_ARRAY, "size": TYPE_INT, "check": TYPE_INT}
const SECTIONS := {"sim": TYPE_DICTIONARY, "economy": TYPE_DICTIONARY, "techs": TYPE_DICTIONARY, "civilizations": TYPE_DICTIONARY,
	"units": TYPE_ARRAY, "buildings": TYPE_ARRAY, "resources": TYPE_DICTIONARY, "local_player": TYPE_INT}

# The match to continue once the map has loaded; empty for a new one.
var pending: Dictionary = {}
var pending_name := ""


func _ready() -> void:
	SimulationManager.tick_finished.connect(_on_tick_finished)


func _on_tick_finished(ticks_done: int) -> void:
	if ticks_done % AUTOSAVE_TICKS == 0 and not SimulationManager.match_over and get_problem() == "":
		var error := save(AUTOSAVE_NAME_ONLINE if is_multiplayer_match() else AUTOSAVE_NAME)
		if error != "":
			push_warning("Autosave: " + error)


# --- Files ---

# Every saved match of one kind, newest first: its header, plus "path" and "problem".
func get_list(multiplayer_matches: bool) -> Array:
	var found: Array = []
	if not DirAccess.dir_exists_absolute(DIR):
		return found
	for file_name in DirAccess.get_files_at(DIR):
		if file_name.get_extension() != EXTENSION:
			continue
		var header := _read_header(DIR.path_join(file_name))
		header["path"] = DIR.path_join(file_name)
		header["name"] = file_name.get_basename()
		if header["problem"] == "" and header["multiplayer"] != multiplayer_matches:
			continue
		found.append(header)
	found.sort_custom(func(a, b): return a.get("saved_at", 0) > b.get("saved_at", 0))
	return found


func get_path_for(save_name: String) -> String:
	return DIR.path_join("%s.%s" % [_clean_name(save_name), EXTENSION])


# Why the match cannot be saved right now, or "".
func get_problem() -> String:
	if not is_in_match() or not SimulationManager.is_running():
		return "There is no match to save"
	if is_multiplayer_match() and SimulationManager.match_over:
		return "This match is over"
	return ""


# Returns "" or what went wrong.
func save(save_name: String) -> String:
	var problem := get_problem()
	if problem != "":
		return problem
	if _clean_name(save_name) == "":
		return "Enter a name"
	var body := var_to_bytes(capture())
	var packed := body.compress(FileAccess.COMPRESSION_ZSTD)
	var header := {
		"version": VERSION,
		"map_id": MapCatalog.selected_map_id,
		"multiplayer": is_multiplayer_match(),
		"seconds": int(SimulationManager.current_tick * SimulationManager.tick_rate),
		"saved_at": int(Time.get_unix_time_from_system()),
		"players": _get_player_names(),
		"size": body.size(),
		"check": hash(packed),
	}
	DirAccess.make_dir_recursive_absolute(DIR)
	# Written next to the old file first, so that a full disk never costs an earlier save.
	var path := get_path_for(save_name)
	var file := FileAccess.open(path + ".new", FileAccess.WRITE)
	if file == null:
		return "Cannot write to the saves folder (%s)" % error_string(FileAccess.get_open_error())
	file.store_line(MAGIC)
	file.store_var(header)
	file.store_buffer(packed)
	var error := file.get_error()
	file.close()
	if error == OK:
		error = DirAccess.rename_absolute(path + ".new", path)
	if error != OK:
		DirAccess.remove_absolute(path + ".new")
		return "The match could not be saved (%s)" % error_string(error)
	return ""


func delete(path: String) -> void:
	DirAccess.remove_absolute(path)


# { "problem", "map_id", "state" }
func read(path: String) -> Dictionary:
	var header := _read_header(path)
	if header["problem"] != "":
		return {"problem": header["problem"]}
	var file := FileAccess.open(path, FileAccess.READ)
	file.get_line()
	file.get_var()
	var packed := file.get_buffer(file.get_length() - file.get_position())
	if hash(packed) != header["check"]:
		return {"problem": "The file is damaged"}
	var state: Variant = bytes_to_var(packed.decompress(header["size"], FileAccess.COMPRESSION_ZSTD))
	if not _is_valid(state):
		return {"problem": "The file is damaged"}
	return {"problem": "", "map_id": header["map_id"], "state": state}


func _read_header(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"problem": "The file cannot be opened"}
	if file.get_length() < MAGIC.length() + 8 or file.get_length() > MAX_BYTES \
			or file.get_buffer(MAGIC.length()).get_string_from_ascii() != MAGIC:
		return {"problem": "Not a saved match"}
	file.seek(MAGIC.length() + 1)
	var length := file.get_32()
	if length > file.get_length() - file.get_position():
		return {"problem": "The file is damaged"}
	file.seek(MAGIC.length() + 1)
	var header: Variant = file.get_var()
	if not header is Dictionary or not header.get("version") is int:
		return {"problem": "The file is damaged"}
	header["problem"] = ""
	if header["version"] != VERSION:
		header["problem"] = "Made with another version of the game"
		return header
	for key in HEADER:
		if typeof(header.get(key)) != HEADER[key]:
			return {"problem": "The file is damaged"}
	if header["size"] < 0 or header["size"] > MAX_BYTES:
		return {"problem": "The file is damaged"}
	if str(MapCatalog.get_map(header["map_id"])["id"]) != header["map_id"]:
		header["problem"] = "Its map is missing"
	return header


func _is_valid(state: Variant) -> bool:
	if not state is Dictionary:
		return false
	for section in SECTIONS:
		if typeof(state.get(section)) != SECTIONS[section]:
			return false
	return (state["units"] + state["buildings"]).all(func(entry): return entry is Dictionary and entry.get("name") is String and entry.get("owner_id") is int)


func _clean_name(save_name: String) -> String:
	return save_name.validate_filename().strip_edges().trim_prefix(".").left(MAX_NAME)


# --- Starting a match from a file ---

func is_in_match() -> bool:
	return is_instance_valid(SimulationManager.units_container) and SimulationManager.units_container.is_inside_tree()


func is_multiplayer_match() -> bool:
	var scene := get_tree().current_scene
	return scene != null and scene.scene_file_path == MultiPlayerManager.MAIN_SCENE


# Single player: loads the map and continues there. Returns "" or what went wrong.
func continue_single_player(path: String) -> String:
	var loaded := read(path)
	if loaded["problem"] != "":
		return loaded["problem"]
	MultiPlayerManager.prepare_single_player()
	SimulationManager.hold()
	MapCatalog.set_selected_map(loaded["map_id"])
	pending = loaded["state"]
	get_tree().change_scene_to_file("res://src/SinglePlayer.tscn")
	return ""


# Host: the next match started from the lobby continues this one.
func choose_for_lobby(path: String) -> String:
	var loaded := read(path)
	if loaded["problem"] != "":
		return loaded["problem"]
	MapCatalog.set_selected_map(loaded["map_id"])
	pending = loaded["state"]
	pending_name = path.get_file().get_basename()
	return ""


func clear_pending() -> void:
	pending = {}
	pending_name = ""


# Called by the match scene when its map is ready.
func resume_offline() -> void:
	if pending.is_empty() or MultiPlayerManager.is_network_active():
		return
	var state := pending
	clear_pending()
	restore(state, {})
	if state.get("camera") is Transform3D:
		get_tree().call_group("rts_camera", "set_view", state["camera"])
	SimulationManager.release()


# Players get new ids with every connection: whoever saved it is the host now, and the other
# player is the one who joined.
func get_owner_map(state: Dictionary, host_id: int, other_id: int) -> Dictionary:
	var owners := {}
	for id in state["civilizations"]:
		owners[id] = host_id if id == state["local_player"] else other_id
	return owners


# --- The match itself ---

func capture() -> Dictionary:
	var state := {
		"local_player": MultiPlayerManager.get_local_peer_id(),
		"civilizations": {},
		"sim": SimulationManager.get_save(),
		"economy": PlayerState.get_save(),
		"techs": TechState.get_save(),
		"units": [],
		"buildings": [],
		"resources": {},
	}
	for id in SimulationManager.get_players():
		if id > 0:
			state["civilizations"][id] = MultiPlayerManager.get_civilization_for_peer(id)
	for unit in SimulationManager.units_container.get_children():
		if not unit.is_dead:
			state["units"].append(unit.get_save())
	for building in SimulationManager.buildings_container.get_children():
		state["buildings"].append(building.get_save())
	for node in SimulationManager.resources_container.get_children():
		if not node.is_depleted():
			state["resources"][str(node.name)] = node.amount
	for camera in get_tree().get_nodes_in_group("rts_camera"):
		state["camera"] = camera.get_view()
	return state


# Fills a freshly loaded map, or corrects a running match: what is there already and belongs
# there stays, so selections and animations survive. The order of units and buildings is
# part of the match. owners maps saved player ids to the ones they have now.
func restore(state: Dictionary, owners: Dictionary) -> void:
	for id in state["civilizations"]:
		MultiPlayerManager.player_civilizations[owners.get(id, id)] = str(state["civilizations"][id])
	PlayerState.load_save(state["economy"], owners)
	TechState.load_save(state["techs"], owners) # before the units, whose strength depends on it

	get_tree().call_group("match_map", "restore_resources", state["resources"])

	var buildings := SimulationManager.buildings_container
	var expected: Array = state["buildings"].map(func(saved): return saved["name"])
	for building in buildings.get_children():
		if not str(building.name) in expected:
			building.collapse()
	for i in expected.size():
		var saved: Dictionary = state["buildings"][i]
		buildings.move_child(SimulationManager.restore_building(saved, int(owners.get(saved["owner_id"], saved["owner_id"]))), i)
	get_tree().call_group("match_map", "rebuild_navigation")

	var units: Array = []
	expected = state["units"].map(func(saved): return saved["name"])
	for unit in SimulationManager.units_container.get_children():
		if not unit.is_dead and not str(unit.name) in expected:
			unit.die()
	for i in expected.size():
		var saved: Dictionary = state["units"][i]
		units.append(SimulationManager.restore_unit(saved, int(owners.get(saved["owner_id"], saved["owner_id"]))))
		SimulationManager.units_container.move_child(units[i], i)
	# Orders point at other units and buildings, so those come once everything is there.
	for i in units.size():
		units[i].load_save(state["units"][i])
	for saved in state["buildings"]:
		var building := SimulationManager.buildings_container.get_node_or_null(str(saved["name"]))
		if building != null and saved.has("worker"):
			building.claim(SimulationManager.find_entity(str(saved["worker"])))
	SimulationManager.load_save(state["sim"], owners)


# Copies values onto a node, skipping any that are not of the type they should be.
static func copy_fields(node: Node, saved: Dictionary, fields: Array) -> void:
	for field in fields:
		if saved.has(field) and typeof(saved[field]) == typeof(node.get(field)):
			node.set(field, saved[field])


# Replaces player ids that are the keys of a dictionary.
static func with_new_owners(by_owner: Dictionary, owners: Dictionary) -> Dictionary:
	var renamed := {}
	for id in by_owner:
		renamed[owners.get(id, id)] = by_owner[id]
	return renamed


func _get_player_names() -> Array:
	return SimulationManager.get_players().filter(func(id): return id > 0).map(func(id): return MultiPlayerManager.get_username_for_peer(id))
