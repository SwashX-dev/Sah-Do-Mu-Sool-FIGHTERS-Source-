extends RefCounted
## MatchView session: ordinary MatchSim physics, scripted dummy, evidence-based lessons.
## Only this isolated lesson session sets training checkpoints. No profile or economy access.

signal changed()
signal lesson_completed(index: int)
signal demonstration_finished()

const C := preload("res://Scripts/sim/sim_const.gd")
const Sim := preload("res://Scripts/sim/match_sim.gd")
const Brain := preload("res://Scripts/ai/ai_brain.gd")
const Book := preload("res://Scripts/tutorial/curriculum.gd")

var chapter := 0
var step := 0
var complete := false
var demonstrating := false
var paused := false
var input_bits := 0
var feedback := ""
var launch_low := 0
var launch_high := 0
var sim: Sim
var ticks := 0
var evidence: Dictionary = {}
## Accessibility settings that change how a lesson's buttons work. The screen sets them.
var toggle_charge := false
var toggle_block := false

var _events: Array = []
var _baseline := PackedInt64Array()
var _brain: RefCounted
var _demo_brain: RefCounted
var _step_tick := 0
var _move_x := 0
var _sprint_ticks := 0
var _charge := 0
var _reset_in := 0
var _success_ticks := 0
var _release := true
var _demo_complete := false
var _practice_over := false
var _air_attack := false
var _worn := false


func start(p_sim: RefCounted, _cfg: Dictionary) -> void:
	sim = p_sim as Sim
	# Lessons skip the match countdown; practice retains its real countdown and result.
	if chapter != 15:
		sim.S[C.H.PHASE] = C.Ph.FIGHT
		sim.S[C.H.PHASE_T] = 0
	_baseline = sim.save_state()
	_brain = Brain.new()
	_brain.call(&"setup", 1, "easy", 111)
	_demo_brain = Brain.new()
	_demo_brain.call(&"setup", 0, "normal", 112)
	retry(demonstrating)


func retry(demo: bool = false) -> void:
	if sim == null:
		return
	demonstrating = demo
	paused = false
	step = 0
	complete = false
	_demo_complete = false
	_practice_over = false
	input_bits = 0
	ticks = 0
	_step_tick = 0
	_success_ticks = 0
	_reset_in = 0
	_sprint_ticks = 0
	_charge = 0
	_air_attack = false
	_worn = false
	launch_low = 0
	launch_high = 0
	evidence.clear()
	_events.clear()
	feedback = "Watch the demonstration" if demo else "Your turn"
	_release = not demo
	sim.load_state(_baseline.duplicate())
	_brain.call(&"setup", 1, "easy", 111)
	_demo_brain.call(&"setup", 0, "normal", 112)
	_checkpoint()
	changed.emit()


func advance(local_inputs: PackedInt32Array) -> int:
	if sim == null or paused:
		return 0
	if complete or _practice_over:
		return 0
	if _demo_complete:
		_success_ticks += 1
		if _success_ticks >= 75:
			retry(false)
			demonstration_finished.emit()
		return 0
	ticks += 1
	_step_tick += 1
	var player := demo_input() if demonstrating else (int(local_inputs[0]) if not local_inputs.is_empty() else 0)
	# Starting/resuming/retrying never consumes the button which confirmed that UI action.
	if _release:
		if player == 0:
			_release = false
		player = 0
	input_bits = player
	if _reset_in > 0:
		_reset_in -= 1
		if _reset_in == 0:
			_checkpoint(true)
			_step_tick = 0
			feedback = "Try the same attack at 100%" if step > 0 else "Dummy back at 0%. Tap Heavy once, without a direction."
			changed.emit()
		player = 0
	var inputs := PackedInt32Array([player, _dummy_input()])
	var old_x := value(0, C.F.X)
	sim.step(inputs)
	_events.append_array(sim.events)
	_charge = maxi(_charge, value(0, C.F.CHARGE))
	if _reset_in == 0:
		_observe(player, old_x)
	if not complete and not _demo_complete and chapter != 15:
		_rescue()
	if demonstrating and chapter == 15 and ticks >= 600:
		retry(false)
		demonstration_finished.emit()
	return 1


