extends SceneTree
## Independent campaign playthrough. Only the temporary headless QA profile is allowed.
## Drive a real human seat with button masks. All other seats, phase transitions,
## round carry, awards and results belong to StoryMatch. Never write sim state,
## call an objective setter or manufacture a completion.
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
var step_count := 0
var boss_phases := 0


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
	if not _create_student():
		_end()
		return
	if not _check((load(MATCH) as PackedScene).can_instantiate() and load("res://Scripts/story/story_match.gd").can_instantiate()
			and load("res://UI/Screens/story.gd").can_instantiate(), "campaign script compilation"):
		_end()
		return
	if OS.get_environment("JOURNEY_SAMPLE") == "realtime":
		await _realtime_sample(missions[0])
		_end()
		return
	if OS.get_environment("JOURNEY_SAMPLE") == "challenges":
		await _challenge_modes()
		_end()
		return
	var titles := {}
	for index in missions.size():
		var row: Dictionary = missions[index]
		current = row.id
		_check(not titles.has(row.title), "repeated mission title")
		titles[row.title] = true
		_check(Story.next_id() == current and Story.unlocked(current), "continue/unlock")
		if index + 1 < missions.size():
			_check(not Story.unlocked(missions[index + 1].id), "next mission open too early")
		_conversation(row, false)
		var result: Dictionary = await _play(row, index)
		if not result.get("won", false):
			_check(false, "no clear")
			_end()
			return
		wins += 1
		_conversation(row, true)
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
	_check(Story.next_id() == "" and Story.cleared() == missions.size(), "campaign not cleared")
	_check(not save.owns("mastergeorge"), "story granted Master George")
	_check(roster.size() >= 15, "missing cast")
	print("CAMPAIGN wins=", wins, " attempts=", attempted, " losses=", failures, " fights=", fight_ticks, " total_ticks=", all_ticks)
	_check(not Story.beat_the_master(), "evaluation should clear via steps before the knockout replay")
	for row: Dictionary in missions:
		if row.get("secret_falls", 0) > 0:
			current = row.id
			var replay: Dictionary = await _play(row, missions.find(row), true)
			_check(replay.get("secret") == true and Story.beat_the_master() and replay.kos >= row.secret_falls, "secret not earned")
	for extra: Dictionary in Story.extras():
		current = extra.id
		_check(Story.unlocked(current), "dojo challenge locked")
		var result: Dictionary = await _play(extra, missions.size() + int(extra.id.trim_prefix("h")) - 1)
		_check(result.get("won") == true and Story.cleared() == missions.size(), "dojo challenge")
	_check(not save.owns("mastergeorge"), "secret granted Master George")
	await _challenge_modes()
	await _realtime_sample(Story.mission("c1m07"))
	_end()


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


func _end() -> void:
	print("JOURNEY wins=", wins, " attempts=", attempted, " losses=", failures, " fights=", fight_ticks,
		" total_ticks=", all_ticks, " wall_ms=", Time.get_ticks_msec() - origin, " roster=", roster.keys(), " lines=", line_count, " steps=", step_count, " phases=", boss_phases, " errors=", errors)
	Files.cleanup()
	quit(0 if errors == 0 else 1)


func _play(row: Dictionary, index: int, secret := false) -> Dictionary:
	# Kyle's neutral special is a real multi-hit option for the long combo
	# and the fundamental drill. Change the same slot in the normal creator.
	var draft := Custom.active()
	var style: String = "kyle" if row.id == "c1m02" or (row.kind == "combo" and row.goal >= 4) else "kaden"
	if draft.moveset != style:
		draft.moveset = style
		_check(Custom.save_slot(2, draft), "style change")
		save.load_profile()
		_check(Custom.active().moveset == style, "style did not persist")
	var game = load(MATCH).instantiate()
	root.add_child(game)
	game.set_process(false)
	var result := {}
	for attempt in 3:
		seed(SEED + index * 100 + attempt + (50 if secret else 0))
		var coins := int(save.profile.coins)
		var best := Story.stars(current)
		if attempt == 0:
			game.enter({"mission":row, "difficulty":"easy"})
		else:
			var retry: Button = game._retry if result.get("won") == true else game._primary
			_check(retry.visible and not retry.disabled, "retry unavailable")
			retry.pressed.emit()
		attempted += 1
		var mission: Dictionary = game.mission
		var rounds := 0
		while game._outcome.is_empty() and rounds < Setup.rounds(mission):
			var view = game.view
			_check_cast(view, mission, rounds)
			rounds += 1
			if not _drive_round(game, secret):
				break
			await process_frame
			if game._outcome.is_empty() and view == game.view:
				await process_frame
			if game._outcome.is_empty() and not _check(view != game.view, "round transition stalled"):
				break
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
		if result.won:
			_check(rounds == Setup.rounds(mission) and rating in [1, 2, 3], "rounds/stars")
			if not secret or game._secret:
				break
		else:
			failures += 1
			_check(rating == 0, "stars on loss")
	game.leave()
	game.queue_free()
	await process_frame
	return result


