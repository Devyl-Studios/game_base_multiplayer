extends Node

# Discoverable maps for single-player and multiplayer lobby.
# Bumpy Hills (generated low-poly heightfield) is the default; Flat Arena is the original
# CSG pad. Terrain3D maps are optional scenes under src/Maps/.

const MAP_FLAT_ARENA := "flat_arena"
const MAP_BUMPY_HILLS := "bumpy_hills"

var selected_map_id: String = MAP_BUMPY_HILLS

# id -> { id, display_name, kind: "flat"|"heightfield"|"terrain3d", scene_path }
var _maps: Dictionary = {}


func _ready() -> void:
	_rebuild_catalog()


func _rebuild_catalog() -> void:
	_maps.clear()
	_maps[MAP_FLAT_ARENA] = {
		"id": MAP_FLAT_ARENA,
		"display_name": "Flat Arena",
		"kind": "flat",
		"scene_path": "",
	}
	_maps[MAP_BUMPY_HILLS] = {
		"id": MAP_BUMPY_HILLS,
		"display_name": "Bumpy Hills (default)",
		"kind": "heightfield",
		"scene_path": "",
	}

	# Terrain3D map scenes live next to their *_data folders under src/Maps/.
	var dir := DirAccess.open("res://src/Maps")
	if dir == null:
		return
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not dir.current_is_dir() and entry.ends_with(".tscn"):
			var path := "res://src/Maps/%s" % entry
			var id := entry.get_basename()
			if id == MAP_FLAT_ARENA:
				entry = dir.get_next()
				continue
			# Prefer maps that have a Terrain3D root / companion data folder.
			var data_dir := "res://src/Maps/%s_data" % id
			var has_data := DirAccess.open(data_dir) != null
			if has_data or id.begins_with("custom_map"):
				_maps[id] = {
					"id": id,
					"display_name": id.replace("_", " ").capitalize(),
					"kind": "terrain3d",
					"scene_path": path,
					"data_directory": data_dir if has_data else "",
				}
		entry = dir.get_next()
	dir.list_dir_end()

	if not _maps.has(selected_map_id):
		selected_map_id = MAP_FLAT_ARENA


func get_map_ids() -> Array:
	_rebuild_catalog()
	var ids: Array = [MAP_FLAT_ARENA]
	for id in _maps.keys():
		if str(id) == MAP_FLAT_ARENA:
			continue
		ids.append(str(id))
	ids.sort()
	# Keep default first.
	ids.erase(MAP_FLAT_ARENA)
	ids.insert(0, MAP_FLAT_ARENA)
	return ids


func get_map(map_id: String) -> Dictionary:
	_rebuild_catalog()
	if _maps.has(map_id):
		return _maps[map_id]
	return _maps[MAP_FLAT_ARENA]


func get_selected_map() -> Dictionary:
	return get_map(selected_map_id)


func set_selected_map(map_id: String) -> void:
	_rebuild_catalog()
	if _maps.has(map_id):
		selected_map_id = map_id
	else:
		selected_map_id = MAP_FLAT_ARENA


func is_flat_selected() -> bool:
	return str(get_selected_map().get("kind", "flat")) == "flat"
