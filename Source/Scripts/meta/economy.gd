extends Node
## Coins, match rewards and crates. Coins come from playing only.
##
## A crate is rolled with the operating system's secure random source, and saved before open_crate() returns.
## The animation only shows a result that is already final.

signal coins_changed(balance: int, delta: int)

const Files = preload("res://Scripts/meta/user_files.gd")
const SaveScript = preload("res://Scripts/meta/save.gd")

const DATA := "res://Data/economy.json"
const RARITIES := "res://Data/rarities.json"
const CRATES := "res://Data/crates.json"
const TICKS := 60
## Complete fallback matches the published standard table.
const FALLBACK_TABLE: Array[Dictionary] = [
	{"id": "shattered", "name": "Shattered", "order": 0, "multiplier": 0.65, "chance": 0.5, "color": "#85898e", "color2": "#42474f", "animated": false},
	{"id": "cursed", "name": "Cursed", "order": 1, "multiplier": 0.75, "chance": 1.5, "color": "#8c1c22", "color2": "#3d0a0e", "animated": false},
	{"id": "weakened", "name": "Weakened", "order": 2, "multiplier": 0.85, "chance": 3, "color": "#5b6068", "color2": "#33363b", "animated": false},
	{"id": "worn", "name": "Worn", "order": 3, "multiplier": 0.95, "chance": 5, "color": "#9a7960", "color2": "#544337", "animated": false},
	{"id": "standard", "name": "Standard", "order": 4, "multiplier": 1, "chance": 16.5, "color": "#f2f2f2", "color2": "#b9bcc2", "animated": false},
	{"id": "refined", "name": "Refined", "order": 5, "multiplier": 1.025, "chance": 13.5, "color": "#c3ccd6", "color2": "#7e8a99", "animated": false},
	{"id": "uncommon", "name": "Uncommon", "order": 6, "multiplier": 1.05, "chance": 13, "color": "#3fbf5f", "color2": "#1f7a3a", "animated": false},
	{"id": "enhanced", "name": "Enhanced", "order": 7, "multiplier": 1.075, "chance": 12, "color": "#7fe8bf", "color2": "#2c9c78", "animated": false},
	{"id": "rare", "name": "Rare", "order": 8, "multiplier": 1.1, "chance": 10, "color": "#3d8bff", "color2": "#1c4fae", "animated": false},
	{"id": "elite", "name": "Elite", "order": 9, "multiplier": 1.125, "chance": 8, "color": "#2f5fe0", "color2": "#10277a", "animated": false},
	{"id": "epic", "name": "Epic", "order": 10, "multiplier": 1.15, "chance": 5.5, "color": "#a653ff", "color2": "#5f22a8", "animated": false},
	{"id": "exalted", "name": "Exalted", "order": 11, "multiplier": 1.2, "chance": 4.5, "color": "#b765ff", "color2": "#ffcf5a", "animated": false},
	{"id": "legendary", "name": "Legendary", "order": 12, "multiplier": 1.25, "chance": 3, "color": "#ffbe2e", "color2": "#b87400", "animated": false},
	{"id": "ascendant", "name": "Ascendant", "order": 13, "multiplier": 1.3, "chance": 2, "color": "#ff8a2a", "color2": "#ffd45e", "animated": false},
	{"id": "mythical", "name": "Mythical", "order": 14, "multiplier": 1.35, "chance": 0.9, "color": "#ff3b2f", "color2": "#ffc837", "animated": true},
	{"id": "divine", "name": "Divine", "order": 15, "multiplier": 1.375, "chance": 0.6, "color": "#fff8e6", "color2": "#ffcf5a", "animated": true},
	{"id": "celestial", "name": "Celestial", "order": 16, "multiplier": 1.4, "chance": 0.25, "color": "#e9ffff", "color2": "#45d9f4", "animated": true},
	{"id": "ethereal", "name": "Ethereal", "order": 17, "multiplier": 1.425, "chance": 0.15, "color": "#b9dcff", "color2": "#cdbcff", "animated": true},
	{"id": "transcendent", "name": "Transcendent", "order": 18, "multiplier": 1.45, "chance": 0.1, "color": "#ffd267", "color2": "#b586ff", "animated": true},
]

