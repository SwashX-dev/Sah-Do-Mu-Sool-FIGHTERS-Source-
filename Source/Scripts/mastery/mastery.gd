extends RefCounted
## Character mastery: XP, levels 1 to 25, challenges and cosmetic rewards. Kept in Save.profile["mastery"] as
## {"xp": {char: n}, "progress": {char: {challenge: n}}, "done": {char: {challenge: true}},
##  "story": {mission: best stars}, "receipts": {run id: {...}}, "sequence": n}.
##
## XP, challenge progress, rewards and the receipt are written in one commit, so a crash or a repeated call can
## neither lose half of a result nor pay it twice. Mastery never gives coins or combat bonuses.
## Save is looked up at run time, so this script compiles without the autoloads.
## const Mastery := preload("res://Scripts/mastery/mastery.gd")

const Catalog := preload("res://Scripts/mastery/mastery_catalog.gd")

const KEY := "mastery"
const RECEIPTS_KEPT := 200
const LIMIT := 9_007_199_254_740_991
const LEVELS: Array[String] = ["easy", "normal", "hard", "expert", "nightmare"]
## Player counters that challenges and technique XP may use.
const STATS: Array[String] = ["kos", "falls", "damage", "hits", "damage_taken", "damage_avoided", "combos", "max_combo",
	"ult_uses", "ult_hits", "pickups", "signatures"]

## Tests may set another Save instance.
static var save_override: Node = null


# ---- Reading ----

static func level(char_id: String) -> int:
	return Catalog.level_of(_xp(_state(), char_id))


## Everything a screen needs for one fighter. A copy.
static func status(char_id: String) -> Dictionary:
	var state := _state()
	var out := Catalog.progress(_xp(state, char_id))
	out["char"] = char_id
	out["max"] = Catalog.max_level()
	var rewards: Array[Dictionary] = Catalog.rewards(char_id)
	for reward in rewards:
		reward["unlocked"] = int(out["level"]) >= int(reward["level"])
	out["rewards"] = rewards
	var have: Dictionary = _dict(_dict(state.get("progress")).get(char_id))
	var done: Dictionary = _dict(_dict(state.get("done")).get(char_id))
	var challenges: Array[Dictionary] = []
	for row: Dictionary in Catalog.fighter(char_id).get("challenges", []):
		var id := str(row["id"])
		var target := int(row["target"])
		var finished: bool = done.get(id) == true
		challenges.append({"id": id, "name": str(row["name"]), "text": str(row["text"]), "target": target, "xp": int(row["xp"]),
			"have": target if finished else clampi(_whole(have.get(id)), 0, target), "done": finished})
	out["challenges"] = challenges
	return out


## True when the level for this reward has been reached.
static func unlocked(category: String, id: String) -> bool:
	var char_id := Catalog.char_of(id)
	for reward in Catalog.rewards(char_id):
		if reward["category"] == category:
			return level(char_id) >= int(reward["level"])
	return false


## The fighter who learns from this player's match. A custom fighter trains the moveset it fights with.
static func fighter(player: Dictionary) -> String:
	var custom := _dict(player.get("custom"))
	return str(custom.get("moveset", "")) if not custom.is_empty() else str(player.get("char", ""))


# ---- Earning ----

## Call once with the receipt from Economy.award_match(result). Only a match that Economy accepted counts, so
## training, local, forfeited, abandoned, very short and undecided matches earn nothing.
static func award_match(result: Dictionary, award: Dictionary) -> Dictionary:
	if award.get("paid") != true:
		return _nothing(str(award.get("reason", "unpaid")))
	var players: Array = result["players"] if result.get("players") is Array else []
	var slot := _whole(result.get("local_slot"))
	if slot >= players.size() or not players[slot] is Dictionary:
		return _nothing("player")
	var player: Dictionary = players[slot]
	var tune: Dictionary = Catalog.data().get("match", {})
	var parts: Array[Dictionary] = []
	_part(parts, "Match completed", _whole(tune.get("complete")))
	var won: bool = award.get("won") == true
	if won:
		_part(parts, "Victory", _whole(tune.get("win")))
	var stats := _stats(player)
	stats.merge({"matches": 1, "wins": int(won), "win": int(won)})
	var difficulty := LEVELS.find(str(result.get("difficulty", ""))) if str(result.get("mode", "")) == "solo" else -1
	return _earn(fighter(player), parts, stats, difficulty, str(result.get("match_id", "")), {}, true)


