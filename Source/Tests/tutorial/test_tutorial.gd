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
