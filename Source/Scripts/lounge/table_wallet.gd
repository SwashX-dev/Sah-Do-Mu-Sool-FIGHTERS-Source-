extends RefCounted
## Exactly-once local ledger. Only game evidence, never a remote amount, can award coins.
const Rules = preload("res://Scripts/lounge/table_rules.gd")

var save: Object
var _busy := false


func bind(profile_store: Object) -> void:
	save = profile_store


func _profile() -> Dictionary:
	if save == null or not save.get("profile") is Dictionary:
		return {}
	return save.get("profile")


func _ledger() -> Dictionary:
	var lounge: Variant = _profile().get("lounge", {})
	if not lounge is Dictionary:
		return {}
	var ledger: Variant = lounge.get("table_wallet", {})
	return ledger.duplicate(true) if ledger is Dictionary else {}


func _commit(ledger: Dictionary, coins: int) -> Dictionary:
	if _busy or save == null or not save.has_method("commit"):
		return {"ok": false, "error": "save"}
	_busy = true
	var before := _profile().duplicate(true)
	var after := before.duplicate(true)
	var lounge: Dictionary = after.get("lounge", {}) if after.get("lounge", {}) is Dictionary else {}
	lounge["table_wallet"] = ledger
	after["lounge"] = lounge
	after["coins"] = coins
	save.set("profile", after)
	var ok: bool = save.call("commit")
	if not ok:
		save.set("profile", before)
	_busy = false
	return {"ok": ok, "error": "" if ok else "save"}


func balance() -> int:
	var ledger := _ledger()
	if ledger.get("free_play", true):
		return int(ledger.get("practice", Rules.PRACTICE_CHIPS))
	return int(_profile().get("coins", 0))


func spent() -> int:
	return int(_ledger().get("spent", 0))


func active() -> Dictionary:
	var value: Variant = _ledger().get("active", {})
	return value.duplicate(true) if value is Dictionary else {}


func limit() -> int:
	return int(_ledger().get("limit", Rules.DEFAULT_LIMIT))


func free_play() -> bool:
	return _ledger().get("free_play", true) == true


func has_receipt(round_key: String) -> bool:
	return not _receipt(_ledger(), round_key).is_empty()


func session_id() -> String:
	return str(_ledger().get("session", ""))


func open_session(id: String, free_play: bool, limit: int) -> Dictionary:
	if id.is_empty() or id.length() > 80 or limit < Rules.MIN_BET or limit > Rules.MAX_SESSION or not Rules.integer(_profile().get("coins"), 0, Rules.COIN_LIMIT):
		return {"ok": false, "error": "settings"}
	var ledger := _ledger()
	if ledger.get("session", "") == id:
		return {"ok": ledger.get("free_play", true) == free_play, "error": "mode" if ledger.get("free_play", true) != free_play else ""}
	var recovery := recover()
	if not recovery.ok:
		return recovery
	ledger = _ledger()
	ledger.merge({"session": id, "free_play": free_play, "limit": limit, "spent": 0, "practice": Rules.PRACTICE_CHIPS, "active": {}}, true)
	var result := _commit(ledger, int(_profile().get("coins", 0)))
	result["recovered"] = recovery.get("recovered", "")
	return result


func lower_limit(limit: int) -> Dictionary:
	var ledger := _ledger()
	if limit < int(ledger.get("spent", 0)) or limit < Rules.MIN_BET or limit > int(ledger.get("limit", Rules.DEFAULT_LIMIT)):
		return {"ok": false, "error": "limit"}
	ledger["limit"] = limit
	return _commit(ledger, int(_profile().get("coins", 0)))


func reserve(round_key: String, game: String, slot: int, op: String, amount: int, choice: Variant = null) -> Dictionary:
	var ledger := _ledger()
	if game not in Rules.GAMES or slot < 0 or slot >= Rules.MAX_SEATS or round_key.length() > 100 or not round_key.begins_with(session_id() + ":") or op.is_empty() or op.length() > 100 or amount < Rules.MIN_BET or amount > Rules.MAX_BET * 2:
		return {"ok": false, "error": "wager"}
	if _receipt(ledger, round_key).size() > 0:
		return {"ok": false, "error": "settled"}
	var held := active()
	if not held.is_empty() and (held.get("round", "") != round_key or held.get("game", "") != game or int(held.get("slot", -1)) != slot):
		return {"ok": false, "error": "round"}
	if held.get("ops", {}).has(op):
		return {"ok": int(held.ops[op]) == amount, "duplicate": true}
	if balance() < amount:
		return {"ok": false, "error": "coins"}
	if int(ledger.get("spent", 0)) + amount > int(ledger.get("limit", Rules.DEFAULT_LIMIT)):
		return {"ok": false, "error": "limit"}
	if int(held.get("stake", 0)) + amount > Rules.MAX_BET * Rules.MAX_HANDS * 2:
		return {"ok": false, "error": "wager"}
	if held.is_empty():
		held = {"round": round_key, "game": game, "slot": slot, "ops": {}, "stake": 0, "locked": false, "choice": choice}
	held.ops[op] = amount
	held["stake"] = int(held.stake) + amount
	ledger["active"] = held
	ledger["spent"] = int(ledger.get("spent", 0)) + amount
	var coins := int(_profile().get("coins", 0))
	if ledger.get("free_play", true):
		ledger["practice"] = balance() - amount
	else:
		coins -= amount
	return _commit(ledger, coins)


