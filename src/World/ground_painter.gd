extends RefCounted

# Gives the ground of a map its textures, and keeps track of where forest floor and bare
# earth show. Only for show: nothing in the simulation asks what the ground looks like.

const SHADER := preload("res://src/World/ground.gdshader")
const SHARED_CODE := "res://src/World/ground.gdshaderinc"
const DIR := "res://src/assets/ground/"
const LAYERS := {"grass": "grass", "litter": "forest_floor", "dirt": "dirt", "rock": "rock"}
const MASK_SIZE := 256
const FOREST_REACH := 3.2 # metres around each tree
const MINE_REACH := 2.6
const YARD_REACH := 1.9 # trodden earth around a building

var _half := 48.0
var _mask: PackedByteArray # RGB: forest floor, bare earth, noise
var _mask_texture: ImageTexture = null
var _yards: Dictionary = {} # instance ids of the buildings painted so far


# map_half is the distance from the centre to the edge of the ground.
func _init(map_half: float) -> void:
	_half = map_half
	var noise := FastNoiseLite.new()
	noise.seed = 11
	noise.frequency = 2.0 * _half / MASK_SIZE * 0.045 # the same size in metres on every map
	var pattern := noise.get_image(MASK_SIZE, MASK_SIZE).get_data()
	_mask.resize(MASK_SIZE * MASK_SIZE * 3)
	for i in pattern.size():
		_mask[i * 3 + 2] = pattern[i]
	_mask_texture = ImageTexture.create_from_image(_get_image())


func create_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	var values := _get_parameters()
	for key in values:
		material.set_shader_parameter(key, values[key])
	return material


# Terrain3D draws itself with a shader it generates. Ours is added to the end of that one.
func apply_to_terrain3d(terrain: Node3D) -> void:
	var material: Resource = terrain.material
	terrain.show_checkered = false
	material.show_checkered = false
	var code := RenderingServer.shader_get_code(material.get_shader_rid())
	if code == "": # nothing is drawn, as on a server
		return
	var last := code.rfind("}")
	var fragment := code.find("void fragment()")
	if fragment < 0 or last < fragment or not code.contains("v_vertex") or not code.contains("w_normal"):
		push_warning("Ground textures do not fit this version of Terrain3D")
		return
	code = code.left(last) + "\tvec3 ground_bent;\n\tpaint_ground(v_vertex, normalize(w_normal), ALBEDO, ground_bent);\n" \
		+ "\tNORMAL_MAP = vec3(0.5, 0.5, 1.0);\n\tNORMAL = normalize((VIEW_MATRIX * vec4(ground_bent, 0.0)).xyz);\n\tROUGHNESS = 0.95;\n\tSPECULAR = 0.2;\n}\n"
	code = code.insert(code.find("void vertex()"), "#include \"%s\"\n\n" % SHARED_CODE)
	var shader := Shader.new()
	shader.code = code
	material.shader_override = shader
	material.shader_override_enabled = true
	var values := _get_parameters()
	for key in values:
		material.set_shader_param(key, values[key])


func add_resources(nodes: Array) -> void:
	for node in nodes:
		var at := Vector2(node.position.x, node.position.z)
		var outline := PackedVector2Array([at])
		if node.kind == "tree":
			_paint(0, outline, FOREST_REACH)
		elif node.kind != "berry_bush":
			_paint(1, outline, MINE_REACH)
	_mask_texture.update(_get_image())


# The earth stays bare after a building is gone.
func add_buildings(buildings: Array) -> void:
	var changed := false
	for building in buildings:
		if _yards.has(building.get_instance_id()):
			continue
		_yards[building.get_instance_id()] = true
		for outline in building.get_footprint_outlines():
			var polygon := PackedVector2Array()
			for point in outline:
				polygon.append(Vector2(point.x, point.z))
			_paint(1, polygon, YARD_REACH)
			changed = true
	if changed:
		_mask_texture.update(_get_image())


# Full strength inside the outline (or at a single point), fading out over `reach` metres.
func _paint(channel: int, outline: PackedVector2Array, reach: float) -> void:
	var bounds := Rect2(outline[0], Vector2.ZERO)
	for point in outline:
		bounds = bounds.expand(point)
	bounds = bounds.grow(reach)
	var metres := 2.0 * _half / MASK_SIZE
	var first := Vector2i(((bounds.position + Vector2.ONE * _half) / metres).floor()).clampi(0, MASK_SIZE - 1)
	var last := Vector2i(((bounds.end + Vector2.ONE * _half) / metres).ceil()).clampi(0, MASK_SIZE - 1)
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var at := Vector2(x + 0.5, y + 0.5) * metres - Vector2.ONE * _half
			var distance := INF
			if outline.size() == 1:
				distance = at.distance_to(outline[0])
			elif Geometry2D.is_point_in_polygon(at, outline):
				distance = 0.0
			else:
				for i in outline.size():
					distance = minf(distance, at.distance_to(Geometry2D.get_closest_point_to_segment(at, outline[i], outline[(i + 1) % outline.size()])))
			var strength := int(255.0 * (1.0 - smoothstep(0.0, reach, distance)))
			var index := (y * MASK_SIZE + x) * 3 + channel
			_mask[index] = maxi(_mask[index], strength)


func _get_image() -> Image:
	return Image.create_from_data(MASK_SIZE, MASK_SIZE, false, Image.FORMAT_RGB8, _mask)


func _get_parameters() -> Dictionary:
	var values := {"ground_mask": _mask_texture, "ground_mask_half": _half}
	for layer in LAYERS:
		values[layer + "_texture"] = load(DIR + LAYERS[layer] + ".webp")
		values[layer + "_relief"] = load(DIR + LAYERS[layer] + "_normal.webp")
	return values
