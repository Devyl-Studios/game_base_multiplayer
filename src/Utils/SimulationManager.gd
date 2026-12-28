# Global/Singleton: SimulationManager.gd
extends Node

# The match itself: a fixed number of ticks per second, each worked out from the last one and
# the orders due in it, with the same result on every machine. When ticks run and how orders
# get here is up to the netcode, see src/Net/netcode.gd.

# Emitted after a tick has run, with the number of ticks completed so far.
signal tick_finished(ticks_done: int)
# An order could not be carried out, or work had to stop. For telling that player, nothing else.
signal order_failed(owner_id: int, reason: String)
# winner_id is 0 for a draw. The simulation keeps running, so players may play on.
signal match_ended(winner_id: int, opponent_left: bool)
# This machine had it wrong: the match goes on after all.
signal match_resumed
# The netcode replaced the match by the host's version, because the two had come apart.
signal match_repaired

var current_tick: int = 0
# Seconds of simulated time per tick. One tick runs per physics frame, so every peer
# advances at the same fixed rate regardless of its render frame rate.
var tick_rate: float = 1.0 / 60.0
var command_buffer: Dictionary = {} # tick_id -> Array of commands
var units_container: Node3D = null
var buildings_container: Node3D = null
var resources_container: Node3D = null

const OFFLINE_NETCODE := preload("res://src/Net/netcode.gd")
const ONLINE_NETCODE := preload("res://src/Net/lockstep.gd") # the online architecture
const BUILDING_SCENE := preload("res://src/Buildings/Building.tscn")
const FARM_SCENE := preload("res://src/Buildings/Farm.tscn")
const PROJECTILE_SCRIPT := preload("res://src/Units/projectile.gd")
const WALL_SCENE := preload("res://src/Buildings/WallPath.tscn")
const UNIT_SCENE := preload("res://src/Units/Unit.tscn")
const SPAWN_CLEARANCE := 1.2 # metres between a building's edge and the first ring of new units
const SPAWN_SLOT_SPACING := 1.6
const FORMATION_SPACING := 1.37 # distance between neighbours, relative to the room they take up
const ARROW_SPEED := 18.0 # metres per second
const FORMATION_WIDTH_RATIO := 1.8 # above 1 makes ranks wider than they are deep
const MATCH_CHECK_TICKS := 30
const ABSENT_PLAYER_ID := 2 # stands in for a player who left; real ids are 1 or very large
const HOSTILE_OWNER_ID := -1 # raiders: enemies of every player
# Most the ground may vary under a building. Its stone skirt covers the difference.
const MAX_FOOTPRINT_SLOPE := 1.5
const UNIT_RADIUS := 0.4
const MAX_CLIMB := 1.19 # rise over run, 50 degrees; paths stay below 40
const OBSTACLE_CELL := 4.0 # metres
var match_map: Node3D = null
var _obstacles: Dictionary = {} # Vector2i cell -> Array of outlines units must stay out of
var _next_building_serial: int = 1
var _next_unit_serial: int = 2
var _waiting_for_start := false # networked match: still loading somewhere
var _loaded_peers: Dictionary = {} # host only: peer_id -> true
var _players: Array[int] = [] # owners still competing in this match
var match_over := false
var _arrows: Array[Dictionary] = [] # in flight: { ticks, target, attacker, damage }
var _offline: OFFLINE_NETCODE = null
var _online: OFFLINE_NETCODE = null
var _held := false # a saved single-player match is being loaded
var _settle_frames := 0 # ticks wait this long, so that physics knows the restored buildings
const SETTLE_FRAMES := 2

func register_units_container(node: Node3D):
	units_container = node
	_players.clear()
	match_over = false
	print("SimulationManager: Units container registered successfully!")


# Everyone who can win or lose this match, including a single-player enemy camp.
func register_player(owner_id: int) -> void:
	if owner_id not in _players:
		_players.append(owner_id)


# A player disconnected: whoever remains wins.
func forfeit(owner_id: int) -> void:
	if match_over:
		return
	_players.erase(owner_id)
	if _waiting_for_start and MultiPlayerManager.is_hosting():
		start_if_everyone_loaded() # they left while loading; begin_match sees nobody is left
	elif _players.size() <= 1:
		_end_match(_players[0] if _players.size() == 1 else MultiPlayerManager.get_local_peer_id(), true)


func _check_match_over() -> void:
	if match_over or _players.size() < 2:
		return
	var standing := _players.filter(func(id): return not TownState.is_eliminated(id))
	if standing.size() <= 1:
		_end_match(standing[0] if standing.size() == 1 else 0, false)


func _end_match(winner_id: int, opponent_left: bool) -> void:
	match_over = true
	match_ended.emit(winner_id, opponent_left)


func register_buildings_container(node: Node3D) -> void:
	buildings_container = node
	print("SimulationManager: Buildings container registered successfully!")


func register_match_map(node: Node3D) -> void:
	match_map = node
	StoneWallMesher.ground_sampler = get_ground_height


# Ground surface under a point; the flat-arena height when no map is loaded.
func get_ground_height(x: float, z: float) -> float:
	if match_map != null and is_instance_valid(match_map):
		return match_map.get_ground_height(x, z)
	return StoneWallMesher.GROUND_Y


# --- Saved matches, see SaveGames ---

func get_players() -> Array[int]:
	return _players


