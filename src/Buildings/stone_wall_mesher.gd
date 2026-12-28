extends RefCounted
class_name StoneWallMesher

# Freehand polyline → solid stone ribbon mesh + continuous segment colliders.
# Jitter is hashed from point index so peers remesh identically.
#
# ---------------------------------------------------------------------------
# FUTURE (after Terrain3D / map integration) — SDF soft edges / bricks
# ---------------------------------------------------------------------------
# TODO(SDF): After the playable map lands, refine this ribbon into a Tiny Glade look:
#   - Brick / stone centers along the path with deterministic jitter.
#   - Smooth unions (polynomial smooth-min SDF) between stones for soft mortar seams.
#   - Soften top coping and wall ends with rounded SDF blends.
#   - Mesh-extract (Marching Cubes / Surface Nets) or raymarch for the visual mesh.
#   - Keep (or rebuild) solid collision from the SDF envelope — gameplay collision
#     must stay continuous so units cannot walk through seams.
# ---------------------------------------------------------------------------

const GROUND_Y := 0.5 # fallback when no map has registered a height sampler
const FOOTING_DEPTH := 0.6 # how far walls sink below the surface on uneven ground
const DEFAULT_WIDTH := 0.55
const DEFAULT_HEIGHT := 1.2
const DEFAULT_SPACING := 0.35
const MIN_PATH_LENGTH := 0.75
const JITTER_XZ := 0.025
const JITTER_Y := 0.02
# Slight overlap so segment boxes have no gaps units can slip through.
const COLLIDER_OVERLAP := 1.08


# func(x, z) -> float. Set by SimulationManager when a map loads.
static var ground_sampler: Callable = Callable()


static func path_length(points: PackedVector3Array) -> float:
	var total := 0.0
	for i in range(1, points.size()):
		var a := points[i - 1]
		var b := points[i]
		total += Vector2(a.x - b.x, a.z - b.z).length()
	return total


static func flatten_point(p: Vector3) -> Vector3:
	return Vector3(p.x, ground_height(p.x, p.z), p.z)


static func ground_height(x: float, z: float) -> float:
	if ground_sampler.is_valid():
		return float(ground_sampler.call(x, z))
	return GROUND_Y


static func normalize_points(raw_points: Array) -> PackedVector3Array:
	var out := PackedVector3Array()
	for item in raw_points:
		if item is Vector3:
			out.append(flatten_point(item))
		elif item is Array and item.size() >= 3:
			out.append(flatten_point(Vector3(float(item[0]), float(item[1]), float(item[2]))))
		elif item is Dictionary:
			out.append(flatten_point(Vector3(
				float(item.get("x", 0.0)),
				float(item.get("y", GROUND_Y)),
				float(item.get("z", 0.0))
			)))
	return out


static func points_to_array(points: PackedVector3Array) -> Array:
	var out: Array = []
	for p in points:
		out.append([p.x, p.y, p.z])
	return out


static func resample(points: PackedVector3Array, spacing: float) -> PackedVector3Array:
	if points.size() == 0:
		return PackedVector3Array()
	if points.size() == 1 or spacing <= 0.001:
		return points.duplicate()

	var out := PackedVector3Array()
	out.append(flatten_point(points[0]))
	var carry := 0.0

	for i in range(1, points.size()):
		var a := flatten_point(points[i - 1])
		var b := flatten_point(points[i])
		var seg := b - a
		seg.y = 0.0
		var seg_len := seg.length()
		if seg_len < 0.0001:
			continue
		var dir := seg / seg_len
		var dist := carry
		while dist + spacing <= seg_len:
			dist += spacing
			out.append(flatten_point(a + dir * dist))
		carry = seg_len - dist
		if i == points.size() - 1:
			var last := flatten_point(b)
			if out[out.size() - 1].distance_to(last) > 0.05:
				out.append(last)

	if out.size() == 1 and points.size() >= 2:
		out.append(flatten_point(points[points.size() - 1]))
	return out


