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
const TICKS := 60
## The published table. Used only when Data/rarities.json is missing or unreadable.
const FALLBACK_TABLE: Array[Dictionary] = [
	{"id": "cursed", "name": "Cursed", "color": "#8b1a1a", "multiplier": 0.70, "chance": 3.0},
	{"id": "weakened", "name": "Weakened", "color": "#5a5a5f", "multiplier": 0.85, "chance": 7.0},
	{"id": "standard", "name": "Standard", "color": "#ffffff", "multiplier": 1.00, "chance": 65.0},
	{"id": "uncommon", "name": "Uncommon", "color": "#3fbf5f", "multiplier": 1.05, "chance": 12.0},
	{"id": "rare", "name": "Rare", "color": "#3f7ff0", "multiplier": 1.10, "chance": 7.0},
	{"id": "epic", "name": "Epic", "color": "#a04fe0", "multiplier": 1.15, "chance": 4.0},
	{"id": "legendary", "name": "Legendary", "color": "#f0b83a", "multiplier": 1.25, "chance": 1.7},
	{"id": "mythical", "name": "Mythical", "color": "#ff4a2a", "multiplier": 1.35, "chance": 0.3},
]
## Eight equally likely tickets. Noel stays in the starter inventory, never in a crate.
const CHARACTER_WEIGHTS: Array[Dictionary] = [
	{"id": "gavin", "weight": 2},
	{"id": "isaiah", "weight": 2},
	{"id": "logan", "weight": 2},
	{"id": "kyle", "weight": 1},
	{"id": "kaden", "weight": 1},
]

## Tests can set another Save instance. Null means the autoload.
var save: SaveScript = null
## Overrides today's date in tests.
var today_override := ""

var _config: Dictionary = {}
var _table: Array[Dictionary] = []
var _characters: Array[Dictionary] = []
var _crypto := Crypto.new()
var _pool := PackedByteArray()
var _pool_at := 0
var _pending_refund := 0


func _init() -> void:
	var parsed: Variant = Files.parse(Files.read_text(DATA))
	if parsed is Dictionary:
		_config = parsed
	_table = _load_table()
	_characters = _normalise(CHARACTER_WEIGHTS.duplicate(true))


func _ready() -> void:
	if save == null:
		save = get_node("/root/Save")


func coins() -> int:
	return int(save.profile["coins"])


func crate_price() -> int:
	return int(_config.get("crate_price", 200))


func can_afford_crate() -> bool:
	return coins() >= crate_price()


# ---- Match rewards ----

## Pays for a finished match, adds it to the statistics and saves. Call it once per match.
## Returns {"coins", "base", "daily_bonus", "won", "paid", "reason", "balance"}.
## reason: "win", "loss", "draw", or why nothing was paid: "mode", "forfeit", "short", "left", "no_contest".
func award_match(result: Dictionary) -> Dictionary:
	var mode := str(result.get("mode", ""))
	var slot := int(result.get("local_slot", 0))
	var winner := int(result.get("winner", -1))
	var won := winner >= 0 and winner == slot
	var rewards: Dictionary = (_config.get("rewards", {}) as Dictionary).get(mode, {})
	var out := {"coins": 0, "base": 0, "daily_bonus": 0, "won": won, "paid": false, "reason": "mode", "balance": coins()}
	if rewards.is_empty():
		return out
	var how := str(result.get("reason", "stocks"))
	if how == "no_contest":
		out["reason"] = how
		return out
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
	save.record_match(result)
	var total := int(out["base"]) + int(out["daily_bonus"])
	out["coins"] = total
	_add(total)
	out["balance"] = coins()
	save.commit()
	if total != 0:
		coins_changed.emit(coins(), total)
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

## The published chances: [{"id","name","color","multiplier","chance" (percent), ..}], weakest first.
## Every other key of Data/rarities.json is passed on.
func drop_table() -> Array[Dictionary]:
	return _table.duplicate(true)


## The chances of the next crate. The first crate leaves out the ranks below Standard.
func next_crate_table() -> Array[Dictionary]:
	return _first_table() if is_first_crate() else drop_table()


## Both first and subsequent crates use the same fighter odds. If the installation
## is incomplete, refuse the purchase instead of changing the odds or awarding missing content.
func character_table() -> Array[Dictionary]:
	var content := get_node_or_null("/root/Content") if is_inside_tree() else null
	if content != null:
		var installed: PackedStringArray = content.call("character_ids")
		for row: Dictionary in _characters:
			if not installed.has(row["id"]):
				return []
	return _characters.duplicate(true)


