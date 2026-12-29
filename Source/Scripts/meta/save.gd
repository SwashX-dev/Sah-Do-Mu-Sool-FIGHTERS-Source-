extends Node
## The player profile: coins, characters, statistics. Saved with a checksum and two backups.
##
## Services snapshot the profile, mutate it, and restore their snapshot if commit() fails.

signal profile_changed()
signal save_conflict()
## The main file was damaged. `source` is the file that was used instead, or "" when nothing could be read.
signal recovered(source: String)

const Files = preload("res://Scripts/meta/user_files.gd")
const Exclusive = preload("res://Scripts/meta/exclusive.gd")

const SCHEMA := 6
const FORMAT := "sdms-profile"
const FILE := "profile.sav"
## The exact file from before the first save of this version. Never rotated or overwritten.
const MIGRATION_BACKUP := ".pre-2.2.0"
## Read only when the main file and every rotating backup are lost. Newest first.
const ARCHIVES: Array[String] = [MIGRATION_BACKUP, ".pre-2.1.0", ".pre-2.0.0", ".pre-1.1.1"]
const AUTOSAVE_SECONDS := 20.0
const NAME_MAX := 16
const STARTER := {"char": "noel", "rarity": "standard"}
## The 19 ordinary rarities, weakest first. Saves hold the ids, never a position in this list.
const RARITY_ORDER: Array[String] = [
	"shattered", "cursed", "weakened", "worn", "standard", "refined", "uncommon", "enhanced", "rare", "elite", "epic",
	"exalted", "legendary", "ascendant", "mythical", "divine", "celestial", "ethereal", "transcendent",
]
## Master George exists only in this form, and nobody else can have it.
const GRANDMASTER := "grandmaster"
const GRANDMASTER_CHAR := "mastergeorge"
const COUNTERS: Array[String] = [
	"matches", "wins", "losses", "draws", "kos", "falls", "damage", "hits", "playtime_ticks",
	"max_combo", "streak", "best_streak", "damage_taken", "damage_avoided", "combos", "ult_uses", "pickups",
]
const GEAR_KEYS: Array[String] = [
	"outfit", "weapon", "skin", "animation", "style", "attribute", "effect", "victory", "banner",
	"intro", "defeat", "trail", "knockout", "frame", "title", "hair", "accessory", "icon", "badge", "nameplate",
]
## Sections owned by other services. Save only guarantees that each one is a Dictionary.
const SECTIONS: Array[String] = [
	"lounge", "rules", "story", "boss", "custom_fighters", "mastery", "daily_login", "social", "voice", "patch_notes",
	"achievements", "promotions", "gifts", "minigames", "showcase", "rule_presets", "endless", "arenas",
]
const COIN_LIMIT := 999_999_999
## JSON numbers must round-trip exactly, including monotonic receipt/revision counters.
const COUNTER_LIMIT := 9_007_199_254_740_991
## Virus scanners and backup tools hold a file for a moment. Wait briefly instead of failing at once.
const HELD_WAIT_MS := 30
const HELD_TRIES := 10
const HELD_TRIES_AT_START := 50
## Stands in for the signature of a file that exists but cannot be read. Never equal to a real one.
const UNREADABLE := "unreadable"

var profile: Dictionary = {}
## "new", "ok", "recovered", "reset", "unsupported", "migration_failed" or "recovery_failed".
var load_status := "new"
## Empty after a successful commit; otherwise a stable diagnostic, with no player data.
var last_error := ""
## The directory that holds the profile. Tests may point it elsewhere before calling load_profile().
var dir := ""

var _dirty := false
var _autosave_in := AUTOSAVE_SECONDS
var _disk_revision := -1
var _conflict := false
var _disk_signature := ""
var _migration_text := ""
var _read_only := false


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

## A failed commit never advances the in-memory revision or leaves a recoverable pending purchase.
## The main file changes only after checked staging and backups. Callers roll back their own mutations.
func commit() -> bool:
	if _conflict or _read_only:
		return false
	last_error = ""
	if _version(profile) > SCHEMA:
		last_error = "newer_schema"
		return false
	if dir == "":
		last_error = "directory"
		return false
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		last_error = "directory"
		return false
	var lock_path := dir + FILE + ".lock"
	var lock_owner := Files.acquire_lock(lock_path)
	if lock_owner == "":
		last_error = "busy"
		return false
	if not _unchanged_disk():
		Files.release_lock(lock_path, lock_owner)
		return false
	if not _backup_migration():
		last_error = "migration_backup"
		Files.release_lock(lock_path, lock_owner)
		return false
	var before := profile
	profile = _clean(_migrate(profile))
	if _disk_revision >= COUNTER_LIMIT:
		profile = before
		last_error = "revision_limit"
		Files.release_lock(lock_path, lock_owner)
		return false
	profile["revision"] = maxi(0, _disk_revision) + 1
	var ok := _write()
	if ok:
		_disk_revision = int(profile["revision"])
		_migration_text = ""
		_dirty = false
	else:
		profile = before
	_autosave_in = AUTOSAVE_SECONDS
	Files.release_lock(lock_path, lock_owner)
	if ok:
		profile_changed.emit()
	return ok


