extends RefCounted
## One Endless Dojo run as a plain dictionary, and everything that happens between its waves.
##
## Static and deterministic: waves, offers and configurations are functions of the run alone, so two machines or a
## resumed save always continue identically. The "generator state" of a run is its seed, its wave and its reroll counts.
## Integers and strings only. A run becomes JSON below 8 KB and `clean` accepts nothing else back.
##
## Flow: create -> config + fight -> report -> advance -> (phase "pick") offers/pick for every hero -> next -> ...
@warning_ignore_start("integer_division")

const Upgrades := preload("res://Scripts/endless/endless_upgrades.gd")
const RunMods := preload("res://Scripts/sim/run_mods.gd")
const C := preload("res://Scripts/sim/sim_const.gd")
const CUSTOM := "res://Scripts/story/custom_fighter.gd"

const VERSION := 1
const MODES := ["solo", "partner", "local", "online"]
const PHASES := ["fight", "pick", "over"]
const LEVELS := ["easy", "normal", "hard", "expert", "nightmare"]
const MAX_WAVE := 999_999_999 ## Storage limit for records, never a victory condition.
const SECONDS := 300 ## safety clock of a wave
const STOCKS := 3
const STOCKS_MAX := 6
const HEAL := 400 ## tenths of a percent after every cleared wave
const RETAIN := 25 ## percent of the ultimate meter that always survives a wave
const REROLLS := 2
const REROLLS_MAX := 9
const OFFERS := 3
const ATTEMPTS_MAX := 9
const COUNT_LIMIT := 999_999_999
## Master George waits at 25, 50, 75, 100, 150, 200 and every 50 waves from there on.
const MASTER_WAVES := [25, 50, 75, 100, 150, 200]
const MASTER := "mastergeorge"

const STUDENTS := ["noel", "gavin", "isaiah", "logan", "nolan"]
const INSTRUCTORS := ["kyle", "kaden", "mason", "owen", "jonathan", "jovanni", "natalie", "annemarie", "younggeorge"]
## Pairs that train together: [title, first, second].
const DUOS := [
	["Crossed Blades", "kaden", "jovanni"], ["Staff and Shield", "kyle", "mason"], ["Honor Guard", "natalie", "annemarie"],
	["Father's Line", "younggeorge", "owen"], ["Judgment Day", "jonathan", "mason"], ["Storm Front", "annemarie", "kaden"],
	["The Tackle Drill", "owen", "logan"], ["Bent Reality", "gavin", "jonathan"], ["Old Rivals", "kyle", "younggeorge"],
	["Silent Step", "jovanni", "noel"], ["Loud and Clear", "nolan", "isaiah"], ["High Ground", "natalie", "kyle"]]
## [first wave, name]
const TIERS := [[1, "White Belt Floor"], [6, "Black Belt Line"], [11, "The Gauntlet"], [21, "Hall of Instructors"], [41, "Crimson Elite"],
	[76, "The Last Masters"], [101, "Beyond the Dojo"]]

## Both sides fight under these. id: [name, text, modifiers]
const RULES := {
	"light_air": ["Light Air", "Gravity is weaker. Jumps and launches carry farther.", {"gravity": -28}],
	"heavy_air": ["Heavy Air", "Gravity is stronger and drifting is harder.", {"gravity": 20, "air": -20}],
	"wet_floor": ["Wet Floor", "Nobody stops quickly.", {"friction": -65}],
	"fury": ["Fury", "Everybody deals 20% more damage.", {"damage": 20}],
	"weapon_festival": ["Weapon Festival", "Weapons appear every five seconds.", {}],
	"empty_hands": ["Empty Hands", "No weapons in this wave.", {}],
	"ultimate_storm": ["Ultimate Storm", "Every ultimate meter fills much faster.", {"ult_rate": 60}]
}
## What a group of opponents is good at. id: [title, modifiers, armed, starting meter]
const THEMES := {
	"berserk": ["Berserkers", {"damage": 10, "rate": 10, "defense": -20}, false, 0],
	"stone": ["Stone Wall", {"defense": 12, "poise": 18, "speed": -10}, false, 0],
	"sky": ["Skyborne", {"aerial": 20, "jumps": 1, "jump_height": 12, "air": 20}, false, 0],
	"patrol": ["Armed Patrol", {"weapon": 12, "durability": 60}, true, 0],
	"ember": ["Ember Guard", {"burn": 8, "durability": 40}, true, 0],
	"frost": ["Frost Guard", {"frost": 60, "durability": 40}, true, 0],
	"storm": ["Storm Guard", {"storm": 25, "durability": 40}, true, 0],
	"seal": ["Seal Bearers", {"ult_rate": 50}, false, 500],
	"shadow": ["Shadow Students", {"speed": 12, "dodge_distance": 20, "dodge_recovery": 3, "shift": 1}, false, 0],
	"counter": ["Counter School", {"counter": 40, "guard": 30, "perfect": 1}, false, 0],
	"horde": ["The Horde", {"damage": -18, "defense": -30, "poise": -15}, false, 0],
	"mirror": ["Your Reflection", {}, false, 250]
}
## Boss variations. id: [epithet, modifiers, armed, starting meter]
const TRAITS := {
	"iron": ["Iron", {"defense": 8, "poise": 12, "barrier": 200}, false, 0],
	"swift": ["Swift", {"speed": 10, "rate": 8, "jumps": 1, "dodge_recovery": 2}, false, 0],
	"tempest": ["Tempest", {"storm": 25, "burn": 6, "durability": 80}, true, 0],
	"ascended": ["Ascended", {"ult_rate": 50}, false, 1000],
	"undying": ["Undying", {"divine": 1, "second_wind": 420}, false, 0],
	"relentless": ["Relentless", {"momentum": 2, "tenacity": 15}, false, 0],
	"watchful": ["Watchful", {"counter": 40, "perfect": 1, "shift": 1}, false, 0]
}
const NO_AREA := ["gavin", "logan", "mason", "mastergeorge"]
const RARITY_WEIGHTS := [400, 280, 180, 90, 34, 12, 4]
## Percent added to a weight at full luck.
const RARITY_LUCK := [-65, -20, 45, 130, 260, 400, 500]


