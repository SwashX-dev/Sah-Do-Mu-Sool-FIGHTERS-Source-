extends RefCounted
## Read-only mastery data: levels, milestone rewards, challenges and the look of every reward.
## const Catalog := preload("res://Scripts/mastery/mastery_catalog.gd")
##
## A reward has the id "mastery_<character id>" in every category, so an id never depends on roster order.
## All functions return copies or plain values. Unknown ids give an empty value, never an error.

const PATH := "res://Data/mastery.json"
const PREFIX := "mastery_"

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH)) if FileAccess.file_exists(PATH) else null
		if parsed is Dictionary and parsed.get("fighters") is Dictionary:
			_data = parsed
		else:
			push_error("Mastery data is missing or damaged: " + PATH)
	return _data


## Character ids with mastery data, in the order of the data file.
static func fighters() -> PackedStringArray:
	return PackedStringArray((data().get("fighters", {}) as Dictionary).keys())


static func fighter(char_id: String) -> Dictionary:
	return (data().get("fighters", {}) as Dictionary).get(char_id, {})


static func item_id(char_id: String) -> String:
	return PREFIX + char_id


## "mastery_kyle" -> "kyle". "" for any other id.
static func char_of(id: String) -> String:
	var char_id := id.trim_prefix(PREFIX) if id.begins_with(PREFIX) else ""
	return char_id if not fighter(char_id).is_empty() else ""


# ---- Levels ----

static func max_level() -> int:
	return int(data().get("max_level", 25))


## XP from `level` to the next one.
static func step(level: int) -> int:
	var curve: Dictionary = data().get("curve", {})
	return int(curve.get("first", 100)) + int(curve.get("step", 25)) * (level - 1)


## Total XP at which `level` is reached. Level 1 needs none.
static func xp_for(level: int) -> int:
	var total := 0
	for n in range(1, clampi(level, 1, max_level())):
		total += step(n)
	return total


static func level_of(xp: int) -> int:
	var level := 1
	var left := xp
	while level < max_level() and left >= step(level):
		left -= step(level)
		level += 1
	return level


## {"level", "xp", "into", "needed", "ratio"}. At the last level needed is 0 and ratio is 1.
static func progress(xp: int) -> Dictionary:
	var level := level_of(xp)
	if level >= max_level():
		return {"level": level, "xp": xp, "into": 0, "needed": 0, "ratio": 1.0}
	var into := xp - xp_for(level)
	return {"level": level, "xp": xp, "into": into, "needed": step(level), "ratio": float(into) / step(level)}


# ---- Rewards ----

## [{"level", "category", "id", "name"}], lowest level first.
static func rewards(char_id: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if fighter(char_id).is_empty():
		return out
	for row: Dictionary in data().get("milestones", []):
		var category := str(row["category"])
		out.append({"level": int(row["level"]), "category": category, "id": item_id(char_id), "name": reward_name(char_id, category)})
	return out


static func reward_name(char_id: String, category: String) -> String:
	var f := fighter(char_id)
	match category:
		"title": return str(f.get("title", ""))
		"victory", "skin", "outfit": return str((f.get(category, {}) as Dictionary).get("name", ""))
		"icon": return "Mastery icon"
		"frame": return "Animated mastery frame"
	return ""


## Five hex colours in the order of WeaponSkin.PALETTES: shadow, base, light, accent, grip.
static func skin_palette(id: String) -> Array:
	return ((fighter(char_of(id)).get("skin", {}) as Dictionary).get("palette", []) as Array).duplicate()


## {"primary", "secondary", "trim"} as Color.
static func outfit_colors(id: String) -> Dictionary:
	return _colors(fighter(char_of(id)).get("outfit", {}), ["primary", "secondary", "trim"])


## {"a", "b", "glow"} as Color.
static func frame_colors(id: String) -> Dictionary:
	return _colors(fighter(char_of(id)).get("frame", {}), ["a", "b", "glow"])


static func title(id: String) -> String:
	return str(fighter(char_of(id)).get("title", ""))


static func emblem(char_id: String) -> String:
	return str(fighter(char_id).get("emblem", ""))


static func _colors(row: Dictionary, keys: Array) -> Dictionary:
	var out := {}
	for key: String in keys:
		if row.has(key):
			out[key] = Color(str(row[key]))
	return out


## The exclusive victory form: a short sequence of the fighter's own paintings that holds its last pose.
## {"anim", "index", "angle", "shift"}, the same shape as OutfitMotion.select. {} when there is none.
static func victory_pose(char_id: String, seconds: float, reduce_motion: bool = false) -> Dictionary:
	var beats: Array = (fighter(char_id).get("victory", {}) as Dictionary).get("beats", [])
	if beats.is_empty():
		return {}
	var at := beats.size() - 1
	if not reduce_motion:
		while at > 0 and seconds < float(beats[at][0]):
			at -= 1
	var beat: Array = beats[at]
	var angle := float(beat[3])
	var shift := Vector2(float(beat[4]), float(beat[5]))
	if not reduce_motion:
		# Each pose settles into place instead of snapping there.
		var settle := exp(-maxf(0.0, seconds - float(beat[0])) * 16.0)
		if at > 0:
			shift += Vector2(-3.0, 0.0) * settle
		if at == beats.size() - 1:
			shift.y += sin(seconds * 2.0) * 0.3
	return {"anim": str(beat[1]), "index": int(beat[2]), "angle": angle, "shift": shift}
