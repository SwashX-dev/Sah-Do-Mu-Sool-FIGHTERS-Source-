extends RefCounted
## Personal bests, coins and the suspended run. Everything lives in Save.profile.endless and nothing else is written,
## except the coin balance and whatever the achievement service stages in the same save.
##
## One finished wave is one transaction: records, coins, milestones and the stored run are saved together or not at all.
## The receipt is the run id with its highest paid wave, so a repeated call, a resumed run or a copied result pays once.
@warning_ignore_start("integer_division")

const Run := preload("res://Scripts/endless/endless_run.gd")
const Upgrades := preload("res://Scripts/endless/endless_upgrades.gd")
const ACHIEVEMENTS := "res://Scripts/meta/achievements.gd"
const COIN_LIMIT := 999_999_999
const KINDS := ["solo", "coop"]
const FIELDS := ["wave", "ticks", "kos", "damage", "bosses", "combo"]
const RECEIPTS := 32
const HISTORY := 8
## [first wave, coins for a wave, percent paid the 1st, 2nd, 3rd .. time on the same day]
const PAY := [[1, 8, [100, 50, 20, 0]], [6, 14, [100, 50, 20, 10]], [11, 24, [100, 75, 50, 25]], [21, 36, [100, 100, 75, 50]],
	[41, 50, [100]], [76, 70, [100]], [101, 90, [100]]]
const BOSS_FACTOR := 3
const MARK := 5
const MARK_COINS := 20 ## times the wave, once for every new mark