func poll_events() -> Array:
	var out := _events
	_events = []
	return out


func status() -> Dictionary:
	return {"ping": 0, "rollback": 0, "stalled": false, "quality": 4, "desync": false}


func finish() -> void:
	sim = null
	_events.clear()


func value(slot: int, field: int) -> int:
	return int(sim.S[C.H.SIZE + slot * C.F.SIZE + field]) if sim != null else 0


func _put(slot: int, field: int, val: int) -> void:
	sim.S[C.H.SIZE + slot * C.F.SIZE + field] = val


func _position(slot: int, x: int, y: int = 0, grounded: bool = true) -> void:
	_put(slot, C.F.X, x * C.SUB)
	_put(slot, C.F.Y, y * C.SUB)
	_put(slot, C.F.FACING, 1 if slot == 0 else -1)
	_put(slot, C.F.GROUNDED, int(grounded))
	_put(slot, C.F.STATE, C.St.IDLE if grounded else C.St.AIR)
	_put(slot, C.F.PLATFORM, -1)


func _checkpoint(preserve_clock: bool = false) -> void:
	if chapter == 15:
		return
	var clock := int(sim.S[C.H.TICK])
	sim.load_state(_baseline.duplicate())
	if preserve_clock:
		sim.S[C.H.TICK] = clock
	_position(0, -70)
	_position(1, 0)
	match chapter:
		0, 1:
			_position(0, -100)
			_position(1, 430)
		2:
			_position(0, -330)
			_position(1, 430)
		8:
			_position(0, -30)
			_position(1, 0)
		9:
			_position(0, -740, 60, false)
			_position(1, 430)
		10:
			_put(1, C.F.DAMAGE, 1000 if step > 0 else 0)
		11, 12:
			_position(0, -130)
			sim.S[C.H.PICKUP_X] = -140 * C.SUB
			sim.S[C.H.PICKUP_Y] = 0
			sim.S[C.H.PICKUP_T] = 1
			sim.S[C.H.OTHER_T] = -1
		13:
			_put(0, C.F.ULT_METER, C.ULT_MAX)
		14:
			_position(0, -280)
			_position(1, 80)
	_move_x = value(0, C.F.X)
	_charge = 0
	_air_attack = false
	_worn = false
	_release = not demonstrating


