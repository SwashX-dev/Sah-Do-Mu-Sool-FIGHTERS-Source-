extends RefCounted
## Read-only presentation of a completed match. Never awards coins or changes a loadout.

const PAGES: Array = [
	[["kos", "Knockouts"], ["falls", "Falls"], ["damage", "Damage dealt"],
		["damage_taken", "Damage received"], ["damage_avoided", "Damage avoided"], ["stocks", "Stocks left"]],
	[["combos", "Successful combos"], ["max_combo", "Longest combo"], ["hits", "Hits landed"],
		["ult_uses", "Ultimates used"], ["pickups", "Weapons collected"]],
]
const MVP_RULE := "MVP on the winning side: most knockouts, then damage dealt, then fewest falls, then successful combos. Exact ties share MVP. Draws compare all fighters."
const PERCENT_STATS := ["damage", "damage_taken", "damage_avoided"]
const HIGHLIGHTS := [["damage", "Most damage"], ["kos", "Most knockouts"], ["recoveries", "Best recovery"],
	["max_combo", "Longest combo"], ["dodges", "Most dodges"]]

var result: Dictionary
var cfg: Dictionary
var players: Array[Dictionary] = []
var winners: Array[int] = []
var mvps: Array[int] = []
var leaders := {}
var progress: Array[Dictionary] = []
var cosmetics: Array[Dictionary] = []
var winner_team := 0
var local_slot := 0
var mode := "solo"


func _init(match_result: Dictionary = {}, config: Dictionary = {}) -> void:
	result = match_result.duplicate(true)
	cfg = config.duplicate(true)
	mode = str(result.get("mode", cfg.get("mode", "solo")))
	local_slot = int(result.get("local_slot", cfg.get("local_slot", 0)))
	var reported := array_value(result.get("players", []))
	var configured := array_value(cfg.get("players", []))
	for i in mini(6, maxi(reported.size(), configured.size())):
		var p := dict_at(configured, i).duplicate(true)
		p.merge(dict_at(reported, i), true)
		p["name"] = str(p.get("name", "Player %d" % (i + 1))).strip_edges()
		if p.name.is_empty():
			p.name = "Player %d" % (i + 1)
		p["char"] = str(p.get("char", ""))
		p["team"] = clampi(int(p.get("team", 0)), 0, 3)
		p["kind"] = str(p.get("kind", "human"))
		p["gear"] = p.get("gear", {}).duplicate(true) if p.get("gear", {}) is Dictionary else {}
		players.append(p)
	if str(result.get("reason", "")) == "no_contest":
		return
	var winner := int(result.get("winner", -1))
	winner_team = int(result.get("winner_team", players[winner].team if winner >= 0 and winner < players.size() else 0))
	for i in players.size():
		if (winner_team > 0 and players[i].team == winner_team) or (winner_team == 0 and i == winner):
			winners.append(i)
	_find_mvps()
	if str(result.get("reason", "")) not in ["forfeit", "disconnect"]:
		for row: Array in HIGHLIGHTS:
			var key := str(row[0])
			var best := 0.0
			for p in players:
				best = maxf(best, stat(p, key))
			if best > 0.0:
				leaders[key] = best


## Compare the settled receipt to its pre-match snapshot. Never grant or claim
## rewards here, even when the same results screen is opened more than once.
func collect_progress(award: Dictionary, achievements: Array) -> void:
	progress.clear()
	cosmetics.clear()
	if award.get("paid") != true or award.get("replayed") == true or mode not in ["solo", "online"]:
		return
	var old := {}
	for row: Dictionary in array_value(award.get("achievement_before")):
		old[row.id] = int(row.progress)
	var items := {}
	var completed := 0
	var advanced: Array[Dictionary] = []
	for row: Dictionary in achievements:
		var value := int(row.progress)
		if row.unlocked:
			completed += 1
		if row.id in array_value(award.get("unlocked")) and row.unlocked:
			progress.append({"type": "Achievement", "name": row.name, "value": "Unlocked", "new": true})
			for item: String in row.items:
				var parts := item.split(":", false, 1)
				if parts.size() == 2:
					items[item] = {"category": parts[0], "id": parts[1]}
		elif not row.unlocked and value > int(old.get(row.id, value)):
			advanced.append({"type": "Achievement", "name": row.name,
				"value": "%d → %d / %d" % [old[row.id], value, row.goal], "ratio": float(value) / maxi(1, row.goal)})
	if not old.is_empty() and not achievements.is_empty() and advanced.is_empty() and progress.is_empty():
		progress.append({"type": "Achievements", "name": "Total completed",
			"value": "%d / %d" % [completed, achievements.size()], "ratio": float(completed) / achievements.size()})
	var gain: Dictionary = award.get("mastery", {})
	if int(gain.get("xp", 0)) > 0 and not gain.get("replayed", false):
		var after: Dictionary = gain.get("after", {})
		progress.append({"type": "Mastery", "name": "%s  ·  Level %d" % [gain.get("name", "Fighter"), after.get("level", 1)],
			"value": "+%d XP" % gain.xp, "ratio": float(after.get("ratio", 0.0))})
		for reward: Dictionary in array_value(gain.get("rewards")):
			items["%s:%s" % [reward.category, reward.id]] = reward
	cosmetics.assign(items.values())
	progress.append_array(advanced)


