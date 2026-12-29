extends RefCounted
## Achievements are earned with the result that completed them. The caller of stage_* owns
## the transaction, including rollback. Only sync() opens a transaction of its own.

const C := preload("res://Scripts/sim/sim_const.gd")
const Exclusive := preload("res://Scripts/meta/exclusive.gd")
const TRIALS := {
	"duel": {"group": "solo", "badge": "grandmaster_defeated", "coins": 50000, "prior": 10000},
	"coop": {"group": "coop", "badge": "strength_in_numbers", "coins": 25000, "prior": 4000},
}
const FIGHTERS := {"kyle": "holy_vanguard", "mason": "rosary_guardian", "gavin": "reality_fracture"}
const LEGEND := ["solo", "the_untouchable", "master_of_arms", "high_honor", "the_completionist", "veteran"]
const HIGH_DAMAGE := 200
const MISSIONS_PER_CHAPTER := 15
const ORIGINAL_CHAPTERS := 6
const CHAPTERS := 12
static var _catalog := {
	"solo": ["Grandmaster Slayer", "Defeat Master George alone in the Grandmaster Trial. Take all three stocks.", 1, "Grandmaster"],
	"coop": ["Brothers in Arms", "Defeat Master George with a friend or a dojo partner in the Grandmaster Trial, Two Against the Master.", 1, "Legendary"],
	"skybreaker": ["Skybreaker", "Score 100 knockouts with aerial attacks.", 100, "Epic"],
	"holy_vanguard": ["Holy Vanguard", "Win 50 matches as Kyle.", 50, "Epic"],
	"rosary_guardian": ["Rosary Guardian", "Win 50 matches as Mason.", 50, "Epic"],
	"reality_fracture": ["Reality Fracture", "Win 50 matches as Gavin.", 50, "Epic"],
	"unstoppable_force": ["Unstoppable Force", "Score 100 knockouts as Isaiah.", 100, "Epic"],
	"last_second": ["Last Second", "Win with at least 200% damage on your surviving stock.", 1, "Legendary"],
	"perfect_discipline": ["Perfect Discipline", "Win a match without losing a stock.", 1, "Rare"],
	"the_untouchable": ["The Untouchable", "Win online against another player without taking any damage.", 1, "Legendary"],
	"master_of_arms": ["Master of Arms", "Win after picking up a weapon in each category.", C.WEAPON_KINDS.size(), "Legendary"],
	"the_original_rival": ["The Original Rival", "Clear every story mission in Chapters 4 through 6.", 3 * MISSIONS_PER_CHAPTER, "Epic"],
	"high_honor": ["High Honor", "Clear Chapters 1 through 6 on Advanced or higher.", ORIGINAL_CHAPTERS * MISSIONS_PER_CHAPTER, "Legendary"],
	"the_completionist": ["The Completionist", "Earn three stars on every mission in Chapters 1 through 6.", ORIGINAL_CHAPTERS * MISSIONS_PER_CHAPTER, "Mythical"],
	"centurion": ["Centurion", "Win 100 online matches.", 100, "Legendary"],
	"veteran": ["Veteran", "Win 500 online matches.", 500, "Mythical"],
	"legend_of_the_dojo": ["Legend of the Dojo", "Earn the six required achievements across combat, story and the trials.", LEGEND.size(), "Transcendent"],
	"chapter_7": ["Selection Team", "Clear every mission in Chapter 7.", MISSIONS_PER_CHAPTER, "Rare"],
	"chapter_8": ["Mountain Retreat", "Clear every mission in Chapter 8.", MISSIONS_PER_CHAPTER, "Epic"],
	"chapter_9": ["Mutual Respect", "Clear every mission in Chapter 9.", MISSIONS_PER_CHAPTER, "Epic"],
	"chapter_10": ["Regional Champion", "Clear every mission in Chapter 10.", MISSIONS_PER_CHAPTER, "Legendary"],
	"chapter_11": ["Rivalry Resolved", "Clear every mission in Chapter 11.", MISSIONS_PER_CHAPTER, "Legendary"],
	"chapter_12": ["Beyond the Dojo", "Clear every mission in Chapter 12.", MISSIONS_PER_CHAPTER, "Mythical"],
	"perfect_campaign": ["Campaign Prestige", "Earn three stars on all 180 campaign missions.", CHAPTERS * MISSIONS_PER_CHAPTER, "Transcendent"],
	"wave_10": ["Endurance", "Clear wave 10 in Endless Dojo.", 10, "Rare"],
	"wave_25": ["Bronze Survivor", "Clear wave 25 in Endless Dojo.", 25, "Epic"],
	"wave_50": ["Silver Survivor", "Clear wave 50 in Endless Dojo.", 50, "Epic"],
	"wave_75": ["Golden Survivor", "Clear wave 75 in Endless Dojo.", 75, "Legendary"],
	"wave_100": ["Endless Master", "Clear wave 100 in Endless Dojo.", 100, "Mythical"],
	"wave_150": ["Crimson Survivor", "Clear wave 150 in Endless Dojo.", 150, "Mythical"],
	"wave_200": ["Infinite Dojo", "Clear wave 200 in Endless Dojo.", 200, "Transcendent"],
	"wave_250": ["Unbroken", "Clear wave 250 in Endless Dojo.", 250, "Transcendent"],
	"wave_300": ["Eternal Tide", "Clear wave 300 in Endless Dojo.", 300, "Transcendent"],
}