func _observe(player: int, old_x: int) -> void:
	if complete or _demo_complete:
		return
	if value(0, C.F.STATE) == C.St.SPRINT and absi(value(0, C.F.X) - old_x) > 0:
		_sprint_ticks += 1
	match chapter:
		0:
			if step == 0 and player & C.IN_LEFT and value(0, C.F.X) <= _move_x - 100 * C.SUB:
				_pass("Moved left")
				_move_x = value(0, C.F.X)
			elif step == 1 and player & C.IN_RIGHT and value(0, C.F.X) >= _move_x + 100 * C.SUB:
				_pass("Moved right")
				_sprint_ticks = 0
			elif step == 2 and _sprint_ticks >= 18:
				_pass("Sprint uses stamina")
		2:
			if step == 0 and value(0, C.F.GROUNDED) == 1 and value(0, C.F.PLATFORM) >= 0:
				_pass("Platform reached")
			elif step == 2 and value(0, C.F.GROUNDED) == 1 and value(0, C.F.Y) == 0:
				_pass("Safe landing")
		9:
			if step == 1 and value(0, C.F.GROUNDED) == 1 and absi(value(0, C.F.X)) <= 640 * C.SUB:
				_pass("Recovered to the stage")
		14:
			if step == 0 and _sprint_ticks >= 18:
				_pass("Speed tested; turn toward the dummy")
	for event: Array in sim.events:
		if complete or _demo_complete:
			break
		var type := int(event[0])
		var who := int(event[1])
		var attacker := int(event[4])
		var move: String = str(sim.move_def(0).get("id", ""))
		if who == 0 and type in [C.Ev.SWING, C.Ev.SPECIAL]:
			_air_attack = value(0, C.F.GROUNDED) == 0 and move.begins_with("air_")
			_charge = value(0, C.F.CHARGE)
		if type == C.Ev.HIT and attacker == 0:
			evidence["hit"] = true
			evidence["last_move"] = move
			match chapter:
				3:
					if move.begins_with("light"):
						_pass("Light hit connected")
				4:
					if move.begins_with("heavy") and _charge >= 200:
						_pass("Charged heavy connected")
					elif move.begins_with("heavy"):
						_hint("That heavy was not charged. Let it charge a little longer.")
				5:
					if move in ["light2", "light3"] and value(0, C.F.COMBO_HITS) >= 2:
						_pass("Two-hit chain connected")
				8:
					if _air_attack and move.begins_with("air_"):
						_pass("Aerial hit connected")
				10:
					if move == "heavy_side" and _charge < 100:
						if step == 0:
							launch_low = int(event[6])
							_pass("Watch the launch; resetting at 100%")
							_reset_in = 90
						else:
							launch_high = int(event[6])
							_pass("More damage, stronger launch")
					else:
						# Any other hit adds damage, so the comparison would no longer start where the lesson says.
						_reset_in = 60
						_hint("Use a quick Heavy without a direction. Resetting the dummy.")
				11:
					if step == 1 and value(0, C.F.WEAPON) != 0:
						_pass("Weapon hit connected")
				12:
					if step == 2 and value(0, C.F.WEAPON) == 0 and move.begins_with("light"):
						_pass("Your unarmed moves remain available")
				14:
					if step == 1 and move.begins_with("heavy"):
						_pass("Power tested")
				15:
					if step == 0:
						_pass("Hit landed. Play to the result")
		if who == 0:
			match chapter:
				1:
					if (step == 0 and type == C.Ev.JUMP) or (step == 1 and type == C.Ev.DJUMP):
						_pass("Jump" if step == 0 else "Double jump")
				2:
					if step == 1 and type == C.Ev.DROP:
						_pass("Dropped through")
				6:
					if step == 0 and type == C.Ev.BLOCKED:
						_pass("Blocked a strike")
					elif step == 1 and type in [C.Ev.DODGE, C.Ev.ROLL]:
						_pass("Dodge performed")
				7:
					if (step == 0 and type == C.Ev.GRAB) or (step == 1 and type == C.Ev.THROW):
						_pass("Grabbed" if step == 0 else "Thrown")
				9:
					if step == 0 and type == C.Ev.SPECIAL and move == "special_u" and value(0, C.F.GROUNDED) == 0:
						_pass("Recovery used; steer toward the ledge")
				11:
					if step == 0 and type == C.Ev.PICKUP:
						_pass("Staff equipped")
					elif step == 2 and type == C.Ev.DISCARD:
						_pass("Weapon put down")
					elif step == 1 and type == C.Ev.DISCARD:
						_hint("Pick the staff up again, then land a weapon attack.")
				12:
					if step == 0 and type == C.Ev.PICKUP:
						_put(0, C.F.DURABILITY, mini(value(0, C.F.DURABILITY_MAX), int(Book.data().get("durability_sample_ticks", 240))))
						_worn = true
						_pass("Watch the worn staff's remaining time")
					elif step == 1 and type == C.Ev.WEAPON_BREAK and _worn:
						_pass("Weapon expired; move close and fight unarmed")
					elif step == 1 and type == C.Ev.DISCARD:
						_hint("Pick the staff up again. Its timer only runs while you hold it.")
				13:
					if (step == 0 and type == C.Ev.ULTIMATE) or (step == 1 and type == C.Ev.ULT_IMPACT and attacker == 1):
						_pass("Ultimate activated" if step == 0 else "Mark applied; strike the dummy")
		if chapter == 13 and step == 2 and type == C.Ev.MARK_USED and attacker == 0:
			_pass("Damage mark used")
	# Wait for the actual result; forfeit and leaving are not completion paths.
	if chapter == 15 and sim.S[C.H.PHASE] == C.Ph.DONE:
		if step == 1 and evidence.get("hit", false):
			_pass("Practice finished — well done")
		else:
			_practice_over = true
			feedback = "Match finished. Retry and land one hit to complete practice."
			changed.emit()