func get_save() -> Dictionary:
	var arrows: Array = []
	for arrow in _arrows:
		arrows.append({"ticks": arrow["ticks"], "damage": arrow["damage"],
			"target": get_reference(arrow["target"]), "attacker": get_reference(arrow["attacker"])})
	return {
		"tick": current_tick,
		"next_building": _next_building_serial,
		"next_unit": _next_unit_serial,
		"players": _players.duplicate(),
		"match_over": match_over,
		"arrows": arrows,
		"commands": command_buffer.duplicate(true),
	}


func load_save(saved: Dictionary, owners: Dictionary) -> void:
	current_tick = int(saved["tick"])
	_next_building_serial = int(saved["next_building"])
	_next_unit_serial = int(saved["next_unit"])
	match_over = bool(saved["match_over"])
	_players.clear()
	for id in saved["players"]:
		_players.append(int(owners.get(id, id)))
	_arrows.clear()
	for arrow in saved["arrows"]:
		_arrows.append({"ticks": int(arrow["ticks"]), "damage": float(arrow["damage"]),
			"target": find_entity(arrow["target"]), "attacker": find_entity(arrow["attacker"])})
	command_buffer = saved["commands"].duplicate(true)
	for tick in command_buffer:
		for cmd in command_buffer[tick]:
			if cmd.has("owner_id"):
				cmd["owner_id"] = owners.get(cmd["owner_id"], cmd["owner_id"])


# A unit, building or resource as text: "" for none, LOST for one that is dead or used up.
const LOST := "lost"

func get_reference(node: Variant) -> String:
	if typeof(node) == TYPE_NIL:
		return ""
	if not is_instance_valid(node) or node.is_queued_for_deletion() or node.get("is_dead"):
		return LOST
	for kind in _get_containers():
		if node.get_parent() == _get_containers()[kind]:
			return "%s/%s" % [kind, node.name]
	return LOST


func find_entity(reference: String) -> Node3D:
	var container: Node = _get_containers().get(reference.get_slice("/", 0))
	return container.get_node_or_null(reference.get_slice("/", 1)) as Node3D if container != null else null


func _get_containers() -> Dictionary:
	return {"unit": units_container, "building": buildings_container, "resource": resources_container}


# The rest of its state follows with unit.load_save(), once everybody is there.
func restore_unit(saved: Dictionary, owner_peer: int) -> Node3D:
	var unit := units_container.get_node_or_null(saved["name"]) as Node3D
	if unit != null:
		if not unit.is_dead and unit.owner_id == owner_peer and unit.unit_type == saved.get("unit_type"):
			return unit
		_discard(unit)
	spawn_local_unit(saved["name"], owner_peer, str(saved.get("unit_type")), str(saved.get("civilization_id")), Vector3.ZERO)
	return units_container.get_child(-1)


# Makes room for something of the same name.
func _discard(node: Node) -> void:
	get_tree().call_group("rts_camera", "on_building_destroyed" if node is StaticBody3D else "on_unit_died", node)
	node.get_parent().remove_child(node)
	node.queue_free()


func restore_building(saved: Dictionary, owner_peer: int) -> Node3D:
	var type := str(saved.get("building_type"))
	var building := buildings_container.get_node_or_null(saved["name"]) as Node3D
	if building != null and (building.owner_id != owner_peer or building.building_type != type or building.is_complete != saved["is_complete"]):
		_discard(building)
		building = null
	if building != null:
		pass
	elif BuildingCatalog.is_wall(type):
		building = spawn_wall(saved["name"], type, owner_peer, saved["points"], not saved["is_complete"])
	else:
		building = spawn_building(saved["name"], type, owner_peer, saved["position"], not saved["is_complete"])
	building.load_save(saved)
	return building


# --- Unit movement: plain arithmetic on game data, so every peer gets the same result ---

# Where a unit ends up when it takes this step: outside buildings and walls, inside the map,
# not up a cliff, and on the ground.
func resolve_step(from: Vector3, step: Vector3) -> Vector3:
	for attempt in [step, Vector3(step.x, 0.0, 0.0), Vector3(0.0, 0.0, step.z)]:
		var spot := _push_out(Vector2(from.x + attempt.x, from.z + attempt.z))
		if match_map != null and is_instance_valid(match_map):
			var half: Vector2 = match_map.get_playable_half()
			spot = spot.clamp(-half, half)
		var height := get_ground_height(spot.x, spot.y)
		var ground := get_ground_height(from.x, from.z)
		if height - ground <= spot.distance_to(Vector2(from.x, from.z)) * MAX_CLIMB + 0.001:
			return Vector3(spot.x, height, spot.y)
	return Vector3(from.x, get_ground_height(from.x, from.z), from.z)


# Called whenever paths are rebuilt, i.e. when a building or wall comes or goes.
func refresh_obstacles() -> void:
	_obstacles.clear()
	for building in get_tree().get_nodes_in_group("buildings"):
		for outline in building.get_nav_obstruction_outlines():
			var polygon := PackedVector2Array()
			var bounds := Rect2(outline[0].x, outline[0].z, 0.0, 0.0)
			for point in outline:
				polygon.append(Vector2(point.x, point.z))
				bounds = bounds.expand(polygon[-1])
			bounds = bounds.grow(UNIT_RADIUS)
			var first := Vector2i((bounds.position / OBSTACLE_CELL).floor())
			var last := Vector2i((bounds.end / OBSTACLE_CELL).floor())
			for x in range(first.x, last.x + 1):
				for y in range(first.y, last.y + 1):
					_obstacles.get_or_add(Vector2i(x, y), []).append(polygon)


