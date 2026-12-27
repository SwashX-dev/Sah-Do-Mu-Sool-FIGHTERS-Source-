extends RefCounted
## Session for solo, local and training matches: one tick per call, no network.

var _sim: RefCounted
var _events: Array = []


func start(sim: RefCounted, _cfg: Dictionary) -> void:
	_sim = sim
	_events = []


func advance(local_inputs: PackedInt32Array) -> int:
	if _sim == null:
		return 0
	_sim.call(&"step", local_inputs)
	_events.append_array(_sim.get(&"events"))
	return 1


func poll_events() -> Array:
	var out := _events
	_events = []
	return out


func status() -> Dictionary:
	return {"ping": 0, "rollback": 0, "stalled": false, "quality": 4, "desync": false}


func finish() -> void:
	_sim = null
