extends Node3D

# An arrow in flight. Only for show: SimulationManager decides when and whether it hits.

const ARC := 0.12 # height of the curve as a share of the distance

var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _target: Node3D = null
var _seconds := 1.0
var _time := 0.0


func launch(from: Vector3, target: Node3D, aim: Vector3, seconds: float) -> void:
	_from = from
	_to = aim
	_target = target if not target is StaticBody3D else null # buildings do not move
	_seconds = maxf(seconds, 0.01)
	var entry := ModelPacks.get_entry("projectiles", "arrow")
	var model := ModelPacks.instantiate(entry.get("model", ""))
	if model != null:
		model.scale *= ModelPacks.number(entry, "scale", 1.0)
		model.rotation_degrees.x = -90.0 # models point up, flight is along -Z
		add_child(model)
	global_position = from
	_process(0.0)


func _process(delta: float) -> void:
	_time += delta
	if _time >= _seconds:
		queue_free()
		return
	if is_instance_valid(_target) and not _target.is_dead:
		_to = _target.global_position + Vector3.UP
	var next := _point(minf(_time / _seconds + 0.02, 1.0))
	global_position = _point(_time / _seconds)
	if next.distance_to(global_position) > 0.001 and absf((next - global_position).normalized().y) < 0.99:
		look_at(next)


func _point(t: float) -> Vector3:
	return _from.lerp(_to, t) + Vector3.UP * (4.0 * t * (1.0 - t) * _from.distance_to(_to) * ARC)