func _push_out(spot: Vector2) -> Vector2:
	for polygon in _obstacles.get(Vector2i((spot / OBSTACLE_CELL).floor()), []):
		var nearest := spot
		var best := INF
		for i in polygon.size():
			var on_edge := Geometry2D.get_closest_point_to_segment(spot, polygon[i], polygon[(i + 1) % polygon.size()])
			var distance := on_edge.distance_squared_to(spot)
			if distance < best:
				best = distance
				nearest = on_edge
		var inside := Geometry2D.is_point_in_polygon(spot, polygon)
		if best < 0.000001 or (not inside and best >= UNIT_RADIUS * UNIT_RADIUS):
			continue
		spot = nearest + (nearest - spot if inside else spot - nearest).normalized() * UNIT_RADIUS
	return spot


func register_resources_container(node: Node3D) -> void:
	resources_container = node


@rpc("authority", "call_local", "reliable")
func reset_match(server_tick: int) -> void:
	current_tick = server_tick
	command_buffer.clear()
	_next_building_serial = 1
	_next_unit_serial = 2
	_arrows.clear()
	_waiting_for_start = true
	_held = false
	_settle_frames = 0
	_loaded_peers.clear()
	_online.reset()
	PlayerState.reset_all()
	TechState.reset_all()


# Sent to the host by every peer (itself included) once its match scene is ready.
@rpc("any_peer", "call_local", "reliable")
func report_loaded() -> void:
	if not MultiPlayerManager.is_hosting():
		return
	_loaded_peers[multiplayer.get_remote_sender_id()] = true
	start_if_everyone_loaded()


func start_if_everyone_loaded() -> void:
	if not _waiting_for_start or not _loaded_peers.has(1):
		return
	for peer_id in multiplayer.get_peers():
		if not _loaded_peers.has(peer_id):
			return
	if SaveGames.pending.is_empty():
		begin_match.rpc(MultiPlayerManager.build_starting_units())
		return
	var state := SaveGames.pending
	SaveGames.clear_pending()
	var peers := multiplayer.get_peers()
	continue_match.rpc(state, SaveGames.get_owner_map(state, 1, peers[0] if not peers.is_empty() else ABSENT_PLAYER_ID))
	if peers.is_empty(): # they left while loading
		forfeit(ABSENT_PLAYER_ID)


# Same units in the same order on every peer, then tick 0.
@rpc("authority", "call_local", "reliable")
func begin_match(starting_units: Array) -> void:
	var own_start := Vector3.ZERO
	var own_count := 0
	MultiPlayerManager.remember_local_peer()
	for data in starting_units:
		register_player(data["peer_id"])
		spawn_local_unit(data["unit_id"], data["peer_id"], data["unit_type"], data["civ_id"], data["position"])
		if data["peer_id"] == MultiPlayerManager.get_local_peer_id():
			own_start += data["position"]
			own_count += 1
	if own_count > 0:
		get_tree().call_group("rts_camera", "move_to_start", own_start / own_count)
	_waiting_for_start = false
	if _players.size() == 1:
		_end_match(_players[0], true)


# The same saved match on every peer. owners maps the player ids in it to the current ones.
@rpc("authority", "call_local", "reliable")
func continue_match(state: Dictionary, owners: Dictionary) -> void:
	MultiPlayerManager.remember_local_peer()
	SaveGames.restore(state, owners)
	var own_place := _get_base(MultiPlayerManager.get_local_peer_id())
	get_tree().call_group("rts_camera", "move_to_start", own_place)
	_settle_frames = SETTLE_FRAMES
	_waiting_for_start = false


# Where to show a player their side: the town hall, or else the middle of their army.
func _get_base(owner_id: int) -> Vector3:
	for building in buildings_container.get_children():
		if int(building.owner_id) == owner_id and BuildingCatalog.is_dropoff(str(building.building_type)):
			return building.global_position
	var own := units_container.get_children().filter(func(unit): return int(unit.owner_id) == owner_id)
	return own.reduce(func(sum, unit): return sum + unit.global_position, Vector3.ZERO) / maxi(own.size(), 1)


# No ticks until release(): the next scene is still loading.
func hold() -> void:
	_held = true


func release() -> void:
	_held = false
	_settle_frames = SETTLE_FRAMES


func is_running() -> bool:
	return not _held and not (_waiting_for_start and MultiPlayerManager.is_network_active())


func _ready():
	tick_rate = 1.0 / float(Engine.physics_ticks_per_second)
	_offline = OFFLINE_NETCODE.new()
	_offline.sim = self
	add_child(_offline)
	use_netcode(ONLINE_NETCODE)


# A Timer fires at most once per rendered frame, which tied the tick count to each
# machine's frame rate; the physics step is fixed, so peers stay on the same tick.
func _physics_process(_delta: float) -> void:
	if _held or not SaveGames.is_in_match():
		return
	if _settle_frames > 0:
		_settle_frames -= 1
		return
	if _waiting_for_start and MultiPlayerManager.is_network_active():
		return
	_get_netcode().advance()