## Small private generator. Never the engine's: its results must not depend on version or platform.
class Dice:
	var state := 1

	func _init(value: int) -> void:
		state = value & 0x7fffffff

	func roll(sides: int) -> int:
		state = (state * 1103515245 + 12345) & 0x7fffffff
		return (state >> 11) % maxi(1, sides)

	func chance(percent: int) -> bool:
		return roll(100) < percent

	func of(list: Array) -> Variant:
		return list[roll(list.size())]

	## Takes one entry out of the list.
	func draw(list: Array) -> Variant:
		var at := roll(list.size())
		var v: Variant = list[at]
		list.remove_at(at)
		return v


static func _mix(a: int, b: int, c: int = 0) -> int:
	var h := (a & 0x7fffffff) ^ 0x5bd1e995
	for v: int in [b, c]:
		h = ((h ^ (v & 0x7fffffff)) * 1540483477) & 0x7fffffffffff
		h = (h ^ (h >> 21)) & 0x7fffffff
	return h


static func _content() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(^"Content") if tree != null else null


# ---------------------------------------------------------------- creating and restoring

## heroes: one or two player rows {char, rarity, gear, custom?, name, kind, difficulty?}. {} when that is not possible.
static func create(mode: String, heroes: Array, seed_value: int, id: String = "") -> Dictionary:
	if mode not in MODES or heroes.size() != (1 if mode == "solo" else 2):
		return {}
	var list: Array = []
	for row: Variant in heroes:
		if not row is Dictionary:
			return {}
		var hero: Dictionary = row.duplicate(true)
		hero.merge({"stocks": STOCKS, "damage": 0, "meter": 0, "weapon": [], "ups": {}, "rerolls": REROLLS}, true)
		list.append(hero)
	if id == "":
		id = "e%x_%x" % [int(Time.get_unix_time_from_system()), _mix(seed_value, Time.get_ticks_usec())]
	return clean({"v": VERSION, "id": id, "seed": seed_value & 0x7fffffff, "mode": mode, "wave": 1, "phase": "fight", "heroes": list})


static func _int(raw: Dictionary, key: String, low: int, high: int, fallback: int = 0) -> int:
	var v: Variant = raw.get(key, fallback)
	if v is int or (v is float and is_finite(v) and v == floorf(v) and absf(v) < 9.0e15):
		return clampi(int(v), low, high)
	return fallback


## A bounded copy that contains only what a run may contain. {} when it is no run at all.
static func clean(raw: Variant) -> Dictionary:
	if not raw is Dictionary or raw.get("mode") not in MODES or raw.get("phase") not in PHASES or _int(raw, "v", 0, 99) != VERSION:
		return {}
	var id: Variant = raw.get("id")
	if not id is String or id.is_empty() or id.length() > 48 or not id.replace("-", "_").is_valid_identifier():
		return {}
	var heroes: Variant = raw.get("heroes")
	if not heroes is Array or heroes.size() != (1 if raw.mode == "solo" else 2):
		return {}
	var out := {"v": VERSION, "id": id, "seed": _int(raw, "seed", 0, 0x7fffffff), "mode": raw.mode,
		"wave": _int(raw, "wave", 1, MAX_WAVE, 1), "phase": raw.phase, "heroes": []}
	out["cleared"] = _int(raw, "cleared", 0, out.wave)
	out["attempt"] = _int(raw, "attempt", 0, ATTEMPTS_MAX)
	out["live"] = _int(raw, "live", 0, 1)
	var stats: Dictionary = raw.stats if raw.get("stats") is Dictionary else {}
	out["stats"] = {}
	for key: String in ["ticks", "kos", "damage", "bosses", "combo"]:
		out.stats[key] = _int(stats, key, 0, COUNT_LIMIT)
	# A cleared wave is only ever in the past or the one just finished.
	if (out.phase == "pick") != (out.cleared == out.wave) and out.phase != "over":
		return {}
	if out.phase == "fight" and out.cleared != out.wave - 1:
		return {}
	for row: Variant in heroes:
		var hero := _clean_hero(row)
		if hero.is_empty():
			return {}
		out.heroes.append(hero)
	return out


static func _name_id(v: Variant, longest: int = 32) -> bool:
	return v is String and v.length() <= longest and v.is_valid_identifier()


