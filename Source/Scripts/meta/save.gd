extends Node
## The player profile: coins, characters, statistics. Saved with a checksum and two backups.
##
## Change the profile only through this script and economy.gd, then call commit().

signal profile_changed()
signal save_conflict()
## The main file was damaged. `source` is the file that was used instead, or "" when nothing could be read.
signal recovered(source: String)

const Files = preload("res://Scripts/meta/user_files.gd")

const SCHEMA := 2
const FORMAT := "sdms-profile"
const FILE := "profile.sav"
const AUTOSAVE_SECONDS := 20.0
const NAME_MAX := 16
const STARTER := {"char": "noel", "rarity": "standard"}
const RARITY_ORDER: Array[String] = ["cursed", "weakened", "standard", "uncommon", "rare", "epic", "legendary", "mythical"]
const COUNTERS: Array[String] = [
	"matches", "wins", "losses", "draws", "kos", "falls", "damage", "hits", "playtime_ticks",
	"max_combo", "streak", "best_streak",
]
const COIN_LIMIT := 999_999_999

var profile: Dictionary = {}
## "new", "ok", "recovered" or "reset".
var load_status := "new"
## The directory that holds the profile. Tests may point it elsewhere before calling load_profile().
var dir := ""

var _dirty := false
var _autosave_in := AUTOSAVE_SECONDS
var _disk_revision := -1
var _conflict := false


func _init() -> void:
	profile = _new_profile()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if dir == "":
		dir = Files.base()
	load_profile()


func _process(delta: float) -> void:
	if not _dirty:
		return
	_autosave_in -= delta
	if _autosave_in <= 0.0:
		commit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_EXIT_TREE or what == NOTIFICATION_APPLICATION_PAUSED:
		if _dirty and dir != "":
			commit()


# ---- Saving and loading ----

## Writes the profile now. Returns false when the disk refused it. The old files are untouched in that case.
func commit() -> bool:
	# A second copy can be running with an older inventory. Never let its
	# autosave overwrite progress already committed by the other copy.
	if _conflict:
		return false
	if FileAccess.file_exists(dir + FILE):
		var current := _read(dir + FILE)
		if not current.is_empty() and int(current["revision"]) != _disk_revision:
			_conflict = true
			_dirty = false
			save_conflict.emit()
			return false
	profile["revision"] = int(profile.get("revision", 0)) + 1
	var ok := _write()
	if ok:
		_disk_revision = int(profile["revision"])
	_dirty = not ok
	_autosave_in = AUTOSAVE_SECONDS
	profile_changed.emit()
	return ok


## Marks a change that can wait for the next autosave.
func mark_dirty() -> void:
	_dirty = true


func load_profile() -> void:
	_dirty = false
	_conflict = false
	_disk_revision = -1
	var path := dir + FILE
	var main := _read(path)
	if not main.is_empty():
		profile = main
		_disk_revision = int(main["revision"])
		load_status = "ok"
		return
	var best := {}
	var source := ""
	var damaged := FileAccess.file_exists(path)
	for suffix: String in [".tmp", ".bak1", ".bak2"]:
		damaged = damaged or FileAccess.file_exists(path + suffix)
		var found := _read(path + suffix)
		if not found.is_empty() and (best.is_empty() or int(found["revision"]) > int(best["revision"])):
			best = found
			source = FILE + suffix
	if FileAccess.file_exists(path):
		# Kept for support. Never read again by the game.
		DirAccess.rename_absolute(path, path + ".damaged")
	profile = best if not best.is_empty() else _new_profile()
	load_status = "recovered" if not best.is_empty() else ("reset" if damaged else "new")
	commit()
	if load_status == "recovered" or load_status == "reset":
		recovered.emit(source)


func _write() -> bool:
	DirAccess.make_dir_recursive_absolute(dir)
	var path := dir + FILE
	var data := JSON.stringify(profile, "", true, true)
	var text := JSON.stringify({"format": FORMAT, "schema": SCHEMA, "sha256": _digest(data), "data": data})
	if not Files.write_checked(path + ".tmp", text):
		return false
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(path + ".bak1"):
			DirAccess.rename_absolute(path + ".bak1", path + ".bak2")
		DirAccess.copy_absolute(path, path + ".bak1")
	return DirAccess.rename_absolute(path + ".tmp", path) == OK