func execute_tick(tick_id: int):
	var commands = command_buffer.get(tick_id, [])
	command_buffer.erase(tick_id)
	for cmd in commands:
		apply_command(cmd)
	get_tree().call_group("units", "deterministic_update", tick_rate)
	get_tree().call_group("buildings", "deterministic_update", tick_rate)
	_update_arrows()
	if tick_id % MATCH_CHECK_TICKS == 0:
		_check_match_over()


# An arrow always follows its target; walls and hills are checked before it is loosed. Only
# the countdown matters here, the node flying through the air is for show.
func shoot_arrow(attacker: Node3D, target: Node3D, aim: Vector3, damage: float) -> void:
	var seconds := attacker.global_position.distance_to(aim) / ARROW_SPEED
	_arrows.append({"ticks": maxi(1, int(round(seconds / tick_rate))), "target": target, "attacker": attacker, "damage": damage})
	var arrow: Node3D = PROJECTILE_SCRIPT.new()
	units_container.get_parent().add_child(arrow)
	arrow.launch(attacker.global_position + Vector3.UP * 1.3 - attacker.global_basis.z * 0.5, target, aim, seconds)


func _update_arrows() -> void:
	if _arrows.is_empty():
		return
	var landed := _arrows.filter(func(arrow):
		arrow["ticks"] -= 1
		return arrow["ticks"] <= 0)
	_arrows = _arrows.filter(func(arrow): return arrow["ticks"] > 0)
	for arrow in landed:
		# Dead units are freed on wall-clock time, so treat dead and freed alike.
		if not is_instance_valid(arrow["target"]) or arrow["target"].is_dead:
			continue
		var attacker = arrow["attacker"]
		if not is_instance_valid(attacker) or attacker.is_dead:
			attacker = null
		arrow["target"].take_hit(arrow["damage"], attacker, true)


func apply_command(cmd: Dictionary):
	if units_container == null:
		print("Error: Command received but no units_container registered!")
		return

	var cmd_type := str(cmd.get("type", "MOVE"))
	if cmd.has("unit_ids"):
		_apply_group_command(cmd_type, cmd)
		return
	match cmd_type:
		"PLACE_FOUNDATION":
			_apply_place_foundation(cmd)
		"PLACE_WALL":
			_apply_place_wall(cmd)
		"BUILD":
			_apply_build_command(cmd)
		"TRAIN_UNIT":
			_apply_train_unit(cmd)
		"RESEARCH":
			_apply_research(cmd)
		"ATTACK":
			_apply_attack_command(cmd)
		"GATHER":
			_apply_gather_command(cmd)
		"MOVE":
			var unit = _find_unit(str(cmd.unit_id))
			if unit:
				unit.set_movement_target(cmd.target)
			else:
				print("SimulationManager: unit not found for id ", cmd.unit_id)
		_:
			print("SimulationManager: unknown command type ", cmd_type)


# An order for several units. Work orders are repeated per unit; moves get a formation.
func _apply_group_command(cmd_type: String, cmd: Dictionary) -> void:
	if cmd_type == "MOVE":
		_apply_group_move(cmd)
		return
	if cmd_type not in ["ATTACK", "GATHER", "BUILD"]:
		return
	for unit_id in cmd["unit_ids"]:
		var single := cmd.duplicate()
		single.erase("unit_ids")
		single["unit_id"] = str(unit_id)
		apply_command(single)


# Ranks facing the direction of travel: soldiers, then archers, then villagers, everyone at
# the pace of the slowest.
func _apply_group_move(cmd: Dictionary) -> void:
	var units: Array[Node3D] = []
	var center := Vector3.ZERO
	var pace := INF
	var spacing := 0.0
	for unit_id in cmd["unit_ids"]:
		var unit := units_container.get_node_or_null(str(unit_id)) as Node3D
		if unit == null or unit.is_dead or unit in units:
			continue
		units.append(unit)
		center += unit.global_position
		pace = minf(pace, unit.move_speed)
		spacing = maxf(spacing, unit.spacing * FORMATION_SPACING)
	if units.is_empty():
		return
	center /= float(units.size())

	var target: Vector3 = cmd["target"]
	if units.size() == 1:
		units[0].set_movement_target(target)
		return

	var forward := Vector3(target.x - center.x, 0.0, target.z - center.z)
	forward = forward.normalized() if forward.length() > 0.5 else Vector3.FORWARD
	var right := Vector3(-forward.z, 0.0, forward.x)

	units.sort_custom(func(a, b):
		var a_rank := CivilizationCatalog.get_formation_rank(a.unit_type)
		var b_rank := CivilizationCatalog.get_formation_rank(b.unit_type)
		if a_rank != b_rank:
			return a_rank < b_rank
		return str(a.name) < str(b.name))

	var columns := int(ceil(sqrt(units.size() * FORMATION_WIDTH_RATIO)))
	var rows := int(ceil(float(units.size()) / columns))
	for row in rows:
		var rank := units.slice(row * columns, (row + 1) * columns)
		# Left-most unit takes the left-most slot, so paths do not cross.
		rank.sort_custom(func(a, b):
			var a_side: float = a.global_position.dot(right)
			var b_side: float = b.global_position.dot(right)
			return a_side < b_side if a_side != b_side else str(a.name) < str(b.name))
		for column in rank.size():
			var offset := right * (column - (rank.size() - 1) * 0.5) - forward * (row - (rows - 1) * 0.5)
			rank[column].set_movement_target(_formation_slot(target, offset * spacing), pace)


