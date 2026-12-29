extends RefCounted
## Shared setup rules. Only UI preferences are persisted; matches get fresh snapshots.

const Proto := preload("res://Networking/protocol.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")
const Custom := preload("res://Scripts/story/custom_fighter.gd")
const ArenaBook := preload("res://Scripts/meta/arena_book.gd")
## Offline rules. Rooms start from Proto.DEFAULT_SETTINGS, where the host has to allow custom fighters.
static var DEFAULTS: Dictionary = Proto.DEFAULT_SETTINGS.merged({"custom_fighters": true}, true)
const MAX_PLAYERS := 6
const PRESET_SLOTS := 8
const PRESET_NAME_LIMIT := 18
const PRESETS := [["standard", "Standard"], ["competitive", "Competitive"], ["no_george", "No George"],
	["unarmed", "No weapons"], ["no_ultimates", "No ultimates"], ["chaos", "Six-player chaos"],
	["training", "Training"], ["tournament", "Tournament rules"]]
const LEVELS := ["easy", "normal", "hard", "expert", "nightmare"]
const FORMATIONS := [["ffa", "Free-for-all"], ["ffa2", "1v1"], ["ffa3", "3-player FFA"],
	["ffa4", "4-player FFA"], ["ffa5", "5-player FFA"], ["ffa6", "6-player FFA"],
	["2v2", "2v2"], ["3v3", "3v3"], ["2v2v2", "2v2v2"]]
## The default first. Excluding Master George is the normal state, so that is what "On" means.
const GEORGE_MODES := [[1, "On - no Master George"], [2, "On - no Georges"], [0, "Off - all fighters"]]
const CUSTOM_MODES := [[true, "Allowed"], [false, "Not allowed"]]
const TEAMS := [[0, "Free-for-all"], [1, "Red team"], [2, "Blue team"], [3, "Gold team"]]


static func normalize(settings: Dictionary, online: bool = false) -> Dictionary:
	return Proto.clean_settings(settings, Proto.DEFAULT_SETTINGS if online else DEFAULTS, Content.arena_ids())


static func preset(id: String, settings: Dictionary = {}, online: bool = false) -> Dictionary:
	var out := normalize(settings, online)
	if id.begins_with("slot_"):
		var slot := id.trim_prefix("slot_").to_int()
		var saved_rules: Dictionary = saved_preset(slot, online).get("rules", out)
		# Presets from before arena votes say nothing about them.
		return saved_rules if saved_rules == out or Save.profile.rule_presets[str(slot)].rules.has("arena_mode") else _with_arena_choice(saved_rules, out)
	if id == "standard":
		return _with_arena_choice(normalize({}, online), out) if online else normalize({}, online)
	if id == "no_george":
		out.no_george = 2
		return out
	if id == "no_ultimates":
		out.ultimates = false
		return out
	if id == "training":
		out.merge({"stocks": 10, "time": 0, "difficulty": "easy", "friendly_fire": false}, true)
		return out
	if id not in ["classic", "unarmed", "competitive", "chaos", "tournament"]:
		return out
	out.merge({"weapons": true, "ultimates": true, "balanced": false, "bonuses": true, "friendly_fire": false}, true)
	if id in ["unarmed", "competitive", "tournament"]:
		out.weapons = false
	if id in ["competitive", "tournament"]:
		out.balanced = true
		out.bonuses = false
		out.no_george = maxi(1, out.no_george)
	if id == "tournament":
		out.merge({"stocks": 3, "time": 480, "ultimates": false, "custom_fighters": false}, true)
	return out


static func _with_arena_choice(rules: Dictionary, from: Dictionary) -> Dictionary:
	for key: String in Proto.ARENA_KEYS:
		rules[key] = from[key]
	return rules


## Presets are private profile data. Only the same normalized rules as a manual
## edit go to the room, never the name, room code, players or input devices.
static func saved_preset(slot: int, online := false) -> Dictionary:
	var slots: Variant = Save.profile.get("rule_presets")
	if slot < 1 or slot > PRESET_SLOTS or not slots is Dictionary:
		return {}
	var record: Variant = slots.get(str(slot))
	if not record is Dictionary or not record.get("rules") is Dictionary or record.rules.is_empty():
		return {}
	var title := _preset_name(record.get("name"), slot)
	return {"name": title, "rules": normalize(record.rules, online)}


static func _preset_name(value: Variant, slot: int) -> String:
	var title := str(value).strip_escapes().strip_edges().left(PRESET_NAME_LIMIT) if value is String else ""
	return title if not title.is_empty() else "Preset %d" % slot


static func save_preset(slot: int, title: String, settings: Dictionary, online := false) -> bool:
	return _write_preset(slot, {"name": _preset_name(title, slot), "rules": normalize(settings, online)})


static func delete_preset(slot: int) -> bool:
	return _write_preset(slot, {})


