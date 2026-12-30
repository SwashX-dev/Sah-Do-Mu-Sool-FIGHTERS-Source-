extends SceneTree
## Independent campaign playthrough. Only the temporary headless QA profile is allowed.
## Drive a real human seat with button masks. All other seats, phase transitions,
## round carry, awards and results belong to StoryMatch. Only the separate
## clock boundary probes inject knockout counts.
##
##   python qa111.py KEY res://Tests/audit200/test_journey.gd [part]
## Several parts may follow each other in one run. No part plays one new student through all 180 missions, the secrets, retries and the dojo.
## Short parts for quick checks, each with its own profile:
##   1..12           one chapter. 4 to 12 start from an upgraded 2.0 save that finished chapter 3.
##   branches1..12    every earlier choice that changes a chapter, picked with the screen buttons and fought.
##   keys1..12        the chapter through the real app router with key events only.
##   saves, retry, secret, dojo, modes, realtime
@warning_ignore_start("integer_division")

const C = preload("res://Scripts/sim/sim_const.gd")
const Brain = preload("res://Scripts/ai/ai_brain.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
const Custom = preload("res://Scripts/story/custom_fighter.gd")
const Daily = preload("res://Scripts/story/daily.gd")
const Shop = preload("res://Scripts/meta/shop_service.gd")
const Story = preload("res://Scripts/story/story_progress.gd")
const Session = preload("res://Scripts/story/story_session.gd")
const Setup = preload("res://Scripts/story/story_setup.gd")
const Boss = preload("res://Scripts/story/boss_progress.gd")
const SaveScript = preload("res://Scripts/meta/save.gd")
const FIXTURE := "res://Tests/meta/fixtures/profile-2.0.0.sav"
## Sections that a 2.0 profile did not have.
const SINCE_210 := ["achievements", "promotions", "gifts", "minigames", "showcase", "rule_presets", "item_acquired", "founders_claimed_at"]
const KEYBOARD := {C.IN_LEFT: KEY_A, C.IN_RIGHT: KEY_D, C.IN_UP: KEY_W, C.IN_DOWN: KEY_S, C.IN_JUMP: KEY_SPACE, C.IN_LIGHT: KEY_J,
	C.IN_HEAVY: KEY_K, C.IN_SPECIAL: KEY_L, C.IN_BLOCK: KEY_SHIFT, C.IN_GRAB: KEY_I, C.IN_DODGE: KEY_O, C.IN_WEAPON: KEY_Q,
	C.IN_ULTIMATE: KEY_U, C.IN_WALK: KEY_CTRL, C.IN_SPRINT: KEY_E}
const MATCH := "res://UI/Screens/story_match.tscn"
const SEED := 200045
var save: Node
var controls: Node
var errors := 0
var attempted := 0
var wins := 0
var fight_ticks := 0
var all_ticks := 0
var failures := 0
var origin := 0
var roster := {}
var current := ""
var line_count := 0
var part_lines := 0
var step_lines := 0
var choices := 0
var step_count := 0
var boss_phases := 0
var asides := 0
var app: Node
var key_pilot: Pilot
var key_session: Session
var key_held := 0
var backed_out := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> bool:
	if not ok:
		errors += 1
		print("FAIL ", current, " ", what)
	return ok


func _run() -> void:
	await process_frame
	if not Files.is_temporary() or DisplayServer.get_name() != "headless":
		quit(2)
		return
	origin = Time.get_ticks_msec()
	save = root.get_node("Save")
	controls = root.get_node("Controls")
	var chapters := Story.chapters()
	var missions := Story.missions()
	_check(chapters.size() >= 3 and missions.size() >= 45, "chapter/mission count")
	for book: Dictionary in chapters:
		_check(book.count >= 15, "chapter too short " + book.title)
	if not _check((load(MATCH) as PackedScene).can_instantiate() and load("res://Scripts/story/story_match.gd").can_instantiate()
			and load("res://UI/Screens/story.gd").can_instantiate(), "campaign script compilation"):
		_end()
		return
	_check(missions.size() == 180 and chapters.size() == 12, "the 2.2 campaign has 180 missions in twelve chapters")
	var parts: Array = Array(OS.get_cmdline_user_args())
	if parts.is_empty():
		parts = [OS.get_environment("JOURNEY_SAMPLE")]
	for part: String in parts:
		var before := errors
		var began := Time.get_ticks_msec()
		if not _check(_fresh() and _create_student(), "new student"):
			break
		await _part(part, missions)
		if parts.size() > 1:
			print("PART ", part, " errors=", errors - before, " wall_ms=", Time.get_ticks_msec() - began)
	_end()


## An empty profile, as on a first start.
func _fresh() -> bool:
	var path: String = save.dir + SaveScript.FILE
	for suffix: String in ["", ".bak1", ".bak2", SaveScript.MIGRATION_BACKUP]:
		if FileAccess.file_exists(path + suffix):
			DirAccess.remove_absolute(path + suffix)
	save.load_profile()
	return save.load_status == "new" and Story.cleared() == 0


func _part(part: String, missions: Array) -> void:
	var number := int(part.trim_prefix(part.rstrip("0123456789")))
	match part.rstrip("0123456789"):
		"realtime":
			await _realtime_sample(missions[0])
		"modes", "challenges":
			await _challenge_modes()
		"saves":
			await _old_saves()
		"branches":
			_finished(number)
			await _branches(number)
		"keys":
			_finished(number - 1)
			await _keyboard(missions.filter(func(m: Dictionary) -> bool: return m.chapter == number))
		"retry":
			_finished(6)
			await _retries()
		"secret":
			_finished(12)
			await _secrets()
		"dojo":
			_finished(Story.chapters().size())
			await _dojo()
		_:
			if part != "":
				_finished(number - 1)
				await _campaign(missions, (number - 1) * 15, number * 15)
			elif await _campaign(missions, 0, missions.size()):
				_check(roster.size() >= 15, "missing cast")
				await _secrets()
				await _retries()
				await _dojo()
				_check(not save.owns("mastergeorge"), "secret granted Master George")
				await _challenge_modes()
				await _realtime_sample(Story.mission("c1m07"))


## Plays missions first..last-1 in order from the current save, with the conversations before and after each one.
func _campaign(missions: Array, first: int, last: int) -> bool:
	var titles := {}
	var parts := 0
	var stars := 0
	var before := {"coins": int(save.profile.coins), "choices": choices, "lines": part_lines}
	var extras := Story.extras()
	_check(extras.size() >= 10, "missing dojo challenges")
	_check(Story.cleared() == first, "wrong starting progress")
	for index in range(first, last):
		var row: Dictionary = missions[index]
		current = row.id
		_check(not titles.has(row.title), "repeated mission title")
		titles[row.title] = current
		_check(Story.next_id() == current and Story.unlocked(current), "continue/unlock")
		if index + 1 < missions.size():
			_check(not Story.unlocked(missions[index + 1].id), "next mission open too early")
		for extra: Dictionary in extras:
			_check(Story.unlocked(extra.id) == (index >= extra.from), "wrong dojo gate " + extra.id)
		if current in ["c6m15", "c12m15"]:
			await _no_early_trial(row)
		_conversation(row, false)
		parts += Story.resolved(row).get("stages", []).size()
		var result: Dictionary = await _play(row, index)
		if not result.get("won", false):
			_check(false, "no clear")
			if last - first > 15:
				return false
			# Already a failure. A short part goes on, so that one run reports every mission of its chapter.
			print("NOT CLEARED ", current, ", opening the next mission without a win")
			Story.complete(row, 1)
			continue
		wins += 1
		stars += Story.stars(current)
		_conversation(row, true, result.get("secret") == true)
		_check(Story.cleared() == index + 1, "clear count")
		if index == 3:
			var changed := Custom.active()
			changed.look.belt = "purple"
			_check(Custom.save_slot(2, changed), "edit")
			save.load_profile()
			_check(Custom.active().look.get("belt") == "purple" and Story.cleared() == 4, "edit lost progress")
		if index + 1 == missions.size() or missions[index + 1].chapter != row.chapter:
			_check(Story.chapter_cleared(row.chapter), "missing chapter badge")
			print("CHAPTER ", row.chapter, " cumulative fights ", fight_ticks, " total ticks ", all_ticks, " wall ms ", Time.get_ticks_msec() - origin)
	_check(Story.next_id() == ("" if last == missions.size() else missions[last].id), "wrong mission after this part")
	_check(not save.owns("mastergeorge"), "story granted Master George")
	_check(part_lines - before.lines >= parts, "missing part introductions")
	_check((save.profile.story as Dictionary).get("advanced", {}).is_empty(), "Casual clears marked as Advanced")
	print("CAMPAIGN ", first + 1, "-", last, " wins=", wins, " attempts=", attempted, " losses=", failures, " fights=", fight_ticks, " total_ticks=", all_ticks,
		" wall_ms=", Time.get_ticks_msec() - origin, " stars=", stars, " coins=", int(save.profile.coins) - int(before.coins),
		" later_parts=", parts, " choices=", choices - int(before.choices), " asides=", asides, " lines=", line_count, " part_lines=", part_lines,
		" step_lines=", step_lines, " steps=", step_count, " phases=", boss_phases, " secrets=", [Story.beat_the_master(), Story.beat_the_master("c6m15")])
	return true


static func _falls_needed(row: Dictionary) -> int:
	var out := int(row.get("secret_falls", 0))
	for stage: Dictionary in row.get("stages", []):
		out = maxi(out, int(stage.get("secret_falls", 0)))
	return out


## The first promotion is a lesson now. The two optional rounds are independent
## of its old receipt and each other, and neither pays coins again.
func _secrets() -> void:
	var missions := Story.missions()
	_check(missions.filter(func(m: Dictionary) -> bool: return _falls_needed(m) > 0).map(func(m: Dictionary) -> String: return m.id) == ["c6m15"], "unexpected in-mission knockout target")
	_check(missions.filter(func(m: Dictionary) -> bool: return Story.has_extra_round(m.id)).map(func(m: Dictionary) -> String: return m.id) == ["c6m15", "c12m15"], "wrong extra rounds")
	current = "c3m15"
	var row := Story.mission(current)
	_check(row.kind == "evaluation" and row.passive and Setup.secret_trial(row).is_empty(), "unexpected trial at first promotion")
	var replay: Dictionary = await _play(row, missions.find(row))
	_check(replay.get("won") == true and replay.get("kos") == 0 and replay.get("secret") == false and not Story.beat_the_master(), "promotion awarded a knockout or secret")
	# The timed round is unarmed. Switch from the aerial build to a legal
	# knockout build in the creator, then restore the student for the full round.
	var student := Custom.active()
	var heavy := student.duplicate(true)
	heavy.stats = Custom.preset("Heavy Hitter")
	heavy.moveset = "mastergeorge"
	_check(Custom.save_slot(2, heavy), "equip knockout build")
	await _secret_trial()
	_check(Custom.save_slot(2, student) and Custom.active() == student, "restore student after timed trial")
	await _full_round()


## Nobody moves. The student is credited two knockouts at the start and a third on the given fight tick, if any.
func _trial_clock(game: Node, third: int) -> void:
	var view = game.view
	var session: Session = game.session
	attempted += 1
	view.set_physics_process(false)
	game._begin()
	var inputs := PackedInt32Array()
	inputs.resize(view.cfg.players.size())
	while session.sim.S[C.H.PHASE] != C.Ph.DONE and session.sim.S[C.H.TICK] < (view.cfg.time + 60) * C.TICK_RATE:
		if session.sim.S[C.H.PHASE] == C.Ph.GAME_SET and session.sim.S[C.H.PHASE_T] == Session.Sim.GAME_SET_TICKS - 1:
			view.input_override = func(_tick: int, _sim: RefCounted) -> PackedInt32Array: return inputs
			view._physics_process(1.0 / C.TICK_RATE)
			break
		if session.sim.S[C.H.PHASE] == C.Ph.FIGHT and session.outcome == 0:
			session.put(0, C.F.KOS, 3 if third >= 0 and session.fight_ticks >= third else 2)
			session.put(session.enemies[0], C.F.FALLS, session.value(0, C.F.KOS))
		session.advance(inputs)
		session.poll_events()
	await process_frame
	if game._outcome.is_empty():
		await process_frame
	fight_ticks += session.fight_ticks
	all_ticks += session.sim.S[C.H.TICK] if session.sim != null else 0
	print("TRIAL CLOCK third=", third, " won=", game._outcome.get("won"), " kos=", session.value(0, C.F.KOS), " ticks=", session.fight_ticks, " reason=", session.reason, " / ", game._summary.text.replace("\n", " / "))


## Asking for the trial before the first clear must start the ordinary exam.
func _no_early_trial(row: Dictionary) -> void:
	var game = load(MATCH).instantiate()
	root.add_child(game)
	game.set_process(false)
	game.enter({"mission": row, "difficulty": "easy", "secret_trial": true})
	_check(game._rounds == Setup.rounds(Story.resolved(row)) and game.session.kind == row.kind, "trial opened before the final was cleared")
	game.leave()
	game.queue_free()
	await process_frame


func _secret_trial() -> void:
	current = "c6m15"
	var row := Story.mission(current)
	var first := Story.beat_the_master()
	var known := Story.beat_the_master(current)
	var story: Dictionary = (save.profile.story as Dictionary).duplicate(true)
	var paid := [int(save.profile.coins), save.profile.mastery.duplicate(true)]
	var screen = load("res://UI/Screens/story.tscn").instantiate()
	root.add_child(screen)
	screen.enter({"id": current})
	_check(screen._trial.visible and not screen._trial.disabled, "a cleared final does not offer the trial")
	screen.queue_free()
	var game = load(MATCH).instantiate()
	root.add_child(game)
	game.set_process(false)
	# The whole clock with two knockouts and no fight. Standing until the bell must lose, on the tick, and save nothing.
	game.enter({"mission": row, "difficulty": "easy", "secret_trial": true})
	await _trial_clock(game, -1)
	_check(game._outcome.get("won") == false and not game._secret and game.session.reason == "time", "two knockouts at the bell did not lose the trial")
	_check(game.session.fight_ticks == Setup.SECRET_SECONDS * C.TICK_RATE, "the trial bell rang after %d ticks" % game.session.fight_ticks)
	_check("2 / 3" in game._summary.text, "the lost trial does not show its knockouts")
	save.load_profile()
	_check(save.profile.story == story and [int(save.profile.coins), save.profile.mastery] == paid, "a lost trial changed the save")
	var tries := 0
	while tries < 8 and not game._secret:
		seed(SEED + 9000 + tries)
		_check(game._primary.text == "Try again" and not game._retry.visible, "trial retry")
		game._primary.pressed.emit()
		tries += 1
		attempted += 1
		var session: Session = game.session
		_check(game._rounds == 1 and session.kind == "secret_trial" and game.view.cfg.time == Setup.SECRET_SECONDS and session.secret_falls == 3
			and game.view.cfg.players.map(func(pl: Dictionary) -> String: return pl.char) == ["natalie", "mastergeorge"], "wrong trial")
		if not _drive_round(game, true):
			break
		await process_frame
		if game._outcome.is_empty():
			await process_frame
		var kos := session.value(0, C.F.KOS)
		var won: bool = game._outcome.get("won") == true
		failures += int(not won)
		save.load_profile()
		_check(session.fight_ticks <= Setup.SECRET_SECONDS * C.TICK_RATE and (won or session.reason in ["time", "stocks"]), "trial ran past its clock")
		print("TRIAL ", tries, " won=", won, " kos=", kos, " falls=", session.value(0, C.F.FALLS), " ticks=", session.fight_ticks, " reason=", session.reason)
		_check(won == (kos >= 3) and game._secret == won, "trial result does not follow the player's knockouts")
		if won:
			story["standard_secret"] = true
		_check(save.profile.story == story, "the trial changed something besides the secret")
		_check([int(save.profile.coins), save.profile.mastery] == paid, "the trial paid coins or mastery")
	_check(game._secret and Story.beat_the_master(current), "secret trial not won")
	_check(Story.beat_the_master() == first and (known or game._secret), "one secret changed the other")
	# The third knockout in the last second still counts. The secret is already earned honestly at this point.
	game.enter({"mission": row, "difficulty": "easy", "secret_trial": true})
	await _trial_clock(game, Setup.SECRET_SECONDS * C.TICK_RATE - 30)
	_check(game._outcome.get("won") == true and game._secret, "a third knockout before the bell did not win the trial")
	save.load_profile()
	_check(save.profile.story == story and [int(save.profile.coins), save.profile.mastery] == paid, "winning the trial again changed the save")
	game.leave()
	game.queue_free()
	await process_frame
	if Story.beat_the_master(current):
		_conversation(row, true, true)


func _full_round() -> void:
	current = "c12m15"
	var row := Story.mission(current)
	var story: Dictionary = save.profile.story.duplicate(true)
	var paid := [int(save.profile.coins), save.profile.mastery.duplicate(true)]
	var game = load(MATCH).instantiate()
	root.add_child(game)
	game.set_process(false)
	for attempt in 8:
		seed(SEED + 18000 + attempt)
		game.enter({"mission": row, "difficulty": "easy", "secret_trial": true})
		_check(game._rounds == 1 and game.session.kind == "legacy_duel" and game.session.steps.is_empty()
			and game.view.cfg.stocks == 3 and game.view.cfg.time == 0 and game.view.cfg.weapons and game.view.cfg.ultimates
			and game.view.cfg.players.map(func(pl: Dictionary) -> String: return pl.char) == ["natalie", "mastergeorge"], "wrong full round")
		attempted += 1
		if not _drive_round(game, false):
			break
		await process_frame
		if game._outcome.is_empty():
			await process_frame
		var won: bool = game._outcome.get("won") == true
		failures += int(not won)
		_check(game._secret == won and won == (game.session.value(1, C.F.STOCKS) == 0), "wrong full round outcome")
		if won:
			story["legacy_secret"] = true
		save.load_profile()
		_check(save.profile.story == story and [int(save.profile.coins), save.profile.mastery] == paid, "full round changed another receipt or paid rewards")
		print("FULL ROUND ", attempt + 1, " won=", won, " ticks=", game.session.fight_ticks)
		if won:
			break
	_check(game._secret and Story.beat_the_master(current), "full round not won")
	game.leave()
	game.queue_free()
	await process_frame
	if Story.beat_the_master(current):
		_conversation(row, true, true)


## Exercise every retry button even on a perfect first run.
## Keep intentional losses out of the campaign timing above.
func _retries() -> void:
	var missions := Story.missions()
	# The 20-second survival round in c4m12 can end before four walk-offs.
	# Use the following two-part lesson to exercise a real second-part loss.
	for id: String in ["c1m10", "c1m14", "c4m02", "c4m13", "c4m04", "c5m03", "c5m14"]:
		current = id
		var row := Story.mission(id)
		var retried := await _play(row, missions.find(row), true)
		_check(retried.get("won") == true, "retry probe did not finish")
	await _jump_loss()


func _dojo() -> void:
	var total := Story.missions().size()
	var dojo_wins := 0
	var before_dojo := int(save.profile.coins)
	var dojo_start := fight_ticks
	var dojo_total_start := all_ticks
	var extras := Story.extras()
	for extra: Dictionary in extras:
		current = extra.id
		_check(Story.unlocked(current), "dojo challenge locked")
		var result: Dictionary = await _play(extra, total + int(extra.id.trim_prefix("h")) - 1)
		_check(result.get("won") == true and Story.cleared() == total, "dojo challenge")
		dojo_wins += int(result.get("won") == true)
	print("DOJO wins=", dojo_wins, "/", extras.size(), " coins=", int(save.profile.coins) - before_dojo,
		" fights=", fight_ticks - dojo_start, " total_ticks=", all_ticks - dojo_total_start)


## The fifth jump of a four-jump challenge. Only jump presses reach the seat.
func _jump_loss() -> void:
	current = "c4m04"
	var row := Story.mission(current)
	var coins := int(save.profile.coins)
	var game = load(MATCH).instantiate()
	root.add_child(game)
	game.set_process(false)
	seed(SEED + 7)
	game.enter({"mission": row, "difficulty": "easy"})
	game.view.set_physics_process(false)
	game._begin()
	var session: Session = game.session
	var inputs := PackedInt32Array()
	inputs.resize(game.view.cfg.players.size())
	while session.outcome == 0 and session.fight_ticks < 3000:
		inputs[0] = controls._shape(0, C.IN_JUMP if session.value(0, C.F.GROUNDED) == 1 and session.fight_ticks % 4 == 0 else 0)
		session.advance(inputs)
	_check(session.outcome == -1 and session.reason == "jumps" and session.jumps == int(row.jumps) + 1, "jump limit does not end the attempt on the next jump")
	while session.sim.S[C.H.PHASE] != C.Ph.DONE:
		session.advance(inputs)
	game._on_finished({}, game.view)
	_check(game._outcome.get("won") == false and "too many jumps" in game._summary.text and game._primary.text == "Try again", "jump loss is not explained")
	save.load_profile()
	_check(int(save.profile.coins) == coins, "jump loss paid coins")
	print("JUMPS lost on jump ", session.jumps, " | ", game._summary.text.replace("\n", " / "))
	game.leave()
	game.queue_free()
	await process_frame


func _create_student() -> bool:
	var shop := Shop.new()
	if not _check(Daily.claim().ok and shop.purchase("outfit", "red", "", "natalie").ok and shop.owns("weapon", "spear", "natalie"), "student gear"):
		return false
	var draft := {"base":"natalie", "name":"June", "moveset":"kaden", "ultimate":"owen",
		"stats":Custom.preset("Aerial Specialist"), "gear":{"weapon":"spear", "outfit":"red"}}
	if not _check(Custom.save_slot(2, draft), "create"):
		return false
	save.load_profile()
	return _check(Custom.active() == Custom.validated(draft) and Story.cleared() == 0, "fresh profile")


## Progress before a part: everything up to `chapter` cleared. Chapters 1 to 3 come from a 2.0 file that this
## version upgrades, the later ones from the normal save path. Choices keep their first option.
func _finished(chapter: int) -> void:
	if chapter < 1:
		return
	var stars := {}
	for m: Dictionary in Story.missions():
		if m.chapter <= mini(chapter, 3):
			stars[m.id] = 1 + stars.size() % 3
	_upgrade_from_200({"stars": stars, "flags": {"style": "kyle", "partner": "noel", "side": "reach", "coach": "owen"}})
	for m: Dictionary in Story.missions():
		if m.chapter > 3 and m.chapter <= chapter:
			_check(Story.complete(m, 1 + int(m.id.right(1)) % 3), "seed " + m.id)
	save.load_profile()


## Writes the current student as a 2.0.0 file (schema 4, only the sections it had) and starts this version on it.
func _upgrade_from_200(story: Dictionary) -> void:
	var old: Dictionary = save.profile.duplicate(true)
	for key: String in SINCE_210:
		old.erase(key)
	old["schema"] = 4
	old["story"] = story
	_load_file(old)


func _load_file(old: Dictionary) -> void:
	var text := JSON.stringify(old, "", true, true)
	var file := JSON.stringify({"format": SaveScript.FORMAT, "schema": 4, "sha256": SaveScript._digest(text), "data": text})
	var path: String = save.dir + SaveScript.FILE
	for suffix: String in ["", ".bak1", ".bak2", SaveScript.MIGRATION_BACKUP]:
		if FileAccess.file_exists(path + suffix):
			DirAccess.remove_absolute(path + suffix)
	_check(Files.write_checked(path, file), "write old save")
	save.load_profile()
	_check(save.load_status == "ok" and save.profile.schema == SaveScript.SCHEMA and SaveScript.SCHEMA > 4, "2.0 save did not upgrade: " + save.load_status)
	_check(Files.read_text(path + SaveScript.MIGRATION_BACKUP) == file, "2.0 save was not archived unchanged")


## Upgraded 2.0 profiles at every interesting point of the old campaign.
func _old_saves() -> void:
	var missions := Story.missions()
	var old_ids := missions.slice(0, 45).map(func(m: Dictionary) -> String: return m.id)
	var gates := {}
	for extra: Dictionary in Story.extras():
		gates[extra.id] = int(extra.from)
	var flags := {"style": "gavin", "partner": "jonathan", "side": "fans", "coach": "logan"}
	for done: int in [0, 1, 7, 22, 44, 45]:
		current = "2.0 save with %d" % done
		var stars := {}
		for i in done:
			stars[old_ids[i]] = 1 + i % 3
		var story := {"stars": stars, "flags": flags if done > 30 else {}}
		if done == 45:
			story["secret"] = true
			stars["h01"] = 2
		var coins := int(save.profile.coins)
		_upgrade_from_200(story)
		_check(save.profile.story == story and int(save.profile.coins) == coins, "upgrade changed the story section or coins")
		_check(Story.cleared() == done and Story.next_id() == missions[done].id, "wrong Continue Story mission")
		for i in missions.size():
			_check(Story.stars(missions[i].id) == int(stars.get(missions[i].id, 0)) and Story.unlocked(missions[i].id) == (i <= done), "wrong stars or lock on " + missions[i].id)
			_check(not Story.advanced(missions[i].id), "invented an Advanced clear")
		for chapter in Story.chapters().size():
			_check(Story.chapter_cleared(chapter + 1) == (done >= (chapter + 1) * 15), "wrong chapter badge %d" % (chapter + 1))
		for id: String in gates:
			_check(Story.unlocked(id) == (done >= gates[id]), "wrong dojo gate " + id)
		_check(Story.beat_the_master() == (done == 45) and not Story.beat_the_master("c6m15"), "secret victories mixed up")
		if done < 45:
			_check(not Story.complete(missions[45], 3) and Story.stars("c4m01") == 0, "chapter 4 opened before the chapter 3 final")
		var screen = load("res://UI/Screens/story.tscn").instantiate()
		root.add_child(screen)
		screen.enter({})
		_check(screen._tabs.size() == Story.chapters().size() and screen._mission.id == missions[done].id and not screen._play.disabled and screen._resume.visible, "campaign list opens elsewhere")
		_check("%d / %d cleared" % [done, missions.size()] in str(screen._heading.get_children().map(func(c: Node) -> String: return str(c.get("text")))), "wrong progress heading")
		screen.queue_free()
		await process_frame
	# The finished 2.0 player: a replay pays nothing, Advanced is recorded, the next chapter pays once.
	current = "c3m15"
	var held := int(save.profile.coins)
	var finale := Story.mission(current)
	_check(Story.complete(finale, 1) and Story.stars(current) == 3 and int(save.profile.coins) == held, "replay after the upgrade changed stars or coins")
	_check(Story.complete(finale, 1, false, "hard") and Story.advanced(current) and Story.stars(current) == 3 and int(save.profile.coins) == held, "Advanced replay")
	save.load_profile()
	_check(Story.advanced(current) and Story.beat_the_master() and not Story.has_extra_round(current), "old victory receipt or new promotion rules lost on reload")
	_check(not Story.finish_secret_trial(true, current), "old receipt opened a retired trial")
	# Answers given in 2.0 decide the new cast without asking again.
	var lesson := Story.resolved(Story.mission("c1m08"))
	_check(lesson.opponents == ["kyle"] and lesson.steps.map(func(s: Dictionary) -> String: return s["do"]) == ["duck", "kick"], "2.0 style ignored in the intro lesson")
	_check(Story.resolved(Story.mission("c2m03")).opponents == ["jonathan"] and Story.resolved(Story.mission("c2m10")).opponents == ["annemarie"], "2.0 practice partners changed")
	_check(Story.resolved(Story.mission("c3m12")).stages[0].opponents == ["logan"], "2.0 coach ignored at practice")
	var exhibition := Story.resolved(Story.mission("c4m10"))
	_check(exhibition.ally == "logan" and exhibition.opponents == ["jonathan", "isaiah"] and "Jonathan" in exhibition.objective, "2.0 choices ignored in chapter 4")
	var partners := Story.resolved(Story.mission("c4m13"))
	_check(partners.opponents == ["jonathan"] and partners.stages[0].opponents == ["annemarie"], "2.0 side choice ignored in chapter 4")
	var first := missions[45] as Dictionary
	current = first.id
	_conversation(first, false)
	var result: Dictionary = await _play(first, 45)
	_check(result.get("won") == true and Story.cleared() == 46 and Story.next_id() == "c4m02", "first new mission after the upgrade")
	# A file from the real 2.0.0 code. It holds a scattered campaign and an unrelated value under a new choice name.
	current = "2.0.0 fixture"
	var fixture: Dictionary = Files.parse(str(Files.parse(Files.read_text(FIXTURE)).data))
	_load_file(fixture)
	_check(Story.stars("c1m01") == 3 and Story.stars("c2m08") == 2 and Story.stars("c3m15") == 1 and Story.cleared() == 3, "fixture stars changed")
	_check(Story.beat_the_master() and not Story.beat_the_master("c6m15") and Story.next_id() == "c1m02" and int(save.profile.coins) == 7654, "fixture progress changed")
	_check(Story.unlocked("c4m01") and not Story.unlocked("c4m02"), "fixture locks")
	_check(not Story.answered("rival") and Story.flag("rival") == "kaden" and save.profile.story.flags.rival == "spared", "an unknown old value was used or removed")
	_check(Story.resolved(Story.mission("c4m15")).ally == "kaden", "default rival")
	print("SAVES checked, coins=", save.profile.coins)


## Flags that change this mission, taken from its own data.
func _flags_of(row: Dictionary) -> Array:
	var text := JSON.stringify(row)
	return _options().keys().filter(func(id: String) -> bool:
		return row.get("variants", {}).has(id) or "\"$%s\"" % id in text or "{%s}" % id in text)


func _options() -> Dictionary:
	var out := {}
	for m: Dictionary in Story.missions():
		if m.has("choice"):
			out[m.choice.flag] = {"mission": m, "values": m.choice.options.map(func(o: Dictionary) -> String: return o.value)}
	return out


## Every combination is checked for cast and text. Every value of every flag is picked on screen and fought.
func _branches(chapter: int) -> void:
	var options := _options()
	var fought := 0
	var read := 0
	for row: Dictionary in Story.missions():
		var used := _flags_of(row)
		if row.chapter != chapter or used.is_empty():
			continue
		var combos: Array = [{}]
		for id: String in used:
			var next: Array = []
			for combo: Dictionary in combos:
				for value: String in options[id].values:
					next.append(combo.merged({id: value}))
			combos = next
		current = row.id
		var held: Dictionary = save.profile.duplicate(true)
		for combo: Dictionary in combos:
			save.profile.story.flags.merge(combo, true)
			_check_branch(row, combo)
			read += 1
		save.profile = held
		var most := 0
		for id: String in used:
			most = maxi(most, options[id].values.size())
		var seen := {}
		for n in most:
			var picks := {}
			for id: String in used:
				var values: Array = options[id].values
				picks[id] = values[n % values.size()]
				await _pick(id, picks[id])
			current = row.id
			var form := Story.resolved(row)
			for text: String in ["dialogue", "aside", "after", "choice"]:
				form.erase(text)
			_conversation(row, true)
			if seen.has(str(form)):
				continue
			seen[str(form)] = true
			var result: Dictionary = await _play(row, Story.missions().find(row) + n * 100)
			_check(result.get("won") == true, "branch not cleared " + str(picks))
			print("BRANCH ", current, " ", picks, " ally=", form.ally, " opponents=", form.opponents, " bonus=", form.bonus)
			fought += int(result.get("won") == true)
	print("BRANCHES chapter ", chapter, " combinations=", read, " fought=", fought)


func _check_branch(row: Dictionary, combo: Dictionary) -> void:
	var m := Story.resolved(row)
	var where := " " + str(combo)
	var text := JSON.stringify(m)
	_check(not "$" in text and not RegEx.create_from_string("\\{\\w+\\}").search(text), "placeholder left" + where)
	_check(Setup.BONUSES.has(m.bonus_rule) and m.bonus != "", "bonus" + where)
	for i in Setup.rounds(m):
		var part := Setup.part(m, i)
		var cast: Array = Setup.foes(part, i).duplicate()
		if Setup.ALLY_KINDS.has(part.kind):
			cast.append(part.ally)
			if part.kind == "squad":
				cast.append(part.ally2)
		if m.has("hero"):
			cast.append(m.hero)
		_check(Setup.known(part.kind) and not cast.is_empty() and part.objective != "", "part %d" % i + where)
		for id: String in cast:
			_check(cast.count(id) == 1 and (Setup.REEDBANK.has(id) or not root.get_node("Content").character(id).is_empty()), "%s on both sides or unknown" % id + where)


## Answers a story question again on a replay, with the buttons of the conversation.
func _pick(id: String, value: String) -> void:
	var source: Dictionary = _options()[id].mission
	var before := current
	current = source.id
	if id == "honor" and not Story.honor_partners().has(value):
		_check(not Story.set_flag("honor", value), "an instructor you never trained with was accepted")
		await _pick("rival", value)
		current = source.id
	var after: bool = source.choice.when == "after"
	var screen = load("res://UI/Screens/story.tscn").instantiate()
	root.add_child(screen)
	screen.enter({"id": source.id, "after": after})
	if not after:
		_check(screen._read.visible, "a cleared mission does not offer its dialogue")
		screen._read.pressed.emit()
	for n in 40:
		if screen._choice_box.visible:
			break
		screen._advance.pressed.emit()
	var answer: Button = screen._choice_box.get_node_or_null("Choice_" + value)
	if _check(answer != null, "choice %s is not offered" % value):
		if id == "honor":
			_check(screen._choice_box.get_child_count() == 2, "the exhibition offers the two instructors you know")
		answer.pressed.emit()
		save.load_profile()
		_check(Story.flag(id) == value and Story.answered(id), "changed choice was not saved")
		for option: Dictionary in Story.resolved(source).choice.options:
			if option.value == value:
				_check_lines(screen, option.reply)
	screen.queue_free()
	current = before
	await process_frame


# ---------------------------------------------------------------- real key events
## Whole missions with the keyboard: list, conversation, choice, fight, result, epilogue, next mission.
## The app router changes screens and MatchView samples Controls. Only the clock runs faster.
func _keyboard(rows: Array) -> void:
	app = root.get_node("App")
	root.get_node("Settings").set_value("reduce_motion", true)
	Engine.physics_ticks_per_second = 1800
	Engine.max_physics_steps_per_frame = 120
	physics_frame.connect(_press_fight_keys)
	var cleared := 0
	var from_row: Array[String] = []
	# The older file these chapters start from may already hold later answers.
	for row: Dictionary in rows:
		if row.get("choice", {}).get("when") == "after" and save.profile.story.get("flags") is Dictionary:
			save.profile.story.flags.erase(row.choice.flag)
	_check(save.commit(), "flags")
	app.goto(&"story")
	await _settle()
	if not _check(app.current == &"story", "campaign did not open"):
		return
	current = rows[0].id
	if root.gui_get_focus_owner() == app.screen._rows[app.screen._selected]:
		await _key(KEY_ENTER)
	await _key(KEY_UP)
	await _key(KEY_LEFT)
	await _key(KEY_DOWN)
	_check(app.screen._difficulty.value() == "easy" and app.screen._play.has_focus(), "difficulty cannot be set with the arrow keys")
	for i in rows.size():
		var row: Dictionary = rows[i]
		current = row.id
		var started := Time.get_ticks_msec()
		var coins := int(save.profile.coins)
		var screen = app.screen
		# Without an epilogue the player lands on the mission's row instead of its button, one Enter earlier.
		if app.current == &"story" and screen._mission.id == current and screen._rows[screen._selected].has_focus():
			from_row.append(current)
			await _key(KEY_ENTER)
		if not _check(app.current == &"story" and screen._mission.id == current and screen._play.has_focus() and screen._play.text == "Start Mission", "list is not ready for the next mission, focus is on %s" % root.gui_get_focus_owner()):
			break
		_train_for(Story.resolved(row))
		await _key(KEY_ENTER)
		_check(screen._conversation.visible, "Enter did not open the conversation")
		await _read_with_keys(screen, row)
		await _settle()
		if not _check(app.current == &"story_match", "the conversation did not lead to the match"):
			break
		var game = app.screen
		var tries := 0
		while tries < 4:
			tries += 1
			attempted += 1
			while game._mode != game.Mode.RESULT and Time.get_ticks_msec() - started < 60000 * tries:
				await process_frame
			if game._outcome.get("won") == true or game._mode != game.Mode.RESULT:
				break
			failures += 1
			print("KEYS LOST ", current, " part ", game._round + 1, " ", game.session.reason, " -> ", game._primary.text)
			_check(game._primary.has_focus(), "retry is not focused")
			await _key(KEY_ENTER)
		if not _check(game._outcome.get("won") == true, "not cleared with the keyboard"):
			break
		wins += 1
		cleared += 1
		_check(Story.stars(current) > 0 and int(save.profile.coins) == coins + int(row.reward), "keyboard clear was not saved")
		_check(game._primary.has_focus() and game._primary.text == "Continue", "Continue is not focused")
		var stars := Story.stars(current)
		var ticks := int(game._outcome.ticks)
		await _key(KEY_ENTER)
		await _settle()
		screen = app.screen
		if not _check(app.current == &"story", "the result did not lead back to the story"):
			break
		if not Story.resolved(row).after.is_empty():
			_check(screen._conversation.visible, "no epilogue")
			await _read_with_keys(screen, row)
		print("KEYS ", current, " tries=", tries, " stars=", stars, " ticks=", ticks, " ms=", Time.get_ticks_msec() - started)
		await _settle()
	if cleared == rows.size() and rows[-1].id == "c6m15" and Story.stars("c6m15") > 0:
		await _trial_with_keys()
	physics_frame.disconnect(_press_fight_keys)
	Engine.physics_ticks_per_second = 60
	Engine.max_physics_steps_per_frame = 6
	print("KEYBOARD wins=", cleared, "/", rows.size(), " next=", Story.next_id(), " flags=", save.profile.story.get("flags"), " extra_enter=", from_row, " choices_reopened=", backed_out)
	_check(cleared == rows.size(), "not every mission was cleared with the keyboard")


## From Replay Mission one step left, Enter, and one fight. Either result has to lead back to the story.
func _trial_with_keys() -> void:
	current = "c6m15 trial"
	var screen = app.screen
	# The epilogue opens chapter seven. Return to the last class challenge by keyboard.
	if screen._mission.id == "c7m01":
		for event in InputMap.action_get_events(&"menu_tab_prev"):
			if event is InputEventKey:
				await _key(event.keycode if event.keycode != 0 else event.physical_keycode)
				break
		for i in screen._rows.size() - 1:
			await _key(KEY_DOWN)
		await _key(KEY_ENTER)
	_check(screen._mission.id == "c6m15" and screen._play.has_focus() and screen._play.text == "Replay Mission", "cannot return to the chapter 6 final")
	await _key(KEY_LEFT)
	if not _check(screen._trial.has_focus(), "the trial cannot be reached with the arrow keys"):
		return
	var story: Dictionary = (save.profile.story as Dictionary).duplicate(true)
	await _key(KEY_ENTER)
	await _settle()
	var game = app.screen
	if not _check(app.current == &"story_match" and game._kind == "secret_trial", "Enter did not start the trial"):
		return
	var started := Time.get_ticks_msec()
	while game._mode != game.Mode.RESULT and Time.get_ticks_msec() - started < 60000:
		await process_frame
	var won: bool = game._outcome.get("won") == true
	if won:
		story["standard_secret"] = true
	_check(save.profile.story == story, "the trial changed something besides the secret")
	print("KEYS TRIAL won=", won, " ", game._summary.text.replace("\n", " / "))
	if not won:
		await _key(KEY_DOWN)
		_check(game._leave.has_focus(), "Leave cannot be reached after a lost trial")
	await _key(KEY_ENTER)
	await _settle()
	_check(app.current == &"story" and app.screen._conversation.visible == won, "the trial did not lead back to the story")


## Enter through the lines. The last option of a question is reached with the down arrow.
func _read_with_keys(screen: Node, row: Dictionary) -> void:
	if screen._conversation.visible and screen._epilogue and not screen._question().is_empty():
		await _back_out_of_choice(screen, row)
	for n in 60:
		if app.current != &"story" or app._busy or not is_instance_valid(screen) or not screen._conversation.visible:
			return
		if screen._choice_box.visible:
			var last: Button = screen._choice_box.get_child(-1)
			for k in 4:
				if last.has_focus():
					break
				await _key(KEY_DOWN)
			_check(last.has_focus(), "the last option cannot be reached with the arrow keys")
			await _key(KEY_ENTER)
			choices += 1
			_check(Story.flag(row.choice.flag) == str(last.name).trim_prefix("Choice_"), "keyboard choice was not saved")
		else:
			await _key(KEY_ENTER)
	_check(false, "conversation never ended")


## Escape before the question asks it instead of dropping it. A second one may leave, and Read Dialogue asks again.
func _back_out_of_choice(screen: Node, row: Dictionary) -> void:
	var key: String = row.choice.flag
	_check(not Story.answered(key), "answered before the question")
	await _key(KEY_ESCAPE)
	if not _check(screen._conversation.visible and screen._choice_box.visible and not Story.answered(key), "Escape skipped the choice"):
		return
	await _key(KEY_ESCAPE)
	_check(app.current == &"story" and not screen._conversation.visible and not Story.answered(key) and screen._mission.id == row.id and screen._play.has_focus(), "a second Escape did not lead back to the list")
	await _key(KEY_LEFT)
	_check(screen._read.has_focus(), "Read Dialogue cannot be reached with the arrow keys")
	await _key(KEY_ENTER)
	if _check(screen._conversation.visible and screen._epilogue and not screen._question().is_empty(), "Read Dialogue does not ask an unanswered choice again"):
		backed_out += 1


func _settle() -> void:
	var from := Time.get_ticks_msec()
	await process_frame
	while (app._busy or (app._wipe != null and app._wipe.visible)) and Time.get_ticks_msec() - from < 15000:
		await process_frame
	await process_frame


func _send(code: Key, down: bool) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = down
	if code in [KEY_SHIFT, KEY_CTRL]:
		e.location = KEY_LOCATION_LEFT
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _key(code: Key) -> void:
	for down: bool in [true, false]:
		_send(code, down)
		await process_frame


## Runs before MatchView samples the seat, once per simulated tick.
func _press_fight_keys() -> void:
	var game = app.screen
	var want := 0
	if app.current == &"story_match" and is_instance_valid(game) and game._mode == game.Mode.PLAYING and game.session != null and game.session.sim != null:
		if game.session != key_session:
			key_session = game.session
			key_pilot = Pilot.new(key_session, game.view.cfg.seed, false)
			_hold(0)
		want = key_pilot.buttons()
	_hold(want)


func _hold(mask: int) -> void:
	var changed := mask ^ key_held
	key_held = mask
	for bit: int in KEYBOARD:
		if changed & bit:
			_send(KEYBOARD[bit], mask & bit != 0)


func _end() -> void:
	print("JOURNEY wins=", wins, " attempts=", attempted, " losses=", failures, " fights=", fight_ticks,
		" total_ticks=", all_ticks, " wall_ms=", Time.get_ticks_msec() - origin, " roster=", roster.keys(), " lines=", line_count, " steps=", step_count, " phases=", boss_phases, " errors=", errors)
	Files.cleanup()
	quit(0 if errors == 0 else 1)


func _style_for(mission: Dictionary) -> String:
	# The student's moveset is fixed for the whole mission. Look at the
	# chosen branch and all its parts before selecting a multi-hit special.
	for i in Setup.rounds(mission):
		if Setup.part(mission, i).kind == "mirror":
			continue # The mission lends the opponent's moveset.
		for task: Dictionary in Setup.steps(Setup.part(mission, i)):
			if task["do"] == "special" or (task["do"] == "combo" and task.count >= 4):
				return "kyle"
	return "kaden"


func _train_for(mission: Dictionary) -> void:
	var draft := Custom.active()
	var style := _style_for(mission)
	if draft.moveset != style:
		draft.moveset = style
		_check(Custom.save_slot(2, draft), "style change")
		save.load_profile()
		_check(Custom.active().moveset == style, "style did not persist")


func _play(row: Dictionary, index: int, retry_probe := false) -> Dictionary:
	var mission := Story.resolved(row)
	_train_for(mission)
	var game = load(MATCH).instantiate()
	root.add_child(game)
	game.set_process(false)
	var result := {}
	var expected_ticks := 0
	var expected_falls := 0
	var saved_ticks := 0
	var saved_falls := 0
	# Rounds of one series start over together. A later part can be tried again on its own.
	var intentional := (1 if Setup.opening_rounds(mission) > 1 else 2) if retry_probe else 0
	for attempt in (3 + intentional):
		seed(SEED + index * 100 + attempt)
		var coins := int(save.profile.coins)
		var best := Story.stars(current)
		if attempt == 0:
			game.enter({"mission":row, "difficulty":"easy"})
		else:
			var from_part: bool = not result.won and game._round >= Setup.opening_rounds(mission)
			var restart := retry_probe and from_part and attempt == 1
			var resume_part := from_part and not restart
			var next_round: int = game._round if resume_part else 0
			var retry: Button = game._retry if result.won or restart else game._primary
			_check(retry.visible and not retry.disabled, "retry unavailable")
			print("RETRY ", current, " ", retry.text, " expected_round=", next_round + 1)
			retry.pressed.emit()
			expected_ticks = saved_ticks if resume_part else 0
			expected_falls = saved_falls + 1 if resume_part else 0
			_check(game._round == next_round and game._outcome.is_empty(), "retry started on wrong round")
		attempted += 1
		var rounds: int = game._round
		while game._outcome.is_empty() and rounds < Setup.rounds(mission):
			var view = game.view
			var part := Setup.part(mission, rounds)
			_check_cast(view, part, rounds)
			_check_part(game, part, rounds)
			saved_ticks = expected_ticks
			saved_falls = expected_falls
			rounds += 1
			if not _drive_round(game, false, attempt < intentional and rounds == 2):
				break
			expected_ticks += game.session.fight_ticks
			expected_falls += game.session.value(0, C.F.FALLS)
			var stocks: int = game.session.value(0, C.F.STOCKS)
			var damage: int = game.session.value(0, C.F.DAMAGE)
			print("ROUND ", current, " ", rounds, "/", Setup.rounds(mission), " ", part.kind, " seed=", view.cfg.seed,
				" fight_ticks=", game.session.fight_ticks, " total_ticks=", view.sim.S[C.H.TICK])
			await process_frame
			if game._outcome.is_empty() and view == game.view:
				await process_frame
			if game._outcome.is_empty() and not _check(view != game.view, "round transition stalled"):
				break
			if game._outcome.is_empty():
				_check(Story.stars(current) == best and int(save.profile.coins) == coins, "paid for incomplete mission")
				if rounds < Setup.opening_rounds(mission):
					# Damage is stored in tenths. A gauntlet heals 30% between opponents, a rotation nothing.
					# Tournament bouts and loaned weapons start fresh.
					var carried: Array = {"gauntlet": [stocks, maxi(0, damage - 300)], "rotation": [stocks, damage],
						"championship": [int(mission.get("stocks", 2)), 0],
						"tournament": [1, int(mission.get("start_damage", 120)) * 10], "exchange": [int(mission.get("stocks", 3)), 0]}[mission.kind]
					_check([game.session.value(0, C.F.STOCKS), game.session.value(0, C.F.DAMAGE)] == carried,
						"%s starts the next round with the wrong stocks or damage" % mission.kind)
		result = game._outcome.duplicate()
		if not _check(not result.is_empty(), "no result"):
			break
		result["secret"] = game._secret
		var rating := int(game._stars)
		var session: Session = game.session
		var reward := int(row.reward.coins if row.reward is Dictionary else row.reward)
		save.load_profile()
		print("PLAY ", current, " ", mission.kind, " ", attempt + 1, " seed=", game.view.cfg.seed, " won=", result.won, " stars=", rating,
			" rounds=", rounds, " ticks=", result.ticks, " kos=", result.kos, " falls=", result.falls, " hits=", result.hits,
			" secret=", game._secret, " progress=", session.step, ":", session.amount(), "/", session.goal(), " reason=", session.reason)
		_check(int(save.profile.coins) == coins + (reward if result.won and best == 0 else 0), "coin delta")
		_check(not game._unsaved and Story.stars(current) == maxi(best, rating), "stars did not persist")
		_check(not result.secret or Story.beat_the_master(current), "secret did not persist")
		_check(result.ticks == expected_ticks and result.falls == expected_falls, "incorrect accumulated ticks or falls")
		if attempt < intentional:
			_check(not result.won and rounds == 2 and session.reason == "stocks", "expected a second-round stock loss")
		if not result.won:
			print("DETAIL jumps=", session.jumps, " ", session.counts)
		if result.won:
			var finished := rounds == Setup.rounds(mission)
			if mission.kind == "championship":
				finished = rounds in [2, 3] and game._series_wins == 2
			_check(finished and rating in [1, 2, 3], "rounds/stars")
			_check(expected_falls == 0 or rating < 3, "clean star after losing a stock")
			if mission.bonus_rule == "time":
				var bonus := expected_ticks <= int(mission.bonus_goal) * C.TICK_RATE
				_check(rating == 1 + int(expected_falls == 0) + int(bonus), "wrong clean or time star")
			break
		else:
			failures += 1
			_check(rating == 0, "stars on loss")
			var later: bool = game._round >= Setup.opening_rounds(mission)
			_check(game._primary.text == ("Try this part again" if later else "Try again"), "wrong retry action")
			_check(game._retry.visible == later and (not later or game._retry.text == "Restart mission"), "wrong restart action")
	game.leave()
	game.queue_free()
	await process_frame
	return result


func _drive_round(game: Node, secret: bool, walk_off := false) -> bool:
	var view = game.view
	var session: Session = game.session
	for requirement: Dictionary in session.steps:
		if requirement["do"] == "armed":
			_check(view.cfg.weapons, "armed objective with weapon pickups disabled")
	view.set_physics_process(false)
	game._begin()
	var readings := []
	session.step_done.connect(func(index: int) -> void:
		var active: Session = game.session
		if index + 1 < active.steps.size() and not active.steps[index + 1].say.is_empty():
			_check_speech(game, active.steps[index + 1].say)
			step_lines += 1
		readings.append([active.step, active.amount(), active.goal()]))
	var pilot := Pilot.new(session, view.cfg.seed, secret)
	var inputs := PackedInt32Array()
	inputs.resize(view.cfg.players.size())
	var falls_at_decision := -1
	var timeout := 360 if session.kind == "legacy_duel" else int(view.cfg.time) + 60
	while session.sim.S[C.H.PHASE] != C.Ph.DONE and session.sim.S[C.H.TICK] < timeout * C.TICK_RATE:
		var buttons := C.IN_LEFT if walk_off and session.sim.S[C.H.PHASE] == C.Ph.FIGHT else pilot.buttons()
		inputs[0] = controls._shape(0, buttons)
		for i: int in view._brains:
			inputs[i] = view._brains[i].think(session.sim)
		if session.sim.S[C.H.PHASE] == C.Ph.GAME_SET and session.sim.S[C.H.PHASE_T] == Session.Sim.GAME_SET_TICKS - 1:
			# The real final tick emits MatchView.finished and drives the result screen.
			view.input_override = func(_tick: int, _sim: RefCounted) -> PackedInt32Array: return inputs
			view._physics_process(1.0 / C.TICK_RATE)
			break
		session.advance(inputs)
		session.poll_events()
		if falls_at_decision < 0 and session.sim.S[C.H.PHASE] == C.Ph.GAME_SET:
			falls_at_decision = session.value(0, C.F.FALLS)
			if session.jump_limit >= 0:
				_check(session.jumps <= session.jump_limit or session.reason == "jumps", "won past the jump limit")
	if not _check(session.value(0, C.F.FALLS) == falls_at_decision, "fall credited after the result"):
		print("POST_MATCH_FALL ", current, " seed=", view.cfg.seed, " before=", falls_at_decision, " after=", session.value(0, C.F.FALLS), " stocks=", session.value(0, C.F.STOCKS))
	for index in readings.size():
		var reading: Array = readings[index]
		_check(reading[0] == index and reading[1] >= reading[2], "early objective completion")
		step_count += 1
	if session.outcome == 1 and not session.secret and not session.to_the_bell:
		_check(readings.size() == session.steps.size(), "missing objective")
	if session.sim.is_winner(0) and not session.phases.is_empty():
		boss_phases += session.phase
		# Phases follow knockouts. Outlasting the clock wins without them.
		_check(session.phase == session.phases.size() or (not session.steps.is_empty() and not session.secret), "missing trial phase")
	fight_ticks += session.fight_ticks
	all_ticks += session.sim.S[C.H.TICK]
	if not _check(session.sim.S[C.H.PHASE] == C.Ph.DONE, "hung round"):
		return false
	return true


func _check_speech(game: Node, line: Array) -> void:
	_check(game._say_box.visible and game._say.text == "%s:  %s" % line and not "{" in game._say.text, "incorrect in-fight line")


func _check_part(game: Node, part: Dictionary, index: int) -> void:
	var session: Session = game.session
	_check(game._round == index and session.kind == part.kind and game._objective.text == part.objective, "wrong round or objective")
	_check(session.steps == Setup.steps(part) and session.limit == part.get("limit", 0), "wrong drills or damage cap")
	var timed: bool = part.kind in ["survive", "protect", "guard", "team_survival"]
	if part.has("stocks"):
		_check(game.view.cfg.stocks == part.stocks, "wrong stock count")
	if part.has("seconds") and not timed:
		_check(game.view.cfg.time == part.seconds, "wrong timer")
	if timed:
		_check(game.view.cfg.time == part.goal, "wrong survival duration")
	if part.kind == "guard":
		_check(session.value(1, C.F.STOCKS) == 1, "the instructor to protect has more than one stock")
	if part.kind == "limited_jump":
		_check(session.jump_limit == part.jumps, "wrong jump limit")
	if part.kind == "no_ultimate" or part.get("ultimates") == false:
		_check(not game.view.cfg.ultimates, "ultimates are enabled")
	if part.get("first_ultimate") == true:
		_check(game.view.cfg.ultimates and session.value(session.enemies[0], C.F.ULT_METER) == C.ULT_MAX, "the opponent does not start with an ultimate")
	if part.kind in ["bell", "landing"]:
		_check(session.marker() != Vector2.INF, "no zone to stand in")
	if part.kind in ["sudden", "tournament"] or part.has("start_damage"):
		_check(session.value(0, C.F.DAMAGE) == part.get("start_damage", 120) * 10, "wrong opening damage")
	if index >= Setup.opening_rounds(game.mission):
		_check(session.hero_stocks == 0 and session.hero_damage == 0, "carried stocks or damage into new part")
		var number := index - Setup.opening_rounds(game.mission) + 2
		_check("Part %d of %d" % [number, game.mission.stages.size() + 1] in game._title.text, "wrong HUD part number")
		_check_speech(game, part.say)
		part_lines += 1
	elif index == 0 and not session.steps.is_empty() and not session.steps[0].say.is_empty():
		_check_speech(game, session.steps[0].say)


func _check_cast(view: Node, m: Dictionary, round_index: int) -> void:
	var cfg: Dictionary = view.cfg
	var hero: Dictionary = view.sim.loadouts[0]
	_check(cfg.arena == m.arena and cfg.players[0].kind == "human", "stage or seat")
	if m.has("hero"):
		_check(hero.id == m.hero, "historical exhibition")
	else:
		var student := Custom.active()
		var weapon := "spear"
		if m.kind == "exchange":
			weapon = Setup.LOANS[round_index]
			student.gear.weapon = weapon
			_check(view.sim.S[C.H.SIZE + C.F.WEAPON] == 1 and Custom.active().gear.weapon == "spear", "loaned weapon is not in hand, or replaced the student's own")
		elif m.get("restriction") == "heavy":
			weapon = "bamboo_staff"
			student.gear.weapon = weapon
		elif m.kind == "mirror":
			student.moveset = Setup.REEDBANK.get(m.opponents[0], {}).get("style", m.opponents[0])
			_check(hero.moves.map(func(v: Dictionary) -> String: return v.id) == view.sim.loadouts[1].moves.map(func(v: Dictionary) -> String: return v.id)
				or hero.custom.moveset == student.moveset, "borrowed moveset")
		_check(hero.id == "natalie" and hero.get("custom") == student and hero.stars.jump == 6 and hero.ultimate_id == "owen"
			and hero.weapon.id == weapon and hero.gear.outfit == "red", "student loadout")
	var partnered: bool = Setup.ALLY_KINDS.has(m.kind)
	_check(partnered == (m.ally != "") , "partner and mission type disagree")
	var expected: Array = [m.ally] if partnered else []
	if m.kind == "squad":
		expected.append(m.ally2)
	var allies := expected.size()
	expected.append_array(Setup.foes(m, round_index))
	_check(cfg.players.size() == expected.size() + 1, "opponent count")
	for i in cfg.players.size():
		var pl: Dictionary = cfg.players[i]
		roster[pl.char] = true
		if i > 0:
			_check(pl.get("reedbank", pl.char) == expected[i - 1] and view.sim.loadouts[i].id == pl.char, "opponent " + str(i))
			var is_ally: bool = i <= allies
			_check(pl.team == (0 if m.kind == "ffa" else (1 if is_ally else 2)), "wrong team")
			_check(pl.kind == ("dummy" if m.get("passive") == true and not is_ally else "cpu"), "wrong training partner")
			_check(pl.difficulty == ("normal" if is_ally else Setup.level("easy", m.get("skill", 0))), "wrong difficulty")
			_check(view._brains.has(i) == (pl.kind == "cpu"), "CPU missing")
			_check(pl.char != "mastergeorge" or pl.rarity == "grandmaster", "master rarity")


## Exercise the actual briefing and epilogue buttons without routing through the
## desktop. Stop before the final Start Mission click and pass its arguments
## directly to the combat screen, as App would.
func _conversation(row: Dictionary, after: bool, secret := false) -> void:
	var screen = load("res://UI/Screens/story.tscn").instantiate()
	root.add_child(screen)
	screen.enter({"id":current, "after":after, "secret":secret})
	var m := Story.resolved(row)
	if after and m.after.is_empty():
		_check(not screen._conversation.visible, "empty epilogue should advance")
		_check(Story.next_id().is_empty() or screen._mission.id == Story.next_id(), "continue after epilogue")
		screen.queue_free()
		return
	_check(screen._mission.id == current and screen._objective.text == m.objective, "wrong mission brief")
	_check(not screen._play.disabled and screen._play.text == ("Replay Mission" if after else "Start Mission"), "replay/start")
	if not after:
		_check(screen._resume.visible, "continue missing")
		_check(screen.MISSION_TYPES.has(m.kind), "no name for mission type " + m.kind)
		if screen._difficulty.value() == "normal":
			screen._difficulty._step(-1)
		_check(screen._difficulty.value() == "easy" and screen._difficulty.options.size() == 5, "difficulty")
		screen._resume.pressed.emit()
	var lines: Array = m.after if after else m.dialogue
	if secret and not m.secret_after.is_empty():
		lines = m.secret_after
	_check_lines(screen, lines)
	var choice: Dictionary = row.get("choice", {})
	if choice.get("when") == ("after" if after else "before"):
		choices += 1
		_check(not screen._skip.visible and not screen._aside.visible, "choice can be skipped")
		screen._advance.pressed.emit()
		var offered: Array = m.choice.options.filter(func(o: Dictionary) -> bool: return choice.flag != "honor" or Story.honor_partners().has(o.value))
		_check(screen._choice_box.get_children().map(func(b: Node) -> String: return str(b.name)) == offered.map(func(o: Dictionary) -> String: return "Choice_" + o.value), "wrong options")
		var option: Dictionary = offered.back()
		var answer: Button = screen._choice_box.get_node("Choice_" + str(option.value))
		_check(answer.visible and answer.text == option.label, "wrong choice")
		answer.pressed.emit()
		save.load_profile()
		_check(Story.answered(choice.flag) and Story.flag(choice.flag) == option.value, "choice reload")
		_check_lines(screen, option.reply)
		m = Story.resolved(row)
		_check(screen._objective.text == m.objective and screen._bonus.text == m.bonus, "brief does not follow the choice")
	_check(screen._advance.text == ("Continue" if after else "Start Mission"), "last dialogue action")
	_check(screen._aside.visible == (not after and not m.aside.is_empty()), "optional talk button")
	if screen._aside.visible:
		# Optional talk returns to the same line and never starts the match.
		var from: String = screen._speech.text
		screen._aside.pressed.emit()
		_check_lines(screen, m.aside)
		_check(screen._advance.text == "Return" and not screen._aside.visible, "optional talk ending")
		screen._advance.pressed.emit()
		_check(screen._conversation.visible and screen._speech.text == from and screen._advance.text == "Start Mission", "optional talk did not return")
		asides += 1
	screen.queue_free()


func _check_lines(screen: Node, lines: Array) -> void:
	_check(not lines.is_empty(), "empty dialogue")
	for i in lines.size():
		line_count += 1
		var line: Dictionary = lines[i]
		if i:
			screen._advance.pressed.emit()
		var id: String = screen._speaker_id(line.speaker)
		_check(Setup.REEDBANK.has(id) or not root.get_node("Content").character(id).is_empty(), "unknown speaker " + line.speaker)
		_check(screen._conversation.visible and screen._speech.visible and screen._speaker.text == line.speaker.to_upper()
			and screen._speech.text == line.text and line.text != "" and not "{" in line.text, "wrong dialogue line " + str(i))


## Independent 1x wall-clock sample. No call to advance(), no time scaling.
func _realtime_sample(row: Dictionary) -> void:
	current = row.id
	var replay := Story.stars(current) > 0
	var before := int(save.profile.coins)
	if not replay:
		_conversation(row, false)
	var game = load(MATCH).instantiate()
	root.add_child(game)
	seed(SEED + Story.missions().find(row) * 100)
	game.enter({"mission":row, "difficulty":"easy"})
	var started := Time.get_ticks_msec()
	var rounds := 0
	var total := 0
	var fighting := 0
	while game._outcome.is_empty() and rounds < Setup.rounds(game.mission):
		var view = game.view
		var session: Session = game.session
		var match_sim = view.sim
		var match_seed: int = view.cfg.seed
		_check_cast(view, Setup.part(game.mission, rounds), rounds)
		var pilot := Pilot.new(session, match_seed, false)
		var inputs := PackedInt32Array()
		inputs.resize(view.cfg.players.size())
		view.input_override = func(_tick: int, sim: RefCounted) -> PackedInt32Array:
			inputs[0] = controls._shape(0, pilot.buttons())
			for i: int in view._brains:
				inputs[i] = view._brains[i].think(sim)
			return inputs
		game._begin()
		while game._outcome.is_empty() and game._round == rounds and Time.get_ticks_msec() - started < 150000:
			await process_frame
		# StoryMatch replaces the previous view on finishing a part.
		if not _check(match_sim.S[C.H.PHASE] == C.Ph.DONE, "realtime round timed out"):
			break
		rounds += 1
		fighting += session.fight_ticks
		total += match_sim.S[C.H.TICK]
		print("REALTIME ROUND ", current, " ", rounds, " seed=", match_seed, " total_ticks=", match_sim.S[C.H.TICK], " fight_ticks=", session.fight_ticks)
	var elapsed := Time.get_ticks_msec() - started
	print("REALTIME ", current, " wall_ms=", elapsed, " total_ticks=", total, " fight_ticks=", fighting, " result=", game._outcome)
	_check(rounds == Setup.rounds(game.mission) and fighting == game._outcome.get("ticks"), "realtime totals")
	_check(game._outcome.get("won") == true and Story.stars(current) > 0, "realtime result")
	_check(not replay or before == int(save.profile.coins), "replay duplicated reward")
	game.leave()
	game.queue_free()
	await process_frame


func _challenge_modes() -> void:
	var total := 0
	for mode: Dictionary in Boss.modes():
		current = mode.id
		var board = load("res://UI/Screens/boss.tscn").instantiate()
		root.add_child(board)
		board.enter({"mode":current})
		var args: Dictionary = board.fight()
		board.queue_free()
		_check(args.boss == current and args.difficulty == mode.difficulty, "wrong boss mode")
		var game = load(MATCH).instantiate()
		root.add_child(game)
		game.set_process(false)
		seed(SEED + total)
		game.enter(args)
		var view = game.view
		var session: Session = game.session
		_check(view.cfg.players.back().char == "mastergeorge" and view.cfg.players.back().rarity == "grandmaster", "wrong boss")
		_check(view.cfg.players.size() == (3 if current == "coop" else 2), "partner count")
		var before := int(save.profile.coins)
		if not _drive_round(game, false):
			_check(false, "challenge timed out")
		await process_frame
		if game._outcome.is_empty():
			await process_frame
		var r: Dictionary = game._outcome
		var won: bool = r.get("won") == true
		save.load_profile()
		var record := Boss.record(current)
		_check(not game._unsaved and record.attempts == 1 and record.wins == int(won)
			and record.longest_ticks == session.fight_ticks and record.best_damage == r.get("dealt", -10) / 10, "boss records")
		var reward := 0
		for badge: Dictionary in Boss.badges():
			if badge.mode != current:
				continue
			var earned: bool = won
			if badge.needs == "seconds":
				earned = session.fight_ticks >= int(badge.count) * C.TICK_RATE
			elif badge.needs == "damage":
				earned = record.best_damage >= int(badge.count)
			_check(Boss.has_badge(badge.id) == earned, "wrong badge " + badge.id)
			if earned:
				reward += int(badge.reward)
		_check(int(save.profile.coins) - before == reward, "wrong badge reward")
		total += 1
		print("CHALLENGE ", current, " record=", record, " reward=", reward)
		game.leave()
		game.queue_free()
		await process_frame
	_check(total == 4 and Boss.totals().attempts == 4 and not save.owns("mastergeorge"), "challenge totals")


## Controller with game AI for ordinary sparring and short drills for specific objectives.
class Pilot:
	var referee: Session
	var brain := Brain.new()
	var secret: bool
	var outside := 0
	var punish := 0
	var blocks := 0
	var left := INF
	var right := -INF

	func _init(session: Session, match_seed: int, challenge: bool) -> void:
		referee = session
		brain.setup(0, "nightmare", match_seed)
		secret = challenge and session.secret_falls > 0
		for solid: Array in session.sim.arena.solids:
			left = minf(left, solid[0])
			right = maxf(right, solid[0] + solid[2])

	func _hero(field: int) -> int:
		return referee.value(0, field)

	func _pos(slot: int) -> Vector2:
		return Vector2(referee.value(slot, C.F.X), referee.value(slot, C.F.Y)) / C.SUB

	func _go(dx: float) -> int:
		return C.IN_RIGHT if dx > 0 else C.IN_LEFT

	func _approach(d: Vector2) -> int:
		var bits := _go(d.x) if absf(d.x) > 22 else 0
		if d.y < -35 and _hero(C.F.VY) >= 0 and not _hero(C.F.IN_PREV) & C.IN_JUMP:
			bits |= C.IN_JUMP
		if d.y < -35 and _hero(C.F.VY) < 0:
			bits |= C.IN_JUMP
		if d.y > 40:
			bits |= C.IN_DOWN
			if _hero(C.F.GROUNDED) and _hero(C.F.PLATFORM) >= 0 and not _hero(C.F.IN_PREV) & C.IN_JUMP:
				bits |= C.IN_JUMP
		return bits

	## A hop under a platform can end on top of it. Use the nearest open floor inside the ring.
	func _hop_x(mark: Vector2) -> float:
		for off in range(0, Session.MARKER_REACH - 2, 2):
			for x: float in [mark.x - off, mark.x + off]:
				if not referee.sim.arena.platforms.any(func(p: Array) -> bool: return p[1] < mark.y and x > p[0] - 2 and x < p[0] + p[2] + 2):
					return x
		return mark.x

	## Spend jumps only on the way back to the stage. A platform above can wait for the opponent to come down.
	func _few_jumps(normal: int) -> int:
		var at := _pos(0)
		var off := at.x < left or at.x > right
		if off and _hero(C.F.STATE) == C.St.LEDGE:
			return C.IN_UP
		if off and referee.jumps < referee.jump_limit:
			return normal
		return normal & ~C.IN_JUMP

	func buttons() -> int:
		var normal := brain.think(referee.sim)
		if referee.sim.S[C.H.PHASE] != C.Ph.FIGHT or referee.steps.is_empty() or secret:
			return normal
		var task := str(referee.steps[mini(referee.step, referee.steps.size() - 1)]["do"])
		if referee.jump_limit >= 0:
			return _few_jumps(normal)
		if referee.showing:
			return normal & ~C.IN_ULTIMATE
		if task in ["hit", "damage", "survive", "launch"]:
			return normal
		var at := _pos(0)
		var state := _hero(C.F.STATE)
		var grounded := _hero(C.F.GROUNDED) == 1
		if task == "recover":
			var outward := _go(at.x - (left + right) / 2)
			if state == C.St.LEDGE:
				return C.IN_UP
			if grounded:
				outside = 0
			elif at.x < left or at.x > right:
				outside += 1
			return normal if outside >= 10 else outward
		if at.x < left or at.x > right or state in [C.St.LEDGE, C.St.TUMBLE, C.St.HITSTUN, C.St.DOWN]:
			return normal
		if task == "marker":
			return _approach(referee.marker() - at)
		var foe := referee.enemies[0]
		if task in ["landing", "bell"]:
			var way := referee.marker() - at
			if task == "landing":
				# Run in, hop on the spot and drift back to the middle of the ring.
				way.x = _hop_x(referee.marker()) - at.x
				# Wait for horizontal momentum to settle before leaving the floor.
				# Otherwise the six-star jumper lands on the side platform and repeats.
				if grounded and absf(way.x) < 14 and absf(way.y) < 8:
					if abs(_hero(C.F.VX)) > C.SUB * 2:
						return 0
					return C.IN_JUMP if referee.fight_ticks % 3 == 0 else 0
				if grounded and absf(way.x) < 60 and absf(way.y) < 8:
					return _go(way.x) | C.IN_WALK
				if grounded:
					return _approach(way)
				# Hold down on descent to pass through high pads above a floor mark.
				var drift := _go(way.x) if absf(way.x) > 8 else 0
				return drift | (C.IN_DOWN if _hero(C.F.VY) > 0 else 0)
			if absf(way.x) > 70 or absf(way.y) > 8:
				return _approach(way)
			var gap := _pos(foe) - at
			if absf(gap.x) > 150 or absf(gap.y) > 110:
				return 0
			if referee.value(foe, C.F.STATE) == C.St.ATTACK:
				return C.IN_BLOCK
			return _go(gap.x) | (C.IN_HEAVY if referee.fight_ticks % 4 == 0 else 0)
		var d := _pos(foe) - at
		var dx := absf(d.x)
		var toward := _go(d.x)
		var tap := referee.fight_ticks % 3 == 0
		match task:
			"duck":
				return C.IN_DOWN if grounded and referee.fight_ticks % 12 == 0 else 0
			"punch", "kick":
				if not tap or not grounded or state > C.St.CROUCH or _hero(C.F.COMBO_T) > 0:
					return 0
				return C.IN_LIGHT if task == "punch" else referee.kick_button()
			"ultimate":
				return C.IN_ULTIMATE if grounded and tap else 0
			"armed":
				if _hero(C.F.WEAPON) > 0:
					return normal & ~(C.IN_WEAPON | C.IN_ULTIMATE)
				var item := referee.sim.nearest_pickup(0)
				if item.is_empty():
					return normal & ~C.IN_ULTIMATE
				if item.distance <= (C.PICKUP_RADIUS * C.SUB) ** 2:
					return C.IN_WEAPON if tap else 0
				return _approach(Vector2(item.x, item.y) / C.SUB - at)
			"block", "dodge", "counter":
				if task == "block" and referee.passive and grounded:
					return C.IN_BLOCK if referee.value(foe, C.F.STATE) == C.St.ATTACK else 0
				if referee.counts.block != blocks:
					blocks = referee.counts.block
					punish = referee.fight_ticks + 68
				if task == "counter" and referee.fight_ticks < punish:
					return toward | (C.IN_LIGHT if tap and dx < 135 else 0)
				if dx > 145 or absf(d.y) > 105:
					return _approach(d)
				if referee.value(foe, C.F.STATE) == C.St.ATTACK:
					return C.IN_DODGE if task == "dodge" else C.IN_BLOCK
				return 0
			"air":
				# Don't jump again on a platform above a stationary dummy.
				# Close the distance, short hop and kick on descent.
				if referee.sim.cfg.players[foe].kind == "dummy":
					if grounded:
						if dx > 64 or absf(d.y) > 70:
							return _approach(d)
						return C.IN_JUMP if tap else 0
					var drift := toward if dx > 24 else 0
					if _hero(C.F.VY) >= 0 and d.y < 155 and dx < 85:
						return drift | (C.IN_LIGHT if tap else 0)
					return drift | (C.IN_DOWN if d.y > 160 else 0)
				if grounded:
					return _approach(d) if dx > 160 else (C.IN_JUMP if tap else 0)
				return _approach(d) | (C.IN_LIGHT if tap and dx < 160 else 0)
			"throw":
				if state == C.St.GRAB_HOLD:
					return C.IN_UP
				return _approach(d) if dx > 75 or absf(d.y) > 60 else toward | (C.IN_GRAB if tap else 0)
			"special", "combo":
				if task == "special" or referee.goal() >= 4:
					if dx > 77 or absf(d.y) > 60:
						return _approach(d)
					if _hero(C.F.FACING) * d.x < 0:
						return toward
					return C.IN_SPECIAL if tap else 0
				if dx > 115 or absf(d.y) > 100:
					return _approach(d)
				if dx < 90 and _hero(C.F.FACING) * d.x >= 0:
					toward = 0
				return toward | (C.IN_LIGHT if tap else 0)
			"light", "heavy":
				if dx > 115 or absf(d.y) > 100:
					return _approach(d)
				var button := C.IN_LIGHT
				if task == "heavy":
					button = C.IN_HEAVY
				elif dx < 90 and _hero(C.F.FACING) * d.x >= 0:
					toward = 0
				return toward | (button if tap else 0)
		return normal
