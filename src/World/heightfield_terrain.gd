extends StaticBody3D

# Low-poly bumpy ground. One height grid drives the mesh, the collision and the
# navigation bake, so what you see, what units stand on and where they path all agree.
#
# Layout is symmetric through the origin (fair for two players):
#   - level clearing in the middle for the first town
#   - rolling bumps everywhere else, plus a walkable hill on each side
#   - a steep ridge north and south, too steep to climb, with one pass through it

const CELL := 1.5
const CELLS := 64
const HALF_SIZE := CELL * CELLS * 0.5 # 48 m
const BASE_Y := 0.5

const CLEARING_RADIUS := 7.0
const CLEARING_BLEND := 9.0
const BUMP_HEIGHT := 1.5
const HILL_CENTER := Vector2(27.0, -7.0)
const HILL_HEIGHT := 4.5
const HILL_RADIUS := 9.0
const RIDGE_Z := -29.0
const RIDGE_HALF_LENGTH := 30.0
const RIDGE_HALF_WIDTH := 3.2
const RIDGE_HEIGHT := 5.5
const PASS_X := 9.0
const PASS_HALF_WIDTH := 4.0

const GRASS_LOW := Color(0.33, 0.5, 0.24)
const GRASS_HIGH := Color(0.55, 0.62, 0.32)
const ROCK := Color(0.45, 0.42, 0.4)

var _heights := PackedFloat32Array()
var _noise := FastNoiseLite.new()


func _init() -> void:
	_noise.seed = 7
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.055
	_noise.fractal_octaves = 2

	_heights.resize((CELLS + 1) * (CELLS + 1))
	for iz in range(CELLS + 1):
		for ix in range(CELLS + 1):
			var p := Vector2(ix * CELL - HALF_SIZE, iz * CELL - HALF_SIZE)
			_heights[iz * (CELLS + 1) + ix] = _shape(p)


func _ready() -> void:
	collision_layer = 1
	collision_mask = 0
	var faces := get_faces()

	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	add_child(collider)

	var mesh_instance := MeshInstance3D.new()
	mesh_instance.mesh = _build_mesh(faces)
	add_child(mesh_instance)


# Exact height of the triangle under a world position (clamped to the map).
func get_height(x: float, z: float) -> float:
	var gx := clampf((x + HALF_SIZE) / CELL, 0.0, CELLS - 0.0001)
	var gz := clampf((z + HALF_SIZE) / CELL, 0.0, CELLS - 0.0001)
	var ix := int(gx)
	var iz := int(gz)
	var fx := gx - ix
	var fz := gz - iz
	var h00 := _grid(ix, iz)
	var h11 := _grid(ix + 1, iz + 1)
	# Cells are split along the (0,0)-(1,1) diagonal, same as get_faces().
	if fx >= fz:
		var h10 := _grid(ix + 1, iz)
		return h00 + (h10 - h00) * fx + (h11 - h10) * fz
	var h01 := _grid(ix, iz + 1)
	return h00 + (h11 - h01) * fx + (h01 - h00) * fz


# Triangle soup, clockwise from above (Godot's front face).
func get_faces() -> PackedVector3Array:
	var faces := PackedVector3Array()
	for iz in range(CELLS):
		for ix in range(CELLS):
			var v00 := _vertex(ix, iz)
			var v10 := _vertex(ix + 1, iz)
			var v01 := _vertex(ix, iz + 1)
			var v11 := _vertex(ix + 1, iz + 1)
			faces.append_array([v00, v10, v11, v00, v11, v01])
	return faces


func _grid(ix: int, iz: int) -> float:
	return _heights[iz * (CELLS + 1) + ix]


func _vertex(ix: int, iz: int) -> Vector3:
	return Vector3(ix * CELL - HALF_SIZE, _grid(ix, iz), iz * CELL - HALF_SIZE)


func _shape(p: Vector2) -> float:
	var bumps := (_noise.get_noise_2d(p.x, p.y) + _noise.get_noise_2d(-p.x, -p.y)) * BUMP_HEIGHT
	bumps *= smoothstep(CLEARING_RADIUS, CLEARING_RADIUS + CLEARING_BLEND, p.length())
	return BASE_Y + bumps + _features(p) + _features(-p)


func _features(p: Vector2) -> float:
	var hill := HILL_HEIGHT * exp(-p.distance_squared_to(HILL_CENTER) / (HILL_RADIUS * HILL_RADIUS))

	var across := 1.0 - smoothstep(0.0, RIDGE_HALF_WIDTH, absf(p.y - RIDGE_Z))
	var along := 1.0 - smoothstep(RIDGE_HALF_LENGTH, RIDGE_HALF_LENGTH + 3.0, absf(p.x))
	var gap := smoothstep(PASS_HALF_WIDTH, PASS_HALF_WIDTH + 2.5, absf(p.x - PASS_X))
	return hill + RIDGE_HEIGHT * across * along * gap


# Unshared vertices with face normals give the faceted low-poly look.
func _build_mesh(faces: PackedVector3Array) -> ArrayMesh:
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	normals.resize(faces.size())
	colors.resize(faces.size())
	for i in range(0, faces.size(), 3):
		var n := (faces[i + 2] - faces[i]).cross(faces[i + 1] - faces[i]).normalized()
		var mid_y := (faces[i].y + faces[i + 1].y + faces[i + 2].y) / 3.0
		var color := GRASS_LOW.lerp(GRASS_HIGH, clampf((mid_y + 0.5) / 5.0, 0.0, 1.0))
		# Rock marks ground too steep to walk on (nav limit is 40 degrees).
		color = color.lerp(ROCK, 1.0 - smoothstep(0.766, 0.8, n.y))
		for k in range(3):
			normals[i + k] = n
			colors[i + k] = color

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = faces
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 1.0
	mesh.surface_set_material(0, mat)
	return mesh
