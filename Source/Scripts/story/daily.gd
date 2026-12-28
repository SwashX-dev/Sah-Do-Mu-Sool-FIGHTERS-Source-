extends RefCounted
## The daily login bonus: 1,000 coins once per day, with no streak. Kept in Save.profile["daily_login"] as
## {"last": day, "days": [day, ...], "claims": n}, where a day is the number of whole UTC days since 1970.
##
## The day changes at 00:00 UTC, so travel and daylight saving never add or remove a day.
## The claim record and the coins are written in one commit. An interrupted claim saves both or neither.
## Profiles from before this feature have no record and may claim at once.
##
## Offline limit: the day comes from this computer's clock. The same day never pays twice, and a small step
## back does not pay, but a player who changes the clock can still reach other days. Only a server can stop that.
## Save is looked up at run time, so this script compiles without the autoloads.

const REWARD := 1000
const DAY_SECONDS := 86400
const KEY := "daily_login"
## A last claim further ahead than this means the clock was wrong then, so it does not block today.
const CLOCK_SLACK_DAYS := 2
const DAYS_KEPT := 400
## The same limit as Save.COIN_LIMIT.
const COIN_LIMIT := 999_999_999

## Tests may set a UTC time in seconds here. 0 uses the system clock.
static var now_override := 0


static func now() -> int:
	return now_override if now_override > 0 else int(Time.get_unix_time_from_system())


static func today() -> int:
	return floori(float(now()) / DAY_SECONDS)


## True when today's bonus has not been claimed.
static func available() -> bool:
	return _autoload("Save") != null and _open(_record(), today())


## Seconds until the next bonus can be claimed. 0 when one is ready.
static func seconds_left() -> int:
	var record := _record()
	var day := today()
	if _open(record, day):
		return 0
	var next := day + 1
	while not _open(record, next):
		next += 1
	return maxi(0, next * DAY_SECONDS - now())


## Pays today's bonus and saves it. Returns {"ok", "coins", "balance", "reason"}.
## reason: "claimed", "already", "full" (no room for the whole bonus) or "save". Only "claimed" changes the profile.
static func claim() -> Dictionary:
	var save := _autoload("Save")
	if save == null:
		return _result("save", 0)
	var held := _whole(save.profile.get("coins"))
	var record := _record()
	var day := today()
	if not _open(record, day):
		return _result("already", held)
	if held > COIN_LIMIT - REWARD:
		return _result("full", held)
	var before: Dictionary = save.profile.duplicate(true)
	var days: Array = record["days"]
	days.append(day)
	record["days"] = days.slice(maxi(0, days.size() - DAYS_KEPT))
	record["last"] = day
	record["claims"] = _whole(record.get("claims")) + 1
	save.profile[KEY] = record
	save.profile["coins"] = held + REWARD
	if not save.commit():
		save.profile = before
		return _result("save", held)
	var economy := _autoload("Economy")
	if economy != null:
		economy.emit_signal("coins_changed", held + REWARD, REWARD)
	return _result("claimed", held + REWARD)


static func _result(reason: String, balance: int) -> Dictionary:
	var ok := reason == "claimed"
	return {"ok": ok, "coins": REWARD if ok else 0, "balance": balance, "reason": reason}


static func _open(record: Dictionary, day: int) -> bool:
	if (record["days"] as Array).has(day):
		return false
	var last: int = record["last"]
	return day > last or last - day > CLOCK_SLACK_DAYS


## A checked copy of the saved record. Missing or damaged fields read as never claimed.
static func _record() -> Dictionary:
	var save := _autoload("Save")
	var saved: Variant = save.profile.get(KEY) if save != null else null
	var record: Dictionary = (saved as Dictionary).duplicate(true) if saved is Dictionary else {}
	var days: Array = []
	if record.get("days") is Array:
		for value: Variant in record["days"]:
			var day := _whole(value)
			if day > 0 and not days.has(day):
				days.append(day)
	record["days"] = days
	record["last"] = maxi(0, _whole(record.get("last")))
	return record


static func _whole(value: Variant) -> int:
	return int(value) if (value is int or value is float) and is_finite(float(value)) else 0


static func _autoload(node: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null(node) if tree != null else null
