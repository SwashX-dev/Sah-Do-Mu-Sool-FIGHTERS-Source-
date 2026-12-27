extends RefCounted
## Stand-in characters for tests, used only for ids that are not installed yet.

const NAMES := [["noel", "Noel", 173, "5'8\" / 173 cm"], ["kyle", "Kyle", 160, "5'3\" / 160 cm"], ["kaden", "Kaden", 186, "6'1\" / 186 cm"]]


static func fill(content: Node, extra := 0) -> void:
	var chars: Dictionary = content.get("_characters")
	var ids: PackedStringArray = content.get("_character_ids")
	for n: Array in NAMES:
		if not chars.has(n[0]):
			chars[n[0]] = _make(n[0], n[1], n[2], n[3])
			ids.append(n[0])
	for i in extra:
		var id := "test%d" % i
		chars[id] = _make(id, "Test %d" % (i + 1), 150 + i * 2, "%d cm" % (150 + i * 2))
		ids.append(id)
	content.set("_character_ids", ids)


static func _make(id: String, title: String, cm: int, height: String) -> Dictionary:
	var stats := {"speed": 4, "power": 3, "jump": 4, "agility": 5, "weight": 2, "defense": 3, "attack_speed": 4, "recovery": 4, "knockback": 3, "stamina": 4, "reach": 2}
	if id == "kyle":
		stats["attack_speed"] = 6
	if id == "kaden":
		stats["jump"] = 6
	var moves := {}
	for m: String in ["light1", "light2", "light3", "special_n", "special_s", "special_u", "special_d"]:
		moves[m] = {"name": m.capitalize(), "total": 24, "keys": [[0, 0]]}
	return {
		"id": id, "name": title, "height_cm": cm, "height_label": height, "stats": stats, "moves": moves, "combo": ["light1", "light2", "light3"],
		"description": "Placeholder text of a realistic length for layout tests only.", "style": "Test style, two short parts",
		"signature": {"name": "Test signature", "text": "One sentence that explains what the signature ability does in a fight."},
	}
