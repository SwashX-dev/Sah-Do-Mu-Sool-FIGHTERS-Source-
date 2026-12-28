extends RefCounted
## Full-body painted dual-sword presentation. Stateless so rollback, charge
## holds and previews can seek directly to any move tick. Never edits moves.

const MOTION := {
	"jump": "armed_jump", "djump": "armed_djump", "fall": "armed_fall",
	"land": "armed_land", "crouch": "armed_crouch", "block": "armed_block",
	"spotdodge": "armed_spotdodge", "airdodge": "armed_airdodge",
}


## Only the caller knows whether signature dual swords are equipped. Call
## after pickup selection, only for the default weapon, outside ultimates.
## Index 1 is the primary contact; 4 the alternate contact in multi-hit cuts.
static func select(bank: Dictionary, anim: String, index: int,
		move: Dictionary = {}, tick: float = 0.0) -> Dictionary:
	var clips: Dictionary = bank.get("anims", {})
	var id := str(move.get("id", ""))
	if id.begins_with("weapon_") and clips.has(id) and not (clips[id] as Array).is_empty():
		var count: int = clips[id].size()
		return {"anim": id, "index": clampi(_attack_frame(move, tick, count), 0, count - 1), "baked": true}
	var selected := str(MOTION.get(anim, anim)) if move.is_empty() else anim
	if clips.has(selected) and not (clips[selected] as Array).is_empty():
		if selected == "draw" or selected == "armed" or selected.begins_with("armed_"):
			return {"anim": selected, "index": clampi(index, 0, clips[selected].size() - 1), "baked": true}
	return {"anim": anim, "index": index, "baked": false}


static func _attack_frame(move: Dictionary, tick: float, count: int) -> int:
	var hits: Array = move.get("hits", [])
	if hits.is_empty():
		return 0
	# Concurrent left/right hitboxes are one stroke. A later start is a
	# separate painted stroke, including adjacent phases of a rising arc.
	var starts: Array[int] = []
	var ends: Array[int] = []
	for value: Variant in hits:
		if not value is Dictionary:
			continue
		var hit: Dictionary = value
		var first := int(hit.get("from", 0))
		var last := int(hit.get("to", first))
		var existing := starts.find(first)
		if existing >= 0:
			ends[existing] = maxi(ends[existing], last)
		else:
			var at := 0
			while at < starts.size() and starts[at] < first:
				at += 1
			starts.insert(at, first)
			ends.insert(at, last)
	if starts.is_empty():
		return 0
	var t := maxi(0, floori(tick))
	if t < starts[0]:
		# A late chamber gives elbows and shoulders a readable lead-in.
		return 6 if count > 6 and t >= maxi(1, starts[0] - 3) else 0
	var last_active := ends[0]
	for i in starts.size():
		last_active = maxi(last_active, ends[i])
		if t >= starts[i] and t <= ends[i]:
			return 4 if i > 0 and count > 4 else 1
		if t < starts[i]:
			return 5 if count > 5 else 2
	var total := maxi(int(move.get("total", last_active + 8)), last_active + 2)
	var settle := last_active + maxi(2, roundi((total - last_active) * 0.4))
	return 2 if t < settle else mini(3, count - 1)
