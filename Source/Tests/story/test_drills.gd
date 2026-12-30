extends "res://Tests/coop/test_coop.gd"
## Run with qa111.py DRILL221 res://Tests/story/test_drills.gd.
## Reuse the delayed, lossy two-peer transport from the co-op suite.
const Referee := preload("res://Scripts/story/story_session.gd")
const Files := preload("res://Scripts/meta/user_files.gd")


func _initialize() -> void:
	await process_frame
	if not Files.is_temporary():
		quit(1)
		return
	content = root.get_node("Content")
	_practice()
	_instructors()
	_online()
	Files.cleanup()
	print("RESULT ", "PASS" if failed == 0 else "FAIL")
	quit(int(failed > 0))


func _lesson(steps: Array, teacher := "kyle", student := "noel") -> Referee:
	var part := {"kind": "technique", "passive": true, "restriction": "close", "arena": "dojo",
		"seconds": 0, "opponents": [teacher], "steps": steps}
	var cfg := Setup.config(content, part, [Setup.fighter(content, student)], "normal", 0, 79)
	var sim := Sim.new()
	sim.setup(cfg, content.loadouts_for(cfg), content.arena(cfg.arena))
	var ref := Referee.new()
	Setup.referee(ref, part, cfg)
	ref.start(sim, cfg)
	_play(ref, 0, Sim.COUNTDOWN_TICKS + 1)
	return ref


func _play(ref: Referee, bits: int, frames := 1) -> void:
	for i in frames:
		ref.advance(PackedInt32Array([bits, 0]))
		ref.poll_events()


func _practice() -> void:
	var ref := _lesson([{"do": "duck", "count": 2}, {"do": "punch"}, {"do": "kick"}, {"do": "duck"}])
	_play(ref, C.IN_DOWN, 120)
	check(ref.amount() == 1 and ref.step == 0, "held Down only counts one grounded crouch")
	_play(ref, 0)
	_play(ref, C.IN_JUMP)
	_play(ref, 0, 8)
	_play(ref, C.IN_DOWN | C.IN_LIGHT)
	_play(ref, 0, 100)
	check(ref.amount() == 1 and ref.counts.punch == 0 and ref.counts.kick == 0 and ref._swings[0] > 0,
		"airborne attack and Down do not count as grounded practice")
	_play(ref, C.IN_LIGHT)
	_play(ref, 0, 60)
	_play(ref, C.IN_DOWN)
	check(ref.step == 1 and ref.amount() == 0 and ref.counts.punch == 1, "early practice counts only for the bonus")
	_play(ref, 0)
	_play(ref, C.IN_LIGHT)
	_play(ref, 0, 60)
	check(ref.kick_button() == (C.IN_DOWN | C.IN_LIGHT), "Noel's Heavy is a straight punch, so the lesson prompts his low kick")
	_play(ref, C.IN_DOWN | C.IN_LIGHT)
	_play(ref, 0, 120)
	check(ref.step == 3 and ref.counts.punch == 2 and ref.counts.kick == 1 and ref.counts.light == 0
		and ref.counts.heavy == 0 and ref.value(0, C.F.HITS) == 0, "whiffs advance practice but not hit-based objectives")
	for id: String in ["duck", "punch", "kick"]:
		var bonus := {"bonus_rule": id, "bonus_goal": ref.counts[id]}
		check(Setup.bonus_met(bonus, ref.counts) and not Setup.bonus_met(bonus.merged({"bonus_goal": int(ref.counts[id]) + 1}, true), ref.counts),
			id + " bonus checks the mission total against its goal")
	_play(ref, C.IN_DOWN)
	check(ref.outcome == 1 and ref.counts.duck == 3 and ref._swings[1] == 0, "final crouch completes the ordered lesson in place")


func _instructors() -> void:
	for teacher: String in content.character_ids():
		var ref := _lesson([{"do": "block", "count": 2}, {"do": "duck"}], teacher)
		var expected := (C.IN_DOWN | C.IN_LIGHT) if teacher in ["annemarie", "mastergeorge", "noel"] else C.IN_HEAVY
		check(ref.kick_button(1) == expected, teacher + " gets a kick hint for the correct moveset")
		for i in 720:
			_play(ref, C.IN_BLOCK if ref.value(1, C.F.STATE) == C.St.ATTACK else 0)
			if ref.step == 1:
				break
		_play(ref, 0, 2 * Referee.FEED_TICKS)
		check(ref.step == 1 and ref.counts.block == 2 and ref._swings[1] == 2 and ref.value(0, C.F.DMG_TAKEN) == 0,
			teacher + " delivers two isolated, blockable strikes and stands down")


func _same_drill() -> bool:
	var t := mini(peers[0].confirmed_tick(), peers[1].confirmed_tick()) - 1
	t = mini(t, mini(peers[0].tick, peers[1].tick) - 2)
	return same() and peers[0]._history.has(t) and peers[0]._history[t] == peers[1]._history.get(t)


func _online() -> void:
	pair({"mode": "story", "id": "c1m02"})
	for i in Sim.COUNTDOWN_TICKS + 10:
		step()
	for i in 40:
		step(0, C.IN_DOWN)
	check(_same_drill() and peers[0].story.amount() == 1 and peers[1].story.amount() == 1, "guest holds a single crouch across rollback")
	for i in 30:
		step(C.IN_DOWN, C.IN_DOWN)
	check(_same_drill() and peers.all(func(s: Session) -> bool: return s.story.outcome == 1 and s.story.counts.duck == 2),
		"each student can contribute one distinct crouch")
	pair({"mode": "story", "id": "c1m15", "choices": {"style": "noel"}})
	var controls := root.get_node("Controls")
	check(Setup.drill_hint("kick", controls, peers[0].story, 0).contains("Heavy")
		and Setup.drill_hint("kick", controls, peers[1].story, 1).contains("Down"), "host and guest see their own kick buttons")
	for i in Sim.COUNTDOWN_TICKS + 10:
		step()
	for i in 480:
		var guard := C.IN_BLOCK if i >= 100 else 0
		step(C.IN_LIGHT if i == 8 else (C.IN_HEAVY if i == 65 else guard), C.IN_LIGHT if i == 18 else guard)
		if peers[0].story.outcome == 1 and peers[1].story.outcome == 1:
			break
	for i in 14:
		step()
	check(_same_drill() and peers.all(func(s: Session) -> bool:
		return (s.stats.rollbacks > 0 and not s.failed and s.story.outcome == 1 and s.story.counts.punch == 2
			and s.story.counts.kick == 1 and s.story.counts.block == 1 and s.story._swings[2] == 1)),
		"the co-op instructor descends, feeds one block and both peers finish with identical practice counts")
