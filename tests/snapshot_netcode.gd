extends "res://src/Net/netcode.gd"

# A second architecture, to prove that the netcode can be swapped: only the host simulates,
# and the others are shown its match ten times a second. Fine for a test, too much traffic
# and too jerky for a real match.

const SEND_TICKS := 6


func submit(order: Dictionary) -> void:
	if MultiPlayerManager.is_hosting():
		_accept(order, 1)
	else:
		_receive_order.rpc_id(1, order)


func advance() -> void:
	if not MultiPlayerManager.is_hosting():
		return
	sim.run_tick()
	if sim.current_tick % SEND_TICKS == 0:
		_receive_state.rpc(SaveGames.capture())


@rpc("any_peer", "call_remote", "reliable")
func _receive_order(order: Dictionary) -> void:
	if MultiPlayerManager.is_hosting():
		_accept(order, multiplayer.get_remote_sender_id())


func _accept(order: Dictionary, player: int) -> void:
	if sim.authorize(order, player):
		super.submit(order)


@rpc("authority", "call_remote", "reliable")
func _receive_state(state: Dictionary) -> void:
	if sim.is_running() and SaveGames.is_in_match():
		sim.adopt(state)