static func array_value(value: Variant) -> Array:
	return value if value is Array else []


static func dict_at(list: Array, slot: int) -> Dictionary:
	return list[slot] if slot >= 0 and slot < list.size() and list[slot] is Dictionary else {}


static func stat(player: Dictionary, key: String) -> float:
	var value: Variant = player.get(key, 0)
	return maxf(0.0, float(value)) if (value is int or value is float) and is_finite(float(value)) else 0.0


static func stat_text(player: Dictionary, key: String, progress := 1.0) -> String:
	var value := roundi(stat(player, key) * clampf(progress, 0.0, 1.0))
	return "%d%%" % value if key in PERCENT_STATS else str(value)


func is_winner(slot: int) -> bool:
	return slot in winners


func star_slot() -> int:
	if not mvps.is_empty():
		return mvps[0]
	if not winners.is_empty():
		return winners[0]
	return clampi(local_slot, 0, players.size() - 1) if not players.is_empty() else -1


func headline() -> String:
	if str(result.get("reason", "")) == "no_contest":
		return "NO CONTEST"
	if winners.is_empty():
		return "DRAW"
	if mode in ["local", "training"]:
		return "TEAM %d WINS" % winner_team if winner_team > 0 else "%s WINS" % str(players[winners[0]].name).to_upper()
	return "VICTORY" if is_winner(local_slot) else "DEFEAT"


func _find_mvps() -> void:
	if str(result.get("reason", "")) in ["forfeit", "disconnect", "no_contest"]:
		return
	var candidates: Array[int] = winners.duplicate()
	if candidates.is_empty():
		for i in players.size():
			candidates.append(i)
	var best: Array = []
	for slot in candidates:
		var p := players[slot]
		# A blank/legacy result with no recorded activity must not invent a highlight.
		if stat(p, "kos") + stat(p, "damage") + stat(p, "hits") + stat(p, "combos") <= 0.0:
			continue
		var score := [stat(p, "kos"), stat(p, "damage"), -stat(p, "falls"), stat(p, "combos")]
		var comparison := 1 if best.is_empty() else 0
		for i in score.size():
			if comparison != 0 or best.is_empty():
				break
			if score[i] != best[i]:
				comparison = 1 if score[i] > best[i] else -1
		if comparison > 0:
			best = score
			mvps.assign([slot])
		elif comparison == 0:
			mvps.append(slot)


func rematch_config(seed_value: int) -> Dictionary:
	var next := cfg.duplicate(true)
	next["seed"] = seed_value & 0x7fffffff
	# A rematch is a new match for settlement; it is not a replay of the old award.
	next.erase("match_id")
	return next


func setup_target() -> Dictionary:
	if bool(cfg.get("custom", false)):
		return {"screen": &"battle", "args": {"config": cfg.duplicate(true)}}
	return {"screen": &"select", "args": {"mode": cfg.get("mode", mode), "slots": players.size(),
		"difficulty": cfg.get("difficulty", "normal"), "settings": cfg.duplicate(true)}}


func vote_summary(votes: Array, roster: Array, voted: bool) -> String:
	var total := 0
	var ready := 0
	var declined := 0
	var disconnected := false
	for i in players.size():
		var p := dict_at(roster, i)
		if str(p.get("kind", players[i].kind)) == "cpu":
			continue
		total += 1
		disconnected = disconnected or not bool(p.get("connected", true))
		var vote: Variant = votes[i] if i < votes.size() else null
		if i == local_slot:
			vote = voted
		if vote is bool:
			if vote:
				ready += 1
			elif i != local_slot:
				declined += 1
	if disconnected:
		return "A player disconnected. Return to the lobby to continue."
	if total == 0:
		return ""
	var count := "%d/%d players ready" % [ready, total]
	if ready == total:
		return count + " · Starting rematch…"
	if declined > 0:
		return count + " · %d declined" % declined
	return count + (" · Waiting for players" if voted else " · Choose Rematch to join")
