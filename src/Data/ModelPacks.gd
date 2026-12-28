extends Node

# Where every model in the game comes from. Game rules never look at a model: sizes, ranges
# and collision live in the catalogs, so players with different packs can share a match.
#
# User packs are folders in user://model_packs holding a pack.json and .glb / .gltf files.
# Only plain model files are accepted, never Godot scenes, which could contain scripts.

const BUILT_IN_ID := "low_poly"
const BUILT_IN := preload("res://src/Data/low_poly_pack.gd")
const USER_DIR := "user://model_packs"
const FOLIAGE_SHADER := preload("res://src/World/foliage.gdshader")
const README := """MODEL PACKS

Each pack is a folder in here:

  model_packs/
    my_pack/
      pack.json
      soldier.glb
      castle.glb

Pick the pack in the game under Settings. Anything your pack leaves out keeps its built-in
look, so a pack can replace a single building. Packs only change how things look; you can
play against somebody who uses a different one.

Example pack.json:

{
  "name": "My Pack",
  "author": "Me",
  "units": {
    "infantry": {
      "model": "soldier.glb",
      "scale": 1.0,
      "clips": {"idle": "Idle", "run": "Run", "attack": "Slash", "hit": "Hurt", "death": "Die"}
    }
  },
  "buildings": {
    "town_hall": {"model": "castle.glb", "enemy_model": "castle_red.glb"}
  }
}

UNITS: villager, infantry, archer, cavalry, raider
  model       .glb or .gltf, about 1.7 m tall, feet at the origin
  scale       size multiplier (default 1)
  turn        degrees around the vertical axis; 180 suits models facing +Z (default 180)
  clips       names of the animations in the file: idle, run, walk, attack, hit,
              death, and for villagers chop and pick. Missing ones are skipped.
  run_speed   metres per second at which the run animation looks right (default 5)
  show        list of mesh names to show, * matches anything (default: all)
  hold        {"model": "axe.glb", "bone": "hand_r"} puts an item in a hand
  cloth_hue   0 to 360: the colour of cloth in the texture. It is repainted blue for the
              player and red for opponents. Leave it out and both look the same.
  team_parts  list of mesh names to paint entirely in the team colour, such as a shield
  bar_height  height of the health bar (default 2.3)
  mount       {"model", "scale", "clips", "seat": [x, y, z], "ride_clip"}; the rider sits on
              it. Leave it out if horse and rider are one model.

BUILDINGS: town_hall, house, barracks, blacksmith, university, archery_range, stable, farm
  model        scaled to fill the building's footprint
  enemy_model  used for opponents (default: same as model)
  empty_model  farm only: the field when it has been used up
  fill         part of the footprint to fill (default 1)
  turn, offset [x, y, z]

RESOURCES: tree, gold_vein, stone_outcrop, berry_bush
  models       one or more files, picked per tree or rock. Or lists of files: each forest
               then uses one of the lists, so that its trees belong together
  scale, tint  [red, green, blue], each 0 to 1
  sink         how deep to put it into the ground, in metres
  stump, log   trees only: shown once the tree has been felled. The log lies along the x
               axis. Without a stump, trees just get smaller.
  A material called "foliage" sways in the wind. Its vertex colours say how: red is
  brightness, green how far it moves.

PROJECTILES: arrow
  model (pointing up), scale
"""

var _pack: Dictionary = {} # active user pack, empty for the built-in look
var _root := ""
var _foliage: Dictionary = {} # original material -> the swaying one
var _scenes: Dictionary = {} # path -> PackedScene, or null if it cannot be loaded


# Every selectable pack: [{ id, name, author, problem }]. A pack with a problem is listed so
# its maker can see what is wrong.
func get_packs() -> Array:
	var packs := [{"id": BUILT_IN_ID, "name": BUILT_IN.PACK["name"], "author": BUILT_IN.PACK["author"], "problem": ""}]
	var folders := DirAccess.get_directories_at(USER_DIR) if DirAccess.dir_exists_absolute(USER_DIR) else PackedStringArray()
	for folder in folders:
		var parsed := _read_pack(folder)
		packs.append({
			"id": folder,
			"name": str(parsed["data"].get("name", folder)),
			"author": str(parsed["data"].get("author", "")),
			"problem": parsed["problem"],
		})
	return packs


