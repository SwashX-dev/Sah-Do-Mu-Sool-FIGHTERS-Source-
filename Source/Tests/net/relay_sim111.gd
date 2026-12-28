extends RefCounted
## Every slot changes its own persistent stream; used to verify real packet delivery.
var S := PackedInt64Array()
var events: Array = []
var loadouts: Array[Dictionary] = []

func setup(cfg: Dictionary) -> void:
	S.resize(1 + cfg.players.size())
	S.fill(int(cfg.seed))
	S[0] = 0

func step(inputs: PackedInt32Array) -> void:
	events = []
	for i in inputs.size():
		S[i + 1] = ((S[i + 1] * 31) + inputs[i] + 7919 * (i + 1)) & 0x7FFFFFFF
	S[0] += 1

func save_state() -> PackedInt64Array:
	return S.duplicate()

func load_state(state: PackedInt64Array) -> void:
	S = state.duplicate()

func checksum() -> int:
	var result := 2166136261
	for value in S:
		result = ((result ^ value) * 16777619) & 0xFFFFFFFF
	return result