# A slot can land in a building or across a wall or ridge. Pull it in towards the click
# until it is a short walk from there, so nobody gets sent the long way round.
func _formation_slot(target: Vector3, offset: Vector3) -> Vector3:
	var nav_map := units_container.get_world_3d().navigation_map
	for fraction in [1.0, 0.5, 0.25]:
		var slot: Vector3 = target + offset * fraction
		slot.y = get_ground_height(slot.x, slot.z)
		var path := NavigationServer3D.map_get_path(nav_map, target, slot, true)
		if path.is_empty() or _flat_distance(path[-1], slot) > 0.5:
			continue
		var walk := 0.0
		for i in range(1, path.size()):
			walk += _flat_distance(path[i - 1], path[i])
		if walk <= offset.length() * fraction * 1.5 + 0.5:
			return slot
	return target


func _pay(owner_peer: int, cost: Dictionary) -> bool:
	if PlayerState.spend(owner_peer, cost):
		return true
	order_failed.emit(owner_peer, PlayerState.format_missing(owner_peer, cost))
	return false


func _apply_train_unit(cmd: Dictionary) -> void:
	if buildings_container == null or units_container == null:
		return

	var building := buildings_container.get_node_or_null(str(cmd.get("building_id", ""))) as Node3D
	if building == null or not bool(building.is_complete):
		return
	var owner_peer := int(building.owner_id)
	var requester := int(cmd.get("owner_id", owner_peer))
	if requester != owner_peer:
		return

	if not TownState.can_train_unit(owner_peer):
		order_failed.emit(owner_peer, TownState.get_population_problem(owner_peer))
		return

	var unit_type := str(cmd.get("unit_type", ""))
	var trainable: Array = BuildingCatalog.get_trainable_units(str(building.building_type))
	if unit_type not in trainable:
		return

	var civ_id := MultiPlayerManager.get_civilization_for_peer(owner_peer)
	if not _pay(owner_peer, TechState.get_unit_cost(owner_peer, civ_id, unit_type)):
		return

	var spawn_pos := _find_spawn_position_near_building(building)
	_spawn_unit(owner_peer, unit_type, civ_id, spawn_pos)


func _apply_research(cmd: Dictionary) -> void:
	if buildings_container == null:
		return
	var building := buildings_container.get_node_or_null(str(cmd.get("building_id", ""))) as Node3D
	var tech_id := str(cmd.get("tech_id", ""))
	var tech := TechCatalog.get_tech(tech_id)
	if building == null or tech.is_empty() or not bool(building.is_complete):
		return
	var owner_peer := int(building.owner_id)
	if int(cmd.get("owner_id", owner_peer)) != owner_peer:
		return
	if str(building.building_type) != str(tech["building"]) or building.research_id != "":
		return
	var problem := TechState.get_problem(owner_peer, tech_id)
	if problem != "":
		order_failed.emit(owner_peer, problem)
		return
	if not _pay(owner_peer, tech["cost"]):
		return
	building.start_research(tech_id)


# First free spot on rings around the building, on walkable ground.
func _find_spawn_position_near_building(building: Node3D) -> Vector3:
	var nav_map := building.get_world_3d().navigation_map
	var base_radius: float = building.get_horizontal_radius() + SPAWN_CLEARANCE
	var fallback := building.global_position
	for slot in range(24):
		var angle := float(slot % 8) / 8.0 * TAU
		var radius := base_radius + floorf(slot / 8.0) * SPAWN_SLOT_SPACING
		var spot := building.global_position + Vector3(cos(angle), 0.0, sin(angle)) * radius
		spot.y = get_ground_height(spot.x, spot.z)
		var walkable := NavigationServer3D.map_get_closest_point(nav_map, spot)
		if _flat_distance(walkable, spot) > 0.5:
			continue
		spot.y += 0.1
		if slot == 0 or fallback == building.global_position:
			fallback = spot
		if _is_spawn_clear(spot, 1.2):
			return units_container.to_local(spot)
	return units_container.to_local(fallback)


func _is_spawn_clear(pos: Vector3, min_sep: float) -> bool:
	if units_container == null:
		return true
	for child in units_container.get_children():
		var unit := child as Node3D
		if unit == null or unit.is_dead: # corpses are cleared on wall-clock time
			continue
		var flat := Vector2(unit.global_position.x - pos.x, unit.global_position.z - pos.z)
		if flat.length() < min_sep:
			return false
	return true


func _spawn_unit(owner_peer: int, unit_type: String, civ_id: String, position: Vector3) -> void:
	spawn_local_unit(_generate_unit_id(owner_peer, unit_type), owner_peer, unit_type, civ_id, position)


# Adds a unit on this machine. In a networked match every peer must make the same call on
# the same tick; replicating the node instead would add it at a different tick on each peer.
func spawn_local_unit(unit_id: String, owner_peer: int, unit_type: String, civ_id: String, position: Vector3) -> void:
	var unit = UNIT_SCENE.instantiate()
	unit.name = unit_id
	unit.owner_id = owner_peer
	if owner_peer > 0:
		unit.set_multiplayer_authority(owner_peer)
	unit.position = position
	units_container.add_child(unit)
	unit.apply_unit_definition(civ_id, unit_type)