func _drive_round(game: Node, secret: bool) -> bool:
	var view = game.view
	var session: Session = game.session
	for requirement: Dictionary in session.steps:
		if requirement["do"] == "armed":
			_check(view.cfg.weapons, "armed objective with weapon pickups disabled")
	view.set_physics_process(false)
	game._begin()
	var readings := []
	session.step_done.connect(func(_index: int) -> void:
		var active: Session = game.session
		readings.append([active.step, active.amount(), active.goal()]))
	var pilot := Pilot.new(session, view.cfg.seed, secret)
	var inputs := PackedInt32Array()
	inputs.resize(view.cfg.players.size())
	while session.sim.S[C.H.PHASE] != C.Ph.DONE and session.sim.S[C.H.TICK] < (view.cfg.time + 60) * C.TICK_RATE:
		inputs[0] = controls._shape(0, pilot.buttons())
		for i: int in view._brains:
			inputs[i] = view._brains[i].think(session.sim)
		session.advance(inputs)
		session.poll_events()
	for index in readings.size():
		var reading: Array = readings[index]
		_check(reading[0] == index and reading[1] >= reading[2], "early objective completion")
		step_count += 1
	if session.outcome == 1 and not session.secret and not session.to_the_bell:
		_check(readings.size() == session.steps.size(), "missing objective")
	if session.sim.is_winner(0) and not session.phases.is_empty():
		boss_phases += session.phase
		_check(session.phase == session.phases.size(), "missing trial phase")
	fight_ticks += session.fight_ticks
	all_ticks += session.sim.S[C.H.TICK]
	if not _check(session.sim.S[C.H.PHASE] == C.Ph.DONE, "hung round"):
		return false
	# Deliver the unmodified final state through the real MatchView finish signal.
	view.input_override = func(_tick: int, _sim: RefCounted) -> PackedInt32Array: return PackedInt32Array()
	view._physics_process(1.0 / C.TICK_RATE)
	return true


func _check_cast(view: Node, m: Dictionary, round_index: int) -> void:
	var cfg: Dictionary = view.cfg
	var hero: Dictionary = view.sim.loadouts[0]
	_check(cfg.arena == m.arena and cfg.players[0].kind == "human", "stage or seat")
	if m.has("hero"):
		_check(hero.id == m.hero, "historical exhibition")
	else:
		_check(hero.id == "natalie" and hero.get("custom") == Custom.active() and hero.stars.jump == 6 and hero.ultimate_id == "owen"
			and hero.weapon.id == "spear" and hero.gear.outfit == "red", "student loadout")
	var expected: Array = [m.ally] if m.ally != "" else []
	expected.append_array([m.opponents[round_index]] if m.kind == "gauntlet" else m.opponents)
	_check(cfg.players.size() == expected.size() + 1, "opponent count")
	for i in cfg.players.size():
		var pl: Dictionary = cfg.players[i]
		roster[pl.char] = true
		if i > 0:
			_check(pl.char == expected[i - 1] and view.sim.loadouts[i].id == pl.char, "opponent " + str(i))
			_check(view._brains.has(i) == (pl.kind == "cpu"), "CPU missing")
			_check(pl.char != "mastergeorge" or pl.rarity == "grandmaster", "master rarity")


## Exercise the actual briefing and epilogue buttons without routing through the
## desktop. Stop before the final Start Mission click and pass its arguments
## directly to the combat screen, as App would.
func _conversation(row: Dictionary, after: bool) -> void:
	var screen = load("res://UI/Screens/story.tscn").instantiate()
	root.add_child(screen)
	screen.enter({"id":current, "after":after})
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
		if screen._difficulty.value() == "normal":
			screen._difficulty._step(-1)
		_check(screen._difficulty.value() == "easy" and screen._difficulty.options.size() == 5, "difficulty")
		screen._resume.pressed.emit()
	var lines: Array = m.after if after else m.dialogue
	_check_lines(screen, lines)
	var choice: Dictionary = row.get("choice", {})
	if choice.get("when") == ("after" if after else "before"):
		_check(not screen._skip.visible, "choice can be skipped")
		screen._advance.pressed.emit()
		var option: Dictionary = choice.options.back()
		var answer: Button = screen._choice_box.get_node("Choice_" + str(option.value))
		_check(answer.visible and answer.text == option.label, "wrong choice")
		answer.pressed.emit()
		save.load_profile()
		_check(Story.answered(choice.flag) and Story.flag(choice.flag) == option.value, "choice reload")
		_check_lines(screen, option.reply)
	_check(screen._advance.text == ("Continue" if after else "Start Mission"), "last dialogue action")
	screen.queue_free()


func _check_lines(screen: Node, lines: Array) -> void:
	_check(not lines.is_empty(), "empty dialogue")
	for i in lines.size():
		line_count += 1
		var line: Dictionary = lines[i]
		if i:
			screen._advance.pressed.emit()
		var id: String = screen._speaker_id(line.speaker)
		_check(not root.get_node("Content").character(id).is_empty(), "unknown speaker " + line.speaker)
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
	var view = game.view
	var pilot := Pilot.new(game.session, view.cfg.seed, false)
	var inputs := PackedInt32Array()
	inputs.resize(view.cfg.players.size())
	view.input_override = func(_tick: int, sim: RefCounted) -> PackedInt32Array:
		inputs[0] = controls._shape(0, pilot.buttons())
		for i: int in view._brains:
			inputs[i] = view._brains[i].think(sim)
		return inputs
	var started := Time.get_ticks_msec()
	game._begin()
	while game._outcome.is_empty() and Time.get_ticks_msec() - started < 150000:
		await process_frame
	var elapsed := Time.get_ticks_msec() - started
	print("REALTIME ", current, " seed=", view.cfg.seed, " wall_ms=", elapsed, " total_ticks=", view.sim.S[C.H.TICK],
		" fight_ticks=", game.session.fight_ticks, " result=", game._outcome)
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
		secret = challenge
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

	func buttons() -> int:
		var normal := brain.think(referee.sim)
		if referee.sim.S[C.H.PHASE] != C.Ph.FIGHT or referee.steps.is_empty() or secret:
			return normal
		var task := str(referee.steps[referee.step]["do"])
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
		var d := _pos(foe) - at
		var dx := absf(d.x)
		var toward := _go(d.x)
		var tap := referee.fight_ticks % 3 == 0
		match task:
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
