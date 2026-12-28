extends CharacterBody3D

# Player-owned unit: movement is driven by SimulationManager's deterministic tick,
# not _physics_process. The rigged character and its animations live in unit_model.gd.
#
# Units sit on physics layer 3 so they can be clicked. Ground, buildings and walls stop them
# through SimulationManager.resolve_step(), not through the physics engine. They push each other apart softly instead, so a crowd can never wedge itself solid.

const DEFAULT_MOVE_SPEED = 5.0

const UNIT_TYPE_VILLAGER := "villager"
const UNIT_TYPE_INFANTRY := "infantry"

@export var owner_id: int
@export var civilization_id: String = "iron_kingdom"
@export var unit_type: String = UNIT_TYPE_VILLAGER

# --- AoE-style vitals (shown in the bottom HUD when selected) ---
@export var unit_display_name: String = "Villager"
@export var max_health: float = 40.0
@export var health: float = 40.0
@export var attack_damage: float = 3.0
@export var armor: float = 0.0
@export var pierce_armor: float = 0.0
@export var attack_range: float = 0.0
@export var move_speed: float = DEFAULT_MOVE_SPEED
var building_damage := 0.0 # extra attack against buildings
var bonus_damage: Dictionary = {} # unit type -> extra attack against it
var attack_interval := 1.3
var is_ranged := false
var spacing := 0.95 # room this unit takes up in a crowd
var carry_capacity := CARRY_CAPACITY
@export var unit_class: String = "Civilian"

@onready var model: Node3D = $visuals
@onready var collision_shape: CollisionShape3D = $CollisionShape3D

# --- Path following ---
# Waypoints come straight from the nav map and are followed on the XZ plane, so bumps
# between the nav mesh and the real ground can never hide a waypoint from the unit.
const WAYPOINT_REACHED := 0.3
const DESTINATION_REACHED := 0.08
const STUCK_CHECK_SEC := 0.75
const STUCK_MIN_PROGRESS := 0.25 # metres per check
const STUCK_MAX_RETRIES := 3
var _path := PackedVector3Array()
var _path_index := 0
var _destination := Vector3.ZERO
var _pace := INF # speed cap while marching in a group, so it arrives together
var _stuck_timer := 0.0
var _stuck_origin := Vector3.ZERO
var _stuck_retries := 0

# --- Crowd separation ---
const SEPARATION_SPEED := 2.0

# --- Combat ---
# A swing takes attack_interval; damage lands (or the arrow leaves) at ATTACK_IMPACT, and
# only if the target is still in reach with nothing solid in between at that moment.
const MELEE_REACH := 0.9 # added to the unit's attack_range, centre to centre
const SETTLED_REACH := 0.2
const REACH_GRACE := 0.4 # extra reach at impact, so a tiny step back is not a dodge
const MAX_REACH_HEIGHT := 1.6
const ATTACK_SWING := 0.9
const ATTACK_IMPACT := 0.4
# Reach from the footprint edge of a building; units cannot path closer than about 1 m.
const STRUCTURE_REACH := 1.5
const CHASE_REPATH_SEC := 0.4
const AGGRO_RADIUS := 8.0
const RANGED_GRACE := 1.5
# Arrows start above head height, so they clear a wall but not a building or a ridge.
const ARROW_ORIGIN := Vector3(0.0, 2.2, 0.0)
const ARROW_TARGET := Vector3(0.0, 1.6, 0.0)
const AGGRO_SCAN_SEC := 0.25
const LEASH_RADIUS := 16.0 # self-started fights are dropped this far from the post
const CHEST := Vector3(0.0, 1.0, 0.0)
const SOLID_LAYER := 1
const CORPSE_SEC := 5.0
var is_dead := false
var _attack_target: Node3D = null
var _attack_ordered := false # true for a player order, false when self-started
var _swing_time := -1.0 # seconds into the current swing, negative when not swinging
var _swing_landed := false
var _chase_timer := 0.0
var _scan_timer := 0.0
var _post := Vector3.ZERO