# Never reuses a name, so a new unit cannot collide with a corpse that is still fading.
func _generate_unit_id(owner_peer: int, unit_type: String) -> String:
	var unit_id := "%d_%s_%d" % [owner_peer, unit_type, _next_unit_serial]
	_next_unit_serial += 1
	return unit_id


func _apply_build_command(cmd: Dictionary) -> void:
	var unit = _find_unit(str(cmd.get("unit_id", "")))
	if unit == null:
		print("SimulationManager: builder unit not found for id ", cmd.get("unit_id", ""))
		return

	if str(unit.unit_type) != CivilizationCatalog.UNIT_VILLAGER:
		return

	if buildings_container == null:
		print("SimulationManager: no buildings_container registered!")
		return

	var building = buildings_container.get_node_or_null(str(cmd.get("building_id", "")))
	if building == null:
		print("SimulationManager: building not found for id ", cmd.get("building_id", ""))
		return

	if bool(building.is_complete):
		return

	var owner_peer := int(unit.owner_id) if int(unit.owner_id) != 0 else unit.get_multiplayer_authority()
	if int(building.owner_id) != owner_peer:
		return

	if unit.has_method("assign_build_task"):
		unit.assign_build_task(building)
	else:
		unit.set_movement_target(building.global_position)


func _apply_place_foundation(cmd: Dictionary) -> void:
	if buildings_container == null:
		print("SimulationManager: no buildings_container registered!")
		return

	var unit = _find_unit(str(cmd.get("unit_id", "")))
	if unit == null:
		print("SimulationManager: builder unit not found for id ", cmd.get("unit_id", ""))
		return

	var building_type := str(cmd.get("building_type", ""))
	if BuildingCatalog.get_building(building_type).is_empty():
		print("SimulationManager: unknown building_type ", building_type)
		return

	var civ_id := str(unit.civilization_id) if unit.civilization_id != "" else CivilizationCatalog.DEFAULT_CIV_ID
	var allowed_ids: Array = CivilizationCatalog.get_available_building_ids(civ_id)
	if str(building_type) not in allowed_ids:
		print("SimulationManager: building ", building_type, " not available to civ ", civ_id)
		return

	var owner_peer := int(unit.owner_id) if int(unit.owner_id) != 0 else unit.get_multiplayer_authority()
	if not BuildingCatalog.can_player_place(building_type, owner_peer):
		order_failed.emit(owner_peer, BuildingCatalog.get_place_problem(building_type, owner_peer))
		return

	var target: Vector3 = cmd.get("target", Vector3.ZERO)
	var problem := get_placement_problem(building_type, target)
	if problem != "":
		order_failed.emit(owner_peer, problem.left(1).to_upper() + problem.substr(1))
		return

	if not _pay(owner_peer, BuildingCatalog.get_cost(building_type)):
		return

	var building_name := str(cmd.get("building_id", "b_%d" % current_tick))

	var building := spawn_building(building_name, building_type, owner_peer, target, true)
	_rebuild_navigation()

	if unit.has_method("assign_build_task"):
		unit.assign_build_task(building)
	else:
		unit.set_movement_target(building.global_position)


# Adds a building on this machine. As with units, every peer makes the same call.
func spawn_building(building_name: String, building_type: String, owner_peer: int, target: Vector3, as_foundation: bool) -> Node3D:
	var is_farm := BuildingCatalog.get_role(building_type) == BuildingCatalog.ROLE_FARM
	var building: Node3D = (FARM_SCENE if is_farm else BUILDING_SCENE).instantiate()
	building.name = building_name
	buildings_container.add_child(building)
	building.global_position = get_building_position(building_type, target)
	building.setup(building_type, owner_peer, as_foundation)
	return building


func spawn_wall(wall_name: String, building_type: String, owner_peer: int, points: PackedVector3Array, as_foundation: bool) -> Node3D:
	var wall: Node3D = WALL_SCENE.instantiate()
	wall.name = wall_name
	buildings_container.add_child(wall)
	wall.setup_from_points(points, owner_peer, as_foundation, building_type)
	return wall


func _apply_place_wall(cmd: Dictionary) -> void:
	if buildings_container == null:
		print("SimulationManager: no buildings_container registered!")
		return

	var unit = _find_unit(str(cmd.get("unit_id", "")))
	if unit == null:
		print("SimulationManager: builder unit not found for id ", cmd.get("unit_id", ""))
		return

	if str(unit.unit_type) != CivilizationCatalog.UNIT_VILLAGER:
		return

	var building_type := str(cmd.get("building_type", BuildingCatalog.BUILDING_STONE_WALL))
	if not BuildingCatalog.is_wall(building_type):
		print("SimulationManager: not a wall type ", building_type)
		return
	if BuildingCatalog.get_building(building_type).is_empty():
		print("SimulationManager: unknown building_type ", building_type)
		return

	var civ_id := str(unit.civilization_id) if unit.civilization_id != "" else CivilizationCatalog.DEFAULT_CIV_ID
	var allowed_ids: Array = CivilizationCatalog.get_available_building_ids(civ_id)
	if str(building_type) not in allowed_ids:
		print("SimulationManager: building ", building_type, " not available to civ ", civ_id)
		return

	var owner_peer := int(unit.owner_id) if int(unit.owner_id) != 0 else unit.get_multiplayer_authority()
	if not BuildingCatalog.can_player_place(building_type, owner_peer):
		order_failed.emit(owner_peer, BuildingCatalog.get_place_problem(building_type, owner_peer))
		return

	var points := StoneWallMesher.normalize_points(cmd.get("points", []))
	if points.size() < 2 or StoneWallMesher.path_length(points) < StoneWallMesher.MIN_PATH_LENGTH:
		order_failed.emit(owner_peer, "Wall too short")
		return

	var wall_cost := BuildingCatalog.get_wall_cost(building_type, StoneWallMesher.path_length(points))
	if not _pay(owner_peer, wall_cost):
		return

	var building_name := str(cmd.get("building_id", "b_%d" % current_tick))
	var wall := spawn_wall(building_name, building_type, owner_peer, points, true)
	_rebuild_navigation()

	if unit.has_method("assign_build_task"):
		unit.assign_build_task(wall)
	else:
		unit.set_movement_target(wall.get_touch_position() if wall.has_method("get_touch_position") else wall.global_position)