## Marks a change that can wait for the next autosave.
func mark_dirty() -> void:
	_dirty = true


func load_profile() -> void:
	if dir == "":
		dir = Files.base()
	_dirty = false
	_conflict = false
	_read_only = false
	_migration_text = ""
	last_error = ""
	_disk_revision = -1
	_autosave_in = AUTOSAVE_SECONDS
	var path := dir + FILE
	_disk_signature = _signature(path, HELD_TRIES_AT_START)
	# Archive the exact text we verified. A second read may fail if the file is held.
	var source_text := Files.read_text(path)
	var main := _decode_document(source_text)
	if not main.is_empty():
		profile = _clean(_migrate(main))
		_disk_revision = _nonnegative(main.get("revision"))
		load_status = "ok"
		if _version(main) > SCHEMA:
			_read_only = true
			load_status = "unsupported"
			last_error = "newer_schema"
		elif _version(main) < SCHEMA:
			_migration_text = source_text
			if not commit():
				load_status = "migration_failed"
		return
	var best := {}
	var source := ""
	var damaged := FileAccess.file_exists(path)
	for suffix: String in [".tmp", ".bak1", ".bak2"]:
		damaged = damaged or FileAccess.file_exists(path + suffix)
		var candidate := Files.read_text(path + suffix)
		var found := _decode_document(candidate)
		if not found.is_empty() and (best.is_empty() or _nonnegative(found.get("revision")) > _nonnegative(best.get("revision"))):
			best = found
			source_text = candidate
			source = FILE + suffix
	if best.is_empty():
		for suffix: String in ARCHIVES:
			source_text = Files.read_text(path + suffix)
			best = _decode_document(source_text)
			if not best.is_empty():
				source = FILE + suffix
				break
	profile = _clean(_migrate(best)) if not best.is_empty() else _new_profile()
	load_status = "recovered" if not best.is_empty() else ("reset" if damaged else "new")
	_disk_revision = _nonnegative(profile.get("revision"))
	if not best.is_empty() and _version(best) > SCHEMA:
		_read_only = true
		load_status = "unsupported"
		last_error = "newer_schema"
		return
	if FileAccess.file_exists(path):
		# Keep the original bytes for support, including malformed UTF-8, before replacing them.
		var archive := path + ".damaged"
		if FileAccess.file_exists(archive):
			archive += ".%d" % Time.get_ticks_usec()
		if DirAccess.copy_absolute(path, archive) != OK:
			load_status = "recovery_failed"
			last_error = "damage_backup"
			_read_only = true
			return
	if not best.is_empty() and _version(best) < SCHEMA:
		_migration_text = source_text
	if not commit() and not _migration_text.is_empty():
		load_status = "migration_failed"
	if load_status == "recovered" or load_status == "reset":
		recovered.emit(source)


func _write() -> bool:
	if DirAccess.make_dir_recursive_absolute(dir) != OK:
		last_error = "directory"
		return false
	var path := dir + FILE
	# Unlike legacy .tmp, a pending file is NEVER a recovery candidate. Even if its
	# removal fails, a purchase reported as failed cannot become committed after restart.
	var pending := path + ".pending.%d.%d" % [OS.get_process_id(), get_instance_id()]
	var data := JSON.stringify(profile, "", true, true)
	var text := JSON.stringify({"format": FORMAT, "schema": SCHEMA, "sha256": _digest(data), "data": data})
	if not Files.write_checked(pending, text):
		DirAccess.remove_absolute(pending)
		last_error = "write"
		return false
	var ok := _unchanged_disk()
	var committed := Files.read_text(path)
	# Never rotate corrupt main/backup bytes over a valid recovery copy.
	if ok and not _read_document(path).is_empty():
		if not _read_document(path + ".bak1").is_empty():
			ok = _write_backup(path + ".bak2", Files.read_text(path + ".bak1"))
		if ok:
			ok = _write_backup(path + ".bak1", committed)
		if not ok:
			last_error = "backup"
	if ok:
		ok = _unchanged_disk()
	if ok:
		ok = _replace_main(pending, path, committed)
	if ok:
		# Taken from the written text, so a scanner reading the new file cannot look like another writer.
		_disk_signature = text.sha256_text()
	else:
		DirAccess.remove_absolute(pending)
	return ok