static func _dict(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}


static func _count(value: Variant) -> int:
	if (value is int or value is float) and is_finite(value) and value >= 0 and value <= 9007199254740991 and int(value) == value:
		return int(value)
	return 0


static func _node(path: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(path) if tree != null else null


static func _result(ok: bool, ids: Array[String] = []) -> Dictionary:
	return {"saved": ok, "unlocked": ids}


## Only aggregate wins and KOs were recorded before 2.1. Import once, before Economy adds
## the next result. Today's counters exclude abandoned, short and otherwise ineligible bouts.
static func _state(profile: Dictionary) -> Dictionary:
	var state := _dict(profile.get("achievements")).duplicate(true)
	var counters := _dict(state.get("counters"))
	if state.get("imported") != true:
		var stats := _dict(profile.get("stats"))
		var chars := _dict(stats.get("chars"))
		for fighter: String in FIGHTERS:
			counters[FIGHTERS[fighter]] = _count(_dict(chars.get(fighter)).get("wins"))
		counters["unstoppable_force"] = _count(_dict(chars.get("isaiah")).get("kos"))
		counters["veteran"] = _count(_dict(stats.get("online")).get("wins"))
		state["imported"] = true
	state["counters"] = counters
	state["unlocked"] = _dict(state.get("unlocked"))
	state["weapons"] = _dict(state.get("weapons"))
	return state


## Older badges paid smaller amounts. Both the receipt and a corresponding win before
## the time limit are required. A timeout or a campaign secret alone proves no knockout win.
static func _upgrade_trials(profile: Dictionary) -> int:
	var boss := _dict(profile.get("boss"))
	var claims := _dict(boss.get("claims"))
	var bonus := 0
	for mode: String in TRIALS:
		var trial: Dictionary = TRIALS[mode]
		var record := _dict(_dict(boss.get("records")).get(mode))
		var best := _count(record.get("best_ticks"))
		var wins := _count(record.get("wins"))
		if claims.get(trial.group) == true or _dict(boss.get("badges")).get(trial.badge) != true:
			continue
		if wins < 1 or _count(record.get("attempts")) < wins or best <= 0 or best >= 480 * C.TICK_RATE - 2:
			continue
		var increase := int(trial.coins) - int(trial.prior)
		if _count(profile.get("coins")) + bonus + increase > 999_999_999:
			continue
		claims[trial.group] = true
		bonus += increase
	if bonus > 0:
		boss["claims"] = claims
		profile["coins"] += bonus
	return bonus


static func sync() -> Dictionary:
	var save := _node("Save")
	if save == null:
		return _result(false)
	var before: Dictionary = save.profile.duplicate(true)
	var bonus := _upgrade_trials(save.profile)
	var result := stage_sync()
	if not result.saved or (before != save.profile and not save.commit()):
		save.profile = before
		return _result(false)
	var economy := _node("Economy")
	if bonus > 0 and economy != null:
		economy.emit_signal("coins_changed", save.profile.coins, bonus)
	result["coins"] = bonus
	return result


static func stage_sync() -> Dictionary:
	var save := _node("Save")
	return _stage(save.profile, _state(save.profile)) if save != null else _result(false)


## Called by Economy before record_match, within its existing receipt and save transaction.
static func stage_match(result: Dictionary, award: Dictionary) -> Dictionary:
	# Freeze the legacy totals before record_match can add a disconnect or short bout.
	var save := _node("Save")
	if save == null:
		return _result(false)
	if _dict(save.profile.get("achievements")).get("imported") != true:
		save.profile["achievements"] = _state(save.profile)
	var players: Array = result.players if result.get("players") is Array else []
	var slot := int(result.get("local_slot", -1))
	var winner := int(result.get("winner", -1))
	var key := str(result.get("match_id", ""))
	if award.get("paid") != true or award.get("replayed") == true or key.is_empty() or key.length() > 128:
		return _result(true)
	if result.get("mode") not in ["solo", "online"] or result.get("reason") not in ["stocks", "time"]:
		return _result(true)
	if result.get("story") == true or result.get("boss") == true or result.get("testing") == true or result.get("replay") == true:
		return _result(true)
	if _count(result.get("duration_ticks")) == 0 or players.size() < 2 or players.size() > C.MAX_FIGHTERS:
		return _result(true)
	if slot < 0 or slot >= players.size() or winner < -1 or winner >= players.size():
		return _result(true)
	var me := _dict(players[slot])
	if me.get("kind") != "human" or str(me.get("char", "")).is_empty():
		return _result(true)
	var team := _count(me.get("team"))
	var rival := false
	var human_rival := false
	for i in players.size():
		var player := _dict(players[i])
		if player.get("kind") not in ["human", "remote", "cpu"]:
			return _result(true)
		if i != slot and (team == 0 or _count(player.get("team")) != team):
			rival = true
			if player.kind != "cpu":
				human_rival = true
	var won := winner == slot or (winner >= 0 and team != 0 and _count(players[winner].get("team")) == team)
	if not rival or won != award.get("won"):
		return _result(true)
	var state := _state(save.profile)
	var receipts: Array = state.receipts if state.get("receipts") is Array else []
	if receipts.has(key):
		return _result(true)
	receipts.append(key)
	state["receipts"] = receipts.slice(-128)
	var counters: Dictionary = state.counters
	var kos := _count(me.get("kos"))
	_add(counters, "skybreaker", mini(kos, _count(me.get("aerial_kos"))))
	if _dict(me.get("custom")).is_empty():
		if me.char == "isaiah":
			_add(counters, "unstoppable_force", kos)
		if won and FIGHTERS.has(me.char):
			_add(counters, FIGHTERS[me.char], 1)
	if won:
		var alive := _count(me.get("stocks")) > 0
		if alive and _count(me.get("final_damage")) >= HIGH_DAMAGE:
			counters["last_second"] = 1
		if alive and me.get("falls") == 0:
			counters["perfect_discipline"] = 1
		if result.mode == "online" and human_rival:
			_add(counters, "veteran", 1)
			if alive and me.get("falls") == 0 and me.get("damage_taken_raw") == 0:
				counters["the_untouchable"] = 1
		if me.get("weapon") in C.WEAPON_KINDS and _count(me.get("pickups")) > 0:
			state.weapons[me.weapon] = true
	return _stage(save.profile, state)


static func _add(counters: Dictionary, id: String, amount: int) -> void:
	counters[id] = mini(int(_catalog[id][2]), _count(counters.get(id)) + amount)

## Derived values never count arbitrary mission IDs, duplicate weapons or saved hub extras.
static func _progress(profile: Dictionary, state: Dictionary) -> Dictionary:
	var values: Dictionary = state.counters.duplicate()
	values["centurion"] = _count(values.get("veteran"))
	var claims := _dict(_dict(profile.get("boss")).get("claims"))
	for key: String in ["solo", "coop"]:
		values[key] = int(claims.get(key) == true)
	var story := _dict(profile.get("story"))
	var stars := _dict(story.get("stars"))
	var advanced := _dict(story.get("advanced"))
	var rivalry := 0
	var perfect := 0
	var original_perfect := 0
	var hard := 0
	for chapter in range(1, CHAPTERS + 1):
		var cleared := 0
		for index in range(1, MISSIONS_PER_CHAPTER + 1):
			var id := "c%dm%02d" % [chapter, index]
			var rating := _count(stars.get(id))
			if rating < 1 or rating > 3:
				continue
			cleared += 1
			perfect += int(rating == 3)
			# The original awards retain their six-chapter goals, including on old saves.
			if chapter <= ORIGINAL_CHAPTERS:
				rivalry += int(chapter >= 4)
				original_perfect += int(rating == 3)
				hard += int(advanced.get(id) == true)
		if chapter > ORIGINAL_CHAPTERS:
			values["chapter_%d" % chapter] = cleared
	values["the_original_rival"] = rivalry
	values["the_completionist"] = original_perfect
	values["perfect_campaign"] = perfect
	# Only the best cleared wave counts. A suspended run can be one wave ahead.
	var endless := _dict(profile.get("endless"))
	var best := maxi(_count(_dict(endless.get("solo")).get("wave")), _count(_dict(endless.get("coop")).get("wave")))
	for id: String in _catalog:
		if id.begins_with("wave_"):
			values[id] = best
	values["high_honor"] = hard
	var weapons := 0
	for kind: String in C.WEAPON_KINDS:
		weapons += int(state.weapons.get(kind) == true)
	values["master_of_arms"] = weapons
	var legend := 0
	for id: String in LEGEND:
		legend += int(_count(state.unlocked.get(id)) > 0 or _count(values.get(id)) >= int(_catalog[id][2]))
	values["legend_of_the_dojo"] = legend
	return values


static func _stage(profile: Dictionary, state: Dictionary) -> Dictionary:
	var progress := _progress(profile, state)
	var ids: Array[String] = []
	var items: Array[String] = []
	for id: String in _catalog:
		if _count(state.unlocked.get(id)) > 0 or _count(progress.get(id)) < int(_catalog[id][2]):
			continue
		var rewards := Exclusive.items_for(id)
		if rewards.is_empty():
			return _result(false)
		items.append_array(rewards)
		ids.append(id)
		state.unlocked[id] = maxi(1, int(Time.get_unix_time_from_system()))
	if not items.is_empty() and not Exclusive.grant(items):
		return _result(false)
	profile["achievements"] = state
	return _result(true, ids)


static func is_unlocked(id: String) -> bool:
	var save := _node("Save")
	if save == null or not _catalog.has(id):
		return false
	return _count(_dict(_dict(save.profile.get("achievements")).get("unlocked")).get(id)) > 0


static func _worn(profile: Dictionary) -> Dictionary:
	var all := _dict(profile.get("gear")).values()
	var slots: Variant = _dict(profile.get("custom_fighters")).get("slots")
	if slots is Array:
		for slot: Variant in slots:
			all.append(_dict(slot).get("gear"))
	var worn := {}
	for entry: Variant in all:
		var gear := _dict(entry)
		for category: Variant in gear:
			worn[str(category) + ":" + str(gear[category])] = true
	return worn


## Pure display data. Reading or previewing a locked reward cannot claim, buy or equip it.
static func collection() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var save := _node("Save")
	var profile: Dictionary = save.profile if save != null else {}
	var state := _state(profile)
	var progress := _progress(profile, state)
	var worn := _worn(profile)
	for id: String in _catalog:
		var definition: Array = _catalog[id]
		var goal := int(definition[2])
		var date := _count(state.unlocked.get(id))
		var items := Exclusive.items_for(id)
		var equipped: Array[String] = []
		var missing: Array[String] = []
		for key: String in items:
			if date > 0 and worn.has(key):
				equipped.append(key)
		if id == "legend_of_the_dojo":
			for requirement: String in LEGEND:
				if _count(state.unlocked.get(requirement)) == 0:
					missing.append(_catalog[requirement][0])
		elif id == "master_of_arms":
			for kind: String in C.WEAPON_KINDS:
				if state.weapons.get(kind) != true:
					missing.append(kind.capitalize())
		rows.append({"id": id, "name": definition[0], "description": definition[1], "rarity": definition[3],
			"progress": goal if date > 0 else mini(goal, _count(progress.get(id))), "goal": goal,
			"items": items, "unlocked": date > 0, "date": Time.get_date_string_from_unix_time(date) if date > 0 else "",
			"equipped": equipped, "missing": missing})
	return rows
