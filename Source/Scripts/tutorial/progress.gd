extends RefCounted
## Local tutorial ledger. Completion and the one-time grant share one atomic commit.
## Called only with a successfully completed player lesson, never with network data.

const Book := preload("res://Scripts/tutorial/curriculum.gd")
const COIN_LIMIT := 999_999_999
var _busy := false


func completed(profile: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var tutorial: Variant = profile.get("tutorial", {})
	var list: Variant = tutorial.get("completed", []) if tutorial is Dictionary else []
	if list is Array:
		for id: String in Book.ids():
			if list.has(id):
				out.append(id)
	return out


func resume_index(profile: Dictionary) -> int:
	var done := completed(profile)
	var list := Book.ids()
	for i in list.size():
		if not done.has(list[i]):
			return i
	return 0


func record(save: Node, id: String) -> Dictionary:
	if _busy or save == null or not Book.ids().has(id):
		return {"ok": false, "reason": "invalid"}
	var before: Dictionary = (save.get("profile") as Dictionary).duplicate(true)
	var raw_coins: Variant = before.get("coins", 0)
	if not (raw_coins is int or raw_coins is float) or not is_finite(float(raw_coins)) \
			or float(raw_coins) != floorf(float(raw_coins)) or raw_coins < 0 or raw_coins > COIN_LIMIT:
		return {"ok": false, "reason": "balance"}
	var state: Dictionary = before.get("tutorial", {}).duplicate(true) if before.get("tutorial", {}) is Dictionary else {}
	var done := completed(before)
	var changed := not done.has(id)
	if changed:
		done.append(id)
	var amount := 0
	var grant: bool = done.size() == Book.ids().size() and state.get("rewarded", false) != true
	if grant:
		amount = Book.reward()
		if int(raw_coins) > COIN_LIMIT - amount:
			return {"ok": false, "reason": "balance_limit"}
	if not changed and not grant:
		return {"ok": true, "reward": 0, "already": true}
	_busy = true
	# Retain future/legacy chapter evidence without letting unknown ids satisfy this curriculum.
	var stored: Array = state.get("completed", []).duplicate() if state.get("completed", []) is Array else []
	if not stored.has(id):
		stored.append(id)
	state["completed"] = stored
	if grant:
		state["rewarded"] = true
	var next := before.duplicate(true)
	next["tutorial"] = state
	next["coins"] = int(raw_coins) + amount
	save.set("profile", next)
	var ok: bool = save.call(&"commit")
	if not ok:
		save.set("profile", before)
	_busy = false
	return {"ok": ok, "reward": amount if ok else 0, "reason": "" if ok else "save"}