# --- Construction ---
# Build jobs come from explicit orders only (right-click building → BUILD, or PLACE_FOUNDATION).
var _build_target: Node3D = null
const BUILD_TOUCH_DISTANCE := 1.5 # metres from building edge to finish construction

# --- Gathering (villagers only) ---
# GATHER order → walk to node → harvest until full → walk to drop-off → deposit → repeat.
# All of it advances inside deterministic_update, so every peer simulates the same trips.
enum GatherState { NONE, TO_NODE, HARVESTING, TO_DROPOFF, WAITING_FOR_DROPOFF }
const CARRY_CAPACITY := 10
const GATHER_RATE_PER_SEC := {
	"food": 0.8,
	"wood": 0.7,
	"gold": 0.6,
	"stone": 0.5,
}
const GATHER_TOUCH_DISTANCE := 1.2 # metres from node edge to start harvesting
const DEPOSIT_TOUCH_DISTANCE := 1.5 # metres from drop-off edge to deposit
# Paths stop at the edge of the nav mesh, which can be short of the target itself, so a
# villager whose path has ended this close still counts as having arrived.
const ARRIVAL_SLACK := 3.0
const GATHER_RETARGET_RADIUS := 14.0 # look this far for a replacement when a node runs out
const DROPOFF_RETRY_SEC := 1.0
const FARM_MOVE_SEC := 5.0 # a farmer works one spot this long, then strolls to the next
const FARM_WALK_SPEED := 1.3

var _gather_state: int = GatherState.NONE
var _gather_node: Node3D = null
var _gather_resource: String = ""
var _gather_node_position: Vector3 = Vector3.ZERO
var _gather_progress: float = 0.0
var _dropoff_target: Node3D = null
var _dropoff_wait: float = 0.0
var _on_farm := false # whether _gather_node is a farm; stays valid after the farm is gone
var _farm_timer := 0.0
var _farm_step := 0
var _carry_type: String = ""
var _carry_amount: int = 0

# --- Saved matches ---
# Everything above that changes during a match. What comes from the catalog or from upgrades
# is worked out again instead. A new variable that the simulation uses belongs in here too.
const SAVED_FIELDS := ["health", "_path", "_path_index", "_destination", "_pace", "_stuck_timer", "_stuck_origin",
	"_stuck_retries", "_attack_ordered", "_swing_time", "_swing_landed", "_chase_timer", "_scan_timer", "_post",
	"_gather_state", "_gather_resource", "_gather_node_position", "_gather_progress", "_dropoff_wait", "_on_farm",
	"_farm_timer", "_farm_step", "_carry_type", "_carry_amount"]
const SAVED_REFERENCES := ["_attack_target", "_build_target", "_gather_node", "_dropoff_target"]


func _ready():
	add_to_group("units") # SimulationManager calls deterministic_update on this group
	health = max_health
	_post = global_position
	_stuck_origin = global_position
	refresh_model()


func get_save() -> Dictionary:
	var saved := {"name": str(name), "owner_id": owner_id, "unit_type": unit_type, "civilization_id": civilization_id,
		"transform": global_transform}
	for field in SAVED_FIELDS:
		saved[field] = get(field)
	for field in SAVED_REFERENCES:
		saved[field] = SimulationManager.get_reference(get(field))
	return saved


func load_save(saved: Dictionary) -> void:
	_load_stats() # upgrades may have changed
	global_transform = saved["transform"]
	SaveGames.copy_fields(self, saved, SAVED_FIELDS)
	for field in SAVED_REFERENCES:
		set(field, SimulationManager.find_entity(str(saved[field])))
	if saved["_attack_target"] == SimulationManager.LOST:
		_end_fight()
	model.set_health_ratio(get_health_ratio())