static func _read(path: String) -> Dictionary:
	var envelope: Variant = Files.parse(Files.read_text(path))
	if not envelope is Dictionary or (envelope as Dictionary).get("format") != FORMAT:
		return {}
	var data: Variant = (envelope as Dictionary).get("data")
	if not data is String or _digest(str(data)) != str((envelope as Dictionary).get("sha256")):
		return {}
	var parsed: Variant = Files.parse(str(data))
	return _clean(_migrate(parsed)) if parsed is Dictionary else {}


## Finds accidental damage. It is not meant to stop someone from editing their own file.
static func _digest(data: String) -> String:
	return ("sdms:" + data).sha256_text()


# ---- Profile shape ----

static func _new_profile() -> Dictionary:
	return {
		"schema": SCHEMA, "revision": 0, "username": _default_name(), "coins": 0,
		"inventory": {"noel": ["standard"]}, "equipped": STARTER.duplicate(),
		"first_crate_opened": false, "crates_opened": 0, "last_crate": {}, "daily_win_date": "",
		"stats": {"total": _counters(), "online": _counters(), "solo": _counters(), "chars": {}, "difficulty_wins": {}},
	}


static func _counters() -> Dictionary:
	var out := {}
	for key: String in COUNTERS:
		out[key] = 0
	return out


static func _default_name() -> String:
	var bytes := Crypto.new().generate_random_bytes(4)
	return "Player%04d" % (bytes.decode_u32(0) % 10000)


## Schema 1 kept the inventory as a list of {"char","rarity"} and the first-crate flag as "first_crate".
static func _migrate(data: Dictionary) -> Dictionary:
	if int(data.get("schema", 1)) < 2:
		if data.get("inventory") is Array:
			var inventory := {}
			for item: Variant in data["inventory"]:
				if item is Dictionary:
					var char_id := str((item as Dictionary).get("char", ""))
					if not inventory.has(char_id):
						inventory[char_id] = []
					(inventory[char_id] as Array).append(str((item as Dictionary).get("rarity", "")))
			data["inventory"] = inventory
		if data.has("first_crate"):
			data["first_crate_opened"] = data["first_crate"]
			data.erase("first_crate")
	return data


## Rebuilds the profile from known keys and correct types. Unknown extra keys survive, so newer data is not lost.
static func _clean(data: Dictionary) -> Dictionary:
	var out := _new_profile()
	for key: Variant in data:
		if not out.has(key):
			out[key] = data[key]
	for key: String in ["revision", "coins", "crates_opened"]:
		out[key] = clampi(_int(data.get(key)), 0, COIN_LIMIT)
	out["first_crate_opened"] = data.get("first_crate_opened") == true
	out["daily_win_date"] = str(data.get("daily_win_date", ""))
	if data.get("last_crate") is Dictionary:
		out["last_crate"] = data["last_crate"]
	var clean_name := clean_username(str(data.get("username", "")))
	if clean_name != "":
		out["username"] = clean_name
	if data.get("inventory") is Dictionary:
		for char_id: Variant in data["inventory"]:
			if str(char_id) == "" or not data["inventory"][char_id] is Array:
				continue
			for rarity: Variant in data["inventory"][char_id]:
				if str(rarity) in RARITY_ORDER:
					_add_item(out["inventory"], str(char_id), str(rarity))
	if data.get("equipped") is Dictionary:
		var char_id := str((data["equipped"] as Dictionary).get("char", ""))
		var rarity := str((data["equipped"] as Dictionary).get("rarity", ""))
		if ((out["inventory"] as Dictionary).get(char_id, []) as Array).has(rarity):
			out["equipped"] = {"char": char_id, "rarity": rarity}
	if data.get("stats") is Dictionary:
		var stats_in: Dictionary = data["stats"]
		for group: String in ["total", "online", "solo"]:
			out["stats"][group] = _clean_counters(stats_in.get(group))
		if stats_in.get("chars") is Dictionary:
			for char_id: Variant in stats_in["chars"]:
				out["stats"]["chars"][str(char_id)] = _clean_counters(stats_in["chars"][char_id])
		if stats_in.get("difficulty_wins") is Dictionary:
			for level: Variant in stats_in["difficulty_wins"]:
				out["stats"]["difficulty_wins"][str(level)] = maxi(0, _int(stats_in["difficulty_wins"][level]))
	return out


static func _clean_counters(data: Variant) -> Dictionary:
	var out := _counters()
	if data is Dictionary:
		for key: String in COUNTERS:
			out[key] = maxi(0, _int((data as Dictionary).get(key)))
	return out


static func _int(value: Variant) -> int:
	return int(value) if (value is int or value is float) and is_finite(float(value)) else 0