static func _clean_hero(raw: Variant) -> Dictionary:
	if not raw is Dictionary or not _name_id(raw.get("char")) or not _name_id(raw.get("rarity", "standard")):
		return {}
	var content := _content()
	if content != null and (content.character(raw.char).is_empty() or content.rarity(raw.get("rarity", "standard")).is_empty()):
		return {}
	# Master George has a rarity of his own. A custom fighter only borrows a body and fights at the ordinary one.
	var custom: bool = raw.get("custom") is Dictionary and not raw.custom.is_empty()
	if not custom and (raw.char == MASTER) != (raw.get("rarity", "standard") == "grandmaster"):
		return {}
	var out := {"char": raw.char, "rarity": raw.get("rarity", "standard"), "gear": {},
		"name": str(raw.get("name", "")).strip_edges().left(24), "kind": "cpu" if str(raw.get("kind")) == "cpu" else "human",
		"difficulty": raw.get("difficulty") if raw.get("difficulty") in LEVELS else "hard"}
	if raw.get("gear") is Dictionary:
		for key: Variant in raw.gear:
			if out.gear.size() < 24 and _name_id(key) and _name_id(raw.gear[key], 64):
				out.gear[key] = raw.gear[key]
	if custom:
		out.rarity = "standard"
		var build: Dictionary = load(CUSTOM).validated(raw.custom)
		if build.is_empty():
			return {}
		out["custom"] = build
	out["ups"] = Upgrades.clean(raw.get("ups"))
	out["stocks"] = _int(raw, "stocks", 0, STOCKS_MAX, STOCKS)
	out["damage"] = _int(raw, "damage", 0, 9990)
	out["meter"] = _int(raw, "meter", 0, C.ULT_MAX)
	out["weapon"] = []
	var weapon: Variant = raw.get("weapon")
	if weapon is Array and weapon.size() == 2:
		var pair := {"left": weapon[0], "whole": weapon[1]}
		var whole := _int(pair, "whole", 0, RunMods.DURATION_MAX)
		var left := _int(pair, "left", 0, whole)
		if left > 0:
			out.weapon = [left, whole]
	out["rerolls"] = _int(raw, "rerolls", 0, REROLLS_MAX, REROLLS)
	out["rolls"] = _int(raw, "rolls", 0, 99)
	out["flawless"] = _int(raw, "flawless", 0, MAX_WAVE)
	out["bosses"] = _int(raw, "bosses", 0, MAX_WAVE)
	var picked: Variant = raw.get("picked", "")
	out["picked"] = picked if picked is String and not Upgrades.find(picked).is_empty() else ""
	for key: String in ["kos", "dealt", "taken", "falls", "combo"]:
		out[key] = _int(raw, key, 0, COUNT_LIMIT)
	return out


## The same number on both machines when their runs agree.
static func digest(run: Dictionary) -> int:
	return JSON.stringify(clean(run), "", true).hash()


# ---------------------------------------------------------------- waves

static func is_master_wave(number: int) -> bool:
	return number in MASTER_WAVES or (number > 200 and number % 50 == 0)


static func tier(number: int) -> int:
	var at := 0
	for k in TIERS.size():
		if number >= int(TIERS[k][0]):
			at = k
	return at


static func wave(run: Dictionary) -> Dictionary:
	return plan(int(run.seed), int(run.wave), (run.heroes as Array).map(func(h: Dictionary) -> String: return h.char))


## Everything about one wave: {number, title, tier, boss, instructor, grandmaster, arena, rules, theme, foes}.
static func plan(seed_value: int, number: int, heroes: Array) -> Dictionary:
	number = clampi(number, 1, MAX_WAVE)
	var dice := Dice.new(_mix(seed_value, number, 101))
	var rank := tier(number)
	var boss := number % 5 == 0
	var master := is_master_wave(number)
	var out := {"number": number, "title": "", "tier": TIERS[rank][1], "boss": boss, "instructor": number % 10 == 0 or master, "grandmaster": master,
		"arena": _arena(seed_value, number, master), "rules": [], "theme": "", "foes": []}
	if boss:
		_boss_wave(out, dice, rank, number, heroes)
	else:
		_common_wave(out, dice, rank, number, heroes)
	# Nobody meets a changed stage before wave 11. Rare on boss waves, never for Master George's first visit.
	var odds: int = [0, 0, 34, 42, 50, 60, 70][rank]
	if boss:
		odds = 0 if rank < 4 else odds / 2
	if dice.chance(odds):
		var pool: Array = RULES.keys()
		if out.foes.any(func(f: Dictionary) -> bool: return f.armed):
			pool.erase("empty_hands")
		var first: String = dice.draw(pool)
		out.rules.append(first)
		if rank >= 5 and dice.chance(35):
			for pair: Array in [["light_air", "heavy_air"], ["weapon_festival", "empty_hands"]]:
				if first in pair:
					pool.erase(pair[0])
					pool.erase(pair[1])
			out.rules.append(dice.draw(pool))
	return out