## On Windows a rename removes the old file first. If the new file is held at that moment the main file is
## gone, so try again, and put the committed profile back when the new one still cannot take its place.
func _replace_main(pending: String, path: String, committed: String) -> bool:
	for attempt: int in HELD_TRIES:
		if attempt > 0:
			OS.delay_msec(HELD_WAIT_MS)
			if FileAccess.file_exists(path) and not _unchanged_disk():
				return false
		if _promote(pending, path):
			return true
	last_error = "replace"
	if not FileAccess.file_exists(path) and (committed == "" or not _write_backup(path, committed)):
		# This commit removed the file, not another copy of the game. The next commit may write it again.
		_disk_signature = ""
	return false


static func _write_backup(path: String, text: String) -> bool:
	for attempt: int in HELD_TRIES:
		if attempt > 0:
			OS.delay_msec(HELD_WAIT_MS)
		if Files.write_atomic(path, text):
			return true
	return false


func _promote(pending: String, path: String) -> bool:
	return DirAccess.rename_absolute(pending, path) == OK


func _unchanged_disk() -> bool:
	var found := _signature(dir + FILE)
	if found == UNREADABLE:
		# Held by another program. Nothing shows that the profile changed, so a later commit may succeed.
		last_error = "held"
		return false
	if found == _disk_signature:
		return true
	_conflict = true
	_dirty = false
	last_error = "conflict"
	save_conflict.emit()
	return false


static func _signature(path: String, tries: int = HELD_TRIES) -> String:
	for attempt: int in tries:
		if attempt > 0:
			OS.delay_msec(HELD_WAIT_MS)
		if not FileAccess.file_exists(path):
			return ""
		var found := FileAccess.get_sha256(path)
		if found != "":
			return found
	return UNREADABLE


func _backup_migration() -> bool:
	if _migration_text == "":
		return true
	var path := dir + FILE + MIGRATION_BACKUP
	if FileAccess.file_exists(path) and Files.read_text(path) != _migration_text:
		# Restoring a different legacy profile must not overwrite an earlier migration archive.
		path += "." + _digest(_migration_text)
	if FileAccess.file_exists(path):
		return Files.read_text(path) == _migration_text
	return Files.write_atomic(path, _migration_text)


static func _read(path: String) -> Dictionary:
	var parsed := _read_document(path)
	return _clean(_migrate(parsed)) if not parsed.is_empty() and _version(parsed) <= SCHEMA else {}


static func _read_document(path: String) -> Dictionary:
	return _decode_document(Files.read_text(path))


## Verify the envelope before interpreting the schema. A future schema is valid but read-only.
static func _decode_document(text: String) -> Dictionary:
	var envelope: Variant = Files.parse(text)
	if not envelope is Dictionary or (envelope as Dictionary).get("format") != FORMAT:
		return {}
	var data: Variant = (envelope as Dictionary).get("data")
	if not data is String or _digest(str(data)) != str((envelope as Dictionary).get("sha256")):
		return {}
	var parsed: Variant = Files.parse(str(data))
	if not parsed is Dictionary:
		return {}
	var version := _version(parsed)
	if version < 1 or ((envelope as Dictionary).has("schema") and _version(envelope) != version):
		return {}
	return parsed


static func _version(data: Dictionary) -> int:
	var value: Variant = data.get("schema", 1)
	if not (value is int or value is float) or not is_finite(float(value)) or float(value) != floorf(float(value)):
		return 0
	return _int(value)


## Finds accidental damage. It is not meant to stop someone from editing their own file.
static func _digest(data: String) -> String:
	return ("sdms:" + data).sha256_text()


# ---- Profile shape ----