## Tests can set another Save instance. Null means the autoload.
var save: SaveScript = null
## Overrides today's date in tests.
var today_override := ""

var _config: Dictionary = {}
var _table: Array[Dictionary] = []
## The Grandmaster row. It is not an ordinary tier, so it is never part of _table.
var _grandmaster: Dictionary = {}
var _ranks: Dictionary = {}
var _crate_config: Dictionary = {}
var _catalog: Dictionary = {}
var _busy := false
var _crypto := Crypto.new()
var _pool := PackedByteArray()
var _pool_at := 0
var _pending_refund := 0


func _init() -> void:
	var parsed: Variant = Files.parse(Files.read_text(DATA))
	if parsed is Dictionary:
		_config = parsed
	_table = _load_table()
	var rarities: Variant = Files.parse(Files.read_text(RARITIES))
	if rarities is Dictionary and rarities.get("grandmaster") is Dictionary:
		_grandmaster = rarities["grandmaster"]
	for i: int in _table.size():
		_ranks[str(_table[i]["id"])] = i
	if str(_grandmaster.get("id", "")) != "":
		_ranks[str(_grandmaster["id"])] = _table.size()
	var crates: Variant = Files.parse(Files.read_text(CRATES))
	if crates is Dictionary:
		_crate_config = crates
		for row: Dictionary in _crate_config.get("crates", []):
			_catalog[str(row.get("id", ""))] = row.duplicate(true)


func _ready() -> void:
	if save == null:
		save = get_node("/root/Save")


func coins() -> int:
	var value: Variant = save.profile.get("coins", 0) if save != null else 0
	return int(value) if (value is int or value is float) and is_finite(float(value)) else 0


func crate_price(crate_id: String = "standard") -> int:
	return int((_catalog.get(crate_id, {}) as Dictionary).get("price", 0))


func can_afford_crate(crate_id: String = "standard") -> bool:
	return crate_price(crate_id) > 0 and coins() >= crate_price(crate_id)


# ---- Match rewards ----

## Pays for a finished match, adds it to the statistics and saves. Call it once per match.
## Returns {"coins", "base", "daily_bonus", "won", "paid", "reason", "balance"}.
## reason: "win", "loss", "draw", or why nothing was paid: "mode", "forfeit", "short", "left", "no_contest".
func award_match(result: Dictionary) -> Dictionary:
	var receipt_id := str(result.get("match_id", ""))
	var receipts: Dictionary = save.profile.get("match_awards", {})
	if receipt_id != "" and receipts.has(receipt_id):
		var previous: Dictionary = receipts[receipt_id].duplicate(true)
		previous["replayed"] = true
		return previous
	var mode := str(result.get("mode", ""))
	var slot := int(result.get("local_slot", 0))
	var winner := int(result.get("winner", -1))
	var won := winner >= 0 and winner == slot
	var players: Array = result.get("players", [])
	var winner_team := int(result.get("winner_team", 0))
	if winner_team > 0 and slot >= 0 and slot < players.size():
		won = int(players[slot].get("team", 0)) == winner_team
	var rewards: Dictionary = (_config.get("rewards", {}) as Dictionary).get(mode, {})
	var out := {"coins": 0, "base": 0, "daily_bonus": 0, "won": won, "paid": false, "reason": "mode", "balance": coins()}
	if rewards.is_empty():
		return out
	var how := str(result.get("reason", "stocks"))
	if how == "no_contest":
		out["reason"] = how
		return out
	if _busy or not _valid_balance():
		out["reason"] = "busy" if _busy else "balance"
		return out
	_busy = true
	var before: Dictionary = save.profile.duplicate(true)
	if how == "forfeit" and not won:
		out["reason"] = "forfeit"
	elif how == "disconnect" and not won:
		out["reason"] = "left"
	elif int(result.get("duration_ticks", 0)) < int(_config.get("min_match_seconds", 20)) * TICKS:
		out["reason"] = "short"
	else:
		out["paid"] = true
		out["reason"] = "win" if won else ("draw" if winner < 0 else "loss")
		out["base"] = int(rewards.get("win" if won else "loss", 0))
		if won and _claim_daily():
			out["daily_bonus"] = int(_config.get("first_daily_win", 200))
	# The receipt, coin award, counters and equipment unlock together.
	if is_inside_tree() and save == get_node_or_null("/root/Save") and out.paid:
		var progress := preload("res://Scripts/meta/achievements.gd").stage_match(result, out)
		if not progress.saved:
			save.profile = before
			_busy = false
			return {"coins": 0, "base": 0, "daily_bonus": 0, "won": won, "paid": false, "reason": "save", "balance": coins()}
		out["unlocked"] = progress.unlocked
	save.record_match(result)
	var total := int(out["base"]) + int(out["daily_bonus"])
	out["coins"] = total
	_add(total)
	out["balance"] = coins()
	if receipt_id != "":
		var records := receipts.duplicate(true)
		var sequence := 0
		for id: String in records:
			sequence = maxi(sequence, int(records[id].get("sequence", 0)))
		records[receipt_id] = out.duplicate(true)
		records[receipt_id]["sequence"] = sequence + 1
		# Only a repeat of a recent result can still arrive. A saved file sorts its keys,
		# so the oldest receipt is found by its number and not by its place.
		while records.size() > 100:
			var oldest: String = records.keys()[0]
			for id: String in records:
				if int(records[id].get("sequence", 0)) < int(records[oldest].get("sequence", 0)):
					oldest = id
			records.erase(oldest)
		save.profile["match_awards"] = records
	if not save.commit():
		save.profile = before
		_busy = false
		return {"coins": 0, "base": 0, "daily_bonus": 0, "won": won, "paid": false, "reason": "save", "balance": coins()}
	if total != 0:
		coins_changed.emit(coins(), total)
	_busy = false
	return out