static func _arena(seed_value: int, number: int, master: bool) -> String:
	var ids: Array = ["dojo"]
	var content := _content()
	if content != null:
		ids = Array(content.arena_ids())
	if master and ids.has("hall"):
		return "hall"
	# Five waves in one place while learning, then two.
	var block := (number - 1) / 5 if number <= 10 else 2 + (number - 11) / 2
	var order := ids.duplicate()
	order.sort()
	var dice := Dice.new(_mix(seed_value, block / order.size(), 211))
	for k in range(order.size() - 1, 0, -1):
		var j := dice.roll(k + 1)
		var held: Variant = order[k]
		order[k] = order[j]
		order[j] = held
	return order[block % order.size()]


## Strength of opponents beyond their skill, straight lines between these waves. Heroes grow with every choice, so
## opponents have to as well, but always inside the same limits.
const POWER_KEYS := ["damage", "defense", "launch", "poise", "rate", "tenacity", "barrier"]
const POWER := [
	[1, -34, -20, 0, 0, 0, 0, 0], [5, -18, -12, 0, 0, 0, 0, 0], [10, -10, -4, 0, 0, 0, 0, 0], [20, -8, -3, 0, 0, 0, 0, 0],
	[30, -2, 2, 0, 0, 0, 0, 0], [40, 10, 8, 0, 2, 0, 0, 0], [50, 22, 16, 0, 6, 0, 0, 0], [60, 32, 22, 4, 10, 2, 4, 0],
	[75, 48, 30, 8, 18, 6, 8, 100], [100, 72, 38, 16, 28, 12, 16, 250], [150, 88, 43, 24, 36, 18, 24, 400],
	[250, 108, 45, 34, 44, 26, 34, 650], [500, 120, 45, 45, 45, 38, 40, 1100]]


static func power(number: int) -> Dictionary:
	var low: Array = POWER[0]
	var high: Array = POWER[-1]
	for row: Array in POWER:
		if row[0] <= number:
			low = row
		if row[0] >= number:
			high = row
			break
	var span: int = maxi(1, high[0] - low[0])
	var out := {}
	for k in POWER_KEYS.size():
		var from: int = low[k + 1]
		out[POWER_KEYS[k]] = from + (int(high[k + 1]) - from) * clampi(number - int(low[0]), 0, span) / span
	return RunMods.clean(out)


static func _sum(into: Dictionary, add: Dictionary) -> Dictionary:
	for key: String in add:
		into[key] = int(into.get(key, 0)) + int(add[key])
	return into


static func _foe(id: String, level: String, stocks: int, number: int) -> Dictionary:
	var rarity := "standard"
	if id == MASTER:
		rarity = "grandmaster"
	elif number > 100:
		rarity = "epic"
	elif number > 60:
		rarity = "rare"
	elif number > 30:
		rarity = "uncommon"
	return {"char": id, "rarity": rarity, "difficulty": level, "stocks": stocks, "mods": power(number), "armed": false, "meter": 0, "boss": false, "epithet": ""}


static func _level(dice: Dice, rank: int, number: int, lead: bool) -> String:
	match rank:
		0:
			return "easy" if number <= 3 else "normal"
		1:
			return "hard" if lead and number >= 8 else "normal"
		2:
			return "hard" if lead or number >= 17 else "normal"
		3:
			return "expert" if lead and number >= 27 else "hard"
		4:
			return "nightmare" if lead and number >= 60 else "expert"
		5:
			return "nightmare" if lead or dice.chance(50) else "expert"
	return "nightmare"


static func _common_wave(out: Dictionary, dice: Dice, rank: int, number: int, heroes: Array) -> void:
	var seats := heroes.size()
	var count := 1
	match rank:
		0:
			count = 2 if number == 4 else 1
		1:
			count = 2 if number in [7, 9] else 1
		2:
			count = 3 if number >= 16 and dice.chance(35) else 2
		3:
			count = 3 if dice.chance(30) else 2
		4:
			count = 3 if dice.chance(45) else 2
		5:
			count = 3 if dice.chance(65) else 2
		6:
			count = 4 if number > 130 and dice.chance(35) else 3
	var theme := ""
	if rank >= 2:
		var pool: Array = THEMES.keys()
		if number < 16:
			for late: String in ["horde", "shadow", "counter", "storm"]:
				pool.erase(late)
		theme = dice.of(pool)
	if theme == "horde":
		count += 1
	count = clampi(count + seats - 1, 1, 4)
	var pool: Array = STUDENTS.duplicate()
	if rank == 1:
		pool.append_array(["kyle", "annemarie", "mason", "natalie"])
	elif rank >= 2:
		pool.append_array(INSTRUCTORS)
	var title := ""
	var pair := _against_two(number)
	var cast: Array = []
	if theme == "mirror":
		cast = heroes.filter(func(id: String) -> bool: return id != MASTER)
	elif rank >= 3 and count >= 2 and dice.chance(45):
		var duo: Array = dice.of(DUOS)
		title = duo[0]
		cast = [duo[1], duo[2]]
	for id: String in cast:
		pool.erase(id)
	while cast.size() < count:
		cast.append(dice.draw(pool))
	for k in count:
		var foe := _foe(cast[k], _level(dice, rank, number, k == 0), 1, number)
		# Three or four at once press harder than their numbers suggest. Each of them is a little less.
		if count >= 3:
			_sum(foe.mods, {"damage": -6 * (count - 2), "defense": -6 * (count - 2)})
		foe.armed = rank == 1 and number in [6, 8, 9] # weapon combinations begin here
		_dress(foe, THEMES.get(theme, []))
		if rank >= 6 or (rank == 5 and k == 0):
			# Unique combinations: each fighter brings something of their own as well.
			foe.epithet = _trait(foe, dice, TRAITS.keys())
		# By now heroes hold several safeguards that return every wave. The leading opponents come back once.
		var returning := 0 if rank < 5 else (1 if number <= 90 else (2 if number <= 200 else 4))
		if seats > 1:
			_sum(foe.mods, pair)
			foe.mods = RunMods.clean(foe.mods)
			returning = [0, 0, 0, 1, 2, 4, 4][rank]
		if (theme != "horde" or (seats > 1 and rank >= 5)) and k < returning:
			foe.stocks = 3 if seats > 1 and rank >= 6 and k == 0 and theme != "horde" else 2
		out.foes.append(foe)
	out.theme = theme
	if title == "":
		title = THEMES[theme][0] if theme != "" else ["First Steps", "Warm-up", "Eager Students", "Two at Once", "", "Armed Practice", "Sparring Pair", "The Armed Senior", "Crossing Staffs"][clampi(number - 1, 0, 8)]
	elif theme != "":
		title += ": " + str(THEMES[theme][0])
	out.title = title


