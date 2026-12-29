extends RefCounted
## Challenge the Grandmaster: the four modes, personal records, badges and their one-time rewards.
## Trial claims are separate from the 2.0 badge receipts. The fight, coins, cosmetics and
## achievement dates share one commit. Nothing here grants ownership of Master George.

const Files = preload("res://Scripts/meta/user_files.gd")
const Achievements := preload("res://Scripts/meta/achievements.gd")
const C := preload("res://Scripts/sim/sim_const.gd")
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
	var list := (data().get("badges", []) as Array).duplicate(true)
	for badge: Dictionary in list:
		if Achievements.TRIALS.has(badge.mode):
			badge.reward = Achievements.TRIALS[badge.mode].coins
	return list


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


## Saves one finished fight. run = {won, ticks, damage (percent), run_id}.
## Returns {saved, records: [record names beaten], badges: [badge data], coins}. On a failed save nothing changes.
static func finish(id: String, run: Dictionary, view: Node = null, session: RefCounted = null) -> Dictionary:
	var out := {"saved": false, "records": [], "badges": [], "coins": 0}
	var save := _autoload("Save")
	var challenge := mode(id)
	if save == null or challenge.is_empty():
		return out
	var state := _state()
	var receipt := str(run.get("run_id", ""))
	var receipts: Array = state.receipts if state.get("receipts") is Array else []
	if receipt != "" and receipts.has(receipt):
		out["saved"] = true
		out["replayed"] = true
		return out
	var won: bool = run.get("won") == true
	var ticks := maxi(0, _whole(run.get("ticks")))
	var damage := maxi(0, _whole(run.get("damage")))
	var trial: Dictionary = Achievements.TRIALS.get(id, {})
	if not trial.is_empty():
		if receipt == "" or receipt.length() > 128 or not _verified(challenge, run, view, session):
			return out
		# Automated input is used for replays and developer testing. Record no victory,
		# even as a legacy personal best that could otherwise turn into a later claim.
		if view.input_override.is_valid():
			won = false
	if receipt != "":
		receipts.append(receipt)
		state["receipts"] = receipts.slice(-128)
	var before: Dictionary = save.profile.duplicate(true)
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
		if badge["mode"] != id or not _earned(badge, won, ticks, damage):
			continue
		if not trial.is_empty():
			var claims: Dictionary = state.claims if state.get("claims") is Dictionary else {}
			if claims.get(trial.group) == true:
				continue
			if owned.get(trial.badge) == true:
				badge.reward = int(trial.coins) - int(trial.prior)
			claims[trial.group] = true
			state["claims"] = claims
		elif owned.get(badge["id"]) == true:
			continue
		owned[badge["id"]] = true
		out["badges"].append(badge)
		coins += maxi(0, _whole(badge.get("reward")))
	state["badges"] = owned
	var held := _whole(before.get("coins"))
	if not trial.is_empty() and (held < 0 or held > COIN_LIMIT):
		return {"saved": false, "records": [], "badges": [], "coins": 0}
	var balance := maxi(held, mini(COIN_LIMIT, held + coins))
	save.profile["boss"] = state
	save.profile["coins"] = balance
	if (not trial.is_empty() and coins > 0 and not Achievements.stage_sync().saved) or not save.commit():
		save.profile = before
		return {"saved": false, "records": [], "badges": [], "coins": 0}
	out["saved"] = true
	out["coins"] = balance - held
	if balance != held:
		var economy := _autoload("Economy")
		if economy != null:
			economy.emit_signal("coins_changed", balance, balance - held)
	return out


## Verify the bound referee and the terminal simulation, not a caller-supplied winner alone.
## A clock decision, campaign objective or a forfeit cannot become a trial win.
static func _verified(m: Dictionary, run: Dictionary, view: Node, session: RefCounted) -> bool:
	if not is_instance_valid(view) or not is_instance_valid(session) or view.get("session") != session:
		return false
	if view.get("online") == true:
		# Only a completed, mutually acknowledged two-human trial can use
		# the existing cooperative badge. Never route it to the solo claim.
		return m.id == "coop" and load("res://Scripts/coop/coop_flow.gd").trial_ok(view, session, run)
	if view.get("_done") != true or view.get("online") != false or session.get("sim") == null or view.get("sim") != session.sim:
		return false
	var cfg: Dictionary = view.cfg
	var result: Dictionary = view._result
	var sim: RefCounted = session.sim
	if sim.S[C.H.PHASE] != C.Ph.DONE or result.get("reason") not in ["stocks", "time"] or result.get("winner") != sim.S[C.H.WINNER]:
		return false
	if session.kind != m.kind or not session.steps.is_empty() or session.refill or session.first_ultimate or session.exam:
		return false
	if session.hero_stocks != 0 or session.enemy_stocks != 0 or session.hero_damage != 0 or session.start_damage != 0:
		return false
	if session.fight_ticks <= 0 or run.get("ticks") != session.fight_ticks or run.get("damage") != floori(session.value(0, C.F.DMG_DEALT) / 10.0):
		return false
	var expected := {"mode": "solo", "story": true, "campaign": true, "boss": true, "chapter": 3, "balanced": false,
		"no_george": 0, "bonuses": true, "weapons": true, "ultimates": true, "friendly_fire": false, "local_slot": 0,
		"arena": m.arena, "stocks": m.stocks, "time": m.seconds, "difficulty": m.difficulty, "weapon_interval": 20}
	for field: String in expected:
		if cfg.get(field) != expected[field]:
			return false
	for flag: String in ["training", "testing", "debug", "developer", "replay"]:
		if cfg.get(flag) == true or run.get(flag) == true:
			return false
	var george := 2 if m.id == "coop" else 1
	var players: Array = cfg.players
	if players.size() != george + 1 or sim.n != players.size() or session.enemies != [george]:
		return false
	for i in george:
		var hero: Dictionary = players[i]
		if hero.get("team") != 1 or session.value(i, C.F.TEAM) != 1 or hero.get("kind") not in ["cpu", "human"]:
			return false
		if hero.kind == "human" and hero.get("local_slot") != i:
			return false
		if hero.kind == "cpu" and (i == 0 or hero.get("difficulty") != "expert"):
			return false
		if i == 1 and hero.get("char") == "mastergeorge":
			return false
	var foe: Dictionary = players[george]
	var kit: Dictionary = sim.loadouts[george]
	if foe.get("kind") != "cpu" or foe.get("team") != 2 or session.value(george, C.F.TEAM) != 2 or foe.get("difficulty") != m.difficulty:
		return false
	if foe.get("char") != "mastergeorge" or foe.get("rarity") != "grandmaster" or foe.has("custom") or not foe.gear.is_empty():
		return false
	if kit.id != "mastergeorge" or kit.rarity != "grandmaster" or kit.balanced or not view._brains.has(george):
		return false
	var eliminated: bool = session.value(george, C.F.STOCKS) == 0 and session.value(george, C.F.FALLS) == 3
	var victory: bool = eliminated and sim.is_winner(0) and result.reason == "stocks" and sim.S[C.H.R1] == 0
	return run.get("won") == victory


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