# For everything created from now on; refresh_match() updates what is there already.
func use_pack(id: String) -> void:
	_pack = {}
	_root = ""
	_scenes.clear()
	_foliage.clear()
	if id == BUILT_IN_ID or id == "":
		return
	var parsed := _read_pack(id)
	if parsed["problem"] != "":
		push_warning("Model pack '%s': %s. Using the built-in models for that." % [id, parsed["problem"]])
	_pack = parsed["data"]
	_root = USER_DIR.path_join(id)


# Gives everything already on the map its new look.
func refresh_match() -> void:
	for unit in get_tree().get_nodes_in_group("units"):
		unit.refresh_model()
	for building in get_tree().get_nodes_in_group("buildings"):
		if building.has_method("refresh_model"): # walls are not made from a model
			building.refresh_model()
	for node in get_tree().get_nodes_in_group("resource_nodes"):
		node.refresh_model()


func open_user_folder() -> void:
	DirAccess.make_dir_recursive_absolute(USER_DIR)
	var readme := FileAccess.open(USER_DIR.path_join("README.txt"), FileAccess.WRITE)
	if readme != null:
		readme.store_string(README)
		readme.close()
	OS.shell_open(ProjectSettings.globalize_path(USER_DIR))


# The definition to use for something: the user pack's if it has a working one.
func get_entry(section: String, id: String) -> Dictionary:
	var custom: Variant = _pack.get(section, {}).get(id) if _pack.get(section, {}) is Dictionary else null
	if custom is Dictionary and _entry_loads(custom):
		return custom
	return BUILT_IN.PACK[section].get(id, {})


# A new instance of a model file named in an entry, or null.
func instantiate(path: Variant) -> Node3D:
	var scene := _load_scene(str(path))
	return scene.instantiate() as Node3D if scene != null else null


# A building scaled to its footprint, standing on the origin.
func create_building(building_id: String, own: bool, footprint: Vector3, model_key := "model") -> Node3D:
	var entry := get_entry("buildings", building_id)
	var root := Node3D.new()
	var path: Variant = entry.get(model_key, entry.get("model", ""))
	if not own and model_key == "model":
		path = entry.get("enemy_model", path)
	var model := instantiate(path)
	if model == null and path != entry.get("model", ""):
		model = instantiate(entry.get("model", ""))
	if model == null:
		return root
	model.rotation_degrees.y = number(entry, "turn", 0.0)
	root.add_child(model)
	var bounds := get_bounds(model, model.transform)
	var fit := minf(footprint.x / maxf(bounds.size.x, 0.01), footprint.z / maxf(bounds.size.z, 0.01)) * number(entry, "fill", 1.0)
	var center := bounds.get_center()
	model.scale *= fit
	model.position = Vector3(-center.x * fit, -bounds.position.y * fit, -center.z * fit) + vector(entry, "offset")

	for extra in entry["extras"] if entry.get("extras") is Array else []:
		if not extra is Dictionary:
			continue
		var prop := instantiate(extra.get("model", ""))
		if prop == null:
			continue
		prop.scale *= number(extra, "scale", 1.0)
		prop.position = vector(extra, "offset")
		prop.rotation_degrees.y = number(extra, "turn", 0.0)
		root.add_child(prop)
		var player := prop.find_child("AnimationPlayer", true, false) as AnimationPlayer
		if player != null and player.has_animation(str(extra.get("clip", ""))):
			player.get_animation(extra["clip"]).loop_mode = Animation.LOOP_LINEAR
			player.play(extra["clip"])
	return root


# null restores the model's own materials.
func override_material(node: Node, material: Material) -> void:
	for mesh in node.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = material


# Gives leaves their own shader: soft light and wind.
func apply_foliage(node: Node) -> void:
	for mesh in node.find_children("*", "MeshInstance3D", true, false):
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.mesh.surface_get_material(surface) as BaseMaterial3D
			if material == null or not material.resource_name.begins_with("foliage"):
				continue
			if not _foliage.has(material):
				_foliage[material] = ShaderMaterial.new()
				_foliage[material].shader = FOLIAGE_SHADER
				_foliage[material].set_shader_parameter("albedo_texture", material.albedo_texture)
			mesh.set_surface_override_material(surface, _foliage[material])


func get_bounds(node: Node, to_parent: Transform3D) -> AABB:
	var bounds := AABB()
	if node is MeshInstance3D and node.mesh != null:
		bounds = to_parent * node.mesh.get_aabb()
	for child in node.get_children():
		if child is Node3D:
			var inner := get_bounds(child, to_parent * child.transform)
			if inner.size != Vector3.ZERO:
				bounds = inner if bounds.size == Vector3.ZERO else bounds.merge(inner)
	return bounds