static func _dress(foe: Dictionary, row: Array) -> void:
	if row.is_empty():
		return
	_sum(foe.mods, row[1])
	foe.armed = foe.armed or row[2]
	foe.meter = maxi(foe.meter, row[3])
	foe.mods = RunMods.clean(foe.mods)


static func _trait(foe: Dictionary, dice: Dice, pool: Array) -> String:
	var id: String = dice.draw(pool)
	_dress(foe, TRAITS[id])
	return TRAITS[id][0]


## Two heroes cover each other, and their safeguards count twice. Opponents answer with the strength of a deeper wave.
static func _against_two(number: int) -> Dictionary:
	var out := {}
	if number > 10:
		var now := power(number)
		var deep := power(number * 7 / 4)
		for key: String in deep:
			out[key] = int(deep[key]) - int(now.get(key, 0)) + int({"damage": 6, "defense": 4}.get(key, 0))
	return out


static func _boss_wave(out: Dictionary, dice: Dice, rank: int, number: int, heroes: Array) -> void:
	var seats := heroes.size()
	var pool: Array = INSTRUCTORS.duplicate()
	var lead: String = MASTER if out.grandmaster else dice.draw(pool)
	var level: String = ["normal", "hard", "hard", "hard", "expert", "nightmare", "nightmare"][rank]
	if number in [35, 40] or (rank == 4 and number >= 60):
		level = "expert" if number <= 40 else "nightmare"
	var stocks := 2 if number < 40 else 3
	if number >= 80 and not out.grandmaster:
		stocks = 2 # there are two of them
	var chief := _foe(lead, level, stocks, number)
	chief.boss = true
	var traits: Array = TRAITS.keys()
	var amount := 0 if number < 15 else (1 if number < 45 else (2 if number < 90 else 3))
	if out.grandmaster:
		# He needs no tricks. On his first visits he holds back.
		amount = 0 if number < 75 else 1
		if number < 50:
			_sum(chief.mods, {"damage": -14})
	for k in amount:
		var epithet := _trait(chief, dice, traits)
		if k == 0:
			chief.epithet = epithet
	if number == 5:
		_sum(chief.mods, {"damage": -6})
	chief.mods = RunMods.clean(chief.mods)
	out.foes.append(chief)
	# Company: a second instructor every ten waves from 30 on, two bosses from 80 on, students in between.
	var company: Array[Dictionary] = []
	if number >= 80 or (number >= 30 and number % 10 == 0 and not out.grandmaster):
		var second := _foe(dice.draw(pool), "nightmare" if number >= 80 else "expert", 2 if number >= 80 and not out.grandmaster else 1, number)
		second.boss = number >= 80
		if second.boss:
			second.epithet = _trait(second, dice, traits)
		company.append(second)
	elif number >= 45 and not out.grandmaster:
		company.append(_foe(dice.of(STUDENTS), "expert", 1, number))
	if number > 100 and (dice.chance(60) or number % 10 == 0):
		company.append(_foe(dice.of(STUDENTS), "nightmare", 1, number))
	if seats > 1 and company.size() < 3:
		company.append(_foe(dice.draw(pool) if number >= 20 else dice.of(STUDENTS), level if number >= 20 else "normal", 1, number))
	if seats > 1:
		for foe: Dictionary in [chief] + company:
			_sum(foe.mods, _against_two(number))
			if rank >= 4:
				foe.stocks = maxi(foe.stocks, 3 if foe.boss else 2)
		chief.mods = RunMods.clean(chief.mods)
	for foe in company:
		if company.size() >= 2:
			_sum(foe.mods, {"damage": -6})
		foe.mods = RunMods.clean(foe.mods)
		out.foes.append(foe)
	if out.grandmaster:
		out.title = {25: "Master George Watches", 50: "The Grandmaster's Lesson", 75: "Crimson Authority", 100: "The Hundredth Wave"}.get(number, "The Grandmaster Returns")
	elif number == 5:
		out.title = "First Examiner"
	elif out.foes.filter(func(f: Dictionary) -> bool: return f.boss).size() > 1:
		out.title = "Two Masters"
	elif number % 10 == 0:
		out.title = "Instructor's Trial"
	else:
		out.title = "Boss Wave"