## True when the next paid win today also pays the daily bonus.
func daily_win_available() -> bool:
	var last := str(save.profile["daily_win_date"])
	var now := _today()
	# Turning the clock back does not pay again. A date far ahead means the clock was wrong, so it is ignored.
	return last == "" or now > last or _days(last) - _days(now) > 2


func _claim_daily() -> bool:
	if not daily_win_available():
		return false
	save.profile["daily_win_date"] = _today()
	return true


func _today() -> String:
	return today_override if today_override != "" else Time.get_date_string_from_system()


static func _days(date: String) -> int:
	return int(Time.get_unix_time_from_datetime_string(date + "T00:00:00")) / 86400


func _add(amount: int) -> void:
	save.profile["coins"] = clampi(coins() + amount, 0, SaveScript.COIN_LIMIT)


# ---- Crates ----

func crate_catalog() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row: Dictionary in _catalog.values():
		out.append(row.duplicate(true))
	return out


func token_catalog() -> Dictionary:
	return (_crate_config.get("tokens", {}) as Dictionary).duplicate(true)


func drop_table() -> Array[Dictionary]:
	return _table.duplicate(true)


func is_first_crate() -> bool:
	return save != null and save.profile.get("first_crate_opened", false) != true


func pity_status() -> Dictionary:
	var stored: Variant = save.profile.get("pity", {}) if save != null else {}
	var counters: Dictionary = stored if stored is Dictionary else {}
	var limits: Dictionary = _crate_config.get("pity", {})
	return {"rare": clampi(int(counters.get("rare", 0)), 0, int(limits.get("rare", 10))),
		"epic": clampi(int(counters.get("epic", 0)), 0, int(limits.get("epic", 25))),
		"rare_limit": int(limits.get("rare", 10)), "epic_limit": int(limits.get("epic", 25))}


func duplicate_refund(rarity_id: String, crate_id: String = "standard") -> int:
	var rates: Dictionary = _crate_config.get("duplicate_percent", {})
	var percent := int(rates.get(rarity_id, 10))
	if rarity_id == str(_exclusive().get("rarity", "")):
		percent = int(_exclusive().get("duplicate_percent", 10))
	var price := crate_price(crate_id)
	return clampi(price * clampi(percent, 0, 85) / 100, 0, maxi(0, price - 1))


