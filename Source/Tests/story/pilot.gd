extends RefCounted
@warning_ignore_start("integer_division")
## A test player. It fights with the ordinary computer brain and only takes over when an objective asks for
## something a brain does not look for. It returns buttons and never touches the simulation.

const C := preload("res://Scripts/sim/sim_const.gd")
const Brain := preload("res://Scripts/ai/ai_brain.gd")

var brain := Brain.new()
var session: RefCounted
var _tick := 0
var _last := 0


func setup(p_session: RefCounted, seed_value: int, level := "nightmare") -> void:
	session = p_session
	brain.setup(0, level, seed_value)


func buttons(sim: RefCounted) -> int:
	_tick += 1
	var out: int = brain.think(sim)
	if session.step < session.steps.size() and sim.S[C.H.PHASE] == C.Ph.FIGHT:
		var special := _objective(str(session.steps[session.step]["do"]))
		if special >= 0:
			out = special
		if session.kind == "limited_jump" and session.jumps >= session.jump_limit - 1 and _v(0, C.F.GROUNDED) == 1:
			out &= ~C.IN_JUMP
	_last = out
	return out


func _v(slot: int, field: int) -> int:
	return session.value(slot, field)


## Buttons only register when they go down.
func _tap(button: int, every := 2) -> int:
	return button if _tick % every == 0 else 0


func _toward(x: int) -> int:
	return C.IN_RIGHT if x > _v(0, C.F.X) else C.IN_LEFT


func _near_foe() -> int:
	var best: int = session.enemies[0]
	for i: int in session.enemies:
		if absi(_v(i, C.F.X) - _v(0, C.F.X)) < absi(_v(best, C.F.X) - _v(0, C.F.X)):
			best = i
	return best


## -1 leaves the tick to the brain.
func _objective(what: String) -> int:
	var foe := _near_foe()
	var dx := (_v(foe, C.F.X) - _v(0, C.F.X)) / C.SUB
	var dy := (_v(foe, C.F.Y) - _v(0, C.F.Y)) / C.SUB
	var state := _v(0, C.F.STATE)
	var grounded := _v(0, C.F.GROUNDED) == 1
	var left: int = session._left
	var right: int = session._right
	var x := _v(0, C.F.X)
	var inside := x > left + 60 * C.SUB and x < right - 60 * C.SUB
	match what:
		"duck":
			return _tap(C.IN_DOWN, 12) if grounded else 0
		"punch", "kick":
			# Practice in place. Wait for the stance to reset between repetitions.
			if not grounded or state > C.St.CROUCH or _v(0, C.F.COMBO_T) > 0:
				return 0
			return _tap(C.IN_LIGHT if what == "punch" else session.kick_button())
		"marker", "landing", "bell":
			var at: Vector2 = session.marker()
			var me := Vector2(_v(0, C.F.X), _v(0, C.F.Y)) / C.SUB
			if what == "landing" and grounded and absf(at.x - me.x) < 90 and absf(at.y - me.y) < 30:
				return _tap(C.IN_JUMP, 5)
			if what == "bell" and session.in_ring:
				return C.IN_BLOCK if abs(dx) < 190 else 0
			return _travel(me, at, grounded, state)
		"recover":
			# Walk off the nearer edge, then steer back and let the brain finish the recovery.
			var edge := right if x > 0 else left
			if grounded:
				return _toward(edge + (400 * C.SUB if edge > 0 else -400 * C.SUB))
			if session._off_ticks == 0 and absi(x) < absi(edge) + 60 * C.SUB and _v(0, C.F.VY) >= 0 and state == C.St.AIR and absi(x) > absi(edge) - 80 * C.SUB:
				return _toward(edge + (400 * C.SUB if edge > 0 else -400 * C.SUB))
			if session._off_ticks < 9 and not inside and state == C.St.AIR:
				return 0
			return -1
		"block":
			if session.passive and grounded:
				return C.IN_BLOCK if _v(foe, C.F.STATE) == C.St.ATTACK else 0
			if grounded and inside and absi(dx) < 380 and absi(dy) < 240:
				return C.IN_BLOCK
		"dodge":
			var threat := _v(foe, C.F.STATE) == C.St.ATTACK or _v(foe, C.F.ULT_STAGE) > 0
			if grounded and inside and threat and absi(dx) < 320 and absi(dy) < 240:
				return _tap(C.IN_DODGE)
			if grounded and inside and absi(dx) < 260:
				return 0
		"counter":
			if session._opening > 0 or not grounded or not inside:
				return -1
			if absi(dx) < 340 and absi(dy) < 240:
				return C.IN_BLOCK
		"throw":
			if grounded and state == C.St.GRAB_HOLD:
				return _tap(C.IN_RIGHT if x < 0 else C.IN_LEFT, 4)
			if grounded and inside and absi(dx) < 90 and absi(dy) < 80:
				return _tap(C.IN_GRAB, 3)
			if grounded and inside and absi(dx) < 500 and absi(dy) < 120:
				return _toward(_v(foe, C.F.X))
		"combo":
			# The neutral light chain up close. Kyle's rapid special carries the longer ones.
			if not grounded or not inside or absi(dy) > 100 or state in [C.St.HITSTUN, C.St.TUMBLE, C.St.LEDGE]:
				return -1
			if absi(dx) > 88 or _v(0, C.F.FACING) != (1 if dx > 0 else -1):
				return _toward(_v(foe, C.F.X)) | (_tap(C.IN_LIGHT, 3) if absi(dx) < 115 else 0)
			return _tap(C.IN_LIGHT if session.goal() < 4 else C.IN_SPECIAL, 3)
		"light", "heavy", "special", "air":
			return _drill(what, dx, dy, grounded, inside, state)
		"armed":
			if _v(0, C.F.WEAPON) == 0:
				var item: Dictionary = session.sim.nearest_pickup(0)
				if item.is_empty():
					return -1
				if item["distance"] <= (C.PICKUP_RADIUS * C.SUB) ** 2:
					return _tap(C.IN_WEAPON, 3)
				return _travel(Vector2(x, _v(0, C.F.Y)) / C.SUB, Vector2(item["x"], item["y"]) / C.SUB, grounded, state)
			return _drill("light", dx, dy, grounded, inside, state)
		"ultimate":
			if grounded and absi(dx) < 300:
				return _tap(C.IN_ULTIMATE, 3)
	return -1


