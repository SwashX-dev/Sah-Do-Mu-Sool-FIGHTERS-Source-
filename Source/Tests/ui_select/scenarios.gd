extends RefCounted
## The states that shots.gd photographs.

const C = preload("res://Scripts/sim/sim_const.gd")
const Fixtures = preload("res://Tests/ui_select/fixtures.gd")


func run(t: SceneTree) -> void:
	for id: String in ["select_solo", "select_local", "select_expansion", "select_big", "hud", "crates", "collection", "results"]:
		if t.wants(id):
			await call("_" + id, t)


func _select_solo(t: SceneTree) -> void:
	var s: Control = await t.open("select", {"mode": "solo"})
	await t.wait(0.5)
	s.call("_command", 0, "right")
	await t.wait(1.7)
	await t.shot("select_solo_browse")
	s.call("_command", 0, "accept")
	s.call("_command", 0, "right")
	s.call("_command", 0, "preview")
	await t.wait(0.12)
	await t.shot("select_solo_variant")
	s.call("_command", 0, "accept")
	await t.wait(0.3)
	s.call("_point", 1, 2)
	s.call("_refresh")
	await t.wait(1.7)
	await t.shot("select_solo_opponent")
	s.call("_command", 1, "accept")
	await t.wait(1.4)
	await t.shot("select_solo_arena")


func _select_local(t: SceneTree) -> void:
	var s: Control = await t.open("select", {"mode": "local"})
	await t.wait(0.4)
	await t.shot("select_local_join")
	s.call("_join", "kb1")
	s.call("_join", "pad0")
	s.call("_point", 0, 0)
	s.call("_point", 1, 2)
	s.call("_refresh")
	await t.wait(1.8)
	await t.shot("select_local_locked")


func _select_expansion(t: SceneTree) -> void:
	var s: Control = await t.open("select", {"mode": "solo"})
	var ids: PackedStringArray = t.n("Content").call("character_ids")
	s.call("_point", 0, ids.find("gavin"))
	s.call("_point", 1, ids.find("isaiah"))
	s.call("_refresh")
	await t.wait(1.7)
	await t.shot("select_expansion_gavin_isaiah")
	s.call("_point", 0, ids.find("logan"))
	s.call("_point", 1, ids.find("gavin"))
	s.call("_refresh")
	await t.wait(1.7)
	await t.shot("select_expansion_logan_gavin")
	s.call("_command", 0, "accept")
	s.call("_command", 1, "accept")
	await t.wait(1.3)
	for arena: String in ["courtyard", "falls", "summit"]:
		s.get("_setup").call("apply", {"arena": arena})
		s.call("_on_settings_changed")
		await t.shot("select_expansion_" + arena)


func _select_big(t: SceneTree) -> void:
	var ids: PackedStringArray = t.n("Content").call("character_ids")
	Fixtures.fill(t.n("Content"), maxi(0, 24 - ids.size()))
	var s: Control = await t.open("select", {"mode": "solo"})
	await t.wait(0.4)
	s.call("_command", 0, "down")
	await t.wait(1.7)
	await t.shot("select_big_24")


func _hud(t: SceneTree) -> void:
	var content: Node = t.n("Content")
	var arena: Dictionary = content.call("arena", "dojo")
	for n: int in [2, 4]:
		for c in t.host.get_children():
			c.queue_free()
		var list: Array = []
		for i in n:
			list.append({"name": ["Player0042", "CPU", "Wide Name Test W", "P4"][i], "char": ["kyle", "kaden", "noel", "kyle"][i], "rarity": ["mythical", "standard", "epic", "cursed"][i], "kind": "human", "local_slot": i})
		var cfg := {"seed": 1, "arena": "dojo", "stocks": 3, "time": 420, "balanced": false, "mode": "online", "difficulty": "normal", "players": list}
		var sim: RefCounted = (load("res://Scripts/sim/match_sim.gd") as GDScript).new()
		sim.call("setup", cfg, content.call("loadouts_for", cfg), arena)
		var hud: Control = (load("res://UI/hud/hud.tscn") as PackedScene).instantiate()
		t.host.add_child(hud)
		hud.call("bind", sim, cfg, Fake.new(), 0)
		var idle := PackedInt32Array()
		idle.resize(4)
		for i in 5:
			sim.call("step", idle)
		await t.wait(0.12)
		await t.shot("hud_%d_countdown" % n)
		for i in 220:
			sim.call("step", idle)
		var s: PackedInt64Array = sim.get("S")
		for i in n:
			var o: int = C.H.SIZE + i * C.F.SIZE
			s[o + C.F.DAMAGE] = [1384, 420, 860, 0][i]
			s[o + C.F.STOCKS] = [1, 2, 3, 0][i]
			s[o + C.F.STAMINA] = [640, 150, 1000, 900][i]
			s[o + C.F.CD_N + i % 4] = 90
		sim.set("S", s)
		await t.wait(1.1)
		await t.shot("hud_%d_fight" % n)
		s[C.H.PHASE] = C.Ph.GAME_SET
		sim.set("S", s)
		await t.wait(0.6)
		if n == 2:
			await t.shot("hud_2_gameset")