## A read-only quote is also the transaction intent. Repeat its id to replay, never to buy twice.
## Integer tickets define the exact probability. basis_points is an apportioned 2dp display only.
## Both tables end with an "exclusive" row in crates that can hold Master George. It is one and the same outcome.
func crate_quote(crate_id: String = "standard", options: Dictionary = {}) -> Dictionary:
	if save == null or not _catalog.has(crate_id):
		return {"ok": false, "error": "content"}
	var crate: Dictionary = _catalog[crate_id]
	var characters := _base_characters(crate)
	var rarities := _base_rarities(crate)
	if characters.is_empty() or rarities.is_empty() or crate_price(crate_id) <= 0:
		return {"ok": false, "error": "content"}
	var pity := pity_status()
	var minimum := _tier(str(crate.get("minimum", "shattered")))
	if is_first_crate():
		minimum = maxi(minimum, _tier("standard"))
	if _contains_tier(rarities, _tier("rare")) and int(pity["rare"]) >= int(pity["rare_limit"]):
		minimum = maxi(minimum, _tier("rare"))
	if _contains_tier(rarities, _tier("epic")) and int(pity["epic"]) >= int(pity["epic_limit"]):
		minimum = maxi(minimum, _tier("epic"))
	rarities = _at_least(rarities, minimum)
	var effects: Array[String] = []
	var tokens: Dictionary = _crate_config.get("tokens", {})
	for axis: String in ["character", "rarity"]:
		var token_id := str(options.get(axis + "_token", ""))
		if token_id == "":
			continue
		if not tokens.has(token_id) or str(tokens[token_id].get("axis", "")) != axis:
			return {"ok": false, "error": "token_incompatible"}
		var stock: Variant = save.profile.get("tokens", {})
		if not stock is Dictionary or int(stock.get(token_id, 0)) <= 0:
			return {"ok": false, "error": "token_missing"}
		var token: Dictionary = tokens[token_id]
		var rows := characters if axis == "character" else rarities
		var targets: Array[String] = []
		var effect := str(token.get("effect", ""))
		for row: Dictionary in rows:
			var id := str(row["id"])
			if effect == "target" and id == str(options.get(axis, "")):
				targets.append(id)
			elif effect == "swat" and bool(row.get("swat", false)):
				targets.append(id)
			elif effect == "discovery" and not _owns_character(id):
				targets.append(id)
			elif effect == "protection" and _tier(id) < _tier("standard"):
				targets.append(id)
		if targets.is_empty() or targets.size() == rows.size():
			return {"ok": false, "error": "token_incompatible"}
		for row: Dictionary in rows:
			if str(row["id"]) in targets:
				row["weight"] = 0 if effect == "protection" else int(row["weight"]) * int(token.get("multiplier", 1))
		if effect == "protection":
			effects.append("Protection: no negative rarity outcomes")
		else:
			effects.append("%s: %dx relative weight for %s" % [token["name"], int(token.get("multiplier", 1)), ", ".join(targets)])
	characters = _normalise(characters)
	rarities = _normalise(rarities)
	if characters.is_empty() or rarities.is_empty():
		return {"ok": false, "error": "content"}
	var exclusive := {}
	if crate.get("exclusive", false) == true:
		# Added after the tokens and guarantees, so none of them can change this chance.
		var rule := _exclusive()
		characters = _with_exclusive(characters, {"id": rule["character"], "swat": false}, false)
		rarities = _with_exclusive(rarities, _grandmaster, true)
		exclusive = {"character": rule["character"], "rarity": rule["rarity"],
			"chance": rarities.back()["chance"], "fraction": rarities.back()["fraction"]}
	for row: Dictionary in rarities:
		row["refund"] = duplicate_refund(str(row["id"]), crate_id)
	return {"ok": true, "crate": crate.duplicate(true), "characters": characters, "rarities": rarities,
		"price": crate_price(crate_id), "balance": coins(), "first": is_first_crate(), "pity": pity,
		"minimum": str(rarities.front()["id"]), "token_effects": effects, "exclusive": exclusive,
		"transaction_id": "crate:%d" % (int(save.profile.get("crates_opened", 0)) + 1)}


func character_table(crate_id: String = "standard", options: Dictionary = {}) -> Array[Dictionary]:
	var quote := crate_quote(crate_id, options)
	return _typed_rows(quote.get("characters", []))


func next_crate_table(crate_id: String = "standard", options: Dictionary = {}) -> Array[Dictionary]:
	var quote := crate_quote(crate_id, options)
	return _typed_rows(quote.get("rarities", []))