static func rule(id: String) -> Dictionary:
	return {"id": id, "name": RULES[id][0], "text": RULES[id][1]} if RULES.has(id) else {}


# ---------------------------------------------------------------- one fight

static func hero_mods(hero: Dictionary) -> Dictionary:
	return Upgrades.mods(hero.ups, hero.flawless, hero.bosses)


static func stock_cap(hero: Dictionary) -> int:
	return mini(STOCKS_MAX, STOCKS + int(hero_mods(hero).get("stock", 0)))


## Match configuration of the current wave. Heroes take the first slots, opponents follow. {} unless a wave is waiting.
static func config(run: Dictionary, base: Dictionary = {}) -> Dictionary:
	if run.get("phase") != "fight":
		return {}
	var w := wave(run)
	var shared := {}
	for id: String in w.rules:
		_sum(shared, RULES[id][2])
	var weapons: bool = not w.rules.has("empty_hands")
	var players: Array = []
	for i: int in run.heroes.size():
		var hero: Dictionary = run.heroes[i]
		var own := hero_mods(hero)
		var row := {"char": hero.char, "rarity": hero.rarity, "gear": hero.gear.duplicate(), "name": hero.name, "kind": hero.kind,
			"difficulty": hero.difficulty, "team": 1, "local_slot": i if hero.kind == "human" else -1}
		if hero.has("custom"):
			row["custom"] = hero.custom.duplicate(true)
		var start := {"stocks": maxi(1, hero.stocks), "damage": hero.damage, "meter": hero.meter}
		var life := int(own.get("rearm", 0))
		if weapons and (life > 0 or not hero.weapon.is_empty()):
			start["armed"] = true
			start["life"] = life
			if not hero.weapon.is_empty():
				start["durability"] = hero.weapon[0]
				start["durability_max"] = hero.weapon[1]
		row["mods"] = RunMods.clean(_sum(own, shared))
		row["start"] = start
		players.append(row)
	var content := _content()
	for foe: Dictionary in w.foes:
		if players.size() == C.MAX_FIGHTERS:
			break
		var title: String = str(content.character(foe.char).get("name", foe.char)) if content != null else foe.char
		var gear := {}
		players.append({"char": foe.char, "rarity": foe.rarity, "gear": gear, "name": (foe.epithet + " " + title).strip_edges(), "kind": "cpu",
			"difficulty": foe.difficulty, "team": 2, "local_slot": -1, "mods": RunMods.clean(_sum(foe.mods.duplicate(), shared)),
			"start": {"stocks": foe.stocks, "damage": 0, "meter": foe.meter, "armed": foe.armed and weapons}})
	var cfg := base.duplicate(true)
	cfg.merge({"arena": w.arena, "seed": _mix(run.seed, run.wave, 307 + run.attempt), "stocks": STOCKS, "time": SECONDS, "balanced": false, "bonuses": true,
		"weapons": weapons, "weapon_interval": 5 if w.rules.has("weapon_festival") else 15, "ultimates": true, "friendly_fire": false,
		"difficulty": w.foes[0].difficulty, "custom_fighters": true, "no_george": 0, "boss": w.boss, "players": players,
		"endless": {"run": run.id, "wave": run.wave, "attempt": run.attempt, "title": w.title, "boss": w.boss, "rules": w.rules.duplicate()}}, true)
	if not cfg.has("mode"):
		cfg["mode"] = "solo"
	if not cfg.has("match_id") and cfg.mode != "online":
		cfg["match_id"] = "%s-%d-%d" % [run.id, run.wave, run.attempt]
	return cfg


## The outcome of the current wave, read from its finished simulation. {} for any other simulation.
static func report(run: Dictionary, sim: RefCounted) -> Dictionary:
	if run.get("phase") != "fight" or sim == null or sim.S.is_empty() or sim.S[C.H.PHASE] < C.Ph.GAME_SET:
		return {}
	var tag: Variant = sim.cfg.get("endless")
	if not tag is Dictionary or tag.get("run") != run.id or tag.get("wave") != run.wave or tag.get("attempt") != run.attempt:
		return {}
	var S: PackedInt64Array = sim.S
	var seats: int = run.heroes.size()
	var w := wave(run)
	if sim.n != mini(C.MAX_FIGHTERS, seats + w.foes.size()):
		return {}
	var out := {"v": VERSION, "run": run.id, "wave": run.wave, "attempt": run.attempt, "stalled": S[C.H.R1] == 1,
		"ticks": clampi(SECONDS * C.TICK_RATE - S[C.H.TIME_LEFT], 0, SECONDS * C.TICK_RATE), "foes": 0, "bosses": 0, "heroes": []}
	for i: int in sim.n:
		var b: int = C.H.SIZE + i * C.F.SIZE
		if i >= seats:
			if S[b + C.F.STOCKS] == 0:
				out.foes += 1
				out.bosses += int(w.foes[i - seats].boss)
			continue
		var weapon: Array = []
		if not sim.cfg.weapons:
			weapon = run.heroes[i].weapon.duplicate()
		elif S[b + C.F.WEAPON] and S[b + C.F.DURABILITY] > 0:
			weapon = [int(S[b + C.F.DURABILITY]), int(S[b + C.F.DURABILITY_MAX])]
		out.heroes.append({"stocks": clampi(S[b + C.F.STOCKS], 0, STOCKS_MAX), "damage": clampi(S[b + C.F.DAMAGE], 0, 9990), "meter": clampi(S[b + C.F.ULT_METER], 0, C.ULT_MAX),
			"weapon": weapon, "falls": int(S[b + C.F.FALLS]), "kos": int(S[b + C.F.KOS]), "dealt": int(S[b + C.F.DMG_DEALT]),
			"taken": int(S[b + C.F.DMG_TAKEN]), "combo": int(S[b + C.F.MAX_COMBO])})
	out["cleared"] = not out.stalled and S[C.H.WINNER] >= 0 and S[C.H.WINNER] < seats and out.foes == sim.n - seats
	return out


