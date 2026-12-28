extends "res://Tests/sim/sim_test.gd"

const Book := preload("res://Scripts/tutorial/curriculum.gd")
const Session := preload("res://Scripts/tutorial/tutorial_session.gd")
const Progress := preload("res://Scripts/tutorial/progress.gd")
const SaveScript := preload("res://Scripts/meta/save.gd")

class MemorySave:
	extends Node
	var profile := {"coins": 42, "tutorial": {"completed": [], "rewarded": false}, "other": {"keep": [1, 2, 3]}}
	var fail := false
	var commits := 0
	func commit() -> bool:
		commits += 1
		return not fail


func new_session(index: int, demo: bool = false) -> RefCounted:
	var cfg := Book.match_config(index)
	var simulation := MatchSim.new()
	simulation.setup(cfg, content.loadouts_for(cfg), content.arena("dojo"))
	var lesson := Session.new()
	lesson.chapter = index
	lesson.demonstrating = demo
	lesson.start(simulation, cfg)
	return lesson


func run() -> void:
	check(Book.ids().size() == 16 and Book.ids().size() == (Book.ids().reduce(func(d: Dictionary, k: String) -> Dictionary: d[k] = true; return d, {}) as Dictionary).size(), "sixteen unique stable chapter ids")
	for index in 16:
		var lesson := new_session(index)
		lesson.advance(PackedInt32Array([0, 0]))
		var limit := 12000 if index == 15 else 2400
		for tick in limit:
			if lesson.complete or lesson.needs_retry():
				break
			lesson.advance(PackedInt32Array([lesson.demo_input(), 0]))
		check(lesson.complete, "chapter %02d %s completes from actual gameplay (step %d, %d ticks, %s)" % [index + 1, Book.chapter(index).id, lesson.step, lesson.ticks, lesson.feedback])
		if not lesson.complete:
			print("DEBUG state ", lesson.value(0, C.F.STATE), " pos ", lesson.value(0, C.F.X) / 256, ",", lesson.value(0, C.F.Y) / 256, " target ", lesson.value(1, C.F.X) / 256, ",", lesson.value(1, C.F.Y) / 256, " evidence ", lesson.evidence)
		if index == 10:
			check(lesson.launch_high > lesson.launch_low, "same attack launches harder at higher percent")
		if index == 12:
			check(lesson.value(0, C.F.WEAPON) == 0 and lesson.value(0, C.F.DURABILITY) == 0, "worn staff expires through simulation")
		lesson.retry()
		check(not lesson.complete and lesson.step == 0, "chapter %02d retry clears evidence" % (index + 1))
		lesson.finish()
	anti_skip()
	recovery_tests()
	demonstrations()
	prompt_tests()
	progress_tests()
	persistence()


func anti_skip() -> void:
	var lesson := new_session(3)
	lesson.advance(PackedInt32Array([0]))
	lesson.sim.S[C.H.SIZE + C.F.X] = -500 * C.SUB
	for tick in 90:
		lesson.advance(PackedInt32Array([C.IN_LIGHT if tick % 20 == 0 else 0]))
	check(not lesson.complete, "light inputs without contact cannot complete a chapter")
	lesson = new_session(6)
	for tick in 25:
		lesson.advance(PackedInt32Array([C.IN_DODGE if tick % 9 == 0 else 0]))
	check(lesson.step == 0, "dodging cannot skip blocking objective")
	lesson = new_session(3, true)
	var emitted := [false]
	lesson.lesson_completed.connect(func(_index: int) -> void: emitted[0] = true)
	for tick in 150:
		lesson.advance(PackedInt32Array([0]))
	check(not emitted[0] and not lesson.complete and not lesson.demonstrating, "real animated demo resets to player practice and cannot grant completion")
	lesson = new_session(15)
	lesson.sim.S[C.H.PHASE] = C.Ph.DONE
	lesson.advance(PackedInt32Array([0]))
	check(not lesson.complete and lesson.needs_retry(), "idle practice result requires a real hit")
	lesson = new_session(0)
	lesson.paused = true
	var snapshot: PackedInt64Array = lesson.sim.save_state()
	for tick in 20:
		lesson.advance(PackedInt32Array([C.IN_LEFT]))
	check(lesson.sim.S == snapshot and lesson.step == 0, "paused lesson cannot move or complete")
	lesson.finish()