static func _new_profile() -> Dictionary:
	var fresh := {
		"schema": SCHEMA, "revision": 0, "username": _default_name(), "coins": 0,
		"inventory": {"noel": ["standard"]}, "equipped": STARTER.duplicate(),
		"first_crate_opened": false, "crates_opened": 0, "last_crate": {}, "daily_win_date": "",
		"stats": {"total": _counters(), "online": _counters(), "solo": _counters(), "chars": {}, "difficulty_wins": {}},
		"gear": {}, "loadouts": {}, "owned_items": {}, "tokens": {}, "pity": {"rare": 0, "epic": 0},
		"favorites": {}, "tutorial": {"completed": [], "rewarded": false},
		"item_acquired": {}, "founders_claimed_at": 0,
	}
	for key: String in SECTIONS:
		fresh[key] = {}
	return fresh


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
	data = data.duplicate(true)
	if _version(data) < 2:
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
			# A partially upgraded save may already have the new flag. Never reset it.
			data["first_crate_opened"] = data.get("first_crate_opened") == true or data["first_crate"] == true
			data.erase("first_crate")
	# Schemas 3 through 6 are additive. Leave existing receipts and gear intact.
	# Only the granting service knows when a reward was earned or claimed.
	if _version(data) <= SCHEMA:
		data["schema"] = SCHEMA
	return data


## Validate known fields while preserving extension keys, including nested receipts and statistics.
static func _clean(data: Dictionary) -> Dictionary:
	data = _whole_numbers(data)
	var out := data.duplicate(true)
	var defaults := _new_profile()
	for key: String in defaults:
		if not out.has(key):
			out[key] = defaults[key]
	out["schema"] = maxi(SCHEMA, _version(data))
	for key: String in ["revision", "crates_opened"]:
		out[key] = _nonnegative(data.get(key))
	out["coins"] = clampi(_int(data.get("coins")), 0, COIN_LIMIT)
	out["founders_claimed_at"] = _nonnegative(data.get("founders_claimed_at"))
	out["item_acquired"] = {}
	for id: Variant in _dictionary(data.get("item_acquired")):
		var stamp: Variant = data["item_acquired"][id]
		if id is String and id != "" and stamp is int and stamp > 0 and stamp <= COUNTER_LIMIT:
			out["item_acquired"][id] = stamp
	out["first_crate_opened"] = data.get("first_crate_opened") == true
	out["daily_win_date"] = data.get("daily_win_date", "") if data.get("daily_win_date", "") is String else ""
	out["last_crate"] = _dictionary(data.get("last_crate"))
	var clean_name := clean_username(data["username"]) if data.get("username") is String else ""
	out["username"] = clean_name if clean_name != "" else defaults["username"]
	out["inventory"] = {"noel": ["standard"]}
	if data.get("inventory") is Dictionary:
		for char_id: Variant in data["inventory"]:
			if not char_id is String or char_id == "" or not data["inventory"][char_id] is Array:
				continue
			for rarity: Variant in data["inventory"][char_id]:
				if rarity is String and rarity_allowed(char_id, rarity):
					_add_item(out["inventory"], char_id, rarity)
	out["equipped"] = STARTER.duplicate()
	if data.get("equipped") is Dictionary:
		var char_id := str((data["equipped"] as Dictionary).get("char", ""))
		var rarity := str((data["equipped"] as Dictionary).get("rarity", ""))
		if ((out["inventory"] as Dictionary).get(char_id, []) as Array).has(rarity):
			out["equipped"] = (data["equipped"] as Dictionary).duplicate(true)
	out["stats"] = _clean_stats(data.get("stats"))
	out["gear"] = {}
	for char_id: Variant in _dictionary(data.get("gear")):
		if char_id is String and char_id != "":
			out["gear"][char_id] = _clean_gear(data["gear"][char_id])
	out["loadouts"] = {}
	for char_id: Variant in _dictionary(data.get("loadouts")):
		if not char_id is String or char_id == "":
			continue
		var slots: Array = data["loadouts"][char_id] if data["loadouts"][char_id] is Array else []
		var cleaned: Array = []
		for slot: int in maxi(3, slots.size()):
			cleaned.append(_clean_gear(slots[slot]) if slot < slots.size() else {})
		out["loadouts"][char_id] = cleaned
	for key: String in ["owned_items", "favorites"]:
		out[key] = {}
		for id: Variant in _dictionary(data.get(key)):
			if id is String and id != "" and data[key][id] == true:
				out[key][id] = true
	out["tokens"] = _clean_counts(data.get("tokens"))
	out["pity"] = _dictionary(data.get("pity"))
	for key: String in ["rare", "epic"]:
		out["pity"][key] = _nonnegative(out["pity"].get(key))
	out["tutorial"] = _dictionary(data.get("tutorial"))
	var chapters: Variant = out["tutorial"].get("completed")
	var completed: Array = []
	if chapters is Array:
		for chapter: Variant in chapters:
			# Chapter ids may be stable strings or numeric indexes; never stringify them.
			if chapter is float and is_finite(chapter) and chapter == floorf(chapter):
				chapter = _int(chapter)
			if ((chapter is String and chapter != "") or (chapter is int and chapter >= 0)) and not completed.has(chapter):
				completed.append(chapter)
	out["tutorial"]["completed"] = completed
	out["tutorial"]["rewarded"] = out["tutorial"].get("rewarded") == true
	for key: String in SECTIONS:
		out[key] = _dictionary(data.get(key))
	if not out.arenas.is_empty():
		out.arenas = preload("res://Scripts/meta/arena_book.gd").clean(out.arenas)
	return out