## Call after StoryProgress.complete() returned true. `run_id` names one attempt; the same id never pays twice.
## Without a run id only a first clear or a new star pays. `player` holds {"char", "custom", counters...}.
static func award_story(mission_id: String, stars: int, player: Dictionary, run_id: String = "") -> Dictionary:
	if mission_id == "" or stars < 1:
		return _nothing("loss")
	stars = mini(stars, 3)
	var tune: Dictionary = Catalog.data().get("story", {})
	var best := clampi(_whole(_dict(_state().get("story")).get(mission_id)), 0, 3)
	var parts: Array[Dictionary] = []
	if best == 0:
		_part(parts, "Mission cleared", _whole(tune.get("clear")))
	elif run_id != "":
		_part(parts, "Mission replayed", _whole(tune.get("replay")))
	if stars > best:
		_part(parts, "New stars", _whole(tune.get("star")) * (stars - best))
	if parts.is_empty():
		return _nothing("replay")
	return _earn(fighter(player), parts, _stats(player), -1, run_id, {mission_id: maxi(best, stars)}, false)


## One transaction. `full` is false for a story run, which carries no result for single-match challenges.
static func _earn(char_id: String, parts: Array[Dictionary], stats: Dictionary, difficulty: int, run_id: String,
		story: Dictionary, full: bool) -> Dictionary:
	if Catalog.fighter(char_id).is_empty():
		return _nothing("fighter")
	var save := _save()
	if save == null:
		return _nothing("save")
	var state := _state()
	var receipts := _dict(state.get("receipts"))
	if run_id != "" and receipts.has(run_id):
		var old := _dict(receipts[run_id])
		var now := Catalog.progress(_xp(state, str(old.get("char", char_id))))
		return {"ok": true, "reason": "replayed", "replayed": true, "char": str(old.get("char", char_id)), "name": _name(str(old.get("char", char_id))),
			"xp": _whole(old.get("xp")), "parts": [], "before": now, "after": now, "levels": [], "rewards": [], "challenges": []}

	var tune: Dictionary = Catalog.data().get("match", {})
	for row: Array in [["Signature techniques", "signatures", "signature"], ["Ultimate used", "ult_uses", "ult_use"],
			["Ultimate landed", "ult_hits", "ult_hit"], ["Combos", "combos", "combo"]]:
		var rate: Dictionary = tune.get(row[2], {})
		_part(parts, row[0], mini(_whole(rate.get("max")), int(stats[row[1]]) * _whole(rate.get("each"))))
	var finished := _advance_challenges(state, char_id, stats, difficulty, full)
	var gained := 0
	for part in parts:
		gained += int(part["xp"])
	for challenge in finished:
		gained += int(challenge["xp"])

	var all_xp := _dict(state.get("xp"))
	var before := Catalog.progress(_xp(state, char_id))
	all_xp[char_id] = mini(LIMIT, int(before["xp"]) + gained)
	state["xp"] = all_xp
	var after := Catalog.progress(int(all_xp[char_id]))
	var stories := _dict(state.get("story"))
	stories.merge(story, true)
	state["story"] = stories
	if run_id != "":
		var sequence := _whole(state.get("sequence")) + 1
		state["sequence"] = sequence
		receipts[run_id] = {"char": char_id, "xp": gained, "sequence": sequence}
		for id: Variant in receipts.keys():
			if _whole(_dict(receipts[id]).get("sequence")) <= sequence - RECEIPTS_KEPT:
				receipts.erase(id)
		state["receipts"] = receipts

	var snapshot: Dictionary = save.profile.duplicate(true)
	save.profile[KEY] = state
	var owned := _dict(save.profile.get("owned_items"))
	var rewards: Array[Dictionary] = []
	var acquired := _dict(save.profile.get("item_acquired"))
	for reward in Catalog.rewards(char_id):
		var key := "%s:%s" % [reward["category"], reward["id"]]
		if int(after["level"]) >= int(reward["level"]) and owned.get(key) != true:
			owned[key] = true
			acquired[key] = int(Time.get_unix_time_from_system())
			rewards.append(reward)
	save.profile["owned_items"] = owned
	save.profile["item_acquired"] = acquired
	if not save.commit():
		save.profile = snapshot
		return _nothing("save")
	return {"ok": true, "reason": "earned", "replayed": false, "char": char_id, "name": _name(char_id), "xp": gained, "parts": parts,
		"before": before, "after": after, "levels": range(int(before["level"]) + 1, int(after["level"]) + 1),
		"rewards": rewards, "challenges": finished}


