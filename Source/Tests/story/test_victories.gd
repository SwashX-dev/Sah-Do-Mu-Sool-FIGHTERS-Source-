extends SceneTree
## Plays every mission to its victory condition: real screen, real MatchView, real opponents, normal difficulty.
## The hero is a saved 44-star custom fighter driven by buttons only (pilot.gd). Every win must then open the next
## mission through the result screen's own save, so the campaign is proven to be completable from start to finish.
##   python qa111.py STORY210 res://Tests/story/test_victories.gd rivals      (chapter 1..12, "beyond", "rivals" or "extras")
const Harness = preload("res://Tests/meta/harness.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
const Story = preload("res://Scripts/story/story_progress.gd")
const Custom = preload("res://Scripts/story/custom_fighter.gd")
const C = preload("res://Scripts/sim/sim_const.gd")
const Pilot = preload("res://Tests/story/pilot.gd")
const ATTEMPTS := 5

var t := Harness.new()
var screen: Control
var draft := {"base": "gavin", "name": "Student", "moveset": "kaden", "ultimate": "owen", "gear": {}}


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
	draft["stats"] = Custom.preset("Balanced Fighter")
	t.check(Custom.save_slot(0, draft), "the student is saved")
	var first := 7 if part == "beyond" else (4 if part == "rivals" else int(part))
	var list: Array = Story.extras() if part == "extras" else Story.missions().filter(func(m: Dictionary) -> bool:
		return (m.chapter >= first and m.chapter <= 6) if part == "rivals" else (m.chapter >= first if part == "beyond" else m.chapter == first))
	t.check(list.size() >= (5 if part == "extras" else (45 if part == "rivals" else 15)), "loaded playable missions")
	for m: Dictionary in Story.missions():
		if part == "extras" or int(m["chapter"]) < first:
			if not Story.complete(m, 1):
				t.check(false, "could not prepare previous save at " + str(m.id))
				Files.cleanup()
				t.finish(self)
				return
	screen = load("res://UI/Screens/story_match.tscn").instantiate()
	root.add_child(screen)
	var save := root.get_node("Save")
	for mission: Dictionary in list:
		await play(mission, save)
		if Story.stars(mission.id) == 0:
			break # Later missions are locked. A cascade of invalid starts hides the original failure.
	if part in ["rivals", "beyond"]:
		save.load_profile()
		if part == "rivals":
			t.check(Story.cleared() == 90 and Story.next_id() == "c7m01", "all three 2.1 chapters persisted through combat")
		else:
			t.check(Story.cleared() == 180 and Story.next_id() == "", "all six 2.2 chapters persisted through combat")
	screen.leave()
	screen.queue_free()
	Files.cleanup()
	print("CLOCK part %s: %d match seconds to clear, %d missions" % [part, clock, list.size()])
	t.finish(self)


func play(mission: Dictionary, save: Node) -> void:
	var id: String = mission["id"]
	var opened := Story.unlocked(id)
	var coins: int = save.profile["coins"]
	var began := Time.get_ticks_msec()
	var tries := 0
	var seconds := 0
	var notes := PackedStringArray()
	# A longer combo wants Kyle's moves, which is one change in the fighter creator.
	var parts: Array = [mission] + mission.get("stages", [])
	var long := parts.any(func(p: Dictionary) -> bool: return p.get("kind") == "combo" and int(p.get("goal", 0)) > 3)
	# Use a legal defensive build when surviving two attackers is the whole objective.
	draft["stats"] = Custom.preset("Defensive Specialist" if mission.kind == "survive" and mission.opponents.size() > 1 else "Balanced Fighter")
	draft["moveset"] = "kyle" if long else "kaden"
	Custom.save_slot(0, draft)
	while tries < ATTEMPTS and Story.stars(id) == 0:
		tries += 1
		# StoryMatch draws the opposing CPUs' seed on entry and retry. Seed both
		# sides independently so a failed run can be reproduced on another host.
		seed(id.hash() * ATTEMPTS + tries)
		if tries == 1:
			screen.enter({"mission": mission, "difficulty": "normal"})
		else:
			screen._primary.pressed.emit()
		seconds = await fight(tries * 101 + id.hash() % 977)
		clock += seconds
		if screen._outcome.get("won") != true:
			notes.append("%s in part %d step %d (%d/%d), match seed %d" % [last_reason, screen._round + 1, last_step + 1, last_amount, last_goal, screen.view.cfg.seed])
	var won: bool = screen._outcome.get("won") == true
	var paid: int = int(save.profile["coins"]) - coins
	var what := "%s %s: %s, attempt %d, %d s, %d stars" % [id, mission["title"], mission["kind"], tries, seconds, Story.stars(id)]
	if not notes.is_empty():
		what += " [lost: %s]" % ", ".join(notes)
	t.check(opened and won and Story.stars(id) >= 1 and paid == int(mission["reward"]) and not screen._unsaved, "%s (%.1f s real)" % [what, (Time.get_ticks_msec() - began) / 1000.0])


var clock := 0 ## match seconds of all attempts
var last_reason := ""
var last_step := 0
var last_amount := 0
var last_goal := 0


## Drives the real view tick by tick until the result panel is up. Returns match seconds.
func fight(seed_value: int) -> int:
	var ticks := 0
	var view: Node = null
	var pilot := Pilot.new()
	while screen._mode != screen.Mode.RESULT and ticks < 60 * 1100:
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
		while not view._done and ticks < 60 * 1100:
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
