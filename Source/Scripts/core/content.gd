extends Node
## Discovers every character, arena and rarity on disk, validates them and compiles loadouts.
## Adding a character or an arena means adding a directory. No code change is needed.
@warning_ignore_start("integer_division")

const Loadout = preload("res://Scripts/sim/loadout.gd")
const RunMods = preload("res://Scripts/sim/run_mods.gd")
const CHARACTER_DIR := "res://Characters"
const ARENA_DIR := "res://Arenas"
const CHARACTER_HASH_KEYS: PackedStringArray = ["id", "height_cm", "authored_cm", "stats", "hurtboxes", "movement", "moves", "combo"]
const ARENA_HASH_KEYS: PackedStringArray = ["id", "solids", "platforms", "ledges", "blast", "spawns", "respawn"]

var errors: PackedStringArray = []
var curves: Dictionary = {}
var damping: Dictionary = {}
var weapons: Dictionary = {}
var shop: Dictionary = {}
var _characters: Dictionary = {}
var _character_ids: PackedStringArray = []
var _character_dirs: Dictionary = {}
var _arenas: Dictionary = {}
var _arena_ids: PackedStringArray = []
var _arena_dirs: Dictionary = {}
var _rarities: Dictionary = {}
var _rarity_ids: PackedStringArray = []
var _cache: Dictionary = {}
var _hash := ""


func _init() -> void:
	reload()


func reload() -> void:
	errors = []
	_characters = {}
	_character_ids = []
	_character_dirs = {}
	_arenas = {}
	_arena_ids = []
	_arena_dirs = {}
	_rarities = {}
	_rarity_ids = []
	_cache = {}
	_hash = ""
	curves = read_json("res://Data/stat_curves.json")
	weapons = read_json("res://Data/weapons.json")
	shop = read_json("res://Data/shop.json") if FileAccess.file_exists("res://Data/shop.json") else {}
	var rar := read_json("res://Data/rarities.json")
	damping = rar.get("damping", {})
	for r: Dictionary in rar.get("rarities", []):
		_rarities[r["id"]] = r
	_rarity_ids = _sorted_ids(_rarities)
	_rarity_ids.erase("grandmaster")
	_rarities["grandmaster"] = rar.get("grandmaster", _rarities.get("grandmaster", {
		"id":"grandmaster", "name":"Grandmaster", "multiplier":1.0, "order":99,
		"color":"#ef2648", "color2":"#ffd873", "animated":true, "chance":0.0}))
	_scan(CHARACTER_DIR, "character.json", _characters, _character_dirs, validate_character)
	_character_ids = _sorted_ids(_characters)
	_scan(ARENA_DIR, "arena.json", _arenas, _arena_dirs, validate_arena)
	_arena_ids = _sorted_ids(_arenas)
	for e in errors:
		push_error("Content: " + e)


func character_ids() -> PackedStringArray: return _character_ids
func character(id: String) -> Dictionary: return _characters.get(id, {})
func character_dir(id: String) -> String: return _character_dirs.get(id, "")
func arena_ids() -> PackedStringArray: return _arena_ids
func arena(id: String) -> Dictionary: return _arenas.get(id, {})
func arena_dir(id: String) -> String: return _arena_dirs.get(id, "")
func rarity_ids() -> PackedStringArray: return _rarity_ids
func rarities_for(id: String) -> PackedStringArray:
	return PackedStringArray(["grandmaster"]) if id == "mastergeorge" else _rarity_ids


func rarity(id: String) -> Dictionary: return _rarities.get(id, {})
func game_version() -> String: return str(ProjectSettings.get_setting("application/config/version"))


## The only entry point for compiled loadouts. The result is shared and must be treated as read-only.
func loadout(char_id: String, rarity_id: String, balanced: bool, gear: Dictionary = {}, bonuses: bool = true) -> Dictionary:
	if char_id == "mastergeorge":
		rarity_id = "grandmaster"
	elif rarity_id == "grandmaster":
		rarity_id = "standard"
	var selection := Loadout.normalize_gear(char_id, gear, shop)
	var key := "%s|%s|%d|%d|%s" % [char_id, rarity_id, int(balanced), int(bonuses), canonical(selection)]
	if _cache.has(key):
		return _cache[key]
	if not _characters.has(char_id):
		push_error("Content.loadout: unknown character '%s'" % char_id)
		return {}
	if not _rarities.has(rarity_id):
		push_error("Content.loadout: unknown rarity '%s'" % rarity_id)
		return {}
	var l := Loadout.compile(_characters[char_id], _rarities[rarity_id], damping, curves, balanced, selection, bonuses, weapons, shop)
	_cache[key] = l
	return l


