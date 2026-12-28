extends Node

# How the machines in a match stay together: where orders go, when ticks run, and what
# happens when the machines disagree. As it stands this is offline play, where every order
# is simply carried out; online architectures extend it.
#
# The simulation knows nothing about the network. An architecture is one script that decides
# when to use these:
#   sim.run_tick()                    simulate one step; carries out the orders due in it
#   sim.schedule(order, tick)         carry an order out in that tick, on this machine
#   sim.authorize(order, player)      whether this player may give it; drops foreign units
#   sim.complete_order(order)         adds what the machine in charge decides, such as names
#   SaveGames.capture()               the whole match as plain values that can be sent
#   sim.adopt(state)                  makes the running match equal to such a state
#   Fingerprint.take()                a short summary, to compare two machines
#
# To replace lockstep, extend this script and name yours in SimulationManager.ONLINE_NETCODE.
# Loading, the lobby, saving and the start of a match stay the same. RPCs work as in any
# node: every peer has it under the same path. tests/snapshot_netcode.gd is a small example
# in which only the host simulates.

const ORDER_DELAY := 5 # ticks between an order being accepted and taking effect

var sim: Node = null


# A new match is about to load.
func reset() -> void:
	pass


# The local player gave an order.
func submit(order: Dictionary) -> void:
	sim.complete_order(order)
	sim.schedule(order, sim.current_tick + ORDER_DELAY)


# Called at a fixed rate, once per tick length, while a match is running.
func advance() -> void:
	sim.run_tick()
