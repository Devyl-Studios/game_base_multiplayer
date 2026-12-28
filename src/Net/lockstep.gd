extends "res://src/Net/netcode.gd"

# Deterministic lockstep. Every peer simulates the same ticks with the same orders, so only
# orders are sent. The host decides which orders count and in which tick, and a client only
# runs a tick once the host has said that no more orders can be added to it.
#
# Every second the machines compare fingerprints of the match. If a client's differs, the
# host sends it the match as it stands, and the client carries on from there.

const Fingerprint := preload("res://src/Net/fingerprint.gd")
# A client this many confirmed ticks behind runs extra ones per frame until it has caught up.
const CATCH_UP_THRESHOLD := 10
const CATCH_UP_TICKS := 4
const CHECK_TICKS := 60
const FIRST_PAUSE := 120 # ticks before asking for the match again; doubles every time ...
const LONGEST_PAUSE := 1800
const CALM_TICKS := 3600 # ... until this much has passed without a difference
const MIN_SEND_MSEC := 500 # the host answers each player at most this often

var repairs := 0 # client: how often this match had to be put right
var _horizon := -1 # client: last tick the host has confirmed
var _own_checks: Dictionary = {} # client: tick -> fingerprint
var _host_checks: Dictionary = {}
var _pause := FIRST_PAUSE
var _next_request := 0
var _last_difference := 0
var _last_sent: Dictionary = {} # host: peer_id -> time


func reset() -> void:
	repairs = 0
	_horizon = -1
	_own_checks.clear()
	_host_checks.clear()
	_pause = FIRST_PAUSE
	_next_request = 0
	_last_difference = 0
	_last_sent.clear()


func submit(order: Dictionary) -> void:
	if MultiPlayerManager.is_hosting():
		_accept(order, 1)
	else:
		_receive_order.rpc_id(1, order)


func advance() -> void:
	if MultiPlayerManager.is_hosting():
		sim.run_tick()
		_confirm.rpc(sim.current_tick + ORDER_DELAY - 1)
		if sim.current_tick % CHECK_TICKS == 0:
			_receive_check.rpc(sim.current_tick, Fingerprint.take())
		return

	var available: int = _horizon - sim.current_tick + 1
	var steps := mini(available, 1 if available <= CATCH_UP_THRESHOLD else CATCH_UP_TICKS)
	for i in steps:
		var had_orders: bool = sim.has_orders(sim.current_tick)
		sim.run_tick()
		if sim.current_tick % CHECK_TICKS == 0:
			_own_checks[sim.current_tick] = Fingerprint.take()
			_compare(sim.current_tick)
		if had_orders:
			break # let the physics server register new buildings first, as on the host


# --- Orders ---

@rpc("any_peer", "call_remote", "reliable")
func _receive_order(order: Dictionary) -> void:
	if MultiPlayerManager.is_hosting():
		_accept(order, multiplayer.get_remote_sender_id())


func _accept(order: Dictionary, player: int) -> void:
	if not sim.authorize(order, player):
		return
	sim.complete_order(order)
	_schedule.rpc(order, sim.current_tick + ORDER_DELAY)


@rpc("authority", "call_local", "reliable")
func _schedule(order: Dictionary, tick: int) -> void:
	sim.schedule(order, tick)


# Reliable RPCs arrive in order, so every order up to this tick is already here.
@rpc("authority", "call_remote", "reliable")
func _confirm(tick: int) -> void:
	_horizon = tick


# --- Finding and repairing differences ---

@rpc("authority", "call_remote", "reliable")
func _receive_check(tick: int, fingerprint: Dictionary) -> void:
	_host_checks[tick] = fingerprint
	_compare(tick) # a client normally gets there later, but it may be ahead


func _compare(tick: int) -> void:
	if not _own_checks.has(tick) or not _host_checks.has(tick):
		return
	var different: Array = _host_checks[tick].keys().filter(func(part): return _own_checks[tick].get(part) != _host_checks[tick][part])
	_own_checks.erase(tick)
	_host_checks.erase(tick)
	if different.is_empty():
		if tick - _last_difference > CALM_TICKS:
			_pause = FIRST_PAUSE
		return
	_last_difference = tick
	if tick < _next_request:
		return
	_next_request = tick + _pause
	_pause = mini(_pause * 2, LONGEST_PAUSE)
	push_warning("Out of step with the host at tick %d: %s. Asking for the match." % [tick, ", ".join(different)])
	_request_state.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _request_state() -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not MultiPlayerManager.is_hosting() or not sim.is_running() or not SaveGames.is_in_match():
		return
	if Time.get_ticks_msec() - int(_last_sent.get(peer, -MIN_SEND_MSEC)) < MIN_SEND_MSEC:
		return
	_last_sent[peer] = Time.get_ticks_msec()
	var state := var_to_bytes(SaveGames.capture())
	_receive_state.rpc_id(peer, state.compress(FileAccess.COMPRESSION_ZSTD), state.size())


# Holds every order the host has scheduled so far; later ones arrive after it.
@rpc("authority", "call_remote", "reliable")
func _receive_state(packed: PackedByteArray, size: int) -> void:
	if not sim.is_running() or not SaveGames.is_in_match():
		return
	_own_checks.clear()
	_host_checks.clear()
	repairs += 1
	sim.adopt(bytes_to_var(packed.decompress(size, FileAccess.COMPRESSION_ZSTD)))
	sim.match_repaired.emit()