func crate_preview(length: int, crate_id: String = "standard", options: Dictionary = {}) -> Dictionary:
	var quote := crate_quote(crate_id, options)
	var cards: Array[Dictionary] = []
	if bool(quote.get("ok", false)):
		for i: int in clampi(length, 0, 256):
			cards.append(_roll(quote["characters"], quote["rarities"]))
	quote["cards"] = cards
	if not quote.has("characters"):
		quote["characters"] = []
		quote["rarities"] = []
	return quote


## Commit before animation. Both token consumption and pity belong to the same save transaction.
func open_crate(crate_id: String = "standard", options: Dictionary = {}, transaction_id: String = "") -> Dictionary:
	if _busy:
		return {"ok": false, "error": "busy"}
	if save == null:
		return {"ok": false, "error": "content"}
	var last: Dictionary = save.profile.get("last_crate", {})
	if transaction_id != "" and transaction_id == str(last.get("transaction_id", "")):
		if str(last.get("crate_id", "standard")) != crate_id or last.get("options", {}) != options:
			return {"ok": false, "error": "transaction"}
		return _presentation(last.duplicate(true), {}, true)
	var quote := crate_quote(crate_id, options)
	if not bool(quote.get("ok", false)):
		return quote
	if transaction_id != "" and transaction_id != str(quote["transaction_id"]):
		return {"ok": false, "error": "transaction"}
	if not _valid_balance() or not can_afford_crate(crate_id):
		return {"ok": false, "error": "coins"}
	if int(save.profile.get("crates_opened", 0)) >= SaveScript.COIN_LIMIT:
		return {"ok": false, "error": "transaction"}
	_busy = true
	finish_crate()
	var before: Dictionary = save.profile.duplicate(true)
	var result := _roll(quote["characters"], quote["rarities"])
	var is_new := save.grant(result["char"], result["rarity"])
	if not save.owns(result["char"], result["rarity"]):
		# Never turn a reward the profile cannot hold into a duplicate refund.
		save.profile = before
		_busy = false
		return {"ok": false, "error": "content"}
	var refund := 0 if is_new else duplicate_refund(result["rarity"], crate_id)
	result.merge({"duplicate": not is_new, "refund": refund, "price": quote["price"],
		"crate_id": crate_id, "transaction_id": quote["transaction_id"],
		"first": quote["first"], "options": options.duplicate(true)})
	_add(refund - int(quote["price"]))
	var stock: Dictionary = (save.profile.get("tokens", {}) as Dictionary).duplicate(true)
	for axis: String in ["character", "rarity"]:
		var token_id := str(options.get(axis + "_token", ""))
		if token_id != "":
			stock[token_id] = int(stock[token_id]) - 1
	save.profile["tokens"] = stock
	_update_pity(str(result["rarity"]), _base_rarities(quote["crate"]))
	save.profile["first_crate_opened"] = true
	save.profile["crates_opened"] = int(save.profile.get("crates_opened", 0)) + 1
	save.profile["last_crate"] = result.duplicate(true)
	if not save.commit():
		save.profile = before
		_busy = false
		return {"ok": false, "error": "save"}
	_pending_refund = refund
	coins_changed.emit(coins() - refund, -int(quote["price"]))
	var out := _presentation(result, quote, false)
	_busy = false
	return out


func _presentation(result: Dictionary, quote: Dictionary, replayed: bool) -> Dictionary:
	var layout: Dictionary = _config.get("strip", {})
	var length := clampi(int(layout.get("length", 48)), 8, 96)
	var low := clampi(int(layout.get("stop_min", 38)), 1, length - 2)
	var high := clampi(int(layout.get("stop_max", 42)), low, length - 2)
	var stop := low + _random_below(high - low + 1)
	var strip: Array[Dictionary] = []
	for i: int in length:
		strip.append({"char": result["char"], "rarity": result["rarity"]} if i == stop or replayed else _roll(quote["characters"], quote["rarities"]))
	return {"ok": true, "result": result.duplicate(true), "strip": strip, "stop_index": stop,
		"first": bool(result.get("first", false)), "price": int(result.get("price", 0)), "balance": coins(),
		"crate_id": str(result.get("crate_id", "standard")), "transaction_id": str(result.get("transaction_id", "")), "replayed": replayed}