static func _node(id: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(NodePath(id)) if tree != null else null


static func _state() -> Dictionary:
	var save := _node("Save")
	return clean(save.profile.get("endless")) if save != null else clean({})


static func _whole(v: Variant, high: int = COIN_LIMIT) -> int:
	return clampi(int(v), 0, high) if v is int or (v is float and is_finite(v) and absf(v) < 9.0e15) else 0


static func _date(v: Variant) -> String:
	return v if v is String and v.length() == 10 and v.count("-") == 2 and v.replace("-", "").is_valid_int() else ""


static func kind_of(run: Dictionary) -> String:
	return "solo" if run.get("mode") == "solo" else "coop"


## Whitelisted section of the profile. Used on every read, so a damaged or hand-edited file cannot do more than lose a record.
static func clean(raw: Variant) -> Dictionary:
	var source: Dictionary = raw if raw is Dictionary else {}
	var out := {"v": 1}
	for kind: String in KINDS:
		var row: Dictionary = source[kind] if source.get(kind) is Dictionary else {}
		var best := {}
		for key: String in FIELDS + ["runs", "waves", "foes"]:
			best[key] = _whole(row.get(key), Run.MAX_WAVE if key == "wave" else COIN_LIMIT)
		# The run behind the highest wave: who fought it and with what.
		best["char"] = row.char if Run._name_id(row.get("char")) else ""
		best["partner"] = row.partner if Run._name_id(row.get("partner")) else ""
		best["ups"] = Upgrades.clean(row.get("ups"))
		best["date"] = _date(row.get("date"))
		out[kind] = best
	out["mark"] = _whole(source.get("mark"), Run.MAX_WAVE)
	out["paid"] = {}
	if source.get("paid") is Dictionary:
		for id: Variant in source.paid:
			if id is String and not id.is_empty() and id.length() <= 48:
				out.paid[id] = _whole(source.paid[id], Run.MAX_WAVE)
		while out.paid.size() > RECEIPTS:
			out.paid.erase(out.paid.keys()[0])
	var day: Dictionary = source.day if source.get("day") is Dictionary else {}
	out["day"] = {"date": _date(day.get("date")), "waves": {}}
	if day.get("waves") is Dictionary:
		for n: Variant in day.waves:
			if n is String and n.is_valid_int() and int(n) > 0 and int(n) <= Run.MAX_WAVE and out.day.waves.size() < 400:
				out.day.waves[n] = _whole(day.waves[n], 99)
	out["history"] = []
	if source.get("history") is Array:
		for row: Variant in source.history.slice(-HISTORY):
			if row is Dictionary and row.get("kind") in KINDS and Run._name_id(row.get("char")):
				out.history.append({"kind": row.kind, "char": row.char, "wave": _whole(row.get("wave"), Run.MAX_WAVE),
					"ticks": _whole(row.get("ticks")), "kos": _whole(row.get("kos")), "date": _date(row.get("date"))})
	# The run that ended last, so a repeated report never adds a second line to the history.
	out["last"] = str(source.get("last", "")).left(48)
	var saved := Run.clean(source.get("saved"))
	if not saved.is_empty() and saved.mode in ["solo", "partner"] and saved.phase != "over":
		out["saved"] = saved
	return out


# ---------------------------------------------------------------- reading

## {wave (cleared), ticks, kos, damage, bosses, combo, runs, waves, foes, char, partner, ups, date}. Zero means no record yet.
static func best(kind: String) -> Dictionary:
	return _state().get(kind, {})


static func best_wave() -> int:
	var state := _state()
	return maxi(state.solo.wave, state.coop.wave)


## Latest finished runs, newest first.
static func history() -> Array:
	var list: Array = _state().history
	list.reverse()
	return list


static func wave_coins(number: int, times_today: int = 0) -> int:
	var row: Array = PAY[0]
	for band: Array in PAY:
		if number >= int(band[0]):
			row = band
	var share: Array = row[2]
	return int(row[1]) * (BOSS_FACTOR if number % 5 == 0 else 1) * int(share[mini(maxi(0, times_today), share.size() - 1)]) / 100


# ---------------------------------------------------------------- finishing a wave

## Call once after Run.advance, for a cleared, a repeated and a lost wave alike.
## {saved, coins, bonus (part of coins), records: [field names], first: bool, unlocked: [milestones], replayed: bool}.
## If the save fails, the profile is exactly as before and the call can be repeated.
static func commit(run: Dictionary, seat: int, result: Dictionary) -> Dictionary:
	var out := {"saved": false, "coins": 0, "bonus": 0, "records": [], "first": false, "unlocked": [], "replayed": false}
	var save := _node("Save")
	var current := Run.clean(run)
	if save == null or current.is_empty() or seat < 0 or seat >= current.heroes.size() or not _belongs(current, result):
		return out
	var before: Dictionary = save.profile.duplicate(true)
	var held: Variant = before.get("coins", 0)
	if not (held is int or held is float) or not is_finite(float(held)) or held < 0 or held > COIN_LIMIT:
		return out
	var state := _state()
	var number: int = result.wave
	var fresh: bool = not state.paid.has(current.id)
	var paid := int(state.paid.get(current.id, 0))
	var kind := kind_of(current)
	var best_row: Dictionary = state[kind]
	if fresh:
		best_row.runs += 1
	var earned := 0
	if result.cleared and number > paid:
		var economy := _node("Economy")
		var today: String = economy._today() if economy != null else Time.get_date_string_from_system()
		if state.day.date != today:
			state.day = {"date": today, "waves": {}}
		var times := int(state.day.waves.get(str(number), 0))
		earned = wave_coins(number, times)
		state.day.waves[str(number)] = mini(99, times + 1)
		if number % MARK == 0 and number > state.mark:
			# Marks are paid once for good, whoever stood beside the player. Skipped ones cannot exist: waves come in order.
			out.bonus = number * MARK_COINS
			earned += out.bonus
			state.mark = number
		best_row.waves = mini(COIN_LIMIT, best_row.waves + 1)
		best_row.foes = mini(COIN_LIMIT, best_row.foes + int(result.foes))
	elif result.cleared:
		out.replayed = true
	# Re-inserting keeps the newest run last.
	state.paid.erase(current.id)
	state.paid[current.id] = maxi(paid, number if result.cleared else 0)
	while state.paid.size() > RECEIPTS:
		state.paid.erase(state.paid.keys()[0])
	var reached := {"wave": current.cleared, "ticks": current.stats.ticks, "kos": current.stats.kos, "damage": current.stats.damage / 10,
		"bosses": current.stats.bosses, "combo": current.stats.combo}
	for key: String in FIELDS:
		if int(reached[key]) > int(best_row[key]):
			best_row[key] = reached[key]
			out.records.append(key)
	if out.records.has("wave"):
		out.first = true
		var hero: Dictionary = current.heroes[seat]
		best_row.char = hero.char
		best_row.partner = current.heroes[1 - seat].char if current.heroes.size() > 1 else ""
		best_row.ups = hero.ups.duplicate()
		best_row.date = Time.get_date_string_from_system()
	if current.phase == "over":
		if state.last != current.id:
			_remember(state, current, seat)
		if state.has("saved") and state.saved.id == current.id:
			state.erase("saved")
	elif current.mode in ["solo", "partner"]:
		state["saved"] = current
	var balance := mini(COIN_LIMIT, int(held) + earned)
	save.profile["endless"] = state
	save.profile["coins"] = balance
	var staged: Dictionary = load(ACHIEVEMENTS).stage_sync() if result.cleared else {"saved": true, "unlocked": []}
	if staged.get("saved") != true or not save.commit():
		save.profile = before
		return {"saved": false, "coins": 0, "bonus": 0, "records": [], "first": false, "unlocked": [], "replayed": false}
	out.saved = true
	out.coins = balance - int(held)
	var unlocked: Variant = staged.get("unlocked")
	out.unlocked = Array(unlocked) if unlocked is Array or unlocked is PackedStringArray else []
	if out.coins > 0 and _node("Economy") != null:
		_node("Economy").emit_signal("coins_changed", balance, out.coins)
	return out


static func _belongs(run: Dictionary, result: Dictionary) -> bool:
	if result.get("run") != run.id or not result.get("wave") is int or not result.get("cleared") is bool or not result.get("foes") is int:
		return false
	# After `advance` the run still names the wave it has just fought.
	return result.wave == run.wave and (not result.cleared or run.cleared == run.wave)


static func _remember(state: Dictionary, run: Dictionary, seat: int) -> void:
	state.history.append({"kind": kind_of(run), "char": run.heroes[seat].char, "wave": run.cleared, "ticks": run.stats.ticks, "kos": run.stats.kos,
		"date": Time.get_date_string_from_system()})
	state.history = state.history.slice(-HISTORY)
	state.last = run.id


## A run that ends between waves by choice, such as a local one the players leave. Remembered once, pays nothing.
static func retire(run: Dictionary, seat: int = 0) -> bool:
	var current := Run.clean(run)
	var state := _state()
	if current.is_empty() or seat >= current.heroes.size() or current.cleared == 0 or state.last == current.id:
		return false
	var save := _node("Save")
	var before: Variant = save.profile.get("endless", {})
	_remember(state, current, seat)
	if state.has("saved") and state.saved.id == current.id:
		state.erase("saved")
	save.profile["endless"] = state
	if save.commit():
		return true
	save.profile["endless"] = before
	return false


# ---------------------------------------------------------------- suspend and resume

## Stores a solo or CPU-partner run as it is. Coins and records are never part of it.
static func suspend(run: Dictionary) -> bool:
	var current := Run.clean(run)
	if current.is_empty() or current.mode not in ["solo", "partner"] or current.phase == "over":
		return false
	return _write(current)


static func suspended() -> Dictionary:
	return _state().get("saved", {}).duplicate(true)


## Gives up the stored run. Everything it has earned stays.
static func discard() -> bool:
	var state := _state()
	if not state.has("saved"):
		return true
	var save := _node("Save")
	var before: Variant = save.profile.get("endless")
	_remember(state, state.saved, 0)
	state.erase("saved")
	save.profile["endless"] = state
	if save.commit():
		return true
	save.profile["endless"] = before
	return false


static func _write(run: Dictionary) -> bool:
	var save := _node("Save")
	if save == null:
		return false
	var before: Variant = save.profile.get("endless", {})
	var state := _state()
	state["saved"] = run
	save.profile["endless"] = state
	if save.commit():
		return true
	save.profile["endless"] = before
	return false