## JSON reads every number as a float. Whole numbers become ints again, at any depth, so receipts,
## counters and keys from newer versions are the same before and after a restart.
static func _whole_numbers(value: Variant) -> Variant:
	if value is float and is_finite(value) and value == floorf(value) and absf(value) <= COUNTER_LIMIT:
		return int(value)
	if value is Dictionary:
		var out := {}
		for key: Variant in value:
			out[key] = _whole_numbers(value[key])
		return out
	if value is Array:
		return (value as Array).map(_whole_numbers)
	return value


static func _dictionary(data: Variant) -> Dictionary:
	return (data as Dictionary).duplicate(true) if data is Dictionary else {}


static func _clean_gear(data: Variant) -> Dictionary:
	var out := _dictionary(data)
	for key: String in GEAR_KEYS:
		if out.has(key) and not out[key] is String:
			out.erase(key)
	return out


static func _clean_counts(data: Variant) -> Dictionary:
	var out := {}
	for key: Variant in _dictionary(data):
		if key is String and key != "":
			out[key] = _nonnegative(data[key])
	return out


static func _clean_stats(data: Variant) -> Dictionary:
	var out := _dictionary(data)
	for group: String in ["total", "online", "solo"]:
		out[group] = _clean_counters(out.get(group))
	out["chars"] = _dictionary(out.get("chars"))
	for char_id: Variant in out["chars"]:
		out["chars"][char_id] = _clean_counters(out["chars"][char_id])
	out["difficulty_wins"] = _clean_counts(out.get("difficulty_wins"))
	return out


static func _clean_counters(data: Variant) -> Dictionary:
	var out := _dictionary(data)
	for key: String in COUNTERS:
		out[key] = _nonnegative(out.get(key))
	return out


static func _int(value: Variant) -> int:
	if value is int:
		return value
	if value is float and is_finite(value):
		return int(clampf(value, -COUNTER_LIMIT, COUNTER_LIMIT))
	return 0


static func _nonnegative(value: Variant) -> int:
	return clampi(_int(value), 0, COUNTER_LIMIT)


# ---- Name ----

func username() -> String:
	return str(profile.get("username", ""))


func set_username(new_name: String) -> void:
	var clean := clean_username(new_name)
	if clean == "" or clean == username():
		return
	var before := profile.duplicate(true)
	profile["username"] = clean
	if not commit():
		profile = before


## Letters of any script, digits, space and - _ . only, at most 16 characters. "" when nothing is left.
static func clean_username(text: String) -> String:
	var out := RegEx.create_from_string("[^\\p{L}\\p{M}\\p{N} _.\\-]").sub(text, "", true)
	out = RegEx.create_from_string(" +").sub(out, " ", true).strip_edges()
	return out.left(NAME_MAX).strip_edges()


# ---- Characters ----

func equipped() -> Dictionary:
	return _dictionary(profile.get("equipped", STARTER))


func equip(char_id: String, rarity_id: String) -> void:
	if not owns(char_id, rarity_id):
		return
	var before := profile.duplicate(true)
	profile["equipped"] = {"char": char_id, "rarity": rarity_id}
	if not commit():
		profile = before


func owns(char_id: String, rarity_id: String = "") -> bool:
	var value: Variant = _dictionary(profile.get("inventory")).get(char_id, [])
	var owned: Array = value if value is Array else []
	return not owned.is_empty() if rarity_id == "" else owned.has(rarity_id)


## Weakest first.
func owned_rarities(char_id: String) -> PackedStringArray:
	var owned: Variant = _dictionary(profile.get("inventory")).get(char_id, [])
	return PackedStringArray(owned) if owned is Array else PackedStringArray()