## Applies a wave's outcome once. After a cleared wave the run waits in "pick", after a lost one it is "over".
## A wave that ran into the safety clock is fought again and costs every hero one stock, so no run can stand still.
static func advance(run: Dictionary, result: Dictionary) -> bool:
	if run.get("phase") != "fight" or result.is_empty() or result.get("run") != run.id or result.get("wave") != run.wave or result.get("attempt") != run.attempt:
		return false
	if not result.get("heroes") is Array or result.heroes.size() != run.heroes.size():
		return false
	run.live = 0
	run.stats.ticks = mini(COUNT_LIMIT, run.stats.ticks + result.ticks)
	run.stats.kos = mini(COUNT_LIMIT, run.stats.kos + result.foes)
	run.stats.bosses = mini(COUNT_LIMIT, run.stats.bosses + (result.bosses if result.cleared else 0))
	for i: int in run.heroes.size():
		var hero: Dictionary = run.heroes[i]
		var row: Dictionary = result.heroes[i]
		run.stats.damage = mini(COUNT_LIMIT, run.stats.damage + row.dealt)
		run.stats.combo = maxi(run.stats.combo, row.combo)
		for key: String in ["kos", "dealt", "taken", "falls"]:
			hero[key] = mini(COUNT_LIMIT, hero[key] + row[key])
		hero.combo = maxi(hero.combo, row.combo)
		hero.stocks = mini(row.stocks, STOCKS_MAX)
		hero.damage = row.damage
		hero.meter = row.meter
		hero.weapon = row.weapon.duplicate()
		hero.picked = ""
		hero.rolls = 0
	if result.stalled:
		for hero: Dictionary in run.heroes:
			hero.stocks = maxi(0, hero.stocks - 1)
		run.attempt += 1
		if run.attempt > ATTEMPTS_MAX - 1 or run.heroes.all(func(h: Dictionary) -> bool: return h.stocks == 0):
			run.phase = "over"
		else:
			for hero: Dictionary in run.heroes:
				hero.stocks = maxi(1, hero.stocks)
		return true
	if not result.cleared:
		run.phase = "over"
		return true
	run.cleared = run.wave
	run.phase = "pick"
	var boss: bool = run.wave % 5 == 0
	for i: int in run.heroes.size():
		_recover(run.heroes[i], result.heroes[i], boss)
	return true


static func _recover(hero: Dictionary, row: Dictionary, boss: bool) -> void:
	if row.falls == 0:
		hero.flawless = mini(MAX_WAVE, hero.flawless + 1)
	if boss:
		hero.bosses = mini(MAX_WAVE, hero.bosses + 1)
	var own := hero_mods(hero)
	if hero.stocks == 0:
		# Their partner carried the wave. They return on one stock.
		hero.stocks = 1
		hero.damage = 0
	hero.damage = maxi(0, hero.damage - HEAL - int(own.get("heal", 0)))
	hero.meter = hero.meter * mini(100, RETAIN + int(own.get("retain", 0))) / 100
	if boss:
		hero.stocks = maxi(hero.stocks, mini(stock_cap(hero), hero.stocks + 1))
		hero.rerolls = mini(REROLLS_MAX, hero.rerolls + 1 + int(own.get("favor", 0)))


## The run was left in the middle of a wave. The wave starts over and that costs one stock, or a wound on the last one.
static func interrupted(run: Dictionary) -> bool:
	if run.get("phase") != "fight" or run.live == 0:
		return false
	run.live = 0
	for hero: Dictionary in run.heroes:
		if hero.stocks > 1:
			hero.stocks -= 1
		else:
			hero.damage = mini(1500, hero.damage + 600)
	return true


# ---------------------------------------------------------------- choosing upgrades

static func _ultimate_of(hero: Dictionary) -> String:
	return str(hero.custom.get("ultimate", hero.char)) if hero.has("custom") else hero.char


static func _possible(hero: Dictionary, id: String) -> bool:
	if int(hero.ups.get(id, 0)) >= int(Upgrades.CATALOG[id][3]):
		return false
	var ultimate := _ultimate_of(hero)
	if id == "wide_circle":
		return ultimate not in NO_AREA
	if id == "clean_landing":
		return RunMods.SPENT.has(ultimate)
	return true