func finish_crate() -> void:
	if _pending_refund > 0:
		var refund := _pending_refund
		_pending_refund = 0
		coins_changed.emit(coins(), refund)


func _valid_balance() -> bool:
	var value: Variant = save.profile.get("coins", 0)
	return (value is int or value is float) and is_finite(float(value)) and float(value) == floorf(float(value)) and float(value) >= 0.0 and float(value) <= SaveScript.COIN_LIMIT


func _owns_character(id: String) -> bool:
	var inventory: Variant = save.profile.get("inventory", {})
	return inventory is Dictionary and inventory.get(id, []) is Array and not (inventory.get(id, []) as Array).is_empty()


func _base_characters(crate: Dictionary) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var content := get_node_or_null("/root/Content") if is_inside_tree() else null
	var installed: PackedStringArray = content.call("character_ids") if content != null else PackedStringArray()
	for row: Dictionary in _crate_config.get("characters", []):
		if str(crate.get("character_pool", "all")) == "swat" and not bool(row.get("swat", false)):
			continue
		if content != null and not installed.has(str(row["id"])):
			return []
		rows.append(row.duplicate(true))
	if crate.get("exclusive", false) == true:
		var rule := _exclusive()
		if rule.is_empty() or (content != null and not installed.has(str(rule["character"]))):
			return []
	return _normalise(rows)


func _base_rarities(crate: Dictionary) -> Array[Dictionary]:
	var weights: Dictionary = crate.get("rarity_weights", {})
	var rows: Array[Dictionary] = []
	for row: Dictionary in _table:
		var weight := int(weights.get(row["id"], 0))
		if weight > 0 and _tier(str(row["id"])) >= _tier(str(crate.get("minimum", "shattered"))):
			var entry := row.duplicate(true)
			entry["weight"] = weight
			rows.append(entry)
	return _normalise(rows)


## Master George and Grandmaster exist only together. Empty when the data does not describe them completely.
func _exclusive() -> Dictionary:
	var rule: Dictionary = _crate_config.get("exclusive", {})
	var tickets := int(rule.get("tickets", 0))
	if tickets <= 0 or int(rule.get("out_of", 0)) <= tickets or str(rule.get("character", "")) == "" \
			or _grandmaster.is_empty() or str(rule.get("rarity", "")) != str(_grandmaster.get("id", "")):
		return {}
	return rule


## Adds the exclusive outcome at exactly tickets / out_of of all openings.
## Rarities: the lowest eligible tier gives up that share, so every better tier keeps its exact chance.
## Fighters: all of them give it up in proportion.
func _with_exclusive(rows: Array[Dictionary], entry: Dictionary, from_lowest: bool) -> Array[Dictionary]:
	var rule := _exclusive()
	var tickets := int(rule["tickets"])
	var out_of := int(rule["out_of"])
	var total := int(rows.front()["total_weight"])
	var share := total * tickets
	var common := share
	for row: Dictionary in rows:
		row["weight"] = int(row["weight"]) * (out_of if from_lowest else out_of - tickets)
		if from_lowest and share > 0 and int(row["weight"]) > share:
			row["weight"] = int(row["weight"]) - share
			share = 0
		common = _gcd(common, int(row["weight"]))
	var added := entry.duplicate(true)
	added["exclusive"] = true
	added["weight"] = total * tickets
	rows.append(added)
	for row: Dictionary in rows:
		row["weight"] = int(row["weight"]) / common
	return _normalise(rows)


func _update_pity(rarity: String, base: Array[Dictionary]) -> void:
	var status := pity_status()
	var next := {"rare": status["rare"], "epic": status["epic"]}
	for id: String in ["rare", "epic"]:
		if _contains_tier(base, _tier(id)):
			next[id] = 0 if _tier(rarity) >= _tier(id) else mini(int(status[id]) + 1, int(status[id + "_limit"]))
	save.profile["pity"] = next


## The exclusive rarity counts as better than every ordinary tier.
func _tier(id: String) -> int:
	return int(_ranks.get(id, -1))


func _contains_tier(rows: Array[Dictionary], tier: int) -> bool:
	for row: Dictionary in rows:
		if _tier(str(row["id"])) >= tier:
			return true
	return false


