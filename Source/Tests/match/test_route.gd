extends SceneTree
## The real way through the game: custom battle with six CPU fighters, teams, results, rematch, pause and
## training, all through the App router. Headless it only checks. With a window it also saves pictures.
## Arguments: arena=palace out=<folder>

const C := preload("res://Scripts/sim/sim_const.gd")
const SIX: Array[String] = ["kyle", "isaiah", "noel", "logan", "kaden", "gavin"]

var failed := 0
var app: Node
var arena := "palace"
var out := ""


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failed += 1


func _initialize() -> void:
	_run.call_deferred()


func idle() -> void:
	await process_frame
	while bool(app.get("_busy")) or (app.get("_wipe") as Control).visible:
		await process_frame


func match_ready() -> void:
	var limit := Time.get_ticks_msec() + 30000
	while app.get("match_view") == null and Time.get_ticks_msec() < limit:
		await process_frame
	if app.get("match_view") == null:
		check(false, "the match opens")
		quit(1)
	await idle()


func shot(id: String) -> void:
	if out == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(id + ".png"))


## Plays quickly. Stops at the end of the match, after some ticks, or at the first moment that fits.
func play(ticks: int, until := Callable()) -> int:
	var done := 0
	while done < ticks and is_instance_valid(app.get("match_view")) and not bool(app.get("_match_over")):
		var view: Node = app.get("match_view")
		for i in 12:
			view.call("_physics_process", 1.0 / 60.0)
			done += 1
			if bool(app.get("_match_over")) or (until.is_valid() and bool(until.call(view.get("sim")))):
				return done
		await process_frame
	return done


func roster(human: bool) -> Array:
	var list: Array = []
	for i in 6:
		list.append({"name": "CPU %d" % (i + 1), "kind": "cpu", "char": SIX[i], "rarity": ["standard", "epic", "rare", "standard", "mythical", "legendary"][i], "difficulty": "hard", "team": 0, "gear": {}})
	if human:
		list[0].merge({"name": "Player 1", "kind": "human", "device": "kb1", "input": {"type": "keyboard", "profile": "kb1"}}, true)
	return list


func battle(formation: String, human: bool) -> void:
	await app.call("goto", &"battle", {"config": {"players": roster(human), "arena": arena, "stocks": 2, "time": 180}})
	await idle()
	var s: Control = app.get("screen")
	s.call("_set_formation", formation)
	check((s.get("players") as Array).size() == 6, "%s keeps six fighters" % formation)
	if human:
		s.call("_start")
	else:
		# The screen itself always wants a local player, so only the last step is replaced here.
		s.call("_start")
		check(app.get("match_view") == null and not bool(app.get("_busy")), "a custom match needs a local player")
		var cfg: Dictionary = s.call("build_config")
		app.call("start_match", cfg)
	await match_ready()


func _run() -> void:
	await process_frame
	for a in OS.get_cmdline_user_args():
		if a.begins_with("arena="):
			arena = a.trim_prefix("arena=")
		elif a.begins_with("out="):
			out = a.trim_prefix("out=")
			DirAccess.make_dir_recursive_absolute(out)
	app = root.get_node("/root/App")
	app.set_meta(&"hold_boot", true)
	root.get_node("/root/Settings").set_process(false)
	root.mode = Window.MODE_WINDOWED
	root.borderless = true
	root.position = Vector2i.ZERO
	root.size = Vector2i(1920, 1080)
	root.get_node("/root/Save").get("profile")["username"] = "Tester"
	root.add_child((load("res://UI/Main.tscn") as PackedScene).instantiate())
	await idle()

	# Everybody against everybody, all computer controlled.
	await battle("ffa6", false)
	var view: Node = app.get("match_view")
	check(view.get("sim").S[C.H.SIZE + 5 * C.F.SIZE + C.F.STOCKS] == 2, "six fighters are in the match")
	await play(700)
	await shot("hud_six")
	await play(60 * 200)
	await idle()
	check(app.get("current") == &"results", "the six-fighter match ends on the results screen")
	var data: RefCounted = app.get("screen").get("_data")
	check((data.get("players") as Array).size() == 6 and not (data.get("mvps") as Array).is_empty(), "results show six fighters and an MVP")
	await create_timer(2.2).timeout
	await shot("results_six")

	# The rematch keeps the same six fighters.
	app.get("screen").call("_on_rematch")
	await match_ready()
	var again: Array = app.get("match_cfg")["players"]
	check(again.size() == 6 and again.all(func(p: Dictionary) -> bool: return SIX.has(p["char"])), "a rematch starts with the same fighters")
	await play(300)

	# Teams, with a person in the first seat.
	await app.call("quit_match")
	await idle()
	check(app.get("current") == &"battle", "leaving a custom battle returns to its setup")
	await battle("3v3", true)
	await play(500)
	await shot("hud_teams")
	app.call("open_pause")
	await create_timer(0.5).timeout
	check(bool(app.get("match_view").get("paused")) and app.get("_pause") != null, "pause stops the match")
	var tick: int = app.get("match_view").get("sim").S[C.H.TICK]
	await create_timer(0.3).timeout
	check(app.get("match_view").get("sim").S[C.H.TICK] == tick, "nothing moves while paused")
	await shot("pause")
	app.call("close_pause")
	await process_frame
	check(not bool(app.get("match_view").get("paused")), "resume continues the match")
	var before: Node = app.get("match_view")
	await app.call("restart_match")
	await idle()
	check(app.get("match_view") != null and app.get("match_view") != before and app.get("match_view").get("sim").S[C.H.TICK] < 200, "restart begins a new match")
	await play(60 * 200)
	await idle()
	var team: RefCounted = app.get("screen").get("_data")
	check(app.get("current") == &"results" and (int(team.get("winner_team")) > 0 or (team.get("winners") as Array).is_empty()), "the team match ends with a team result")
	await create_timer(2.2).timeout
	await shot("results_teams")

	# Two fighters and training.
	await app.call("start_match", {"seed": 9, "arena": "blossoms", "stocks": 3, "time": 420, "mode": "solo", "difficulty": "hard", "players": [
		{"name": "Tester", "kind": "cpu", "char": "noel", "rarity": "standard", "local_slot": 0, "difficulty": "hard"}, {"name": "CPU", "kind": "cpu", "char": "kyle", "rarity": "epic", "local_slot": 1, "difficulty": "hard"}]})
	await idle()
	await play(900)
	await shot("hud_two")
	await app.call("quit_match")
	await idle()
	await app.call("start_match", {"seed": 9, "arena": "dojo", "stocks": 3, "time": 0, "mode": "training", "difficulty": "normal", "players": [
		{"name": "Tester", "kind": "human", "char": "kaden", "rarity": "standard", "local_slot": 0}, {"name": "CPU", "kind": "cpu", "char": "gavin", "rarity": "standard", "local_slot": 1}]})
	await idle()
	app.call("set_training_option", "dummy", "jump")
	app.call("set_training_option", "hitboxes", true)
	await play(400)
	check(app.get("current") == &"match" and not bool(app.get("_match_over")), "training keeps running")
	await shot("training_match")
	app.call("open_pause")
	await create_timer(0.4).timeout
	app.get("_pause").call("_open_training")
	await create_timer(0.4).timeout
	await shot("pause_training")
	await app.call("quit_match")
	await idle()
	check(app.get("match_view") == null and not paused, "leaving training cleans up")
	print("%s: route" % ("PASS" if failed == 0 else "FAIL"))
	quit(1 if failed > 0 else 0)