func progress_tests() -> void:
	var ledger := Progress.new()
	var save := MemorySave.new()
	var result := ledger.record(save, "missing")
	check(not result.ok and save.commits == 0, "invalid ids never persist or grant")
	var pristine := save.profile.duplicate(true)
	save.fail = true
	result = ledger.record(save, Book.ids()[0])
	check(not result.ok and save.profile == pristine, "failed completion rolls entire profile back")
	save.fail = false
	for id: String in Book.ids().slice(0, 15):
		result = ledger.record(save, id)
	check(save.profile.coins == 42 and ledger.resume_index(save.profile) == 15, "partial progress earns no coins and resumes first missing chapter")
	pristine = save.profile.duplicate(true)
	save.fail = true
	result = ledger.record(save, "practice")
	check(not result.ok and save.profile == pristine, "failed final grant rolls completion and balance back together")
	save.fail = false
	result = ledger.record(save, "practice")
	check(result.ok and result.reward == Book.reward() and save.profile.coins == 42 + Book.reward(), "one fixed reward on all sixteen completed chapters")
	var commits: int = save.commits
	for index in 50:
		result = Progress.new().record(save, Book.ids()[index % 16])
	check(save.profile.coins == 42 + Book.reward() and save.commits == commits and result.reward == 0, "replay, duplicate buttons and recreated services cannot duplicate reward")
	check(save.profile.other == {"keep": [1, 2, 3]}, "unrelated profile state preserved")
	save.profile = {"coins": -1, "tutorial": {}}
	check(not ledger.record(save, "movement").ok, "invalid balance rejected")
	save.free()


func persistence() -> void:
	var dir := "user://tutorial_test_%d/" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(dir)
	var save := SaveScript.new()
	save.dir = dir
	save.load_profile()
	var ledger := Progress.new()
	for id: String in Book.ids():
		check(ledger.record(save, id).ok, "disk commit " + id)
	var coins: int = save.profile.coins
	save.free()
	for cycle in 3:
		save = SaveScript.new()
		save.dir = dir
		save.load_profile()
		check(ledger.completed(save.profile).size() == 16 and save.profile.tutorial.rewarded, "all progress survives reload %d" % cycle)
		check(ledger.record(save, "practice").reward == 0 and save.profile.coins == coins, "reload cannot reissue coins %d" % cycle)
		save.free()


func finish_by_playing(lesson: RefCounted, limit: int = 2400) -> bool:
	for tick in limit:
		if lesson.complete:
			break
		lesson.advance(PackedInt32Array([lesson.demo_input()]))
	return lesson.complete


func play_to_step(lesson: RefCounted, step: int) -> void:
	# A lesson ignores input until every button has been released once.
	hold(lesson, 0, 1)
	for tick in 1200:
		if lesson.step >= step:
			return
		lesson.advance(PackedInt32Array([lesson.demo_input()]))


func hold(lesson: RefCounted, bits: int, ticks: int) -> void:
	for tick in ticks:
		lesson.advance(PackedInt32Array([bits]))