# Called once per simulation tick on every peer — must stay deterministic.
func deterministic_update(tick_delta: float):
	var move_velocity := _follow_path(tick_delta)
	if move_velocity.length_squared() > 0.01:
		_face(move_velocity, tick_delta)
	var slide := move_velocity + _separation()

	# Not move_and_slide(): where two things touch, its result depends on how many frames the
	# machine has drawn, and players would drift apart.
	velocity = slide
	global_position = SimulationManager.resolve_step(global_position, slide * tick_delta)
	_check_stuck(tick_delta)

	_try_complete_build()
	_update_gather(tick_delta)
	_update_combat(tick_delta)
	_update_model(move_velocity.length(), tick_delta)


func is_moving() -> bool:
	return _path_index < _path.size()


func _move_to(target: Vector3) -> void:
	_pace = INF
	_stuck_retries = 0
	_set_path(target)


func _stop_moving() -> void:
	_path = PackedVector3Array()
	_path_index = 0


func _set_path(target: Vector3) -> void:
	_destination = target
	_path = NavigationServer3D.map_get_path(get_world_3d().navigation_map, global_position, target, true)
	_path_index = 1 if _path.size() > 1 else 0 # point 0 is where we already are
	_stuck_timer = 0.0
	_stuck_origin = global_position


# The map re-baked (new building or wall): route around it if we were on the move.
func on_navigation_changed() -> void:
	if is_moving():
		_set_path(_destination)


func _follow_path(tick_delta: float) -> Vector3:
	while is_moving():
		var offset := _path[_path_index] - global_position
		offset.y = 0.0
		var distance := offset.length()
		var is_last := _path_index == _path.size() - 1
		if distance <= (DESTINATION_REACHED if is_last else WAYPOINT_REACHED):
			_path_index += 1
			continue
		# Slow down for the final step instead of overshooting and jittering.
		return offset / distance * minf(minf(move_speed, _pace), distance / tick_delta)
	return Vector3.ZERO


func _check_stuck(tick_delta: float) -> void:
	if not is_moving():
		return
	_stuck_timer += tick_delta
	if _stuck_timer < STUCK_CHECK_SEC:
		return
	var progress := _flat_distance_to(_stuck_origin)
	_stuck_timer = 0.0
	_stuck_origin = global_position
	if progress >= STUCK_MIN_PROGRESS:
		_stuck_retries = 0
		return
	_stuck_retries += 1
	if _stuck_retries > STUCK_MAX_RETRIES:
		_stop_moving()
	else:
		_set_path(_destination)


# Soft push away from overlapping neighbours, same result on every peer.
func _separation() -> Vector3:
	var push := Vector3.ZERO
	for other in get_tree().get_nodes_in_group("units"):
		if other == self:
			continue
		var away: Vector3 = global_position - other.global_position
		if absf(away.y) > 2.0:
			continue
		away.y = 0.0
		var distance := away.length()
		var room: float = (spacing + other.spacing) * 0.5
		if distance >= room:
			continue
		if distance < 0.01:
			# Exactly stacked: split along a fixed axis, by name so both agree.
			away = Vector3.RIGHT if str(name) < str(other.name) else Vector3.LEFT
			distance = 1.0
			push += away
		else:
			push += away / distance * (1.0 - distance / room)
	return push.limit_length(1.0) * SEPARATION_SPEED


func _flat_distance_to(pos: Vector3) -> float:
	return Vector2(global_position.x - pos.x, global_position.z - pos.z).length()


# Standard move order — clears any build or gather job so the villager is free to go
# elsewhere. Anything already carried is kept until the next deposit.
func set_movement_target(target: Vector3, pace: float = INF):
	_build_target = null
	_clear_gather_task()
	_clear_attack()
	_post = target
	_move_to(target)
	_pace = pace


# Sent after PLACE_FOUNDATION or BUILD commands — path to the building shell, not its centre.
func assign_build_task(building: Node3D) -> void:
	_clear_gather_task()
	_clear_attack()
	_build_target = building
	if building != null and is_instance_valid(building):
		if building.has_method("get_approach_position"):
			_move_to(building.get_approach_position(global_position))
		else:
			_move_to(building.global_position)


func _get_unit_owner_peer() -> int:
	if owner_id != 0:
		return owner_id
	return get_multiplayer_authority()


