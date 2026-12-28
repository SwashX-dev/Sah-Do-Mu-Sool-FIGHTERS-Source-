extends SceneTree
## Plays every mission to its victory condition: real screen, real MatchView, real opponents, normal difficulty.
## The hero is a saved 44-star custom fighter driven by buttons only (pilot.gd). Every win must then open the next
## mission through the result screen's own save, so the campaign is proven to be completable from start to finish.
##   python qa111.py STORY200 res://Tests/story/test_victories.gd 1      (chapter 1, 2, 3 or "extras")
const Harness = preload("res://Tests/meta/harness.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
const Story = preload("res://Scripts/story/story_progress.gd")
const Custom = preload("res://Scripts/story/custom_fighter.gd")
const C = preload("res://Scripts/sim/sim_const.gd")
const Pilot = preload("res://Tests/story/pilot.gd")
const ATTEMPTS := 5

var t := Harness.new()
var screen: Control


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if not Files.is_temporary():
		t.check(false, "requires throwaway test data")
		t.finish(self)
		return
	var part := "1"
	for a in OS.get_cmdline_user_args():
		part = a
	var draft := {"base": "gavin", "name": "Student", "moveset": "kaden", "ultimate": "owen", "stats": Custom.preset("Balanced Fighter"), "gear": {}}
	t.check(Custom.save_slot(0, draft), "the student is saved")
	var list: Array = Story.extras() if part == "extras" else Story.missions().filter(func(m: Dictionary) -> bool: return m["chapter"] == int(part))
	for m: Dictionary in Story.missions():
		if part == "extras" or int(m["chapter"]) < int(part):
			Story.complete(m, 1)
	screen = load("res://UI/Screens/story_match.tscn").instantiate()
	root.add_child(screen)
	var save := root.get_node("Save")
	for mission: Dictionary in list:
		await play(mission, save)
	screen.leave()
	screen.queue_free()
	Files.cleanup()
	t.finish(self)


func play(mission: Dictionary, save: Node) -> void:
	var id: String = mission["id"]
	var opened := Story.unlocked(id)
	var coins: int = save.profile["coins"]
	var began := Time.get_ticks_msec()
	var tries := 0
	var seconds := 0
	var notes := PackedStringArray()
	while tries < ATTEMPTS and Story.stars(id) == 0:
		tries += 1
		if tries == 1:
			screen.enter({"mission": mission, "difficulty": "normal"})
		else:
			screen._restart()
		seconds = await fight(tries * 101 + id.hash() % 977)
		if screen._outcome.get("won") != true:
			notes.append("%s at step %d (%d/%d)" % [last_reason, last_step + 1, last_amount, last_goal])
	var won: bool = screen._outcome.get("won") == true
	var paid: int = int(save.profile["coins"]) - coins
	var what := "%s %s: %s, attempt %d, %d s, %d stars" % [id, mission["title"], mission["kind"], tries, seconds, Story.stars(id)]
	if not notes.is_empty():
		what += " [lost: %s]" % ", ".join(notes)
	t.check(opened and won and Story.stars(id) >= 1 and paid == int(mission["reward"]) and not screen._unsaved, "%s (%.1f s real)" % [what, (Time.get_ticks_msec() - began) / 1000.0])


var last_reason := ""
var last_step := 0
var last_amount := 0
var last_goal := 0


## Drives the real view tick by tick until the result panel is up. Returns match seconds.
func fight(seed_value: int) -> int:
	var ticks := 0
	var view: Node = null
	var pilot := Pilot.new()
	while screen._mode != screen.Mode.RESULT and ticks < 60 * 420:
		if screen.view != view:
			view = screen.view
			view.set_physics_process(false)
			view.set_process(false)
			screen._begin()
			pilot = Pilot.new()
			pilot.setup(screen.session, seed_value)
			var mine := pilot
			var seen := view
			view.input_override = func(_tick: int, sim: RefCounted) -> PackedInt32Array:
				var out := PackedInt32Array()
				out.resize(sim.n)
				out[0] = mine.buttons(sim)
				for i: int in seen._brains:
					out[i] = seen._brains[i].think(sim)
				return out
		while not view._done and ticks < 60 * 420:
			view._physics_process(1.0 / 60.0)
			ticks += 1
			if screen.session.outcome != 0 or screen.session.sim.S[C.H.PHASE] == C.Ph.GAME_SET:
				last_reason = screen.session.reason if screen.session.reason != "" else "match"
				last_step = screen.session.step
				last_amount = screen.session.amount()
				last_goal = screen.session.goal()
		# `finished` is connected deferred.
		await process_frame
	return ticks / 60
