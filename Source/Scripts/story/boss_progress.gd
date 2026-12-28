extends RefCounted
## Challenge the Grandmaster: the four modes, personal records, badges and their one-time rewards.
## Kept in Save.profile["boss"]: records {mode: {...}}, badges {id: true}. A badge is also the receipt for
## its reward, and nothing here ever grants ownership of Master George.

const Files = preload("res://Scripts/meta/user_files.gd")
const DATA := "res://Data/Story/boss.json"
const COIN_LIMIT := 999_999_999

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = Files.parse(Files.read_text(DATA))
		if parsed is Dictionary:
			_data = parsed
		else:
			push_error("Boss challenge data is missing or damaged")
	return _data


static func modes() -> Array:
	return (data().get("modes", []) as Array).duplicate(true)


static func mode(id: String) -> Dictionary:
	for m: Dictionary in modes():
		if m["id"] == id:
			return m
	return {}


static func badges() -> Array:
	return (data().get("badges", []) as Array).duplicate(true)


static func has_badge(id: String) -> bool:
	var owned: Variant = _state().get("badges")
	return owned is Dictionary and (owned as Dictionary).get(id) == true


## {attempts, wins, best_ticks (fastest win), longest_ticks, best_damage (percent)}. Zero means no record yet.
static func record(id: String) -> Dictionary:
	var all: Variant = _state().get("records")
	var saved: Variant = (all as Dictionary).get(id) if all is Dictionary else null
	var out := {}
	for key: String in ["attempts", "wins", "best_ticks", "longest_ticks", "best_damage"]:
		out[key] = maxi(0, _whole((saved as Dictionary).get(key))) if saved is Dictionary else 0
	return out


static func totals() -> Dictionary:
	var out := {"attempts": 0, "wins": 0, "longest_ticks": 0, "best_damage": 0}
	for m: Dictionary in modes():
		var r := record(m["id"])
		out["attempts"] += r["attempts"]
		out["wins"] += r["wins"]
		out["longest_ticks"] = maxi(out["longest_ticks"], r["longest_ticks"])
		out["best_damage"] = maxi(out["best_damage"], r["best_damage"])
	return out


## Saves one finished fight. run = {won, ticks, damage (percent)}.
## Returns {saved, records: [record names beaten], badges: [badge data], coins}. On a failed save nothing changes.
static func finish(id: String, run: Dictionary) -> Dictionary:
	var out := {"saved": false, "records": [], "badges": [], "coins": 0}
	var save := _autoload("Save")
	if save == null or mode(id).is_empty():
		return out
	var before: Dictionary = save.profile.duplicate(true)
	var state := _state()
	var won: bool = run.get("won") == true
	var ticks := maxi(0, _whole(run.get("ticks")))
	var damage := maxi(0, _whole(run.get("damage")))
	var r := record(id)
	r["attempts"] += 1
	r["wins"] += int(won)
	if won and ticks > 0 and (r["best_ticks"] == 0 or ticks < r["best_ticks"]):
		r["best_ticks"] = ticks
		out["records"].append("best_ticks")
	if ticks > r["longest_ticks"]:
		r["longest_ticks"] = ticks
		out["records"].append("longest_ticks")
	if damage > r["best_damage"]:
		r["best_damage"] = damage
		out["records"].append("best_damage")
	var records: Dictionary = state["records"] if state.get("records") is Dictionary else {}
	records[id] = r
	state["records"] = records
	var owned: Dictionary = state["badges"] if state.get("badges") is Dictionary else {}
	var coins := 0
	for badge: Dictionary in badges():
		if owned.get(badge["id"]) == true or badge["mode"] != id or not _earned(badge, won, ticks, damage):
			continue
		owned[badge["id"]] = true
		out["badges"].append(badge)
		coins += maxi(0, _whole(badge.get("reward")))
	state["badges"] = owned
	save.profile["boss"] = state
	var held := _whole(before.get("coins"))
	var balance := maxi(held, mini(COIN_LIMIT, held + coins))
	save.profile["coins"] = balance
	if not save.commit():
		save.profile = before
		return {"saved": false, "records": [], "badges": [], "coins": 0}
	out["saved"] = true
	out["coins"] = balance - held
	if balance != held:
		var economy := _autoload("Economy")
		if economy != null:
			economy.emit_signal("coins_changed", balance, balance - held)
	return out


static func _earned(badge: Dictionary, won: bool, ticks: int, damage: int) -> bool:
	match str(badge.get("needs", "win")):
		"win":
			return won
		"seconds":
			return ticks >= _whole(badge.get("count")) * 60
		"damage":
			return damage >= _whole(badge.get("count"))
	return false


static func _state() -> Dictionary:
	var save := _autoload("Save")
	var state: Variant = save.profile.get("boss") if save != null else null
	return (state as Dictionary).duplicate(true) if state is Dictionary else {}


static func _whole(value: Variant) -> int:
	return int(value) if (value is int or value is float) and is_finite(float(value)) else 0


static func _autoload(node: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(node) if tree != null else null