## Adds this result to the open challenges and returns the ones it completed.
static func _advance_challenges(state: Dictionary, char_id: String, stats: Dictionary, difficulty: int, full: bool) -> Array[Dictionary]:
	var all_progress := _dict(state.get("progress"))
	var all_done := _dict(state.get("done"))
	var have := _dict(all_progress.get(char_id))
	var done := _dict(all_done.get(char_id))
	var finished: Array[Dictionary] = []
	for row: Dictionary in Catalog.fighter(char_id).get("challenges", []):
		var id := str(row["id"])
		var single: bool = row["scope"] == "match"
		if done.get(id) == true or (single and not full) or not _meets(row.get("need", {}), stats, difficulty):
			continue
		var amount := int(stats.get(row["stat"], 0))
		var held := _whole(have.get(id))
		have[id] = maxi(held, amount) if single else mini(LIMIT, held + amount)
		if have[id] >= int(row["target"]):
			done[id] = true
			finished.append({"id": id, "name": str(row["name"]), "xp": int(row["xp"])})
	all_progress[char_id] = have
	all_done[char_id] = done
	state["progress"] = all_progress
	state["done"] = all_done
	return finished


static func _meets(need: Dictionary, stats: Dictionary, difficulty: int) -> bool:
	for key: String in need:
		if key == "difficulty_min":
			if difficulty < LEVELS.find(str(need[key])):
				return false
		elif key.ends_with("_max"):
			if int(stats.get(key.trim_suffix("_max"), 0)) > int(need[key]):
				return false
		elif int(stats.get(key.trim_suffix("_min"), 0)) < int(need[key]):
			return false
	return true


static func _stats(player: Dictionary) -> Dictionary:
	var out := {}
	for key in STATS:
		out[key] = _whole(player.get(key))
	# One ultimate may strike several times or several fighters. It still counts as one that landed.
	out["ult_hits"] = mini(out["ult_hits"], out["ult_uses"])
	return out


static func _part(parts: Array[Dictionary], label: String, xp: int) -> void:
	if xp > 0:
		parts.append({"label": label, "xp": xp})


static func _nothing(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason, "replayed": false, "char": "", "name": "", "xp": 0, "parts": [],
		"before": {}, "after": {}, "levels": [], "rewards": [], "challenges": []}


# ---- Saved state ----

static func _state() -> Dictionary:
	var save := _save()
	return _dict(save.profile.get(KEY)) if save != null else {}


static func _xp(state: Dictionary, char_id: String) -> int:
	return _whole(_dict(state.get("xp")).get(char_id))


static func _name(char_id: String) -> String:
	var content := _autoload("Content")
	return str(content.character(char_id).get("name", char_id.capitalize())) if content != null else char_id.capitalize()


## A copy, so nothing changes in the profile before the commit.
static func _dict(value: Variant) -> Dictionary:
	return (value as Dictionary).duplicate(true) if value is Dictionary else {}


static func _whole(value: Variant) -> int:
	return clampi(int(value), 0, LIMIT) if (value is int or value is float) and is_finite(float(value)) else 0


static func _save() -> Node:
	return save_override if is_instance_valid(save_override) else _autoload("Save")


static func _autoload(node: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(node) if tree != null else null
