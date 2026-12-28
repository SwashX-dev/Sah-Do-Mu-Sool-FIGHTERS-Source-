extends RefCounted
## Explicit per-pose local-pixel sockets take precedence over baked measured
## sockets. No fighter borrows another fighter's proportions or hand positions.

const DATA := "res://Assets/Gear/weapon_grips.json"
static var _data: Dictionary = {}
static var _measured: Dictionary = {}
static var _loaded := false


static func _points(raw: Variant, pivot: Vector2, ppu: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if raw is Array or raw is PackedVector2Array:
		for p: Variant in raw:
			if p is Vector2:
				out.append((p - pivot) / maxf(ppu, 0.001))
			elif p is Array and p.size() >= 2:
				out.append((Vector2(float(p[0]), float(p[1])) - pivot) / maxf(ppu, 0.001))
	return out


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	if FileAccess.file_exists(DATA):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA))
		if parsed is Dictionary:
			_data = parsed.get("characters", {})
			_measured = parsed.get("measured", {})


## True when the hands in every frame of this pose were located by eye. The
## automatic fallback can mistake a foot or a face for a hand in other poses.
static func verified(id: String, anim: String) -> bool:
	_load()
	return anim in (_measured.get(id, []) as Array)


static func sample(id: String, anim: String, index: int, bank: Dictionary) -> Array[Vector2]:
	var sequence: Array = bank.get("anims", {}).get(anim, [])
	if not sequence.is_empty():
		var frame: Dictionary = sequence[posmod(index, sequence.size())]
		var explicit := _points(frame.get("weapon_grips", []), frame.get("pivot", Vector2.ZERO), float(bank.get("ppu", 1.0)))
		if not explicit.is_empty():
			return explicit
	_load()
	var poses: Array = _data.get(id, {}).get(anim, [])
	if poses.is_empty():
		return []
	return _points(poses[posmod(index, poses.size())], Vector2.ZERO, 1.0)
