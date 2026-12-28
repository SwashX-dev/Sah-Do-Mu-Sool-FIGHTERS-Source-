extends RefCounted
## Stable chapter ids, teaching copy and economy values in one editable resource.

const PATH := "res://Data/tutorial.json"
static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if parsed is Dictionary:
			_data = parsed
	return _data


static func chapters() -> Array:
	return data().get("chapters", [])


static func chapter(index: int) -> Dictionary:
	return chapters()[clampi(index, 0, chapters().size() - 1)]


## The instructions of a chapter. Toggle charge and Toggle block replace "hold" with "press again".
static func steps(index: int, toggle_charge: bool = false, toggle_block: bool = false) -> Array:
	var entry := chapter(index)
	if toggle_charge and entry.has("toggle_charge_steps"):
		return entry.toggle_charge_steps
	if toggle_block and entry.has("toggle_block_steps"):
		return entry.toggle_block_steps
	return entry.steps


static func ids() -> Array[String]:
	var out: Array[String] = []
	for entry: Dictionary in chapters():
		out.append(str(entry.id))
	return out


static func reward() -> int:
	return clampi(int(data().get("reward_coins", 100)), 0, 1000)


static func match_config(index: int) -> Dictionary:
	return {"mode": "solo" if index == 15 else "training", "tutorial": true,
		"arena": "dojo", "seed": 111, "stocks": 1 if index == 15 else 3,
		"time": int(data().get("practice_seconds", 60)) if index == 15 else 0,
		"balanced": true, "bonuses": false, "weapons": index in [11, 12, 15],
		"weapon_interval": 20 if index == 15 else 600, "ultimates": index in [13, 15],
		"friendly_fire": false, "difficulty": "easy", "local_slot": 0,
		"players": [
			{"char": "kyle", "rarity": "standard", "name": "You", "kind": "human", "local_slot": 0, "team": 0, "gear": {}},
			{"char": "kaden", "rarity": "standard", "name": "Practice CPU" if index == 15 else "Practice dummy", "kind": "cpu", "difficulty": "easy", "team": 0, "gear": {}}]}


static func prompt(text: String, controls: Node) -> String:
	for action: String in ["left", "right", "up", "down", "jump", "light", "heavy", "special", "block", "grab", "dodge", "weapon", "discard", "ultimate", "sprint", "pause"]:
		if not text.contains("{" + action + "}"):
			continue
		text = text.replace("{" + action + "}", binding(controls, action))
	return text


static func binding(controls: Node, action: String) -> String:
	var key := str(controls.call(&"glyph_for_slot", 0, action)) if controls != null else ""
	# Old controls expose pickup and discard as one action; newer profiles can split them.
	if key == "" and action == "discard":
		key = str(controls.call(&"glyph_for_slot", 0, "weapon")) if controls != null else ""
	return key if key != "" else "%s unbound (Settings)" % action.capitalize()