func _is_owned_incomplete_foundation(building: Node) -> bool:
	if building == null or not is_instance_valid(building) or building.is_dead:
		return false
	if not ("is_complete" in building) or bool(building.is_complete):
		return false
	if not ("owner_id" in building):
		return false
	return int(building.owner_id) == _get_unit_owner_peer()


# Horizontal distance from a world point to the building's outer footprint (not its pivot).
func _distance_to_building_edge(building: Node3D, world_pos: Vector3) -> float:
	if building.has_method("distance_from_edge"):
		return float(building.distance_from_edge(world_pos))

	var center: Vector3 = building.global_position
	if building.has_method("get_touch_position"):
		center = building.get_touch_position()
	var to_center: Vector3 = center - world_pos
	to_center.y = 0.0
	var radius := 0.0
	if building.has_method("get_horizontal_radius"):
		radius = building.get_horizontal_radius()
	return maxf(0.0, to_center.length() - radius)


# Finish construction only for an explicitly assigned target (BUILD / PLACE_FOUNDATION).
func _try_complete_build() -> void:
	if unit_type != UNIT_TYPE_VILLAGER:
		return

	var building := _build_target
	if building == null or not is_instance_valid(building) or not _is_owned_incomplete_foundation(building):
		_build_target = null
		return

	if not _has_arrived(_distance_to_building_edge(building, global_position), BUILD_TOUCH_DISTANCE):
		return

	if building.has_method("complete_construction"):
		building.complete_construction()
	model.play_once(model.CLIP_PICK, 0.8)
	_build_target = null
	_stop_moving()
	if SimulationManager.is_farm(building):
		assign_gather_task(building)


# Sent by the GATHER command. Switching resource type drops whatever was being carried.
func assign_gather_task(node: Node3D) -> void:
	if unit_type != UNIT_TYPE_VILLAGER or not _is_harvestable(node):
		return

	_clear_attack()
	_build_target = null
	_dropoff_target = null
	_set_gather_node(node)
	_gather_resource = str(node.resource_type)
	_gather_node_position = node.global_position
	_gather_progress = 0.0
	if _carry_amount > 0 and _carry_type != _gather_resource:
		_carry_amount = 0
	_carry_type = _gather_resource

	if _carry_amount >= carry_capacity:
		_begin_return_to_dropoff()
	else:
		_walk_to_gather_node()


func _set_gather_node(node: Node3D) -> void:
	_gather_node = node
	_on_farm = node.has_method("claim")
	if _on_farm:
		node.claim(self)


func is_gathering() -> bool:
	return _gather_state != GatherState.NONE


func _clear_gather_task() -> void:
	_gather_state = GatherState.NONE
	_gather_node = null
	_dropoff_target = null
	_gather_progress = 0.0


# Untyped on purpose: a depleted node is freed, and a freed object fails a typed argument.
func _is_harvestable(node) -> bool:
	if node == null or not is_instance_valid(node) or node.is_queued_for_deletion():
		return false
	return node.has_method("is_depleted") and not node.is_depleted()


func _walk_to_gather_node() -> void:
	_gather_state = GatherState.TO_NODE
	_gather_node_position = _gather_node.global_position
	_move_to(_gather_node.get_approach_position(global_position))


func _begin_return_to_dropoff() -> void:
	_dropoff_target = SimulationManager.find_nearest_dropoff(_get_unit_owner_peer(), global_position)
	if _dropoff_target == null:
		# No town hall yet (or it is still a foundation): hold position and retry.
		if _gather_state != GatherState.WAITING_FOR_DROPOFF:
			SimulationManager.order_failed.emit(owner_id, "No Town Hall to bring the %s to" % _carry_type)
		_gather_state = GatherState.WAITING_FOR_DROPOFF
		_dropoff_wait = 0.0
		_stop_moving()
		return

	_gather_state = GatherState.TO_DROPOFF
	if _dropoff_target.has_method("get_approach_position"):
		_move_to(_dropoff_target.get_approach_position(global_position))
	else:
		_move_to(_dropoff_target.global_position)