# Re-bake paths around the structure that was just placed (same call on every peer).
func _rebuild_navigation() -> void:
	get_tree().call_group("match_map", "rebuild_navigation")


func _apply_attack_command(cmd: Dictionary) -> void:
	var unit = _find_unit(str(cmd.get("unit_id", "")))
	var target_id := str(cmd.get("target_id", ""))
	var target = units_container.get_node_or_null(target_id)
	if target == null and buildings_container != null:
		target = buildings_container.get_node_or_null(target_id)
	if unit == null or target == null:
		return
	unit.assign_attack_task(target)


# Corners and centre of a building's footprint, as ground positions.
func get_footprint_samples(building_type: String, target: Vector3) -> PackedVector3Array:
	var rect := BuildingCatalog.get_footprint(building_type)
	var samples := PackedVector3Array()
	for corner in [rect.position, rect.end, Vector2(rect.position.x, rect.end.y), Vector2(rect.end.x, rect.position.y), rect.get_center()]:
		var x: float = target.x + corner.x
		var z: float = target.z + corner.y
		samples.append(Vector3(x, get_ground_height(x, z), z))
	return samples


# Buildings sit level on the highest corner; the skirt fills in below. Fields follow the ground.
func get_building_position(building_type: String, target: Vector3) -> Vector3:
	if BuildingCatalog.is_walkable(building_type):
		return Vector3(target.x, get_ground_height(target.x, target.z), target.z)
	var top := -INF
	for sample in get_footprint_samples(building_type, target):
		top = maxf(top, sample.y)
	return Vector3(target.x, top, target.z)


# Why a building cannot go here, or "" if it can. Shared by the ghost and the simulation.
func get_placement_problem(building_type: String, target: Vector3) -> String:
	var low := INF
	var high := -INF
	var samples := get_footprint_samples(building_type, target)
	for sample in samples:
		low = minf(low, sample.y)
		high = maxf(high, sample.y)
		if match_map != null and is_instance_valid(match_map):
			var half: Vector2 = match_map.get_playable_half()
			if absf(sample.x) > half.x or absf(sample.z) > half.y:
				return "outside the map"
	if high - low > MAX_FOOTPRINT_SLOPE:
		return "ground too steep"

	var rect := BuildingCatalog.get_footprint(building_type)
	rect.position += Vector2(target.x, target.z)
	for building in get_tree().get_nodes_in_group("buildings"):
		for outline in building.get_footprint_outlines():
			var other := PackedVector2Array()
			for point in outline:
				other.append(Vector2(point.x, point.z))
			var own := PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])
			if not Geometry2D.intersect_polygons(own, other).is_empty():
				return "overlaps a building"
	for node in get_tree().get_nodes_in_group("resource_nodes"):
		if rect.grow(node.radius).has_point(Vector2(node.global_position.x, node.global_position.z)):
			return "overlaps a resource"
	return ""


func _apply_gather_command(cmd: Dictionary) -> void:
	var unit = _find_unit(str(cmd.get("unit_id", "")))
	if unit == null:
		return
	if str(unit.unit_type) != CivilizationCatalog.UNIT_VILLAGER:
		return
	if resources_container == null or buildings_container == null:
		return

	var node_id := str(cmd.get("node_id", ""))
	var node := resources_container.get_node_or_null(node_id) as Node3D
	if node == null:
		node = _get_farm_for(unit, buildings_container.get_node_or_null(node_id))
	if node == null or node.is_depleted():
		return
	unit.assign_gather_task(node)


# The farm this villager should work when sent to `farm`: that one, reseeded if it lies
# fallow, or a free one nearby when somebody else has it.
func _get_farm_for(unit: Node3D, farm: Node3D) -> Node3D:
	if farm == null or not is_farm(farm) or not farm.is_complete or int(farm.owner_id) != int(unit.owner_id):
		return null
	if not farm.is_free_for(unit):
		var other := find_nearest_farm(unit, farm.global_position, unit.GATHER_RETARGET_RADIUS)
		if other == null:
			order_failed.emit(int(unit.owner_id), "That farm already has a farmer")
		return other
	if farm.is_depleted() and not farm.reseed():
		order_failed.emit(int(unit.owner_id), "Cannot reseed the farm. " + PlayerState.format_missing(int(unit.owner_id), farm.RESEED_COST))
	return farm