# JSON values may be of any type, so nothing from a pack is used unchecked.
func number(entry: Dictionary, key: String, fallback: float) -> float:
	var value: Variant = entry.get(key, fallback)
	return float(value) if value is float or value is int else fallback


func vector(entry: Dictionary, key: String) -> Vector3:
	var value: Variant = entry.get(key)
	if value is Array and value.size() == 3 and value.all(func(n): return n is float or n is int):
		return Vector3(value[0], value[1], value[2])
	return Vector3.ZERO


func dictionary(entry: Dictionary, key: String) -> Dictionary:
	var value: Variant = entry.get(key)
	return value if value is Dictionary else {}


func _entry_loads(entry: Dictionary) -> bool:
	var paths := _get_paths(entry)
	return not paths.is_empty() and paths.all(func(path): return _load_scene(str(path)) != null)


# Every model of an entry, lists of lists included. Empty if the entry makes no sense.
func _get_paths(entry: Dictionary) -> Array:
	var models: Variant = entry.get("models", [entry.get("model", "")])
	if not models is Array or models.is_empty() or not models[0] is Array:
		return models if models is Array and models.all(func(m): return m is String) else []
	var paths: Array = []
	for group in models:
		if not group is Array or group.is_empty() or not group.all(func(m): return m is String):
			return []
		paths.append_array(group)
	return paths


func _load_scene(path: String) -> PackedScene:
	if _scenes.has(path):
		return _scenes[path]
	var scene: PackedScene = null
	if path.begins_with("res://"):
		scene = load(path) as PackedScene
	elif _is_safe_path(path):
		scene = _load_user_model(_root.path_join(path))
	_scenes[path] = scene
	return scene


func _load_user_model(path: String) -> PackedScene:
	if not FileAccess.file_exists(path):
		push_warning("Model pack: %s not found" % path)
		return null
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	if document.append_from_file(path, state) != OK:
		push_warning("Model pack: %s is not a readable model" % path)
		return null
	var node := document.generate_scene(state)
	if node == null:
		return null
	var scene := PackedScene.new()
	var result := scene.pack(node)
	node.free()
	return scene if result == OK else null


# A user pack may only name its own files, never res:// or user:// ones.
func _without_urls(value: Variant) -> Variant:
	if value is Dictionary:
		for key in value:
			value[key] = _without_urls(value[key])
	elif value is Array:
		return value.map(_without_urls)
	elif value is String and value.contains("://"):
		return ""
	return value


# Files inside the pack's own folder only.
func _is_safe_path(path: String) -> bool:
	return path.get_extension().to_lower() in ["glb", "gltf"] and not path.contains("..") \
		and not path.contains(":") and not path.begins_with("/") and not path.begins_with("\\")


func _read_pack(folder: String) -> Dictionary:
	var path := USER_DIR.path_join(folder).path_join("pack.json")
	if not FileAccess.file_exists(path):
		return {"data": {}, "problem": "pack.json is missing"}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return {"data": {}, "problem": "pack.json, line %d: %s" % [json.get_error_line() + 1, json.get_error_message()]}
	if not json.data is Dictionary:
		return {"data": {}, "problem": "pack.json must be an object: { ... }"}

	var data: Dictionary = _without_urls(json.data)
	var problem := ""
	for section in ["units", "buildings", "resources", "projectiles"]:
		if not data.has(section):
			continue
		if not data[section] is Dictionary:
			problem = "\"%s\" must be an object" % section
			data.erase(section)
			continue
		for id in data[section]:
			var entry: Variant = data[section][id]
			if not entry is Dictionary:
				problem = "%s \"%s\" must be an object" % [section, id]
				continue
			var paths: Array = _get_paths(entry).duplicate()
			if paths.is_empty():
				problem = "%s \"%s\": \"models\" must be a list of files" % [section, id]
			for key in ["enemy_model", "empty_model", "stump", "log"]:
				if entry.has(key):
					paths.append(entry[key])
			for model in paths:
				if not _is_safe_path(str(model)):
					problem = "%s \"%s\": \"%s\" is not a .glb or .gltf in the pack folder" % [section, id, model]
				elif not FileAccess.file_exists(USER_DIR.path_join(folder).path_join(str(model))):
					problem = "%s \"%s\": %s is missing" % [section, id, model]
	return {"data": data, "problem": problem}