# The assigned node ran out: move on to a nearby node of the same resource, otherwise
# bank what is being carried and stop.
func _retarget_or_finish() -> void:
	var replacement: Node3D = null
	if not _on_farm:
		replacement = SimulationManager.find_nearest_resource_node(_gather_node_position, _gather_resource, GATHER_RETARGET_RADIUS)
	if replacement == null and _gather_resource == "food": # farms are where food ends up coming from
		replacement = SimulationManager.find_nearest_farm(self, _gather_node_position, GATHER_RETARGET_RADIUS)
	if replacement != null:
		_set_gather_node(replacement)
		_gather_progress = 0.0
		if _carry_amount >= carry_capacity:
			_begin_return_to_dropoff()
		else:
			_walk_to_gather_node()
		return

	_gather_node = null
	if _carry_amount > 0:
		_begin_return_to_dropoff()
	else:
		_clear_gather_task()
		_stop_moving()


func _update_gather(tick_delta: float) -> void:
	match _gather_state:
		GatherState.NONE:
			return

		GatherState.TO_NODE:
			if not _is_harvestable(_gather_node):
				_retarget_or_finish()
				return
			if _has_arrived(float(_gather_node.distance_from_edge(global_position)), GATHER_TOUCH_DISTANCE):
				_gather_state = GatherState.HARVESTING
				_stop_moving()
			elif not is_moving():
				_clear_gather_task() # path ended too far away: the node is unreachable
				SimulationManager.order_failed.emit(owner_id, "Villagers cannot get there")

		GatherState.HARVESTING:
			if not _is_harvestable(_gather_node):
				_retarget_or_finish()
				return
			if _on_farm:
				_stroll_over_farm(tick_delta)
			var rate: float = TechState.modify(owner_id, "gather", _gather_resource, float(GATHER_RATE_PER_SEC.get(_gather_resource, 0.5)))
			_gather_progress += rate * tick_delta
			var whole := int(_gather_progress)
			if whole > 0:
				_gather_progress -= float(whole)
				var room := carry_capacity - _carry_amount
				_carry_amount += int(_gather_node.take(mini(whole, room)))
				_carry_type = _gather_resource
			if _carry_amount >= carry_capacity:
				_begin_return_to_dropoff()

		GatherState.TO_DROPOFF:
			if _dropoff_target == null or not is_instance_valid(_dropoff_target) or _dropoff_target.is_dead:
				_begin_return_to_dropoff()
				return
			if not _has_arrived(_distance_to_building_edge(_dropoff_target, global_position), DEPOSIT_TOUCH_DISTANCE):
				if not is_moving():
					_gather_state = GatherState.WAITING_FOR_DROPOFF # cut off: retry shortly
					_dropoff_wait = 0.0
				return
			PlayerState.add_resource(_get_unit_owner_peer(), _carry_type, _carry_amount)
			_carry_amount = 0
			_dropoff_target = null
			if _is_harvestable(_gather_node):
				_walk_to_gather_node()
			else:
				_retarget_or_finish()

		GatherState.WAITING_FOR_DROPOFF:
			_dropoff_wait += tick_delta
			if _dropoff_wait >= DROPOFF_RETRY_SEC:
				_begin_return_to_dropoff()


func _stroll_over_farm(tick_delta: float) -> void:
	_farm_timer -= tick_delta
	if _farm_timer > 0.0:
		return
	_farm_timer = FARM_MOVE_SEC
	_farm_step += 1
	_move_to(_gather_node.get_work_spot(_farm_step))
	_pace = FARM_WALK_SPEED


func _has_arrived(edge_distance: float, touch_distance: float) -> bool:
	if edge_distance <= touch_distance:
		return true
	return not is_moving() and edge_distance <= ARRIVAL_SLACK


