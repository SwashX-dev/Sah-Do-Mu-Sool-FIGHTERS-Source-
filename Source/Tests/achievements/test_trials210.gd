extends SceneTree
## End-to-end trial receipts in the real match view. Only the blast-zone positions are
## controlled to finish the fights quickly. No normal profile or network room is used.

const Harness := preload("res://Tests/meta/harness.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const Boss := preload("res://Scripts/story/boss_progress.gd")
const Achievements := preload("res://Scripts/meta/achievements.gd")
const Exclusive := preload("res://Scripts/meta/exclusive.gd")
const Setup := preload("res://Scripts/story/story_setup.gd")
const Session := preload("res://Scripts/story/story_session.gd")
const C := preload("res://Scripts/sim/sim_const.gd")

var t := Harness.new()
var save: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if not Files.is_temporary():
		t.check(false, "Temporary data required")
		t.finish(self)
		return
	save = root.get_node("Save")
	var balance: int = save.profile.coins
	t.check(not Boss.finish("duel", {"won": true, "ticks": 12000, "damage": 330, "run_id": "fake"}).saved, "A caller-supplied win flag is insufficient")
	await _trial("duel", false)
	t.check(save.profile.coins == balance + 50000 and not Achievements.is_unlocked("coop"), "Solo pays exactly 50,000 and leaves co-op open")
	await _trial("coop", true)
	t.check(save.profile.coins == balance + 75000, "Two local humans share a single profile and co-op receipt")
	await _trial("coop", false, true)
	t.check(save.profile.coins == balance + 75000 and not save.owns("mastergeorge"), "The dojo partner cannot earn a second payment or award George")
	Files.cleanup()
	t.finish(self)


func _trial(id: String, friend: bool, repeat := false) -> void:
	var board: Control = load("res://UI/Screens/boss.tscn").instantiate()
	root.add_child(board)
	board.enter({"mode": id})
	board._second = "kb2" if friend else "cpu"
	await process_frame
	var args: Dictionary = board.fight()
	var cfg := Setup.config(root.get_node("Content"), args.mission, args.fighters, args.difficulty, 0, 127)
	var session := Session.new()
	Setup.referee(session, args.mission, cfg)
	board.queue_free()
	var view: Node = load("res://Scripts/match/match_view.tscn").instantiate()
	view.setup(cfg, session)
	root.add_child(view)
	view.set_physics_process(false)
	view.set_process(false)
	var run := {"run_id": id + ("_friend" if friend else "_cpu"), "won": true, "ticks": 1, "damage": 0}
	t.check(not Boss.finish(id, run, view, session).saved, id + " rejects an unfinished trial")
	var george: int = session.enemies[0]
	for tick in 1800:
		if view._done:
			break
		if view.sim.S[C.H.PHASE] == C.Ph.FIGHT and session.value(george, C.F.STATE) not in [C.St.KO, C.St.RESPAWN]:
			session.put(george, C.F.Y, 4000 * C.SUB)
			session.put(george, C.F.GROUNDED, 0)
		view._physics_process(1.0 / 60.0)
	t.check(view._done and session.value(george, C.F.FALLS) == 3 and view.sim.is_winner(0), id + " reaches three stock eliminations through MatchSim")
	run.ticks = session.fight_ticks
	run.damage = floori(session.value(0, C.F.DMG_DEALT) / 10.0)
	var group := "solo" if id == "duel" else "coop"
	var original: Dictionary = save.profile.duplicate(true)
	var bad := {"mode": "training", "boss": false, "difficulty": "easy", "balanced": true, "weapons": false,
		"stocks": 1, "no_george": 1, "ultimates": false, "time": 300, "testing": true}
	for field: String in bad:
		var old: Variant = cfg.get(field)
		cfg[field] = bad[field]
		t.check(not Boss.finish(id, run, view, session).saved, id + " rejects altered " + field)
		if old == null:
			cfg.erase(field)
		else:
			cfg[field] = old
	for reason: String in ["disconnect", "forfeit", "no_contest", "time"]:
		view._result.reason = reason
		t.check(not Boss.finish(id, run, view, session).saved, id + " rejects " + reason)
	view._result.reason = "stocks"
	cfg.players[george].difficulty = "normal"
	t.check(not Boss.finish(id, run, view, session).saved, id + " refuses a weakened opponent")
	cfg.players[george].difficulty = "nightmare"
	session.put(george, C.F.FALLS, 2)
	t.check(not Boss.finish(id, run, view, session).saved, id + " rejects a missing knockout")
	session.put(george, C.F.FALLS, 3)
	t.check(save.profile == original, id + " invalid attempts leave the entire profile unchanged")
	if not repeat:
		save.set_meta(&"shop_busy", true)
		t.check(not Boss.finish(id, run, view, session).saved and save.profile == original, id + " item failure rolls back badges and coins")
		save.remove_meta(&"shop_busy")
		save.set("_read_only", true)
		t.check(not Boss.finish(id, run, view, session).saved and save.profile == original, id + " disk failure rolls back items, achievements and records")
		save.set("_read_only", false)
	var gain := Boss.finish(id, run, view, session)
	t.check(gain.saved and gain.coins == (0 if repeat else (50000 if id == "duel" else 25000)), id + " pays only on the first valid win")
	t.check(gain.badges.size() == (0 if repeat else 1) and Boss.record(id).wins == (2 if repeat else 1), id + " records are separate from receipts")
	save.load_profile()
	var after: Dictionary = save.profile.duplicate(true)
	var replay := Boss.finish(id, run, view, session)
	t.check(replay.get("replayed") == true and replay.coins == 0 and save.profile == after, id + " repeated callback after reload changes nothing")
	t.check(Achievements.is_unlocked(group), id + " achievement persists")
	for key: String in Exclusive.items_for(group):
		t.check(Exclusive.owns(key), "Persisted " + key)
	view.queue_free()
	await process_frame
