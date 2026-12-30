extends SceneTree
## Challenge the Grandmaster, the dojo hub and every way to lose a mission, on the real screens.
const Harness = preload("res://Tests/meta/harness.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
const Boss = preload("res://Scripts/story/boss_progress.gd")
const Story = preload("res://Scripts/story/story_progress.gd")
const Custom = preload("res://Scripts/story/custom_fighter.gd")
const Setup = preload("res://Scripts/story/story_setup.gd")
const C = preload("res://Scripts/sim/sim_const.gd")
const MASTER := "mastergeorge"

var t := Harness.new()
var save: Node
var controls: Node
var game: Control


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if not Files.is_temporary():
		t.check(false, "requires throwaway test data")
		t.finish(self)
		return
	save = root.get_node("Save")
	controls = root.get_node("Controls")
	for path: String in ["res://UI/Screens/boss.tscn", "res://UI/Screens/story.tscn", "res://UI/Screens/dojo_hub.tscn", "res://UI/Screens/story_match.tscn"]:
		var node: Node = (load(path) as PackedScene).instantiate()
		# Let _ready adopt the dojo room before freeing its screen.
		root.add_child(node)
		t.check(node.get_script() != null and node.has_method("enter"), "%s opens" % path)
		node.free()
	Custom.save_slot(0, {"base": "gavin", "name": "Student", "moveset": "kaden", "ultimate": "owen", "stats": Custom.preset("Balanced Fighter"), "gear": {}})
	check_records()
	game = load("res://UI/Screens/story_match.tscn").instantiate()
	root.add_child(game)
	await check_modes()
	await check_losses()
	await check_hub()
	game.leave()
	game.queue_free()
	Files.cleanup()
	t.finish(self)


func check_records() -> void:
	var coins: int = save.profile["coins"]
	save.set("_read_only", true)
	var failed := Boss.finish("survival", {"won": true, "ticks": 10800, "damage": 90})
	t.check(not failed["saved"] and Boss.record("survival")["attempts"] == 0 and save.profile["coins"] == coins, "a failed save keeps no record, badge or coins")
	save.set("_read_only", false)
	t.check(not Boss.finish("nothing", {"won": true})["saved"], "an unknown mode is refused")
	var first := Boss.finish("survival", {"won": false, "ticks": 70 * 60, "damage": 40})
	t.check(first["saved"] and first["badges"].size() == 1 and first["coins"] == 500, "lasting a minute earns its badge in a lost fight")
	var again := Boss.finish("survival", {"won": false, "ticks": 65 * 60, "damage": 30})
	t.check(again["badges"].is_empty() and again["coins"] == 0 and again["records"].is_empty(), "a repeated badge pays nothing and a worse run is no record")
	var held := Boss.finish("survival", {"won": true, "ticks": 180 * 60, "damage": 20})
	t.check(held["coins"] == 2000 and Boss.has_badge("held_ground") and held["records"].has("longest_ticks"), "holding out pays once and sets the record")
	save.load_profile()
	var r := Boss.record("survival")
	t.check(r["attempts"] == 3 and r["wins"] == 1 and r["longest_ticks"] == 10800 and r["best_damage"] == 40, "records survive a reload")
	t.check(save.profile["coins"] == coins + 2500, "badge coins survive a reload")
	t.check(Boss.totals()["attempts"] == 3 and Boss.totals()["wins"] == 1, "completion statistics add up")


## Opens the challenge screen like the menu does, then plays the fight it would start.
func check_modes() -> void:
	for mode: Dictionary in Boss.modes():
		var id: String = mode["id"]
		seed(id.hash())
		var before: int = Boss.record(id)["attempts"]
		var board: Control = load("res://UI/Screens/boss.tscn").instantiate()
		root.add_child(board)
		board.enter({"mode": id})
		await process_frame
		t.check(board._name.text == str(mode["title"]).to_upper() and board._coop.visible == (id == "coop") and board.first_focus() != null, "%s: the screen opens on its mode" % id)
		var args: Dictionary = board.fight()
		if id == "coop":
			board._second = "kb2"
			var friends: Dictionary = board.fight()
			board._second = "cpu"
			game.enter(friends)
			var seats: Array = game.view.cfg["players"]
			t.check(seats.size() == 3 and seats[1]["kind"] == "human" and seats[1]["local_slot"] == 1 and seats[2]["char"] == MASTER, "coop: two people share the fight")
			t.check(controls.assigned(0).get("profile") == "kb1" and controls.assigned(1).get("profile") == "kb2", "coop: each has their own side of the keyboard")
			game.leave()
			t.check(controls.assigned(0).get("profile") != "kb1", "coop: one player has the whole keyboard again afterwards")
		board.queue_free()
		game.enter(args)
		var cfg: Dictionary = game.view.cfg
		var foe: Dictionary = cfg["players"][-1]
		t.check(foe["char"] == MASTER and foe["rarity"] == "grandmaster" and cfg["no_george"] == 0 and cfg["boss"] and foe["difficulty"] == mode["difficulty"], "%s: the real Master George, whatever the house rules" % id)
		t.check(cfg["players"][0].has("custom") and game.view.sim.loadouts[0].get("ultimate_id") == "owen", "%s: the student brings their own build" % id)
		var seconds := await drive(id != "survival")
		var after := Boss.record(id)
		var won: bool = game._outcome.get("won") == true
		t.check(game._mode == game.Mode.RESULT and not game._unsaved and after["attempts"] == before + 1, "%s: a real fight is played out and saved (%s, %d s, %d%%)" % [id, "won" if won else "lost", seconds, int(game._outcome["dealt"]) / 10])
		if id == "damage":
			t.check(won == (int(game._outcome["dealt"]) >= 1500) and (seconds >= 90 or game.session.value(0, C.F.STOCKS) == 0), "damage: the clock runs on for the record")
			for dealt: int in [1499, 1500, 3340]:
				game.enter(args)
				var round_session: RefCounted = game.session
				round_session.put(0, C.F.STOCKS, 1)
				round_session.put(0, C.F.DMG_DEALT, dealt)
				await drive(false, true)
				t.check(round_session.value(0, C.F.STOCKS) == 0 and game._outcome.won == (dealt >= 1500), "damage: final stock resolves the score at %d tenths" % dealt)
	t.check(not save.owns(MASTER) and save.owned_rarities(MASTER).is_empty(), "no challenge hands out Master George")


## The student fights like a strong player, or stands still.
func drive(fights: bool, last_stock := false) -> int:
	var view: Node = game.view
	view.set_physics_process(false)
	view.set_process(false)
	game._begin()
	var brain: RefCounted = load("res://Scripts/ai/ai_brain.gd").new()
	brain.setup(0, "nightmare", 77)
	view.input_override = func(_tick: int, sim: RefCounted) -> PackedInt32Array:
		var out := PackedInt32Array()
		out.resize(sim.n)
		out[0] = brain.think(sim) if fights else 0
		for i: int in view._brains:
			out[i] = view._brains[i].think(sim)
		return out
	var ticks := 0
	while not view._done and ticks < 60 * 520:
		if last_stock and view.sim.S[C.H.PHASE] == C.Ph.FIGHT:
			game.session.put(0, C.F.Y, 4000 * C.SUB)
			game.session.put(0, C.F.GROUNDED, 0)
			last_stock = false
		view._physics_process(1.0 / 60.0)
		ticks += 1
	await process_frame
	await process_frame
	return ticks / 60


func check_losses() -> void:
	var coins: int = save.profile["coins"]
	var base: Dictionary = Story.mission("c1m04").duplicate(true)
	# Isolate the clock from the second combat drill in this mission.
	base.erase("stages")
	# The class itself is a cooperative drill. These cases need a partner who spars.
	base.erase("passive")
	var cases := {
		"time": {"kind": "hits", "goal": 90, "seconds": 5},
		"limit": {"kind": "damage", "goal": 900, "limit": 10},
		"stocks": {"kind": "damage", "goal": 900, "stocks": 1, "start_damage": 300, "opponents": [MASTER], "skill": 3},
		"ally": {"kind": "protect", "goal": 170, "stocks": 1, "start_damage": 300, "ally": "noel", "opponents": [MASTER, "owen"], "skill": 3},
	}
	for why: String in cases:
		var mission := base.duplicate(true)
		mission.merge(cases[why], true)
		for attempt in 3:
			# Reproduce the CPU matchups. In Protect either fighter can run
			# out of stocks first, and the two cases have different results.
			seed(why.hash() * 3 + attempt)
			game.enter({"mission": mission, "difficulty": "nightmare" if why != "time" else "easy"})
			await drive(why == "ally")
			if game.session.reason == why:
				break
		t.check(game._outcome.get("won") == false and game.session.reason == why and game._stars == 0, "losing by %s ends the mission without stars (%s)" % [why, game.session.reason])
		t.check(game._primary.text == "Try again" and game._leave.visible, "losing by %s offers another try" % why)
	t.check(save.profile["coins"] == coins and Story.stars("c1m04") == 0, "a loss saves nothing")
	# The final stand has to last its full time.
	var stand := base.duplicate(true)
	stand.merge({"kind": "evaluation", "seconds": 8, "steps": [{"do": "survive", "count": 4}, {"do": "survive", "count": 15}], "opponents": ["noel"]}, true)
	game.enter({"mission": stand, "difficulty": "easy"})
	await drive(false)
	t.check(game._outcome.get("won") == false and game.session.reason == "time", "the bell does not shorten a final stand")
	stand.erase("steps")
	stand.merge({"kind": "survive", "goal": 6, "seconds": 6}, true)
	game.enter({"mission": stand, "difficulty": "easy"})
	await drive(false)
	t.check(game._outcome.get("won") == true, "lasting the whole match wins at the bell")


func check_hub() -> void:
	var missions := Story.missions()
	var seen := {}
	var offered := {}
	for cleared: int in [0, 2, 5, 9, 16, 24, 31, 43, 45, 60, 75, 90, 105, 120, 135, 150, 165, 180]:
		while Story.cleared() < cleared:
			Story.complete(missions[Story.cleared()], 1)
		var hub: Control = load("res://UI/Screens/dojo_hub.tscn").instantiate()
		root.add_child(hub)
		hub.enter({})
		await process_frame
		var cast := [hub._player.char_id, hub._coach.char_id, hub._rival.char_id]
		var repeated := false
		for i: int in hub._visitors.size():
			var visitor: Dictionary = hub._visitors[i]
			repeated = repeated or cast.has(visitor["data"]["char"])
			cast.append(visitor["data"]["char"])
			seen[visitor["data"]["id"]] = true
			hub._foot.x = visitor["x"]
			hub._near = hub._nearest(hub._foot.x)
			hub._use()
			var spoken := 0
			while not hub._talk.is_empty() and hub._talk_line + 1 < hub._talk["lines"].size():
				spoken += 1
				hub._use()
			if hub._talk.is_empty() or hub._near != hub.STOPS.size() + i:
				t.check(false, "%s cannot be talked to" % visitor["data"]["id"])
			offered[str(hub._talk.get("challenge", ""))] = true
			hub.handle_back()
		t.check(not repeated and hub._visitors.size() >= 1, "after %d missions %d visitors train in the hall, nobody twice" % [cleared, hub._visitors.size()])
		if cleared >= 2:
			hub._show_board()
			t.check(hub._board != null and hub.handle_back() and hub._board == null, "challenge archive opens and closes")
		hub.leave()
		hub.queue_free()
		await process_frame
	offered.erase("")
	t.check(seen.size() >= 17, "the visitors change with the campaign (%d met)" % seen.size())
	for extra: Dictionary in Story.extras():
		t.check(Story.unlocked(extra["id"]) and extra["kind"] != "" and Setup.known(extra["kind"]), "%s is open once the campaign is cleared" % extra["title"])
	t.check(offered.size() >= 9, "visitors offer challenges (%s)" % ", ".join(offered.keys()))