func lock_round(round_key: String) -> Dictionary:
	var ledger := _ledger()
	var held := active()
	if held.get("round", "") != round_key:
		return {"ok": false, "error": "round"}
	if held.get("locked", false):
		return {"ok": true, "duplicate": true}
	held["locked"] = true
	ledger["active"] = held
	return _commit(ledger, int(_profile().get("coins", 0)))


## Service invokes only when all players are still before the draw and the lock barrier failed.
func abort_unstarted(round_key: String) -> Dictionary:
	var ledger := _ledger()
	var held := active()
	if held.is_empty():
		return {"ok": true, "duplicate": true}
	if held.get("round", "") != round_key:
		return {"ok": false, "error": "round"}
	var amount := int(held.get("stake", 0))
	ledger["active"] = {}
	ledger["spent"] = maxi(0, int(ledger.get("spent", 0)) - amount)
	var coins := int(_profile().get("coins", 0))
	if ledger.get("free_play", true):
		ledger["practice"] = balance() + amount
	else:
		coins = mini(Rules.COIN_LIMIT, coins + amount)
	return _commit(ledger, coins)


## Cancels only unstarted stakes, or a single rejected funded command before its acceptance.
func refund(round_key: String, op: String = "") -> Dictionary:
	var ledger := _ledger()
	var held := active()
	if held.is_empty():
		return {"ok": true, "duplicate": true}
	if held.get("round", "") != round_key or (held.get("locked", false) and op.is_empty()):
		return {"ok": false, "error": "locked"}
	var amount := int(held.get("stake", 0))
	if not op.is_empty():
		if not held.ops.has(op):
			return {"ok": true, "duplicate": true}
		amount = int(held.ops[op])
		held.ops.erase(op)
		held["stake"] = int(held.stake) - amount
		ledger["active"] = held if int(held.stake) > 0 else {}
	else:
		ledger["active"] = {}
	ledger["spent"] = maxi(0, int(ledger.get("spent", 0)) - amount)
	var coins := int(_profile().get("coins", 0))
	if ledger.get("free_play", true):
		ledger["practice"] = balance() + amount
	else:
		coins = mini(Rules.COIN_LIMIT, coins + amount)
	return _commit(ledger, coins)


func settle(round_key: String, result: Dictionary) -> Dictionary:
	var ledger := _ledger()
	var receipt := _receipt(ledger, round_key)
	if not receipt.is_empty():
		return {"ok": true, "duplicate": true, "payout": int(receipt.get("payout", 0))}
	var held := active()
	if held.get("round", "") != round_key or not held.get("locked", false) or str(result.get("round_key", "")) != round_key or str(result.get("game", "")) != held.get("game", ""):
		return {"ok": false, "error": "round"}
	if held.game == "roulette":
		var mine: Dictionary = {}
		for row: Variant in result.get("players", []):
			if row is Dictionary and int(row.get("slot", -1)) == int(held.slot):
				mine = row
		if Rules.roulette_bet(mine.get("choice")) != Rules.roulette_bet(held.get("choice")):
			return {"ok": false, "error": "choice"}
	var award := Rules.award_for(result, int(held.slot), int(held.stake))
	if not award.ok:
		return award
	var payout := int(award.payout)
	_append_receipt(ledger, {"round": round_key, "stake": int(held.stake), "payout": payout, "game": held.game, "status": "settled"})
	ledger["active"] = {}
	var coins := int(_profile().get("coins", 0))
	if ledger.get("free_play", true):
		ledger["practice"] = balance() + payout
	else:
		coins = mini(Rules.COIN_LIMIT, coins + payout)
	var committed := _commit(ledger, coins)
	committed.merge(award, false)
	return committed


## On restart/host loss: no draw happened while merely held; a locked stake is already at risk.
func recover() -> Dictionary:
	var ledger := _ledger()
	var held := active()
	if held.is_empty():
		return {"ok": true}
	if not held.get("locked", false):
		var refunded := refund(str(held.get("round", "")))
		refunded["recovered"] = "refunded"
		return refunded
	_append_receipt(ledger, {"round": held.get("round", ""), "stake": int(held.get("stake", 0)), "payout": 0, "game": held.get("game", ""), "status": "forfeit"})
	ledger["active"] = {}
	var result := _commit(ledger, int(_profile().get("coins", 0)))
	result["recovered"] = "forfeit"
	return result


func _receipt(ledger: Dictionary, round_key: String) -> Dictionary:
	for entry: Variant in ledger.get("receipts", []):
		if entry is Dictionary and entry.get("round", "") == round_key:
			return entry
	return {}


func _append_receipt(ledger: Dictionary, receipt: Dictionary) -> void:
	var receipts: Array = ledger.get("receipts", []) if ledger.get("receipts", []) is Array else []
	receipts.append(receipt)
	while receipts.size() > 128:
		receipts.pop_front()
	ledger["receipts"] = receipts