func _at_least(rows: Array[Dictionary], tier: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row: Dictionary in rows:
		if _tier(str(row["id"])) >= tier:
			out.append(row.duplicate(true))
	return _normalise(out)


static func _typed_rows(rows: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.assign(rows)
	return out


## The rarity comes first: Grandmaster is always Master George. Any other rarity is shared by all ordinary fighters.
func _roll(characters: Array[Dictionary], rarities: Array[Dictionary]) -> Dictionary:
	var rarity := _roll_id(rarities)
	if rarity == str(_grandmaster.get("id", "")):
		return {"char": str(_exclusive()["character"]), "rarity": rarity}
	return {"char": _roll_id(characters, true), "rarity": rarity}


func _roll_id(table: Array[Dictionary], ordinary_only: bool = false) -> String:
	# The exclusive row is always last.
	var count := table.size()
	if ordinary_only and table.back().get("exclusive", false) == true:
		count -= 1
	var total := int(table.front()["total_weight"])
	if count < table.size():
		total -= int(table.back()["weight"])
	var pick := _random_below(total)
	for i: int in count:
		pick -= int(table[i]["weight"])
		if pick < 0:
			return str(table[i]["id"])
	return str(table[count - 1]["id"])


## An even secure random number from 0 to n - 1.
func _random_below(n: int) -> int:
	if n <= 1:
		return 0
	var limit := 4294967296 - 4294967296 % n
	while true:
		if _pool_at + 4 > _pool.size():
			_pool = _crypto.generate_random_bytes(1024)
			_pool_at = 0
		var value := _pool.decode_u32(_pool_at)
		_pool_at += 4
		if value < limit:
			return value % n
	return 0


## Accepts {"rarities": [..]}, {"rarities": {id: ..}}, {id: ..} or a plain list.
static func _load_table() -> Array[Dictionary]:
	var data: Variant = Files.parse(Files.read_text(RARITIES))
	if data is Dictionary and (data as Dictionary).has("rarities"):
		data = (data as Dictionary)["rarities"]
	var rows: Array[Dictionary] = []
	if data is Dictionary:
		for id: Variant in data:
			if data[id] is Dictionary:
				var row: Dictionary = (data[id] as Dictionary).duplicate()
				row["id"] = str(id)
				rows.append(row)
	elif data is Array:
		for row: Variant in data:
			if row is Dictionary:
				rows.append((row as Dictionary).duplicate())
	var by_id := {}
	for row: Dictionary in rows:
		by_id[str(row.get("id", ""))] = row
	var out: Array[Dictionary] = []
	for base: Dictionary in FALLBACK_TABLE:
		var row: Dictionary = by_id.get(base["id"], {})
		if not (row.get("chance") is float or row.get("chance") is int):
			return _normalise(FALLBACK_TABLE.duplicate(true))
		var merged := base.duplicate()
		merged.merge(row, true)
		out.append(merged)
	return _normalise(out)


## Preserve integer draw tickets exactly; rounded labels sum to 100% by largest remainder.
static func _normalise(rows: Array[Dictionary]) -> Array[Dictionary]:
	var total := 0
	var active: Array[Dictionary] = []
	for row: Dictionary in rows:
		row["weight"] = maxi(0, int(row["weight"])) if row.has("weight") else maxi(0, roundi(float(row["chance"]) * 10000.0))
		if int(row["weight"]) > 0:
			active.append(row)
			total += int(row["weight"])
	if total <= 0 or total > 4294967296:
		return []
	var remaining := 10000
	for row: Dictionary in active:
		var weight := int(row["weight"])
		row["total_weight"] = total
		var gcd := _gcd(weight, total)
		row["fraction"] = "%d/%d" % [weight / gcd, total / gcd]
		row["chance"] = 100.0 * float(weight) / float(total)
		row["basis_points"] = (weight * 10000) / total
		remaining -= int(row["basis_points"])
	if remaining > 0:
		var ranked := active.duplicate()
		ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return (int(a["weight"]) * 10000) % total > (int(b["weight"]) * 10000) % total)
		for i: int in remaining:
			ranked[i]["basis_points"] += 1
	return active


static func _gcd(a: int, b: int) -> int:
	while b != 0:
		var remainder := a % b
		a = b
		b = remainder
	return a
