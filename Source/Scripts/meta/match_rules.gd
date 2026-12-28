extends RefCounted
## Shared setup rules. Only UI preferences are persisted; matches get fresh snapshots.

const Proto := preload("res://Networking/protocol.gd")
const DEFAULTS := Proto.DEFAULT_SETTINGS
const MAX_PLAYERS := 6
const LEVELS := ["easy", "normal", "hard", "expert", "nightmare"]
const FORMATIONS := [["ffa", "Free-for-all"], ["ffa2", "1v1"], ["ffa3", "3-player FFA"],
	["ffa4", "4-player FFA"], ["ffa5", "5-player FFA"], ["ffa6", "6-player FFA"],
	["2v2", "2v2"], ["3v3", "3v3"], ["2v2v2", "2v2v2"]]
const TEAMS := [[0, "Free-for-all"], [1, "Red team"], [2, "Blue team"], [3, "Gold team"]]


static func normalize(settings: Dictionary) -> Dictionary:
	return Proto.clean_settings(settings, DEFAULTS, Content.arena_ids())


static func preset(id: String, settings: Dictionary = {}) -> Dictionary:
	var out := normalize(settings)
	if id not in ["classic", "unarmed", "competitive", "chaos"]:
		return out
	out.merge({"weapons": true, "ultimates": true, "balanced": false, "bonuses": true, "friendly_fire": false}, true)
	if id in ["unarmed", "competitive"]:
		out.weapons = false
	if id == "competitive":
		out.balanced = true
		out.bonuses = false
	return out


static func saved() -> Dictionary:
	var rules: Variant = Save.profile.get("rules", {})
	return normalize(rules if rules is Dictionary else {})


static func remember(settings: Dictionary) -> bool:
	var next := normalize(settings)
	if Save.profile.get("rules", {}) == next:
		return true
	var before := Save.profile.duplicate(true)
	Save.profile["rules"] = next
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


static func roster_error(players: Array) -> String:
	if players.size() < 2:
		return "Add a CPU or invite another player."
	if players.size() > MAX_PLAYERS:
		return "A match supports up to six fighters."
	var sides := {}
	for i in players.size():
		var p: Dictionary = players[i]
		if not bool(p.get("connected", true)):
			return "Waiting for a player to reconnect."
		var team := int(p.get("team", 0))
		sides["slot%d" % i if team == 0 else "team%d" % team] = true
	return "Assign at least two opposing sides." if sides.size() < 2 else ""


static func random_character(owned_only: bool = false) -> String:
	var pool := Save.owned_characters() if owned_only else Content.character_ids()
	return str(pool[randi() % pool.size()]) if not pool.is_empty() else "noel"


static func resolve_arena(preference: String, seed_value: int) -> String:
	var ids := Content.arena_ids()
	if preference != "random":
		return preference if ids.has(preference) else (str(ids[0]) if not ids.is_empty() else "dojo")
	return str(ids[posmod(seed_value, ids.size())]) if not ids.is_empty() else "dojo"