func _pass(message: String) -> void:
	step += 1
	_step_tick = 0
	feedback = message
	if step >= (Book.chapter(chapter).checks as Array).size():
		if demonstrating:
			_demo_complete = true
			feedback = "Demonstration complete — your turn next"
		else:
			complete = true
			lesson_completed.emit(chapter)
	changed.emit()


func _hint(message: String) -> void:
	feedback = message
	changed.emit()


## Back to the first objective with fresh positions, pickups and meter.
func _restart(message: String) -> void:
	step = 0
	_checkpoint(true)
	_step_tick = 0
	_hint(message)


func _rescue() -> void:
	# A fall is a retryable teaching moment, never a forced chapter advance.
	if value(0, C.F.STATE) == C.St.KO or value(1, C.F.STATE) == C.St.KO:
		if chapter == 10 and _reset_in > 0:
			return
		var previous := step
		_checkpoint(true)
		if chapter in [1, 2, 7, 9, 11, 12, 13]:
			step = 0
			_checkpoint(true)
		feedback = "Positions reset. Try again — no penalty."
		_step_tick = 0
		if previous != step or not demonstrating:
			changed.emit()
	if chapter == 1 and step == 1 and value(0, C.F.GROUNDED) == 1 and _step_tick > 10:
		step = 0
		feedback = "Try again: release Jump, then press it again while airborne."
		changed.emit()
	if chapter == 9 and step == 0 and value(0, C.F.GROUNDED) == 1:
		_checkpoint(true)
		feedback = "Try Up + Special before returning to the stage."
		changed.emit()
	if chapter == 7 and step == 1 and value(0, C.F.STATE) not in [C.St.GRAB_HOLD, C.St.THROW] and _step_tick > 80:
		step = 0
		_checkpoint(true)
		feedback = "The grab escaped. Grab again, then hold a direction."
		changed.emit()
	if chapter == 2 and step == 1 and value(0, C.F.GROUNDED) == 1 and value(0, C.F.PLATFORM) < 0 and _step_tick > 2:
		step = 0
		_step_tick = 0
		_hint("You are on the floor. Land on the platform again, then drop through it.")
	# A worn-out staff has no replacement within a lesson, and a missed ultimate leaves an empty meter.
	if (chapter == 11 and step > 0 or chapter == 12 and step == 1) and value(0, C.F.WEAPON) == 0 and value(0, C.F.WEAPON_DROP_DUR) <= 0:
		_restart("Your staff is gone. Pick up a new one.")
	if chapter == 13 and step == 1 and _step_tick > 30 and value(0, C.F.ULT_T) <= 0 and value(0, C.F.ULT_STAGE) == 0:
		_restart("The ultimate missed. Your meter is full again. Stand close to the dummy.")


func _dummy_input() -> int:
	if chapter == 15:
		return int(_brain.call(&"think", sim))
	if chapter != 6 or step > 0:
		return 0
	var dx := value(0, C.F.X) - value(1, C.F.X)
	var toward := C.IN_RIGHT if dx > 0 else C.IN_LEFT
	if absi(dx) > 68 * C.SUB and absi(dx) < 650 * C.SUB:
		return toward | C.IN_WALK
	# A readable single strike every 1.5 seconds; no attacks between strikes.
	if ticks % 90 == 35:
		_put(1, C.F.FACING, 1 if dx > 0 else -1)
		return C.IN_LIGHT
	return 0