static func _write_preset(slot: int, record: Dictionary) -> bool:
	if slot < 1 or slot > PRESET_SLOTS:
		return false
	var before := Save.profile.duplicate(true)
	var slots: Variant = Save.profile.get("rule_presets")
	if not slots is Dictionary:
		slots = {}
	if record.is_empty():
		if not slots.erase(str(slot)):
			return false
	else:
		slots[str(slot)] = record
	Save.profile["rule_presets"] = slots
	if Save.commit():
		return true
	Save.profile = before
	return false


static func saved() -> Dictionary:
	var rules: Variant = Save.profile.get("rules", {})
	return normalize(rules if rules is Dictionary else {})


## A room and the offline screens share one record. Custom fighters have different defaults there,
## so a room never changes the offline choice.
static func remember(settings: Dictionary, online: bool = false) -> bool:
	var next := normalize(settings, online)
	if online:
		next.custom_fighters = saved().custom_fighters
	var before := Save.profile.duplicate(true)
	Save.profile["rules"] = next
	if online:
		ArenaBook.keep_room_rules(Save, next)
	if Save.profile == before:
		return true
	if Save.commit():
		return true
	Save.profile = before
	return false


static func team_name(team: int) -> String:
	return str(TEAMS[clampi(team, 0, 3)][1])


static func formation_size(id: String, current: int) -> int:
	if id in ["3v3", "2v2v2"]:
		return 6
	if id == "2v2":
		return 4
	if id.begins_with("ffa") and id.length() == 4:
		return clampi(int(id.right(1)), 2, 6)
	return clampi(current, 2, 6)


static func teams_for(id: String, count: int) -> Array[int]:
	var out: Array[int] = []
	for i in count:
		if id == "2v2v2":
			out.append(1 + i / 2)
		elif id in ["2v2", "3v3"]:
			out.append(1 if i < count / 2 else 2)
		else:
			out.append(0)
	return out


## "" when these rules allow the fighter, otherwise one sentence for the player. Rooms and the select
## screens give the same answer: it looks at the body, never at a custom fighter's moveset or ultimate.
static func fighter_error(player: Dictionary, rules: Dictionary) -> String:
	var id := str(player.get("char", ""))
	if id == "random" and player.get("kind", "human") == "cpu":
		return "" # Rooms draw this one from the allowed fighters.
	var build: Variant = player.get("custom", {})
	var custom := {}
	if not build is Dictionary or not build.is_empty():
		custom = Custom.validated(build)
		if custom.is_empty():
			return "This custom fighter is not valid. Choose another fighter."
	elif Content.character(id).is_empty():
		return "Choose an available fighter."
	return Kit.blocked(id, int(rules.get("no_george", 1)), bool(rules.get("custom_fighters", true)), custom)


## Everything a match needs to know about one seat's fighter. `custom` only exists for a custom fighter.
static func seat_fields(char_id: String, rarity: String, human: bool, custom: Dictionary = {}) -> Dictionary:
	var build := Custom.validated(custom) if not custom.is_empty() else {}
	if build.is_empty():
		return Kit.player_fields(char_id, rarity, human)
	return {"char": build.base, "rarity": "standard", "gear": build.gear.duplicate(true), "custom": build}


## The equipped fighter, or the first owned one that these rules allow.
static func allowed_loadout(rules: Dictionary) -> Dictionary:
	var eq := Save.equipped()
	var id := str(eq.get("char", "noel"))
	if fighter_error({"char": id}, rules).is_empty():
		return seat_fields(id, str(eq.get("rarity", "standard")), true)
	var pool := Kit.choices(int(rules.get("no_george", 1)), false, true)
	id = "noel" if pool.is_empty() else str(pool[0].key)
	return seat_fields(id, Kit.preferred_rarity(id), true)


## With rules, every fighter has to be allowed as well.
static func roster_error(players: Array, rules: Dictionary = {}) -> String:
	if players.size() < 2:
		return "Add a CPU or invite another player."
	if players.size() > MAX_PLAYERS:
		return "A match supports up to six fighters."
	var sides := {}
	for i in players.size():
		var p: Dictionary = players[i]
		if not bool(p.get("connected", true)):
			return "Waiting for a player to reconnect."
		var problem := fighter_error(p, rules) if not rules.is_empty() else ""
		if not problem.is_empty():
			return "Slot %d: %s" % [i + 1, problem]
		var team := int(p.get("team", 0))
		sides["slot%d" % i if team == 0 else "team%d" % team] = true
	return "Assign at least two opposing sides." if sides.size() < 2 else ""


static func random_character(owned_only: bool = false, rules: Dictionary = {}) -> String:
	var pool := Kit.choices(int(rules.get("no_george", 1)), false, owned_only)
	return str(pool[randi() % pool.size()].key) if not pool.is_empty() else "noel"


static func resolve_arena(preference: String, seed_value: int) -> String:
	var ids := Content.arena_ids()
	if preference != "random":
		return preference if ids.has(preference) else (str(ids[0]) if not ids.is_empty() else "dojo")
	return str(ids[posmod(seed_value, ids.size())]) if not ids.is_empty() else "dojo"