static func build(
	points: PackedVector3Array,
	width: float = DEFAULT_WIDTH,
	height: float = DEFAULT_HEIGHT,
	spacing: float = DEFAULT_SPACING,
	jitter_seed: int = 0
) -> Dictionary:
	var sampled := resample(points, spacing)
	if sampled.size() < 2:
		return {"mesh": null, "colliders": [], "aabb": AABB(), "centroid": Vector3.ZERO}

	var half_w := width * 0.5
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var colliders: Array = []

	var path_aabb := AABB(sampled[0], Vector3.ZERO)
	var centroid := Vector3.ZERO
	for i in sampled.size():
		centroid += sampled[i]
	centroid /= float(sampled.size())
	centroid.y += height * 0.5

	for i in range(sampled.size()):
		var p := sampled[i]
		path_aabb = path_aabb.expand(p)

		var tangent := Vector3.FORWARD
		if i < sampled.size() - 1:
			tangent = sampled[i + 1] - p
		elif i > 0:
			tangent = p - sampled[i - 1]
		tangent.y = 0.0
		if tangent.length_squared() < 0.0001:
			tangent = Vector3.FORWARD
		else:
			tangent = tangent.normalized()
		var side := Vector3(-tangent.z, 0.0, tangent.x).normalized()

		var jx := _hash01(jitter_seed, i, 1) * 2.0 - 1.0
		var jz := _hash01(jitter_seed, i, 2) * 2.0 - 1.0
		var jy := _hash01(jitter_seed, i, 3) * 2.0 - 1.0
		var jitter := side * (jx * JITTER_XZ) + Vector3(0.0, jy * JITTER_Y, 0.0) + tangent * (jz * JITTER_XZ * 0.5)
		var center := p + jitter
		center.y = p.y

		var footing := Vector3(0.0, -FOOTING_DEPTH, 0.0)
		var top := Vector3(0.0, height, 0.0)
		var left := center - side * half_w + footing
		var right := center + side * half_w + footing
		var top_left := center - side * half_w + top
		var top_right := center + side * half_w + top

		var base := verts.size()
		verts.append(left)
		verts.append(right)
		verts.append(top_right)
		verts.append(top_left)

		normals.append(-side)
		normals.append(side)
		normals.append(Vector3.UP)
		normals.append(Vector3.UP)

		var u := float(i) * spacing
		uvs.append(Vector2(u, 0.0))
		uvs.append(Vector2(u, 1.0))
		uvs.append(Vector2(u, 1.0))
		uvs.append(Vector2(u, 0.0))

		if i > 0:
			var prev := base - 4
			indices.append_array([prev + 0, base + 0, base + 3, prev + 0, base + 3, prev + 3])
			indices.append_array([prev + 1, prev + 2, base + 2, prev + 1, base + 2, base + 1])
			indices.append_array([prev + 3, base + 3, base + 2, prev + 3, base + 2, prev + 2])
			indices.append_array([prev + 0, prev + 1, base + 1, prev + 0, base + 1, base + 0])

			# Continuous overlapping box along this segment (gameplay blocker).
			var a := sampled[i - 1]
			var b := sampled[i]
			var mid := (a + b) * 0.5
			mid.y += (height - FOOTING_DEPTH) * 0.5
			var seg := b - a
			seg.y = 0.0
			var seg_len := maxf(seg.length(), 0.05)
			var yaw := atan2(seg.x, seg.z)
			colliders.append({
				"size": Vector3(width, height + FOOTING_DEPTH, seg_len * COLLIDER_OVERLAP),
				"position": mid,
				"yaw": yaw,
			})

	if sampled.size() >= 2:
		_append_cap(indices, 0, true)
		_append_cap(indices, (sampled.size() - 1) * 4, false)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	path_aabb.size.y += height

	return {
		"mesh": mesh,
		"colliders": colliders,
		"aabb": path_aabb,
		"centroid": centroid,
		"sampled": sampled,
	}


static func _append_cap(indices: PackedInt32Array, base: int, start_cap: bool) -> void:
	if start_cap:
		indices.append_array([base + 0, base + 1, base + 2, base + 0, base + 2, base + 3])
	else:
		indices.append_array([base + 0, base + 2, base + 1, base + 0, base + 3, base + 2])


static func _hash01(jitter_seed: int, index: int, channel: int) -> float:
	var n := jitter_seed * 374761393 + index * 668265263 + channel * 2147483647
	n = (n ^ (n >> 13)) * 1274126177
	n = n ^ (n >> 16)
	return float(n & 0x7fffffff) / float(0x7fffffff)