func _get_task_label() -> String:
	if _is_valid_enemy(_attack_target):
		return "Attacking %s" % _attack_target.get_vitals()["name"]
	match _gather_state:
		GatherState.TO_NODE:
			return "Going to gather %s" % _gather_resource
		GatherState.HARVESTING:
			return "Gathering %s" % _gather_resource
		GatherState.TO_DROPOFF:
			return "Returning %s" % _carry_type
		GatherState.WAITING_FOR_DROPOFF:
			return "No reachable Town Hall to drop off"
	if _build_target != null and is_instance_valid(_build_target):
		return "Building"
	return ""


# --- Combat ---

# Sent by the ATTACK command.
func assign_attack_task(target: Node3D) -> void:
	if not _is_valid_enemy(target):
		return
	_build_target = null
	_clear_gather_task()
	_start_attack(target, true)


# Untyped on purpose: the target may already have been freed.
func _is_valid_enemy(target) -> bool:
	if target == null or not is_instance_valid(target) or target.is_queued_for_deletion():
		return false
	return not target.is_dead and int(target.owner_id) != int(owner_id)


func _start_attack(target: Node3D, ordered: bool) -> void:
	_attack_target = target
	_attack_ordered = ordered
	_chase_timer = 0.0


# A blow not yet struck is called off. After one, the wait for the next still runs, so
# stepping away and back never makes a unit attack faster.
func _clear_attack() -> void:
	_attack_target = null
	if not _swing_landed:
		_swing_time = -1.0


func _update_combat(tick_delta: float) -> void:
	# A swing always plays out, even if the target dies or leaves halfway through.
	if _swing_time >= 0.0:
		_swing_time += tick_delta
		if not _swing_landed and _swing_time >= ATTACK_IMPACT:
			_swing_landed = true
			if _is_valid_enemy(_attack_target) and _can_hit(_attack_target, RANGED_GRACE if is_ranged else REACH_GRACE):
				_deal_damage(_attack_target)
		if _swing_time >= attack_interval:
			_swing_time = -1.0

	if not _is_valid_enemy(_attack_target):
		if _attack_target != null:
			_end_fight()
		_look_for_enemies(tick_delta)
		return

	# Once in position, being nudged by a neighbour is no reason to walk again.
	if _can_hit(_attack_target, 0.0 if is_moving() else SETTLED_REACH):
		_stop_moving()
		_face(_target_point(_attack_target) - global_position, tick_delta)
		if _swing_time < 0.0:
			_swing_time = 0.0
			_swing_landed = false
			model.play_once(model.CLIP_ATTACK, ATTACK_SWING)
		return

	if not _attack_ordered and _flat_distance_to(_post) > LEASH_RADIUS:
		_clear_attack()
		_return_to_post()
		return
	_chase_timer -= tick_delta
	if _chase_timer <= 0.0:
		_chase_timer = CHASE_REPATH_SEC
		var goal := _target_point(_attack_target)
		# Buildings stay put, so one path is enough until it ends or the map changes.
		if not is_moving() or (not _attack_target is StaticBody3D and _destination.distance_to(goal) > 0.5):
			_move_to(goal)


# The target is gone.
func _end_fight() -> void:
	_clear_attack()
	if _attack_ordered:
		_post = global_position
	_stop_moving()
	_return_to_post()


func _deal_damage(target: Node3D) -> void:
	var is_building := target is StaticBody3D
	var damage := attack_damage + (building_damage if is_building else float(bonus_damage.get(target.unit_type, 0.0)))
	if is_ranged:
		SimulationManager.shoot_arrow(self, target, _target_point(target) + CHEST, damage)
	else:
		target.take_hit(damage, self)


# Units are met at their centre, buildings and walls at the nearest part of their outline.
func _target_point(target: Node3D) -> Vector3:
	return target.get_closest_point(global_position) if target is StaticBody3D else target.global_position


func _can_hit_structure(target: Node3D, extra_reach: float) -> bool:
	var point := _target_point(target)
	if _flat_distance_to(point) > maxf(STRUCTURE_REACH, attack_range + MELEE_REACH) + extra_reach:
		return false
	var chest := global_position + CHEST
	var query := PhysicsRayQueryParameters3D.create(chest, Vector3(point.x, chest.y, point.z), SOLID_LAYER)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or hit["collider"] == target


