extends RefCounted
## Small deterministic stand-in for match_sim.gd with the same API. Every input bit changes the state
## for good, so a single wrong or missing input shows up in the checksum.

const C := preload("res://Scripts/sim/sim_const.gd")
const SIZE := 40

var S := PackedInt64Array()
var events: Array = []
var loadouts: Array[Dictionary] = []


func setup(cfg: Dictionary, p_loadouts: Array[Dictionary], _arena: Dictionary) -> void:
	loadouts = p_loadouts
	S.resize(SIZE)
	S.fill(0)
	S[1] = int(cfg.get("seed", 1))
	for p in 2:
		S[4 + p * 8] = -20000 + p * 40000
		S[4 + p * 8 + 4] = 3


func step(inputs: PackedInt32Array) -> void:
	events = []
	S[1] = (S[1] * 1103515245 + 12345) & 0x7FFFFFFF
	for p in 2:
		var o := 4 + p * 8
		var i := inputs[p]
		var was := S[o + 5]
		if i & C.IN_LEFT:
			S[o + 2] -= 90
		if i & C.IN_RIGHT:
			S[o + 2] += 90
		if (i & ~was) & C.IN_JUMP and S[o + 1] == 0:
			S[o + 3] = -1500
			events.append([C.Ev.JUMP, p, S[o], S[o + 1], 0, 0, 0])
		if (i & ~was) & C.IN_LIGHT:
			events.append([C.Ev.SWING, p, S[o], S[o + 1], 0, 0, 0])
			var other := 4 + (1 - p) * 8
			if absi(S[o] - S[other]) < 12000:
				S[other + 6] += 10 + (S[1] >> 8) % 5
				S[other + 2] += 2000 if S[other] > S[o] else -2000
				events.append([C.Ev.HIT, 1 - p, S[other], S[other + 1], p, 10, 0])
		S[o + 3] += 60
		S[o] += S[o + 2]
		S[o + 1] = mini(0, S[o + 1] + S[o + 3])
		if S[o + 1] == 0:
			S[o + 3] = 0
		S[o + 2] = (S[o + 2] * 15) >> 4
		S[o + 5] = i
		S[o + 7] = (S[o + 7] * 31 + i + 7) & 0xFFFFFFFFFF
		if absi(S[o]) > 90000:
			S[o + 4] -= 1
			events.append([C.Ev.KO, p, S[o], S[o + 1], 0 if S[o] < 0 else 1, 1 - p, S[o + 4]])
			S[o] = 0
			S[o + 2] = 0
	S[0] += 1


func save_state() -> PackedInt64Array:
	return S.duplicate()


func load_state(s: PackedInt64Array) -> void:
	S = s.duplicate()


func checksum() -> int:
	var h := 2166136261
	for v in S:
		h = ((h ^ (v & 0xFFFFFFFF)) * 16777619) & 0xFFFFFFFF
		h = ((h ^ ((v >> 32) & 0xFFFFFFFF)) * 16777619) & 0xFFFFFFFF
	return h