## Custom builds are compiled from catalog records. Only validated choices are copied.
## Never change a cached loadout, and never accept authored move or hitbox data from a peer.
func custom_loadout(data: Dictionary, bonuses: bool = true) -> Dictionary:
	var custom: Dictionary = load("res://Scripts/story/custom_fighter.gd").validated(data)
	if custom.is_empty():
		return {}
	var body := character(custom.base).duplicate(true)
	var kit := character(custom.moveset)
	body["custom"] = true
	body["moveset_id"] = custom.moveset
	body["moveset_authored_cm"] = int(kit.get("authored_cm", kit.height_cm))
	body["name"] = custom.name
	body["stats"] = custom.stats
	body["moves"] = kit.moves
	body["combo"] = kit.combo
	body["height_cm"] = int(custom.get("height_cm", body.height_cm))
	# The base body determines the hurtboxes. The moveset supplies attack timing and branches.
	var compiled := Loadout.compile(body, rarity("standard"), damping, curves, true, custom.gear, bonuses, weapons, shop)
	var width := clampi(int(custom.get("width_pct", 100)), 90, 112)
	if width != 100:
		compiled.p[Loadout.P.HALF_W] = roundi(compiled.p[Loadout.P.HALF_W] * width / 100.0)
		for pose: String in compiled.hurt:
			for box: Array in compiled.hurt[pose]:
				box[0] = roundi(box[0] * width / 100.0)
				box[2] = maxi(1, roundi(box[2] * width / 100.0))
	compiled["half_w"] = compiled.p[Loadout.P.HALF_W]
	compiled["ultimate_id"] = custom.ultimate
	compiled["custom"] = custom
	return compiled


## Loadouts for every player of a match config, in slot order.
func loadouts_for(cfg: Dictionary) -> Array[Dictionary]:
	var out := _loadouts_for(cfg)
	# Endless Dojo: this wave's copies. Permanent stats and every other mode stay as compiled.
	if cfg.get("endless") is Dictionary:
		for i in out.size():
			out[i] = RunMods.dress(out[i], cfg.players[i].get("mods", {}))
	return out