func demo_input() -> int:
	if sim == null or _reset_in > 0:
		return 0
	var age := _step_tick
	var x := value(0, C.F.X)
	var y := value(0, C.F.Y)
	var dx := value(1, C.F.X) - x
	var toward := C.IN_RIGHT if dx > 0 else C.IN_LEFT
	match chapter:
		0:
			return C.IN_LEFT if step == 0 else (C.IN_RIGHT | (C.IN_SPRINT if step == 2 else 0))
		1:
			return C.IN_JUMP if step == 0 or age == 18 else 0
		2:
			if step == 0:
				# Walk back under the platform after falling off it.
				if value(0, C.F.GROUNDED) == 1 and absi(x + 330 * C.SUB) > 70 * C.SUB:
					return (C.IN_LEFT if x > -330 * C.SUB else C.IN_RIGHT) | C.IN_WALK
				return C.IN_JUMP if age % 100 < 25 else 0
			return C.IN_DOWN | C.IN_JUMP if step == 1 else 0
		3, 5:
			if absi(dx) > 65 * C.SUB:
				return toward | C.IN_WALK
			return C.IN_LIGHT if ticks % 9 == 1 else 0
		4:
			if absi(dx) > 70 * C.SUB:
				return toward | C.IN_WALK
			return C.IN_HEAVY if age % 120 < 30 else 0
		6:
			return C.IN_BLOCK if step == 0 else (C.IN_DODGE if age % 16 == 1 else 0)
		7:
			if step == 1:
				return C.IN_RIGHT
			if absi(dx) > 55 * C.SUB:
				return toward | C.IN_WALK
			return C.IN_GRAB if age % 40 == 1 else 0
		8:
			if value(0, C.F.GROUNDED) == 1:
				return C.IN_JUMP if age % 60 < 15 else 0
			var drift := toward if absi(dx) > 12 * C.SUB else 0
			if y < -95 * C.SUB and y > -250 * C.SUB:
				return drift | (C.IN_DOWN | C.IN_LIGHT if ticks % 12 == 0 else 0)
			return drift
		9:
			if step == 0:
				return C.IN_UP | C.IN_SPECIAL if age % 20 == 1 else 0
			return C.IN_RIGHT | (C.IN_UP if value(0, C.F.STATE) == C.St.LEDGE else 0)
		10:
			return C.IN_HEAVY if age % 120 == 1 else 0
		11, 12:
			if step == 0:
				return C.IN_WEAPON if age % 30 == 2 else 0
			if chapter == 12 and step == 1:
				return 0
			if chapter == 11 and step == 2:
				return C.IN_WEAPON if age % 30 == 2 else 0
			if absi(dx) > (115 if chapter == 11 else 60) * C.SUB:
				return toward | C.IN_WALK
			return C.IN_LIGHT if age % 30 == 1 else 0
		13:
			if step == 0:
				return C.IN_ULTIMATE if age % 40 == 1 else 0
			if step == 1 or value(0, C.F.ULT_STAGE) > 0:
				return 0
			if absi(dx) > 65 * C.SUB:
				return toward | C.IN_WALK
			return C.IN_LIGHT if age % 20 == 1 else 0
		14:
			if step == 0:
				return C.IN_RIGHT | C.IN_SPRINT
			if absi(dx) > 70 * C.SUB:
				return toward | C.IN_WALK
			return C.IN_HEAVY if age % 90 == 1 else 0
		15:
			return int(_demo_brain.call(&"think", sim))
	return 0


func release_input() -> void:
	_release = true
	input_bits = 0


func needs_retry() -> bool:
	return _practice_over


func objective() -> String:
	if complete:
		return "Chapter complete"
	if _demo_complete:
		return "Now try it yourself"
	if _practice_over:
		return feedback
	var steps := Book.steps(chapter, toggle_charge, toggle_block)
	return str(steps[mini(step, steps.size() - 1)])