func owned_characters() -> PackedStringArray:
	return PackedStringArray(_dictionary(profile.get("inventory")).keys())


## Whether this fighter can exist in this rarity.
static func rarity_allowed(char_id: String, rarity_id: String) -> bool:
	if char_id == GRANDMASTER_CHAR or rarity_id == GRANDMASTER:
		return char_id == GRANDMASTER_CHAR and rarity_id == GRANDMASTER
	return char_id != "" and rarity_id in RARITY_ORDER


## Adds a character. Returns false for an exact duplicate or an impossible rarity. The caller commits.
func grant(char_id: String, rarity_id: String) -> bool:
	if not rarity_allowed(char_id, rarity_id):
		return false
	if not profile.get("inventory") is Dictionary:
		profile["inventory"] = {}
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


# ---- Customization ----

## Missing fields mean character defaults. Return only gear strings, never shared mutable profile data.
func gear_for(char_id: String) -> Dictionary:
	var saved := _clean_gear(_dictionary(profile.get("gear")).get(char_id))
	var owned: Variant = profile.get("owned_items")
	var out := {}
	for key: String in GEAR_KEYS:
		if not saved.has(key):
			continue
		var item := key + ":" + String(saved[key])
		if Exclusive.is_exclusive(item) and not (owned is Dictionary and owned.get(item) is bool and owned[item]):
			continue
		out[key] = saved[key]
	return out


func is_favorite(char_id: String, rarity_id: String) -> bool:
	return _dictionary(profile.get("favorites")).get(char_id + ":" + rarity_id) == true


## Returns whether the toggle was saved, including a successful removal.
func toggle_favorite(char_id: String, rarity_id: String) -> bool:
	if not owns(char_id, rarity_id):
		return false
	var before := profile.duplicate(true)
	var favorites := _dictionary(profile.get("favorites"))
	var key := char_id + ":" + rarity_id
	if favorites.get(key) == true:
		favorites.erase(key)
	else:
		favorites[key] = true
	profile["favorites"] = favorites
	if commit():
		return true
	profile = before
	return false


# ---- Statistics ----

## {"total","online","solo": counters, "chars": {id: counters}, "difficulty_wins": {level: n}}. A copy.
## Counters also carry "win_rate" (0..1) and "playtime_seconds".
func stats() -> Dictionary:
	var out := _clean_stats(profile.get("stats"))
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
	var slot := _int(result.get("local_slot", 0))
	var participants: Variant = result.get("players", [])
	if not participants is Array or not mode in ["online", "solo"] or str(result.get("reason", "")) == "no_contest":
		return
	var players: Array = participants
	if slot < 0 or slot >= players.size() or not players[slot] is Dictionary:
		return
	var me: Dictionary = players[slot]
	var winner := _int(result.get("winner", -1))
	var team := _int(me.get("team", 0))
	var winner_team := _int(result.get("winner_team", 0))
	var won := winner == slot or (team > 0 and winner_team == team)
	var all := _clean_stats(profile.get("stats"))
	var char_id := str(me.get("char", ""))
	if char_id == "" or winner >= players.size():
		return
	if not (all["chars"] as Dictionary).has(char_id):
		all["chars"][char_id] = _counters()
	for counters: Dictionary in [all["total"], all[mode], all["chars"][char_id]]:
		_add_counter(counters, "matches", 1)
		_add_counter(counters, "playtime_ticks", result.get("duration_ticks", 0))
		for key: String in ["kos", "falls", "damage", "hits", "damage_taken", "damage_avoided", "combos", "ult_uses", "pickups"]:
			_add_counter(counters, key, me.get(key, 0))
		counters["max_combo"] = maxi(int(counters["max_combo"]), _nonnegative(me.get("max_combo")))
		if won:
			_add_counter(counters, "wins", 1)
			_add_counter(counters, "streak", 1)
			counters["best_streak"] = maxi(int(counters["best_streak"]), int(counters["streak"]))
		elif winner < 0:
			_add_counter(counters, "draws", 1)
		else:
			_add_counter(counters, "losses", 1)
			counters["streak"] = 0
	if mode == "solo" and won:
		var level := str(result.get("difficulty", "normal"))
		_add_counter(all["difficulty_wins"], level, 1)
	profile["stats"] = all


static func _add_counter(counters: Dictionary, key: String, amount: Variant) -> void:
	counters[key] = mini(COUNTER_LIMIT, _nonnegative(counters.get(key)) + _nonnegative(amount))