func _can_shoot(target: Node3D, extra_reach: float) -> bool:
	var point := _target_point(target)
	if _flat_distance_to(point) > attack_range + extra_reach:
		return false
	var query := PhysicsRayQueryParameters3D.create(global_position + ARROW_ORIGIN, point + ARROW_TARGET, SOLID_LAYER)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or hit["collider"] == target


# In reach, and no wall or building between the two chests.
func _can_hit(target: Node3D, extra_reach: float) -> bool:
	if is_ranged:
		return _can_shoot(target, extra_reach)
	if target is StaticBody3D:
		return _can_hit_structure(target, extra_reach)
	if absf(target.global_position.y - global_position.y) > MAX_REACH_HEIGHT:
		return false
	if _flat_distance_to(target.global_position) > attack_range + MELEE_REACH + extra_reach:
		return false
	var query := PhysicsRayQueryParameters3D.create(
		global_position + CHEST, target.global_position + CHEST, SOLID_LAYER)
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


# Idle soldiers defend the area around their post; villagers only fight when ordered.
func _look_for_enemies(tick_delta: float) -> void:
	if unit_type == UNIT_TYPE_VILLAGER or is_moving():
		return
	_scan_timer -= tick_delta
	if _scan_timer > 0.0:
		return
	_scan_timer = AGGRO_SCAN_SEC
	var best: Node3D = null
	var best_distance := maxf(AGGRO_RADIUS, attack_range + 1.0)
	for other in get_tree().get_nodes_in_group("units"):
		if not _is_valid_enemy(other):
			continue
		var distance := _flat_distance_to(other.global_position)
		if distance < best_distance:
			best_distance = distance
			best = other
	if best != null:
		_start_attack(best, false)


func _return_to_post() -> void:
	if unit_type != UNIT_TYPE_VILLAGER and _flat_distance_to(_post) > 1.0:
		_move_to(_post)


func take_hit(raw_damage: float, attacker: Node3D, pierce := false) -> void:
	if is_dead:
		return
	apply_damage(maxf(1.0, raw_damage - (pierce_armor if pierce else armor)))
	if is_dead:
		return
	if _swing_time < 0.0 or _swing_time >= ATTACK_SWING: # never cut a swing short
		model.play_once(model.CLIP_HIT, 0.35)
	if unit_type != UNIT_TYPE_VILLAGER and not is_moving() and not _is_valid_enemy(_attack_target) \
			and _is_valid_enemy(attacker):
		_start_attack(attacker, false)


func apply_damage(amount: float) -> void:
	if is_dead:
		return
	health = clampf(health - amount, 0.0, max_health)
	model.set_health_ratio(get_health_ratio())
	if health <= 0.0:
		die()


func die() -> void:
	is_dead = true
	_stop_moving()
	_clear_gather_task()
	_clear_attack()
	_build_target = null
	velocity = Vector3.ZERO
	remove_from_group("units") # no more ticks, targeting or minimap dot
	collision_layer = 0
	model.play_death()
	get_tree().call_group("rts_camera", "on_unit_died", self)
	get_tree().create_timer(CORPSE_SEC).timeout.connect(_remove_corpse)


func _remove_corpse() -> void:
	queue_free()


func get_health_ratio() -> float:
	if max_health <= 0.0:
		return 0.0
	return health / max_health


func get_vitals() -> Dictionary:
	return {
		"name": unit_display_name,
		"class": unit_class,
		"health": health,
		"max_health": max_health,
		"attack": attack_damage,
		"armor": armor,
		"pierce_armor": pierce_armor,
		"attack_range": attack_range,
		"move_speed": move_speed,
		"owner_id": owner_id,
		"civilization_id": civilization_id,
		"civilization": CivilizationCatalog.get_display_name(civilization_id),
		"unit_type": unit_type,
		"can_build": unit_type == UNIT_TYPE_VILLAGER,
		"carry_type": _carry_type,
		"carry_amount": _carry_amount,
		"carry_capacity": carry_capacity,
		"task": _get_task_label(),
	}