func is_farm(building: Node) -> bool:
	return BuildingCatalog.get_role(str(building.building_type)) == BuildingCatalog.ROLE_FARM


# Closest farm with a crop that belongs to this villager's owner and has no farmer.
func find_nearest_farm(unit: Node3D, from_pos: Vector3, max_distance: float) -> Node3D:
	var best: Node3D = null
	var best_dist := max_distance
	for building in buildings_container.get_children():
		if not is_farm(building) or int(building.owner_id) != int(unit.owner_id):
			continue
		if building.is_depleted() or not building.is_free_for(unit):
			continue
		var dist := _flat_distance(building.global_position, from_pos)
		if dist < best_dist:
			best_dist = dist
			best = building
	return best


# Closest harvestable node of a resource type within max_distance of a point.
# Iterates in scene-tree order, so every peer picks the same node.
func find_nearest_resource_node(from_pos: Vector3, resource_type: String, max_distance: float) -> Node3D:
	if resources_container == null:
		return null
	var best: Node3D = null
	var best_dist := max_distance
	for child in resources_container.get_children():
		var node := child as Node3D
		if node == null or node.is_queued_for_deletion():
			continue
		if str(node.resource_type) != resource_type or node.is_depleted():
			continue
		var dist := _flat_distance(node.global_position, from_pos)
		if dist < best_dist:
			best_dist = dist
			best = node
	return best


# Closest completed drop-off building (town hall for now) owned by this player.
func find_nearest_dropoff(owner_peer: int, from_pos: Vector3) -> Node3D:
	if buildings_container == null:
		return null
	var best: Node3D = null
	var best_dist := INF
	for child in buildings_container.get_children():
		var building := child as Node3D
		if building == null or not ("owner_id" in building):
			continue
		if int(building.owner_id) != owner_peer or not bool(building.is_complete):
			continue
		if not BuildingCatalog.is_dropoff(str(building.building_type)):
			continue
		var dist := _flat_distance(building.global_position, from_pos)
		if dist < best_dist:
			best_dist = dist
			best = building
	return best


func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _find_unit(unit_id: String) -> Node:
	var unit = units_container.get_node_or_null(unit_id)
	if unit:
		return null if unit.is_dead else unit
	for child in units_container.get_children():
		if child.is_dead:
			continue
		if "owner_id" in child and str(child.owner_id) == unit_id:
			return child
		if str(child.get_multiplayer_authority()) == unit_id:
			return child
	return null


# Host only: players may command their own units and buildings, nothing else. Units that
# are not theirs are dropped from group orders.
func authorize(cmd: Dictionary, sender: int) -> bool:
	if units_container == null or buildings_container == null:
		return false
	if str(cmd.get("type", "")) in ["TRAIN_UNIT", "RESEARCH"]:
		var building = buildings_container.get_node_or_null(str(cmd.get("building_id", "")))
		cmd["owner_id"] = sender
		return building != null and int(building.owner_id) == sender
	if cmd.has("unit_ids"):
		if not cmd["unit_ids"] is Array:
			return false
		cmd["unit_ids"] = cmd["unit_ids"].filter(func(id): return _owns_unit(sender, str(id)))
		return not cmd["unit_ids"].is_empty()
	return _owns_unit(sender, str(cmd.get("unit_id", "")))


func _owns_unit(sender: int, unit_id: String) -> bool:
	var unit = units_container.get_node_or_null(unit_id)
	return unit != null and int(unit.owner_id) == sender


# --- Orders and ticks, for the netcode ---

# The one way for the interface to give an order.
func submit_order(order: Dictionary) -> void:
	_get_netcode().submit(order)


# Things only one machine may decide, so that everybody gets the same.
func complete_order(order: Dictionary) -> void:
	if not order.has("building_id") and str(order.get("type", "")) in ["PLACE_FOUNDATION", "PLACE_WALL"]:
		order["building_id"] = "b_%d_%d" % [current_tick, _next_building_serial]
		_next_building_serial += 1


# An order for a tick that has already run would otherwise be lost.
func schedule(order: Dictionary, tick: int) -> void:
	command_buffer.get_or_add(maxi(tick, current_tick), []).append(order)


func has_orders(tick: int) -> bool:
	return command_buffer.has(tick)


func run_tick() -> void:
	execute_tick(current_tick)
	current_tick += 1
	tick_finished.emit(current_tick)


# Turns the running match into the given one, keeping whatever is right already.
func adopt(state: Dictionary) -> void:
	var was_over := match_over
	SaveGames.restore(state, {})
	if match_over and not was_over: # find out who won here too, so that the player is told
		match_over = false
		_check_match_over()
	elif was_over and not match_over:
		match_resumed.emit()
	_settle_frames = SETTLE_FRAMES


# Swaps the online architecture. Every peer has to use the same one.
func use_netcode(script: Script) -> void:
	if _online != null:
		remove_child(_online)
		_online.queue_free()
	_online = script.new()
	_online.name = script.resource_path.get_file().get_basename().to_pascal_case() # part of the RPC path
	_online.sim = self
	add_child(_online)


func _get_netcode() -> OFFLINE_NETCODE:
	return _online if MultiPlayerManager.is_network_active() else _offline
