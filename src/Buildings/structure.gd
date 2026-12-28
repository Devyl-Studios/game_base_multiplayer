extends StaticBody3D

# Shared by buildings and walls: ownership, health, taking damage and collapsing.
# Everything except the visuals runs inside the simulation tick, identically on every peer.

const FOUNDATION_HEALTH := 0.2 # share of full health before construction is finished
const COLLAPSE_SEC := 2.5
const PIERCE_ARMOR := 8.0 # on top of armor: arrows barely scratch buildings
const HEALTH_BAR_SCRIPT := preload("res://src/UI/health_bar_3d.gd")

@export var building_type: String = ""
@export var owner_id: int = 0
@export var is_complete: bool = false

var health := 1.0
var max_health := 1.0
var armor := 0.0
var is_dead := false
var _definition: Dictionary = {}
var _health_bar: MeshInstance3D = null


# Overridden by each kind of structure.
func get_nav_obstruction_outlines() -> Array:
	return []


# The ground it covers, whether or not units can walk there.
func get_footprint_outlines() -> Array:
	return get_nav_obstruction_outlines()


func _base_health() -> float:
	return float(_definition.get("health", 200.0))


# Where the health bar floats, relative to the structure.
func _health_bar_position() -> Vector3:
	return Vector3.UP * 2.0


func _start_health() -> void:
	_load_stats()
	health = max_health if is_complete else max_health * FOUNDATION_HEALTH


func _load_stats() -> void:
	max_health = float(TechState.modify(owner_id, "building", "max_health", _base_health()))
	armor = float(TechState.modify(owner_id, "building", "armor", float(_definition.get("armor", 1.0))))
	if building_type == BuildingCatalog.BUILDING_STONE_WALL:
		max_health = float(TechState.modify(owner_id, "wall", "max_health", max_health))


# For saved matches; each kind of structure adds what it needs.
func get_save() -> Dictionary:
	return {"name": str(name), "owner_id": owner_id, "building_type": building_type, "is_complete": is_complete, "health": health}


func load_save(saved: Dictionary) -> void:
	_load_stats()
	health = clampf(float(saved["health"]), 1.0, max_health)
	_refresh_health_bar()


# An upgrade finished: raise the maximum without healing damage already taken.
func refresh_stats() -> void:
	var ratio := health / max_health
	_load_stats()
	health = max_health * ratio
	_refresh_health_bar()


# Damage done to the foundation stays; the rest of the building's health is added on top.
func _finish_health() -> void:
	health = minf(max_health, health + max_health * (1.0 - FOUNDATION_HEALTH))
	_refresh_health_bar()


func take_hit(raw_damage: float, _attacker: Node3D, pierce := false) -> void:
	apply_damage(maxf(1.0, raw_damage - armor - (PIERCE_ARMOR if pierce else 0.0)))


func apply_damage(amount: float) -> void:
	if is_dead:
		return
	health = clampf(health - amount, 0.0, max_health)
	_refresh_health_bar()
	if health <= 0.0:
		collapse()


# Leaves the simulation at once (container, group, collision, navigation). The node itself
# sinks into the ground and is freed later, on wall-clock time, so is_dead is what counts.
func collapse() -> void:
	is_dead = true
	remove_from_group("buildings")
	collision_layer = 0
	if _health_bar != null:
		_health_bar.visible = false
	get_tree().call_group("rts_camera", "on_building_destroyed", self)
	reparent(get_parent().get_parent())
	get_tree().call_group("match_map", "rebuild_navigation")

	var tween := create_tween()
	tween.tween_property(self, "position:y", position.y - 5.0, COLLAPSE_SEC).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tween.parallel().tween_property(self, "rotation:z", 0.12, COLLAPSE_SEC)
	tween.tween_callback(queue_free)


# Closest ground point of the footprint, for reaching and facing it.
func get_closest_point(from: Vector3) -> Vector3:
	var flat := Vector2(from.x, from.z)
	var best := Vector2(global_position.x, global_position.z)
	var best_distance := INF
	for outline in get_footprint_outlines():
		var polygon := PackedVector2Array()
		for point in outline:
			polygon.append(Vector2(point.x, point.z))
		if Geometry2D.is_point_in_polygon(flat, polygon):
			best = flat
			break
		for i in polygon.size():
			var on_edge := Geometry2D.get_closest_point_to_segment(flat, polygon[i], polygon[(i + 1) % polygon.size()])
			var distance := on_edge.distance_squared_to(flat)
			if distance < best_distance:
				best_distance = distance
				best = on_edge
	return Vector3(best.x, SimulationManager.get_ground_height(best.x, best.y), best.y)


func _refresh_health_bar() -> void:
	if is_dead:
		return
	if _health_bar == null:
		_health_bar = HEALTH_BAR_SCRIPT.new(2.0)
		add_child(_health_bar)
	_health_bar.position = _health_bar_position()
	var full := max_health if is_complete else max_health * FOUNDATION_HEALTH
	_health_bar.set_ratio(health / max_health)
	_health_bar.visible = health < full - 0.01