## The idle reel and its labels use the same two distributions as a paid spin.
func crate_preview(length: int) -> Dictionary:
	var characters := character_table()
	var rarities := next_crate_table()
	var cards: Array[Dictionary] = []
	if not characters.is_empty() and not rarities.is_empty():
		for i: int in length:
			cards.append(_roll(characters, rarities))
	return {"characters": characters, "rarities": rarities, "cards": cards}


func is_first_crate() -> bool:
	return save.profile["first_crate_opened"] != true


func duplicate_refund(rarity_id: String) -> int:
	return int((_config.get("duplicate_refund", {}) as Dictionary).get(rarity_id, 50))


## Pays, rolls, stores and saves, in that order, then returns what the roulette needs:
## {"ok": true, "result": {"char","rarity","duplicate","refund"}, "strip": [{"char","rarity"}..], "stop_index",
##  "first", "price", "balance"} or {"ok": false, "error": "coins"|"content"|"save"}.
## Each strip entry is an independent roll from the same table. strip[stop_index] is the result.
## A duplicate's refund is already saved. Call finish_crate() at the reveal so coin counters show it.
func open_crate() -> Dictionary:
	finish_crate()
	if not can_afford_crate():
		return {"ok": false, "error": "coins"}
	var characters := character_table()
	var rarities := next_crate_table()
	if characters.is_empty() or rarities.is_empty():
		return {"ok": false, "error": "content"}
	var before: Dictionary = save.profile.duplicate(true)
	var first := is_first_crate()
	var result := _roll(characters, rarities)
	var is_new := save.grant(result["char"], result["rarity"])
	var refund := 0 if is_new else duplicate_refund(result["rarity"])
	result["duplicate"] = not is_new
	result["refund"] = refund
	_add(refund - crate_price())
	save.profile["first_crate_opened"] = true
	save.profile["crates_opened"] = int(save.profile["crates_opened"]) + 1
	save.profile["last_crate"] = result.duplicate()
	if not save.commit():
		save.profile = before
		return {"ok": false, "error": "save"}
	_pending_refund = refund
	coins_changed.emit(coins() - refund, -crate_price())
	var layout: Dictionary = _config.get("strip", {})
	var length := maxi(8, int(layout.get("length", 48)))
	var low := clampi(int(layout.get("stop_min", 38)), 0, length - 1)
	var high := clampi(int(layout.get("stop_max", 42)), low, length - 1)
	var stop := low + _random_below(high - low + 1)
	var strip: Array[Dictionary] = []
	for i: int in length:
		strip.append({"char": result["char"], "rarity": result["rarity"]} if i == stop else _roll(characters, rarities))
	return {
		"ok": true, "result": result, "strip": strip, "stop_index": stop,
		"first": first, "price": crate_price(), "balance": coins(),
	}


## Announces the refund of the last crate through coins_changed. Safe to call at any time.
func finish_crate() -> void:
	if _pending_refund > 0:
		var refund := _pending_refund
		_pending_refund = 0
		coins_changed.emit(coins(), refund)


func _first_table() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row: Dictionary in _table:
		if float(row["multiplier"]) >= 1.0:
			out.append(row.duplicate())
	return _normalise(out)


func _roll(characters: Array[Dictionary], rarities: Array[Dictionary]) -> Dictionary:
	var fighter := _roll_id(characters)
	var rarity := _roll_id(rarities)
	return {"char": fighter, "rarity": rarity}


func _roll_id(table: Array[Dictionary]) -> String:
	var total := 0
	for row: Dictionary in table:
		total += int(row["weight"])
	var pick := _random_below(total)
	for row: Dictionary in table:
		pick -= int(row["weight"])
		if pick < 0:
			return str(row["id"])
	return str(table.back()["id"])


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


## Only integer weights enter a draw. For repeating first-crate fractions, distribute
## leftover hundredths of a percent by largest remainder so the labels sum to 100%.
static func _normalise(rows: Array[Dictionary]) -> Array[Dictionary]:
	var total := 0
	for row: Dictionary in rows:
		row["weight"] = int(row["weight"]) if row.has("weight") else maxi(0, roundi(float(row["chance"]) * 10000.0))
		total += int(row["weight"])
	if total <= 0:
		return []
	var remaining := 10000
	for row: Dictionary in rows:
		row["chance"] = 100.0 * float(row["weight"]) / float(total)
		row["basis_points"] = floori(10000.0 * float(row["weight"]) / float(total))
		remaining -= int(row["basis_points"])
	if remaining > 0:
		var ranked := rows.duplicate()
		ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return (int(a["weight"]) * 10000) % total > (int(b["weight"]) * 10000) % total)
		for i: int in remaining:
			ranked[i]["basis_points"] += 1
	return rows
