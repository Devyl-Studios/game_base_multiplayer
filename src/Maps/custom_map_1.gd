extends Terrain3D

# Editor-sculpted Terrain3D map.
#
# Sculpt: open this scene → select Terrain3D → brush tools → save
# (region files go to the companion *_data folder).
#
# IMPORTANT: use Full/Game collision so units don't fall when the camera zooms out.
# Dynamic/Game only builds collision near the camera — that caused fall-through.
#
# Region grid note: Terrain3D regions snap to multiples of region_size (corners at
# 0, ±size, …). A single region therefore has its CORNER at a grid point, not its
# center. To keep world (0,0) in the middle of the playable pad (matching units/nav),
# we import a 2×2 block of regions centered on the origin.
#
# TODO(SDF walls): sample terrain.data.get_height(pos) for wall/building Y after hills.

const DATA_DIR := "res://src/Maps/custom_map_1_data"
const FLAT_SURFACE_Y := 0.5
## One region edge length in metres. Playable pad is 2× this (centered on origin).
const SEED_REGION_SIZE := 128


func _ready() -> void:
	add_to_group("terrain3d")
	if data_directory.is_empty():
		data_directory = DATA_DIR

	collision_layer = 1
	collision_mask = 1
	# Full map collision (not camera-local Dynamic) — required for RTS top-down play.
	if collision != null:
		collision.mode = Terrain3DCollision.FULL_GAME

	# Untextured clipmaps render as a black void — keep checkered until textures are painted.
	show_checkered = true
	if material:
		material.show_checkered = true
		material.world_background = Terrain3DMaterial.NONE

	# Keep the Terrain3D node at the world origin; centering is done via import placement.
	global_position = Vector3.ZERO

	await get_tree().process_frame
	if data != null and data.get_region_count() == 0:
		_seed_flat_playable_region()
		print("CustomMap1: seeded centered flat pad (±%dm) at Y=%s" % [SEED_REGION_SIZE, FLAT_SURFACE_Y])


func get_surface_height(world_pos: Vector3) -> float:
	if data == null:
		return FLAT_SURFACE_Y
	var h: float = data.get_height(world_pos)
	if is_nan(h):
		return FLAT_SURFACE_Y
	return h


func _seed_flat_playable_region() -> void:
	region_size = SEED_REGION_SIZE
	# 2×2 regions → image spans [-size, +size] on XZ when imported from (-size, -size).
	var img_size := SEED_REGION_SIZE * 2
	var img := Image.create(img_size, img_size, false, Image.FORMAT_RF)
	img.fill(Color(0.0, 0.0, 0.0, 1.0))
	var corner := Vector3(-float(SEED_REGION_SIZE), 0.0, -float(SEED_REGION_SIZE))
	data.import_images([img, null, null], corner, FLAT_SURFACE_Y, 1.0)