func _loadouts_for(cfg: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for pl: Dictionary in cfg.get("players", []):
		if pl.get("custom") is Dictionary and not pl.custom.is_empty():
			var custom := custom_loadout(pl.custom, bool(cfg.get("bonuses", true)))
			if not custom.is_empty():
				out.append(custom)
				continue
		var gear: Variant = pl.get("gear", {})
		out.append(loadout(pl["char"], pl.get("rarity", "standard"), bool(cfg.get("balanced", false)),
			gear if gear is Dictionary else {}, bool(cfg.get("bonuses", true))))
	return out


## Same value on every platform for the same gameplay data. Text, colours and scenery are not part of it.
func content_hash() -> String:
	if _hash == "":
		var parts := PackedStringArray([canonical(curves), canonical(damping), canonical(weapons)])
		for item: Dictionary in shop.get("items", []):
			if item.get("category", "") in ["outfit", "style", "attribute"]:
				parts.append(canonical(_subset(item, ["id", "category", "eligible", "stat", "percent", "stats"])))
		for id in _rarity_ids:
			parts.append("%s=%s" % [id, canonical(_rarities[id].get("multiplier", 1))])
		for id in _character_ids:
			parts.append(canonical(_subset(_characters[id], CHARACTER_HASH_KEYS)))
		for id in _arena_ids:
			parts.append(canonical(_subset(_arenas[id], ARENA_HASH_KEYS)))
		_hash = "\n".join(parts).sha256_text().left(16)
	return _hash


static func canonical(v: Variant) -> String:
	match typeof(v):
		TYPE_DICTIONARY:
			var keys: Array = (v as Dictionary).keys()
			keys.sort()
			var parts := PackedStringArray()
			for k: Variant in keys:
				if not str(k).begins_with("_"):
					parts.append("%s:%s" % [k, canonical(v[k])])
			return "{" + ",".join(parts) + "}"
		TYPE_ARRAY:
			var items := PackedStringArray()
			for e: Variant in v:
				items.append(canonical(e))
			return "[" + ",".join(items) + "]"
		TYPE_FLOAT, TYPE_INT:
			return str(roundi(float(v) * 10000.0))
	return str(v)


static func _subset(d: Dictionary, keys: PackedStringArray) -> Dictionary:
	var out := {}
	for k in keys:
		if d.has(k):
			out[k] = d[k]
	return out


func read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		errors.append("%s is missing" % path)
		return {}
	var json := JSON.new()
	var err := json.parse(FileAccess.get_file_as_string(path))
	if err != OK:
		errors.append("%s line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return {}
	if not json.data is Dictionary:
		errors.append("%s must contain an object" % path)
		return {}
	return json.data


func _scan(dir: String, file: String, into: Dictionary, dirs: Dictionary, validate: Callable) -> void:
	var names := DirAccess.get_directories_at(dir)
	names.sort()
	for n in names:
		var path := "%s/%s/%s" % [dir, n, file]
		if not FileAccess.file_exists(path):
			continue
		var data := read_json(path)
		if data.is_empty():
			continue
		var problems: PackedStringArray = validate.call(data)
		if not problems.is_empty():
			for p in problems:
				errors.append("%s: %s" % [path, p])
			continue
		if into.has(data["id"]):
			errors.append("%s: id '%s' is already used by %s" % [path, data["id"], dirs[data["id"]]])
			continue
		into[data["id"]] = data
		dirs[data["id"]] = "%s/%s" % [dir, n]


static func _sorted_ids(d: Dictionary) -> PackedStringArray:
	var ids: Array = d.keys()
	ids.sort_custom(func(a: String, b: String) -> bool:
		var oa := int(d[a].get("order", 999))
		var ob := int(d[b].get("order", 999))
		return oa < ob if oa != ob else a < b)
	return PackedStringArray(ids)


static func _is_box(v: Variant, n: int) -> bool:
	if not v is Array or (v as Array).size() != n:
		return false
	for e: Variant in v:
		if not (e is float or e is int):
			return false
	return true


static func validate_character(d: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for k: String in ["id", "name", "height_cm", "stats", "hurtboxes", "moves", "combo"]:
		if not d.has(k):
			out.append("missing '%s'" % k)
	if not out.is_empty():
		return out
	if d["id"] != str(d["id"]).to_lower():
		out.append("id must be lowercase")
	for s in Loadout.STATS:
		var v: Variant = d["stats"].get(s)
		if d.id == "mastergeorge" and s == "power":
			if v != 7:
				out.append("Grandmaster power must be seven")
			continue
		if not (v is float or v is int) or v < 1 or v > 6 or v != floorf(v):
			out.append("stats.%s must be a whole number from 1 to 6" % s)
	for pose: String in ["stand", "crouch", "air", "down"]:
		var boxes: Variant = d["hurtboxes"].get(pose)
		if not boxes is Array or (boxes as Array).is_empty():
			out.append("hurtboxes.%s needs at least one box" % pose)
			continue
		for b: Variant in boxes:
			if not _is_box(b, 4):
				out.append("hurtboxes.%s boxes must be [x, y, w, h]" % pose)
	var moves: Dictionary = d["moves"]
	for id in Loadout.MOVE_IDS:
		if not moves.has(id):
			out.append("missing move '%s'" % id)
	for id: String in moves:
		var m: Dictionary = moves[id]
		if not m.has("total") or not m.has("keys") or (m["keys"] as Array).is_empty():
			out.append("moves.%s needs 'total' and 'keys'" % id)
			continue
		var limit := float(m["total"])
		if (m.get("extra", {}) as Dictionary).has("branch"):
			limit = maxf(limit, float(m["extra"]["branch"]["total"]))
		for h: Dictionary in m.get("hits", []):
			for k: String in ["from", "to", "box", "dmg", "angle", "base_kb", "growth"]:
				if not h.has(k):
					out.append("moves.%s has a hit without '%s'" % [id, k])
			if h.has("box") and not _is_box(h["box"], 4):
				out.append("moves.%s hit box must be [x, y, w, h]" % id)
			if float(h.get("from", 0)) > float(h.get("to", 0)) or float(h.get("to", 0)) > limit:
				out.append("moves.%s hit window is outside the move" % id)
		for list: String in ["into", "hit_into"]:
			for t: String in (m.get("cancel", {}) as Dictionary).get(list, []):
				if not moves.has(t) and not t in ["jump", "dodge", "block"]:
					out.append("moves.%s cancels into unknown move '%s'" % [id, t])
	for id: String in d["combo"]:
		if not moves.has(id):
			out.append("combo uses unknown move '%s'" % id)
	return out


static func validate_arena(d: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for k: String in ["id", "name", "solids", "platforms", "ledges", "blast", "camera", "spawns", "respawn"]:
		if not d.has(k):
			out.append("missing '%s'" % k)
	if not out.is_empty():
		return out
	for rule: Array in [["solids", 4], ["platforms", 3], ["ledges", 3], ["spawns", 2]]:
		for b: Variant in d[rule[0]]:
			if not _is_box(b, rule[1]):
				out.append("%s entries need %d numbers" % rule)
	if (d["solids"] as Array).is_empty():
		out.append("needs at least one solid")
	if (d["spawns"] as Array).size() < 4:
		out.append("needs 4 spawns")
	if not _is_box(d["blast"], 4) or not _is_box(d["camera"], 4) or not _is_box(d["respawn"], 2):
		out.append("blast and camera need 4 numbers, respawn needs 2")
	return out
