extends RefCounted
## Compact all-slot simulation: every command permanently affects the state.

const C := preload("res://Scripts/sim/sim_const.gd")

var S := PackedInt64Array()
var events: Array = []
var loadouts: Array[Dictionary] = []
var n := 0


func setup(cfg: Dictionary, loads: Array[Dictionary], _arena: Dictionary) -> void:
	n = cfg.players.size()
	loadouts = loads
	S.resize(3 + n * 5)
	S.fill(0)
	S[1] = int(cfg.get("seed", 1))
	S[2] = n


func step(inputs: PackedInt32Array) -> void:
	events = []
	S[1] = (S[1] * 1103515245 + 12345) & 0x7fffffff
	for p in n:
		var o := 3 + p * 5
		var bits := inputs[p]
		var pressed := bits & ~S[o]
		S[o] = bits
		S[o + 1] = (S[o + 1] * 31 + bits + S[1]) & 0xffffffff
		S[o + 2] += int(bool(bits & C.IN_RIGHT)) - int(bool(bits & C.IN_LEFT))
		S[o + 3] += int(bool(pressed & C.IN_LIGHT))
		S[o + 4] ^= bits * (S[0] + 1)
		if pressed & C.IN_WEAPON:
			events.append([C.Ev.PICKUP, p, 0, 0, S[0], 0, 0])
		if pressed & C.IN_ULTIMATE:
			events.append([C.Ev.ULTIMATE, p, 0, 0, S[0], 0, 0])
		if pressed & C.IN_HEAVY:
			events.append([C.Ev.WEAPON_BREAK, p, 0, 0, S[0], 0, 0])
	S[0] += 1


func save_state() -> PackedInt64Array:
	return S.duplicate()


func load_state(state: PackedInt64Array) -> void:
	S = state.duplicate()


func checksum() -> int:
	var h := 2166136261
	for value in S:
		h = ((h ^ (value & 0xffffffff)) * 16777619) & 0xffffffff
		h = ((h ^ ((value >> 32) & 0xffffffff)) * 16777619) & 0xffffffff
	return h