## Every mistake a player can make must lead back to a lesson that can still be finished.
func recovery_tests() -> void:
	var lesson := new_session(13)
	hold(lesson, 0, 2)
	lesson._position(1, 500)
	hold(lesson, C.IN_ULTIMATE, 2)
	check(lesson.step == 1, "a distant ultimate still activates")
	hold(lesson, 0, 600)
	check(lesson.step == 0 and lesson.value(0, C.F.ULT_METER) == C.ULT_MAX, "a missed ultimate refills the practice meter and starts over")
	check(finish_by_playing(lesson), "ultimate chapter can be finished after a miss")
	for stage in [1, 2]:
		lesson = new_session(11)
		play_to_step(lesson, stage)
		lesson._put(0, C.F.DURABILITY, 2)
		hold(lesson, 0, 30)
		check(lesson.step == 0 and lesson.value(0, C.F.WEAPON) == 0, "a staff that expires at weapon step %d brings back the pickup" % (stage + 1))
		check(finish_by_playing(lesson), "weapon chapter can be finished after the staff expired at step %d" % (stage + 1))
	lesson = new_session(12)
	play_to_step(lesson, 1)
	hold(lesson, 0, 30)
	hold(lesson, C.IN_WEAPON, 1)
	hold(lesson, 0, 40)
	hold(lesson, C.IN_WEAPON, 1)
	check(lesson.step == 1 and finish_by_playing(lesson), "discarding and retrieving the worn staff keeps the durability chapter finishable")
	lesson = new_session(10)
	hold(lesson, 0, 2)
	hold(lesson, C.IN_HEAVY, 45)
	hold(lesson, 0, 240)
	check(lesson.step == 0 and lesson.value(1, C.F.DAMAGE) == 0, "a charged heavy does not spoil the 0%% comparison (step %d, damage %d)" % [lesson.step, lesson.value(1, C.F.DAMAGE)])
	check(finish_by_playing(lesson) and lesson.launch_high > lesson.launch_low, "damage chapter still compares 0% with 100% afterwards")
	lesson = new_session(2)
	play_to_step(lesson, 1)
	check(lesson.step == 1, "the platform is reached before walking off")
	var trace := PackedStringArray()
	for tick in 200:
		if lesson.value(0, C.F.GROUNDED) == 1 and lesson.value(0, C.F.PLATFORM) < 0:
			break
		hold(lesson, C.IN_RIGHT, 1)
		if tick % 10 == 0:
			trace.append("%d:%d,%d g%d p%d s%d" % [tick, lesson.value(0, C.F.X) / C.SUB, lesson.value(0, C.F.Y) / C.SUB, lesson.value(0, C.F.GROUNDED), lesson.value(0, C.F.PLATFORM), lesson.step])
	hold(lesson, 0, 5)
	check(lesson.step == 0 and lesson.feedback.contains("platform again"), "walking off the platform asks for the platform again (step %d, %s) %s" % [lesson.step, lesson.feedback, "" if lesson.step == 0 else trace])
	check(finish_by_playing(lesson), "platform chapter can be finished after walking off")
	lesson = new_session(4)
	hold(lesson, 0, 2)
	hold(lesson, C.IN_HEAVY, 2)
	hold(lesson, 0, 60)
	check(lesson.step == 0 and lesson.feedback != "Your turn", "an uncharged heavy explains what was missing")
	lesson.finish()


## All sixteen demonstrations end by themselves, hand over to the player and never grant completion.
func demonstrations() -> void:
	for index in 16:
		var lesson := new_session(index, true)
		var seen := {"finished": false, "granted": false}
		lesson.demonstration_finished.connect(func() -> void: seen.finished = true)
		lesson.lesson_completed.connect(func(_i: int) -> void: seen.granted = true)
		for tick in 3000:
			if seen.finished:
				break
			lesson.advance(PackedInt32Array([0]))
		check(seen.finished and not seen.granted and not lesson.demonstrating and lesson.step == 0, "chapter %02d demonstration hands over to the player" % (index + 1))
		lesson.finish()


class FakeControls:
	extends Node
	func glyph_for_slot(_slot: int, action: String) -> String:
		return "" if action == "discard" else "<%s>" % action


func prompt_tests() -> void:
	var controls := FakeControls.new()
	var known: Array = preload("res://Scripts/core/controls.gd").ACTIONS
	for index in 16:
		var entry := Book.chapter(index)
		var ok: bool = entry.steps.size() == entry.checks.size()
		for action: String in entry.actions:
			ok = ok and known.has(action)
		for key: String in ["steps", "toggle_charge_steps", "toggle_block_steps"]:
			if entry.has(key):
				ok = ok and entry[key].size() == entry.steps.size()
			for text: String in entry.get(key, []):
				ok = ok and not Book.prompt(text, controls).contains("{")
		check(ok, "chapter %02d prompts resolve to real bindings and match its objectives" % (index + 1))
	for item: Array in [[4, "toggle_charge"], [10, "toggle_charge"], [6, "toggle_block"]]:
		var lesson := new_session(item[0])
		var normal: String = lesson.objective()
		lesson.set(item[1], true)
		check(lesson.objective() != normal and lesson.objective().contains("again"), "chapter %02d teaches the %s accessibility setting" % [item[0] + 1, item[1]])
		lesson.finish()
	controls.free()
