extends SceneTree
## Isolated regression for story-only rules, the twelve chapter browser and real dialogue actions.
## python qa111.py STORY210 res://Tests/story/test_rivals.gd
const Harness := preload("res://Tests/meta/harness.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const Progress := preload("res://Scripts/story/story_progress.gd")
const Setup := preload("res://Scripts/story/story_setup.gd")
const Session := preload("res://Scripts/story/story_session.gd")
const Custom := preload("res://Scripts/story/custom_fighter.gd")
const Sim := preload("res://Scripts/sim/match_sim.gd")
const C := preload("res://Scripts/sim/sim_const.gd")
const Pilot := preload("res://Tests/story/pilot.gd")
const Journey := preload("res://Scripts/story/story_journey.gd")

var t := Harness.new()
var content: Node
var student: Dictionary


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if not Files.is_temporary() or Progress.missions().size() != 180:
		quit(2)
		return
	content = root.get_node("Content")
	student = Setup.student({"base": "gavin", "name": "Student", "moveset": "kaden", "ultimate": "owen",
		"stats": Custom.preset("Balanced Fighter"), "gear": {"weapon": "batons"}})
	# No argument runs everything. "rules" and "screens" are independent parts.
	var parts := OS.get_cmdline_user_args()
	if not parts.has("screens"):
		_rules()
		_exam()
		_beyond()
	if not parts.has("rules"):
		await _dialogue()
	# The battle runs faster than real time. Finish the outstanding match cues
	# and the chapter music transition before the dummy audio driver exits.
	root.get_node("AudioDirector").stop_music(0.0)
	await create_timer(2.4).timeout
	Files.cleanup()
	t.finish(self)


## A mission id, or the rules of a round written out here. Rules that no chapter has to use are tested on their own.
func _start(source: Variant, index := 0) -> Session:
	var mission: Dictionary = source if source is Dictionary else Progress.resolved(Progress.mission(source))
	var cfg := Setup.config(content, mission, [student], "normal", index, 2137)
	var sim := Sim.new()
	sim.setup(cfg, content.loadouts_for(cfg), content.arena(cfg.arena))
	var session := Session.new()
	Setup.referee(session, Setup.part(mission, index), cfg)
	session.start(sim, cfg)
	return session


func _team_trial(data: Dictionary) -> Session:
	var guests := [student, student.duplicate(true)]
	guests[1]["kind"] = "remote"
	var cfg := Setup.config(content, data, guests, "normal", 0, 22)
	var session := Session.new()
	Setup.referee(session, data, cfg)
	var sim := Sim.new()
	sim.setup(cfg, content.loadouts_for(cfg), content.arena(cfg.arena))
	session.start(sim, cfg)
	sim.S[C.H.PHASE] = C.Ph.FIGHT
	return session


func _beyond() -> void:
	var answers := Progress.choices({"travel": "logan", "exchange_pair": "tae", "corner": "jonathan", "invalid": "kyle"})
	var save := root.get_node("Save")
	var prior: Dictionary = save.profile.story.duplicate(true)
	var checkin := Progress.resolved(Progress.mission("c10m01"), answers)
	var squad := Progress.resolved(Progress.mission("c10m11"), answers)
	t.check(checkin.ally == "logan" and checkin.stages[0].opponents.has("tae") and squad.ally2 == "jonathan"
		and not answers.has("invalid") and prior == save.profile.story, "host choices resolve names and lineups without changing guest progress")
	t.check(Progress.choices({"travel": "../mira"}).travel == "nolan" and Progress.choices({}).exchange_pair == "mira",
		"invalid and absent choices have deterministic defaults")
	var team := _team_trial(squad)
	t.check(team.sim.n == 6 and team.heroes == 2 and team.allies == [2] and team.enemies == [3, 4, 5],
		"two students and one instructor face three Reedbank visitors")
	for i in team.enemies:
		var kit: Dictionary = team.sim.loadouts[i]
		t.check(kit.has("custom") and kit.custom.look.kind == "original" and kit.custom.name == str(team.reedbank[i]).capitalize(),
			"custom opponent is compiled from the story build " + str(team.reedbank[i]))
	var bridge := Session.marker_route(content.arena("suspended"), 7)
	t.check(bridge.size() == 7 and bridge[0] != bridge[1] and bridge[0] == bridge[2] and bridge[1] == bridge[3], "flat shuttles always cross the floor")
	for id in ["bamboo", "original"]:
		var arena: Dictionary = content.arena(id)
		var clear := true
		for side: int in [-1, 1]:
			var x := Session._landing_x(arena, arena.solids[0], side)
			for platform: Array in arena.platforms:
				if platform[1] >= -240 and x > platform[0] - 48 and x < platform[0] + platform[2] + 48:
					clear = false
		t.check(clear, "both landing marks clear of low overhead platforms in " + id)
	var opening := _start("c10m08")
	t.check(opening.value(1, C.F.WEAPON) == 1 and opening.sim.loadouts[1].weapon.id == "bamboo_staff",
		"Tae starts the loan exchange with his own staff")
	var relay := _team_trial({"kind": "hits", "goal": 3, "opponents": ["nolan"]})
	relay.put(0, C.F.STOCKS, 0)
	relay.put(1, C.F.HITS, 3)
	relay._watch()
	t.check(relay.outcome == 1 and relay.sim.is_winner(1), "the remote player can finish the objective alone")
	var pair := _team_trial({"kind": "team_survival", "goal": 12, "ally": "logan", "opponents": ["nolan"]})
	pair.put(1, C.F.STOCKS, 0)
	pair._watch()
	t.check(pair.reason == "ally" and pair.outcome == -1, "team survival requires both students")
	var counter := _team_trial({"kind": "riposte", "goal": 1, "opponents": ["nolan"]})
	counter._note([C.Ev.BLOCKED, 1, 0, 0, 2])
	counter._note_hit(50, 2, 0)
	t.check(counter.amount() == 0, "player one cannot steal player two's opening")
	counter._note_hit(50, 2, 1)
	t.check(counter.amount() == 1, "the correct player can finish their counter")
	var both := _team_trial({"kind": "bell", "goal": 1, "opponents": ["nolan"]})
	for i in 2:
		both.put(i, C.F.X, roundi(both.marker().x * C.SUB))
		both.put(i, C.F.Y, roundi(both.marker().y * C.SUB))
	both._watch()
	t.check(both.bell_ticks == 1, "the bell clock runs once per tick even with two students inside")
	var snapshot := student.duplicate(true)
	for offset in Setup.RESTRICTIONS.size():
		var lesson := _start("c11m%02d" % (offset + 3))
		var bits := PackedInt32Array([C.IN_MASK, 0])
		lesson._tracks[0].last_strike = 0
		lesson._rules(bits)
		var blocked: int = [C.IN_JUMP, C.IN_SPECIAL, C.IN_LIGHT, C.IN_WEAPON, 0, C.IN_ULTIMATE, C.IN_LIGHT][offset]
		var valid: bool = lesson.restriction == Setup.RESTRICTIONS[offset] and (bits[0] & blocked) == 0
		if lesson.restriction == "control":
			lesson.put(1, C.F.KBX, 1000)
			lesson._note([C.Ev.HIT, 1, 0, 0, 0, 0, 1000])
			valid = valid and lesson.value(1, C.F.KBX) == 0
		if lesson.restriction == "heavy":
			valid = valid and lesson.sim.loadouts[0].weapon.id == "bamboo_staff" and lesson.value(0, C.F.WEAPON) == 1
		t.check(valid and student == snapshot, "round-local restriction " + lesson.restriction)
	var final := Progress.resolved(Progress.mission("c12m15"))
	var kinds: Array = []
	for i in Setup.rounds(final):
		kinds.append(Setup.part(final, i).kind)
	t.check(kinds == ["evaluation", "armed", "team", "riposte", "survive"] and Setup.rounds(Progress.mission("c12m13")) == 15,
		"the last two trials include fifteen opponents and five distinct exam stages")
	t.check(not Progress.finish_secret_trial(true, "c12m15"), "the full duel cannot replace an uncleared exam")


func _rules() -> void:
	var snapshot := student.duplicate(true)
	var loans := {"kind": "exchange", "opponents": ["jonathan", "jovanni"]}
	var first := _start(loans)
	var second := _start(loans, 1)
	t.check(first.value(0, C.F.WEAPON) == 1 and second.value(0, C.F.WEAPON) == 1 and first.sim.loadouts[0].weapon.id == "bamboo_staff"
		and second.sim.loadouts[0].weapon.id == "dual_swords", "the exchange lends two different compiled weapon kits")
	var mirror := _start({"kind": "mirror", "goal": 2, "opponents": ["nolan"]})
	t.check(mirror.sim.loadouts[0].custom.moveset == "nolan" and mirror.sim.loadouts[0].ultimate_id == "owen"
		and student == snapshot, "borrowing a moveset or weapon never changes the saved fighter")
	var duel := _start({"kind": "no_ultimate", "opponents": ["natalie"]})
	t.check(not duel.sim.cfg.ultimates and not duel.sim.cfg.weapons, "Natalie's restrictions reach combat")
	var tour := _start({"kind": "tournament", "opponents": ["noel", "kyle", "isaiah"]}, 2)
	t.check(tour.sim.n == 2 and tour.value(0, C.F.STOCKS) == 1 and tour.value(1, C.F.STOCKS) == 1
		and tour.value(0, C.F.DAMAGE) == 1200 and tour.value(1, C.F.DAMAGE) == 1200, "final sudden-death round starts fresh")
	var guard := _start({"kind": "guard", "goal": 40, "ally": "mastergeorge", "opponents": ["gavin", "kyle"]})
	t.check(guard.value(1, C.F.STOCKS) == 1 and guard.value(0, C.F.STOCKS) == 3, "only the instructor gets one stock")
	guard.sim.S[C.H.PHASE] = C.Ph.FIGHT
	guard.put(1, C.F.STOCKS, 0)
	guard._watch()
	t.check(guard.outcome == -1 and guard.reason == "ally", "instructor loss ends the mission")
	var jumps := _start({"kind": "limited_jump", "goal": 5, "jumps": 4, "opponents": ["jonathan"]})
	jumps.sim.S[C.H.PHASE] = C.Ph.FIGHT
	for i in jumps.jump_limit:
		jumps._note([C.Ev.JUMP, 0])
	jumps.sim.events = [[C.Ev.DJUMP, 0]]
	jumps._watch()
	t.check(jumps.outcome == -1 and jumps.reason == "jumps", "an extra double jump loses the trial")
	var landing := _start({"kind": "landing", "goal": 3, "opponents": ["kaden"]})
	landing.put(0, C.F.X, roundi(landing.marker().x * C.SUB))
	landing._watch_marker()
	t.check(landing.amount() == 0, "walking into a landing target earns no credit")
	var bell := _start({"kind": "bell", "goal": 4, "opponents": ["jovanni"]})
	bell.put(0, C.F.X, roundi(bell.marker().x * C.SUB))
	for tick in 90:
		bell._watch_marker()
	bell.put(0, C.F.GROUNDED, 0)
	for tick in 30:
		bell._watch_marker()
	t.check(bell.bell_ticks == 90 and bell.amount() == 1, "air time and incomplete seconds cannot capture a bell")
	var charged := _start({"kind": "survive", "goal": 30, "first_ultimate": true, "opponents": ["kaden"]})
	t.check(charged.value(1, C.F.ULT_METER) == C.ULT_MAX and charged.value(0, C.F.ULT_METER) == 0, "only Kaden opens with a charged ultimate")
	_lessons()


## The first classes: ducking, striking the air, and a teacher who only throws what the student can block.
func _lessons() -> void:
	for id: String in content.character_ids():
		var form := _form(id)
		form.sim.S[C.H.PHASE] = C.Ph.FIGHT
		form.hold_input()
		_hold(form, 0, 2)
		_hold(form, C.IN_DOWN, 30)
		var held := int(form.counts.duck)
		_hold(form, 0, 12)
		_hold(form, C.IN_DOWN, 12)
		var ducked := form.step
		for button: int in [C.IN_LIGHT, form.kick_button()]:
			for swing in 2:
				_hold(form, 0, 90)
				_hold(form, button, 2)
		t.check(held == 1 and ducked == 1 and form.outcome == 1 and form.value(1, C.F.DMG_TAKEN) == 0,
			"%s: one duck per crouch and the suggested punch and kick work without a target (%s)" % [id, form.counts])
	var class_drill := {"kind": "technique", "passive": true, "opponents": ["kyle"], "restriction": "close", "seconds": 0,
		"steps": [{"do": "marker", "count": 1}, {"do": "block", "count": 3}, {"do": "duck", "count": 1}]}
	for teacher: String in content.character_ids() + PackedStringArray(["mira", "tae", "sol"]):
		class_drill.opponents = [teacher]
		var drill := _start(class_drill)
		drill.sim.S[C.H.PHASE] = C.Ph.FIGHT
		_hold(drill, 0, 240)
		var waited: bool = drill._swings[1] == 0
		drill.step = 1
		drill._begin_step()
		var ticks := 0
		while drill.step == 1 and ticks < 60 * 40:
			_hold(drill, C.IN_BLOCK, 1)
			ticks += 1
		var thrown := drill._swings[1]
		_hold(drill, 0, 240)
		t.check(waited and drill.step == 2 and drill._swings[1] <= thrown and drill.value(0, C.F.FALLS) == 0,
			"%s waits, feeds blockable strikes (%d in %d s), then waits again" % [teacher, thrown, ticks / 60])
	var missed := _start({"kind": "technique", "passive": true, "opponents": ["kyle"], "restriction": "close", "seconds": 0, "steps": [{"do": "block", "count": 3}]})
	missed.sim.S[C.H.PHASE] = C.Ph.FIGHT
	_hold(missed, 0, 60 * 45)
	t.check(missed.outcome == 0 and missed.value(0, C.F.FALLS) == 0 and missed._swings[1] > 5, "a student who never blocks is not knocked out in 45 seconds (%d%%)" % (missed.value(0, C.F.DAMAGE) / 10))
	for rule: String in ["duck", "punch", "kick"]:
		t.check(Setup.bonus_met({"bonus_rule": rule, "bonus_goal": 3}, {rule: 3}) and not Setup.bonus_met({"bonus_rule": rule, "bonus_goal": 3}, {rule: 2}), "bonus rule " + rule)


func _form(moveset: String) -> Session:
	var keep := student
	student = Setup.student({"base": "gavin", "name": "Student", "moveset": moveset, "ultimate": "owen", "stats": Custom.preset("Balanced Fighter"), "gear": {}})
	var session := _start({"kind": "technique", "passive": true, "opponents": ["noel"], "restriction": "close", "seconds": 0,
		"steps": [{"do": "duck", "count": 2}, {"do": "punch", "count": 2}, {"do": "kick", "count": 2}]})
	student = keep
	return session


func _hold(session: Session, button: int, ticks: int) -> void:
	for i in ticks:
		session.advance(PackedInt32Array([button, 0]))


func _exam() -> void:
	var mission := Progress.resolved(Progress.mission("c6m15"))
	var kinds: Array = []
	for i in Setup.rounds(mission):
		kinds.append(Setup.part(mission, i).kind)
	t.check(kinds == ["survive", "riposte", "aerial", "assist", "survive"], "the exam has five distinct rounds")
	var reply := _start("c6m15", 1)
	reply._note([C.Ev.BLOCKED, 0, 0, 0, 1])
	t.check(reply._opening == 0, "blocking an unrelated move does not pass the palm drill")
	reply._note([C.Ev.SWING, 1, 0, 0, reply.sim.loadouts[1].move_index.special_n])
	reply._note([C.Ev.BLOCKED, 0, 0, 0, 1])
	reply._note_hit(200, 1)
	reply._note_hit(200, 1)
	t.check(reply.amount() == 1, "blocking Crimson Palm and answering scores once")
	var last := _start("c6m15", 4)
	last.sim.S[C.H.PHASE] = C.Ph.FIGHT
	last.put(1, C.F.FALLS, 3)
	last._watch()
	t.check(not last.secret and last.outcome == 0 and last.phase == 0, "uncredited falls never give the secret victory")
	last.fight_ticks = last.goal() * C.TICK_RATE
	last._watch()
	t.check(last.outcome == 1 and not last.secret, "endurance alone completes the ordinary ending")
	t.check(last.goal() == 75 and last.sim.cfg.time == 75, "standard endurance still lasts 75 seconds")
	t.check(not Progress.finish_secret_trial(true), "an uncleared exam cannot be skipped")


func _secret_trial() -> void:
	var save := root.get_node("Save")
	var args := {"mission": Progress.mission("c6m15"), "difficulty": "easy", "secret_trial": true}
	var game = load("res://UI/Screens/story_match.tscn").instantiate()
	root.add_child(game)
	Custom.save_slot(0, {"base": "gavin", "name": "Student", "moveset": "mastergeorge", "ultimate": "owen",
		"stats": Custom.preset("Heavy Hitter"), "gear": {}})
	var coins: int = save.profile.coins
	var mastery: Dictionary = save.profile.mastery.duplicate(true)
	game.enter(args)
	var trial: Session = game.session
	t.check(game._rounds == 1 and trial.kind == "secret_trial" and trial.sim.cfg.time == 150
		and trial.goal() == 3 and trial.secret_falls == 3 and not game._bonus_label.visible, "elective replay only runs the final round with a longer clock")
	trial.sim.S[C.H.PHASE] = C.Ph.FIGHT
	trial.sim.S[C.H.TIME_LEFT] = 1
	trial.put(0, C.F.KOS, 2)
	trial._watch()
	t.check(trial.outcome == -1 and not trial.secret, "merely surviving the extended clock does not earn the secret")
	# Fresh simulation. Use ordinary inputs and let the match screen handle phases, results and saving.
	for attempt in 8:
		seed(1008 + attempt)
		game.enter(args)
		var view: Node = game.view
		view.set_physics_process(false)
		view.set_process(false)
		game._begin()
		var pilot := Pilot.new()
		pilot.setup(game.session, 148 + attempt)
		view.input_override = func(_tick: int, sim: RefCounted) -> PackedInt32Array:
			return PackedInt32Array([pilot.buttons(sim), view._brains[1].think(sim)])
		for tick in 165 * C.TICK_RATE:
			view._physics_process(1.0 / C.TICK_RATE)
			if view._done:
				break
		view.input_override = Callable()
		await process_frame
		await process_frame
		print("Secret trial attempt ", attempt + 1, ", credited KOs ", game.session.value(0, C.F.KOS), ", ticks ", game.session.fight_ticks)
		if game._secret:
			break
	t.check(game._secret and game._outcome.get("won") == true and game.session.value(0, C.F.KOS) == 3 and not game._unsaved,
		"three real credited KOs on the extended clock earn the secret")
	save.load_profile()
	t.check(Progress.beat_the_master("c6m15") and not Progress.beat_the_master() and Progress.stars("c6m15") == 1
		and not Progress.advanced("c6m15") and save.profile.coins == coins and save.profile.mastery == mastery,
		"the trial saves the secret without changing the exam rating, Advanced credit, mastery or coins")
	game.leave()
	game.queue_free()
	await process_frame


func _legacy_duel() -> void:
	var save := root.get_node("Save")
	var coins: int = save.profile.coins
	var mastery: Dictionary = save.profile.mastery.duplicate(true)
	var game = load("res://UI/Screens/story_match.tscn").instantiate()
	root.add_child(game)
	for attempt in 5:
		seed(1008 + attempt)
		game.enter({"mission": Progress.mission("c12m15"), "difficulty": "easy", "secret_trial": true})
		var view: Node = game.view
		t.check(game._rounds == 1 and game.session.kind == "legacy_duel" and view.cfg.time == 0
			and view.cfg.weapons and view.cfg.ultimates and view.cfg.stocks == 3, "the optional duel is unrestricted and untimed")
		view.set_physics_process(false)
		view.set_process(false)
		game._begin()
		var pilot := Pilot.new()
		pilot.setup(game.session, 148 + attempt)
		view.input_override = func(_tick: int, sim: RefCounted) -> PackedInt32Array:
			return PackedInt32Array([pilot.buttons(sim), view._brains[1].think(sim)])
		for tick in 360 * C.TICK_RATE:
			view._physics_process(1.0 / C.TICK_RATE)
			if view._done:
				break
		view.input_override = Callable()
		await process_frame
		await process_frame
		print("Full duel ", attempt + 1, " opponent falls ", game.session.value(1, C.F.FALLS), " ticks ", game.session.fight_ticks)
		if game._secret:
			break
	t.check(game._secret and game._outcome.get("won") == true and game.session.value(1, C.F.FALLS) == 3 and not game._unsaved,
		"a real stock victory over George earns the third ending")
	save.load_profile()
	t.check(Progress.beat_the_master("c12m15") and Progress.beat_the_master("c6m15") and not Progress.beat_the_master()
		and Progress.stars("c12m15") == 1 and not Progress.advanced("c12m15") and save.profile.coins == coins and save.profile.mastery == mastery,
		"the legacy duel preserves both previous endings, rating, mastery and coins")
	game.leave()
	game.queue_free()
	await process_frame


func _dialogue() -> void:
	var save := root.get_node("Save")
	var ratings := {}
	for mission: Dictionary in Progress.missions():
		ratings[mission.id] = 1
	save.profile.story = {"stars": ratings}
	var screen = load("res://UI/Screens/story.tscn").instantiate()
	screen.set_anchors_preset(Control.PRESET_TOP_LEFT)
	root.add_child(screen)
	screen.size = Vector2(1920, 1080)
	screen.enter({"id": "c4m01"})
	await process_frame
	await process_frame
	t.check(screen._tabs.size() == 12 and screen._tabs[8].position.y > screen._tabs[4].position.y, "twelve chapter tabs use three rows")
	for tab: Button in screen._tabs:
		var width := tab.get_theme_font("font").get_string_size(tab.text, HORIZONTAL_ALIGNMENT_LEFT, -1, tab.get_theme_font_size("font_size")).x
		t.check(width + 126 <= tab.size.x, "uncut chapter title " + tab.text)
	for path: String in Journey.SHEETS + [screen.REEDBANK_PORTRAITS]:
		t.check(ResourceLoader.exists(path), "illustrations imported " + path)
	var panels := {}
	var declared := {}
	var asides := 0
	var choices := 0
	var lines := 0
	for mission: Dictionary in Progress.missions():
		screen._find_mission(mission.id)
		await process_frame
		await process_frame
		var valid: bool = screen._read.visible and screen._play.text == "Replay Mission"
		valid = valid and screen._play.get_global_rect().end.y <= 955 and screen._title.get_global_rect().end.y <= screen._art.get_global_rect().end.y
		for after in [false, true]:
			if after:
				screen._begin_epilogue()
			elif screen._mission.get("choice", {}).get("when") == "after" and not Progress.answered(str(screen._mission.choice.flag)):
				screen._read.pressed.emit()
				valid = valid and screen._epilogue and screen.handle_back() and screen._choice_box.visible
				screen.handle_back()
				screen._begin_conversation()
			else:
				screen._read.pressed.emit()
			var expected: Array = screen._mission.after if after else screen._mission.dialogue
			for i in expected.size():
				if i:
					screen._advance.pressed.emit()
				valid = valid and screen._speech.text == expected[i].text and screen._speaker.text == str(expected[i].speaker).to_upper()
				lines += 1
				var plate := Journey.plate(expected[i])
				valid = valid and screen._plate == plate and (not expected[i].has("plate") or plate >= 0)
				valid = valid and screen._opening.visible == (mission.id.ends_with("m01") and i == 0 and not after)
				if plate >= 0:
					declared[plate] = true
				if screen._plate >= 0:
					panels[screen._plate] = true
			if not screen._question().is_empty():
				choices += 1
				valid = valid and not screen._skip.visible
				screen._advance.pressed.emit()
				if screen._mission.choice.flag == "honor":
					valid = valid and screen._choice_box.get_child_count() == 2
				screen._choice_box.get_child(-1).pressed.emit()
				valid = valid and screen._answered and screen._speech.visible
			if screen._aside.visible:
				asides += 1
				var old: String = screen._speech.text
				screen._aside.pressed.emit()
				valid = valid and screen._speech.text == screen._mission.aside[0].text
				screen._skip.pressed.emit()
				valid = valid and screen._speech.text == old and screen._conversation.visible
			await process_frame
			screen.handle_back()
		t.check(valid, str(mission.id) + " brief, dialogue, choices and epilogue")
	t.check(panels == declared and panels.size() >= 6 and asides >= 12 and choices >= 12, "%d panels, %d side talks, %d choices and %d lines" % [panels.size(), asides, choices, lines])
	t.check(not screen._ending.visible and screen._trial.visible and screen._trial.text == "Full Round", "an ordinary clear unlocks the optional full round only")
	screen._find_mission("c6m15")
	t.check(not screen._ending.visible, "the ordinary clear leaves the secret scene locked")
	t.check(screen._trial.visible and screen._trial.text == "150s Round", "the 150-second replay appears after the normal clear")
	await _secret_trial()
	screen._find_mission("c6m15")
	await process_frame
	await process_frame
	t.check(screen._play.get_global_rect().end.x <= 1810, "exam, trial, dialogue and secret buttons fit together")
	t.check(screen._ending.visible, "a genuine secret receipt enables the ending replay")
	screen._ending.pressed.emit()
	t.check(screen._speech.text == screen._mission.secret_after[0].text and screen._lines != screen._mission.after, "secret dialogue replaces the standard ending")
	screen.handle_back()
	await _legacy_duel()
	screen._find_mission("c12m15")
	await process_frame
	await process_frame
	t.check(screen._ending.visible and screen._play.get_global_rect().end.x <= 1810, "legacy replay actions fit")
	screen._ending.pressed.emit()
	t.check(screen._plate == Journey.plate(screen._mission.secret_after[0]) and screen._speech.text == screen._mission.secret_after[0].text, "the secret illustration opens with the new ending")
	screen.queue_free()
	await process_frame