## Three different upgrades for one hero: {id, name, rarity, text, category, level, levels, synergy, synergy_text}.
static func offers(run: Dictionary, seat: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if run.get("phase") != "pick" or seat < 0 or seat >= run.heroes.size() or run.heroes[seat].picked != "":
		return out
	var hero: Dictionary = run.heroes[seat]
	var dice := Dice.new(_mix(run.seed, run.wave * 128 + hero.rolls, 401 + seat))
	var own := hero_mods(hero)
	var luck := mini(100, run.wave / 2 + (25 if run.wave % 5 == 0 else 0) + 35 * int(own.get("favor", 0)))
	var pools := {}
	for id: String in Upgrades.CATALOG:
		if _possible(hero, id):
			var rarity: String = Upgrades.CATALOG[id][2]
			if not pools.has(rarity):
				pools[rarity] = []
			pools[rarity].append(id)
	var least := 0
	if run.wave % 5 == 0:
		least = 3 if is_master_wave(run.wave) else 2 # one Rare or better after a boss, one Epic or better after Master George
	for k in OFFERS:
		var id := _draw_upgrade(dice, pools, luck, least if k == 0 else 0)
		if id == "":
			break
		out.append(_card(hero, id))
	for id: String in Upgrades.FALLBACKS:
		if out.size() >= OFFERS:
			break
		out.append(_card(hero, id))
	return out


static func _draw_upgrade(dice: Dice, pools: Dictionary, luck: int, least: int) -> String:
	for floor_rank: int in [least, 0]:
		var total := 0
		var weights: Array[int] = []
		for r in Upgrades.RARITIES.size():
			var w := 0
			if r >= floor_rank and not (pools.get(Upgrades.RARITIES[r], []) as Array).is_empty():
				w = maxi(1, int(RARITY_WEIGHTS[r]) * (100 + int(RARITY_LUCK[r]) * luck / 100))
			weights.append(w)
			total += w
		if total == 0:
			continue
		var at := dice.roll(total)
		for r in weights.size():
			if at < weights[r]:
				return dice.draw(pools[Upgrades.RARITIES[r]])
			at -= weights[r]
	return ""


static func _card(hero: Dictionary, id: String) -> Dictionary:
	var q := Upgrades.find(id)
	var card := {"id": id, "name": q.name, "rarity": q.rarity, "text": q.text, "category": q.category,
		"level": int(hero.ups.get(id, 0)) + 1 if q.levels > 0 else 0, "levels": q.levels, "synergy": "", "synergy_text": ""}
	if q.levels > 0:
		for key in Upgrades.completes(hero.ups, id):
			card.synergy = Upgrades.SYNERGIES[key][0]
			card.synergy_text = Upgrades.SYNERGIES[key][3]
			break
	return card


static func pick(run: Dictionary, seat: int, id: String) -> bool:
	if not offers(run, seat).any(func(card: Dictionary) -> bool: return card.id == id):
		return false
	var hero: Dictionary = run.heroes[seat]
	hero.picked = id
	match id:
		"quiet_rest":
			hero.damage = maxi(0, hero.damage - 600)
		"gathered_spirit":
			hero.meter = C.ULT_MAX
		"clear_mind":
			hero.rerolls = mini(REROLLS_MAX, hero.rerolls + 2)
		_:
			hero.ups[id] = int(hero.ups.get(id, 0)) + 1
			hero.ups = Upgrades.clean(hero.ups) # catalogue order, whatever was picked first
			if id == "another_chance":
				hero.stocks = mini(stock_cap(hero), hero.stocks + 1)
	return true


static func reroll(run: Dictionary, seat: int) -> bool:
	if run.get("phase") != "pick" or seat < 0 or seat >= run.heroes.size():
		return false
	var hero: Dictionary = run.heroes[seat]
	if hero.picked != "" or hero.rerolls <= 0 or hero.rolls >= 99:
		return false
	hero.rerolls -= 1
	hero.rolls += 1
	return true


## The best offer by rarity, for a CPU partner or a player who ran out of time.
static func auto_pick(run: Dictionary, seat: int) -> String:
	var best := ""
	var score := -1
	for card in offers(run, seat):
		var value := Upgrades.RARITIES.find(card.rarity) * 2 + int(card.synergy != "") * 3 + int(card.category in ["offensive", "defensive"])
		if value > score:
			score = value
			best = card.id
	return best if best != "" and pick(run, seat, best) else ""


static func ready(run: Dictionary) -> bool:
	return run.get("phase") == "pick" and run.heroes.all(func(h: Dictionary) -> bool: return h.picked != "")


static func next(run: Dictionary) -> bool:
	if not ready(run):
		return false
	if run.wave >= MAX_WAVE:
		# Keep playing at full strength if the save counter fills up. Rotate the
		# seed and repeat a 50-wave cycle without resetting the paid watermark.
		run.seed = _mix(run.seed, run.wave, 353)
		run.wave -= 50
		run.cleared = run.wave
	run.wave += 1
	run.attempt = 0
	run.live = 0
	run.phase = "fight"
	for hero: Dictionary in run.heroes:
		hero.picked = ""
		hero.rolls = 0
	return true