# ---- Name ----

func username() -> String:
	return str(profile["username"])


func set_username(new_name: String) -> void:
	var clean := clean_username(new_name)
	if clean == "" or clean == username():
		return
	profile["username"] = clean
	commit()


## Letters of any script, digits, space and - _ . only, at most 16 characters. "" when nothing is left.
static func clean_username(text: String) -> String:
	var out := RegEx.create_from_string("[^\\p{L}\\p{M}\\p{N} _.\\-]").sub(text, "", true)
	out = RegEx.create_from_string(" +").sub(out, " ", true).strip_edges()
	return out.left(NAME_MAX).strip_edges()


# ---- Characters ----

func equipped() -> Dictionary:
	return (profile["equipped"] as Dictionary).duplicate()


func equip(char_id: String, rarity_id: String) -> void:
	if not owns(char_id, rarity_id):
		return
	profile["equipped"] = {"char": char_id, "rarity": rarity_id}
	commit()


func owns(char_id: String, rarity_id: String = "") -> bool:
	var owned: Array = (profile["inventory"] as Dictionary).get(char_id, [])
	return not owned.is_empty() if rarity_id == "" else owned.has(rarity_id)


## Weakest first.
func owned_rarities(char_id: String) -> PackedStringArray:
	return PackedStringArray((profile["inventory"] as Dictionary).get(char_id, []) as Array)


func owned_characters() -> PackedStringArray:
	return PackedStringArray((profile["inventory"] as Dictionary).keys())


## Adds a character. Returns false for an exact duplicate. The caller commits.
func grant(char_id: String, rarity_id: String) -> bool:
	return _add_item(profile["inventory"], char_id, rarity_id)


static func _add_item(inventory: Dictionary, char_id: String, rarity_id: String) -> bool:
	if not inventory.has(char_id):
		inventory[char_id] = []
	var owned: Array = inventory[char_id]
	if owned.has(rarity_id):
		return false
	owned.append(rarity_id)
	owned.sort_custom(func(a: String, b: String) -> bool: return RARITY_ORDER.find(a) < RARITY_ORDER.find(b))
	return true


# ---- Statistics ----

## {"total","online","solo": counters, "chars": {id: counters}, "difficulty_wins": {level: n}}. A copy.
## Counters also carry "win_rate" (0..1) and "playtime_seconds".
func stats() -> Dictionary:
	var out: Dictionary = (profile["stats"] as Dictionary).duplicate(true)
	for group: String in ["total", "online", "solo"]:
		_derive(out[group])
	for char_id: String in out["chars"]:
		_derive(out["chars"][char_id])
	return out


static func _derive(counters: Dictionary) -> void:
	counters["win_rate"] = float(counters["wins"]) / maxf(1.0, float(counters["matches"]))
	counters["playtime_seconds"] = int(counters["playtime_ticks"]) / 60


## Adds an online or solo match to the statistics. Economy.award_match() calls this. The caller commits.
func record_match(result: Dictionary) -> void:
	var mode := str(result.get("mode", ""))
	var slot := int(result.get("local_slot", 0))
	var players: Array = result.get("players", [])
	if not mode in ["online", "solo"] or slot < 0 or slot >= players.size():
		return
	var me: Dictionary = players[slot]
	var winner := int(result.get("winner", -1))
	var all: Dictionary = profile["stats"]
	var char_id := str(me.get("char", ""))
	if not (all["chars"] as Dictionary).has(char_id):
		all["chars"][char_id] = _counters()
	for counters: Dictionary in [all["total"], all[mode], all["chars"][char_id]]:
		counters["matches"] += 1
		counters["playtime_ticks"] += maxi(0, int(result.get("duration_ticks", 0)))
		for key: String in ["kos", "falls", "damage", "hits"]:
			counters[key] += maxi(0, int(me.get(key, 0)))
		counters["max_combo"] = maxi(int(counters["max_combo"]), int(me.get("max_combo", 0)))
		if winner == slot:
			counters["wins"] += 1
			counters["streak"] += 1
			counters["best_streak"] = maxi(int(counters["best_streak"]), int(counters["streak"]))
		elif winner < 0:
			counters["draws"] += 1
		else:
			counters["losses"] += 1
			counters["streak"] = 0
	if mode == "solo" and winner == slot:
		var level := str(result.get("difficulty", "normal"))
		all["difficulty_wins"][level] = int((all["difficulty_wins"] as Dictionary).get(level, 0)) + 1