func _drill(what: String, dx: int, dy: int, grounded: bool, inside: bool, state: int) -> int:
	if not inside or absi(dy) > 330 or state in [C.St.LEDGE, C.St.HITSTUN, C.St.TUMBLE]:
		return -1
	var side := C.IN_RIGHT if dx > 0 else C.IN_LEFT
	if absi(dx) > (150 if what == "air" else 105):
		return side
	if what == "air":
		if grounded:
			return _tap(C.IN_JUMP, 6)
		return side | _tap(C.IN_LIGHT, 5) if _v(0, C.F.VY) > -900 else side
	if absi(dy) > 110:
		return -1
	# Turn to the opponent first, so a neutral attack cannot miss behind the back.
	if _v(0, C.F.FACING) != (1 if dx > 0 else -1) and grounded:
		return side
	return _tap({"light": C.IN_LIGHT, "heavy": C.IN_HEAVY, "special": C.IN_SPECIAL}[what], 6)


## Runs along the ground, and jumps when the marker is higher than the feet or a gap is in the way.
func _travel(me: Vector2, at: Vector2, grounded: bool, state: int) -> int:
	if state in [C.St.LEDGE, C.St.LEDGE_CLIMB]:
		return _tap(C.IN_UP, 3)
	var out := 0
	if absf(at.x - me.x) > 34.0:
		out = C.IN_RIGHT if at.x > me.x else C.IN_LEFT
	var climb := me.y - at.y
	if climb > 40.0 and absf(at.x - me.x) < 330.0:
		if grounded or (_v(0, C.F.VY) >= 0 and _v(0, C.F.JUMPS_LEFT) > 0):
			out |= _tap(C.IN_JUMP, 3)
		elif _v(0, C.F.VY) < 0:
			out |= C.IN_JUMP
		elif _v(0, C.F.RECOVERY_USED) == 0 and climb > 90.0:
			out |= C.IN_UP | _tap(C.IN_SPECIAL, 3)
	elif climb < -40.0 and absf(at.x - me.x) < 120.0 and grounded:
		out |= _tap(C.IN_DOWN, 4)
	elif not grounded and _v(0, C.F.VY) > 0 and me.y > 30.0:
		out |= _tap(C.IN_JUMP, 3) if _v(0, C.F.JUMPS_LEFT) > 0 else C.IN_UP | _tap(C.IN_SPECIAL, 3)
	return out