func get_buildable_buildings() -> Array:
	if unit_type != UNIT_TYPE_VILLAGER:
		return []
	var owner_peer := owner_id if owner_id != 0 else get_multiplayer_authority()
	return BuildingCatalog.get_buildable_for_civ(civilization_id, unit_type, owner_peer)


func apply_unit_definition(civ_id: String, type_id: String) -> void:
	civilization_id = civ_id
	unit_type = type_id if type_id != "" else UNIT_TYPE_VILLAGER
	_load_stats()
	health = max_health
	refresh_model()


# An upgrade finished: new stats now, and any extra health is added on top.
func refresh_stats() -> void:
	var old_max := max_health
	_load_stats()
	health = minf(max_health, health + maxf(0.0, max_health - old_max))
	model.set_health_ratio(get_health_ratio())


func _load_stats() -> void:
	var stats := CivilizationCatalog.get_unit_stats(civilization_id, unit_type)
	for stat in ["unit_display_name", "max_health", "attack_damage", "armor", "pierce_armor", "move_speed", "attack_range", "attack_interval"]:
		stats[stat] = TechState.modify(owner_id, unit_type, stat, stats[stat])
	building_damage = TechState.modify(owner_id, unit_type, "building_damage", 0.0)
	carry_capacity = int(TechState.modify(owner_id, unit_type, "carry_capacity", float(CARRY_CAPACITY)))
	unit_display_name = str(stats.get("unit_display_name", unit_display_name))
	unit_class = str(stats.get("unit_class", unit_class))
	max_health = float(stats.get("max_health", max_health))
	attack_damage = float(stats.get("attack_damage", attack_damage))
	armor = float(stats.get("armor", armor))
	pierce_armor = float(stats.get("pierce_armor", pierce_armor))
	attack_range = float(stats.get("attack_range", attack_range))
	move_speed = float(stats.get("move_speed", DEFAULT_MOVE_SPEED))
	attack_interval = float(stats["attack_interval"])
	is_ranged = bool(stats["ranged"])
	bonus_damage = stats["bonus"]
	spacing = float(stats["spacing"])
	_set_body_height(float(stats["height"]))


# Same width for everyone, so all units fit the same paths.
func _set_body_height(height: float) -> void:
	var capsule := collision_shape.shape as CapsuleShape3D
	if capsule == null or is_equal_approx(capsule.height, height):
		return
	capsule = capsule.duplicate()
	capsule.height = height
	collision_shape.shape = capsule
	collision_shape.position.y = height * 0.5


func apply_civilization(civ_id: String) -> void:
	apply_unit_definition(civ_id, unit_type)


func on_selection_changed(selected_units: Array) -> void:
	model.set_selected(self in selected_units)


func refresh_model() -> void:
	if not is_inside_tree() or model == null:
		return # _ready() builds it once the unit is in the scene
	var own := MultiPlayerManager.is_local_owner(self)
	model.setup(unit_type, own)


func _face(direction: Vector3, tick_delta: float) -> void:
	direction.y = 0.0
	if direction.length_squared() < 0.0001:
		return
	basis = basis.slerp(Basis.looking_at(direction.normalized()), minf(10.0 * tick_delta, 1.0)).orthonormalized()


# Cosmetic, apart from turning to face the work.
func _update_model(ground_speed: float, tick_delta: float) -> void:
	if is_dead:
		return
	if ground_speed > 0.2:
		model.show_activity(model.CLIP_RUN, ground_speed)
	elif _gather_state == GatherState.HARVESTING and _is_harvestable(_gather_node):
		_face(_gather_node.global_position - global_position, tick_delta)
		model.show_activity(model.CLIP_PICK if _gather_resource == "food" else model.CLIP_CHOP)
	else:
		model.show_activity(model.CLIP_IDLE)