class Fake:
	extends RefCounted
	func status() -> Dictionary:
		return {"ping": 42, "rollback": 1, "stalled": false, "quality": 3, "desync": false}


func _crates(t: SceneTree) -> void:
	var s: Control = await t.open("crates", {})
	await t.wait(0.4)
	await t.shot("crates_idle")
	s.call("open_crate")
	await t.wait(0.4)
	await t.shot("crates_confirm")
	var app: Node = t.n("App")
	var ask: Control = app.get("_modals")[-1]
	ask.emit_signal(&"answered", true)
	app.call("close_modal", ask)
	await t.wait(0.5)
	await t.shot("crates_opening")
	await t.wait(1.6)
	await t.shot("crates_spin")
	s.call("_skip")
	await t.wait(3.2)
	await t.shot("crates_reveal_real")
	for r: String in ["cursed", "legendary", "mythical"]:
		s.set("_result", {"char": "kyle" if r != "legendary" else "noel", "rarity": r, "duplicate": r == "cursed", "refund": 40})
		s.call("_show_reveal", r, false)
		await t.wait(1.7)
		await t.shot("crates_reveal_" + r)


func _collection(t: SceneTree) -> void:
	var s: Control = await t.open("collection", {"char": "kyle"})
	s.call("first_focus").grab_focus()
	await t.wait(1.5)
	s.call("_pick_variant", "epic")
	await t.wait(0.2)
	await t.shot("collection_stats")
	s.get("_tabs").call("select", 1)
	s.call("_demo")
	await t.wait(0.12)
	await t.shot("collection_moves")
	s.call("_pick", "kaden")
	s.get("_tabs").call("select", 0)
	await t.wait(1.5)
	await t.shot("collection_locked")
	s.call("_pick", "gavin")
	s.call("_pick_variant", "mythical")
	await t.wait(1.5)
	await t.shot("collection_gavin")
	s.call("_pick", "isaiah")
	s.get("_tabs").call("select", 2)
	await t.wait(0.6)
	await t.shot("collection_isaiah_skills")


func _results(t: SceneTree) -> void:
	var res := {"mode": "solo", "winner": 0, "local_slot": 0, "duration_ticks": 9120, "reason": "stocks", "difficulty": "hard", "players": [
		{"name": "Player0042", "char": "kyle", "rarity": "epic", "kos": 3, "falls": 1, "damage": 312, "hits": 58, "max_combo": 6, "stocks": 2},
		{"name": "CPU", "char": "kaden", "rarity": "standard", "kos": 1, "falls": 3, "damage": 184, "hits": 31, "max_combo": 4, "stocks": 0}]}
	await t.open("results", {"result": res, "award": {"coins": 300, "base": 100, "daily_bonus": 200, "won": true, "paid": true, "reason": "win", "balance": 1750}, "cfg": {"mode": "solo"}, "online": false})
	await t.wait(2.2)
	await t.shot("results_solo_win")
	res["mode"] = "online"
	res["winner"] = 1
	var s: Control = await t.open("results", {"result": res, "award": {"coins": 50, "base": 50, "daily_bonus": 0, "won": false, "paid": true, "reason": "loss", "balance": 1500}, "cfg": {"mode": "online"}, "online": true})
	s.call("_on_rematch")
	s.call("_on_votes", [true, true])
	await t.wait(2.0)
	await t.shot("results_online_loss")
