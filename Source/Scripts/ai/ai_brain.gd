extends RefCounted
## A computer player. think() returns the input bits for this tick, exactly like a human's controls.
##
## Fair play: the opponent is only ever seen through a copy of the match that is `delay` ticks old. Everything about
## where they are now is a guess from that. The levels differ in reaction time, judgement, aim, combos, defence,
## launch control, recovery and how varied they play. No level changes damage or speed.
## Decisions use whole numbers and a private random sequence, so the same seed always plays the same match.
@warning_ignore_start("integer_division")

const C = preload("res://Scripts/sim/sim_const.gd")
const Sim = preload("res://Scripts/sim/match_sim.gd")
const Arts = preload("res://Scripts/sim/ultimate_arts.gd")
const Arrows = preload("res://Scripts/sim/arrows.gd")
const Moves = preload("res://Scripts/ai/ai_moves.gd")

const SUB := C.SUB
const HS: int = C.H.SIZE
const FS: int = C.F.SIZE
const X: int = C.F.X
const Y: int = C.F.Y
const VX: int = C.F.VX
const VY: int = C.F.VY
const FACING: int = C.F.FACING
const STATE: int = C.F.STATE
const STATE_T: int = C.F.STATE_T
const MOVE: int = C.F.MOVE
const MOVE_T: int = C.F.MOVE_T
const DAMAGE: int = C.F.DAMAGE
const STOCKS: int = C.F.STOCKS
const STAMINA: int = C.F.STAMINA
const GROUNDED: int = C.F.GROUNDED
const PLATFORM: int = C.F.PLATFORM
const JUMPS: int = C.F.JUMPS_LEFT
const HITLAG: int = C.F.HITLAG
const HITSTUN: int = C.F.HITSTUN
const INVULN: int = C.F.INVULN
const FLAGS: int = C.F.FLAGS
const LEFT: int = C.IN_LEFT
const RIGHT: int = C.IN_RIGHT
const UP: int = C.IN_UP
const DOWN: int = C.IN_DOWN
const JUMP: int = C.IN_JUMP
const LIGHT: int = C.IN_LIGHT
const HEAVY: int = C.IN_HEAVY
const SPECIAL: int = C.IN_SPECIAL
const BLOCK: int = C.IN_BLOCK
const GRAB: int = C.IN_GRAB
const DODGE: int = C.IN_DODGE
const X_AT: int = Arrows.A.X
const Y_AT: int = Arrows.A.Y
const TAPS: int = JUMP | LIGHT | HEAVY | SPECIAL | GRAB | DODGE | C.IN_WEAPON | C.IN_ULTIMATE
const HISTORY := 32

## Ages at which input moves Heavenfall's landing point on the next tick.
const HEAVENFALL_STEER := 33
const HEAVENFALL_COMMIT := 50

## Last dangerous age of the ultimates that end in a long recovery.
const SPENT_AFTER := {"owen": Sim.TOUCHDOWN_IMPACT, "kaden": Sim.HEAVENFALL_END, "annemarie": Arts.LAST_CONTACT.annemarie}

enum Mode { APPROACH, HOVER, RETREAT, JUMP_IN, GUARD, IDLE, KITE }

## delay: reaction ticks. think: ticks between plans. check: ticks between looks for an opening. The rest are percent,
## except noise (score points) and aim (px of misjudged distance).
const LEVELS := {
	"easy": {"delay": 26, "think": 34, "check": 11, "act": 32, "noise": 70, "aim": 34, "lead": 30, "defend": 10, "combo": 10, "di": 0, "tech": 5, "recover": 72, "punish": 15, "edge": 0, "mix": 5},
	"normal": {"delay": 21, "think": 24, "check": 8, "act": 46, "noise": 42, "aim": 20, "lead": 60, "defend": 24, "combo": 40, "di": 25, "tech": 25, "recover": 86, "punish": 40, "edge": 6, "mix": 10},
	"hard": {"delay": 14, "think": 16, "check": 4, "act": 74, "noise": 22, "aim": 9, "lead": 85, "defend": 44, "combo": 68, "di": 60, "tech": 50, "recover": 95, "punish": 70, "edge": 16, "mix": 16},
	"expert": {"delay": 10, "think": 11, "check": 3, "act": 88, "noise": 9, "aim": 3, "lead": 95, "defend": 72, "combo": 90, "di": 88, "tech": 80, "recover": 100, "punish": 88, "edge": 28, "mix": 24},
	"nightmare": {"delay": 5, "think": 8, "check": 2, "act": 100, "noise": 3, "aim": 0, "lead": 100, "defend": 94, "combo": 100, "di": 100, "tech": 96, "recover": 100, "punish": 100, "edge": 40, "mix": 30},
}

var slot := 0
var difficulty := "normal"

var _k: Dictionary = LEVELS["normal"]
var _delay := 21
var _rng := 1
var _sim: RefCounted = null
var _books: Array[Moves.Book] = []
var _me: Moves.Book = null
var _foe: Moves.Book = null
var _kit: Moves.Kit
var _foe_kit: Moves.Kit
var _foe_slot := -1
var _weapons := true
var _ultimates := true
var _friendly_fire := false
var _hist: Array[PackedInt64Array] = []
var _head := 0

# Arena, in px.
var _floors: PackedInt32Array = [] ## left, right, y, is_solid
var _solids: PackedInt32Array = [] ## left, top, right, bottom
var _ledges: PackedInt32Array = [] ## x, y, dir
var _blast: PackedInt32Array = []

# Plan.
var _tick := 0
var _last := 0
var _script: Array[PackedInt32Array] = [] ## [bits, ticks]
var _mode := Mode.HOVER
var _mode_until := 0
var _check_at := 0
var _aim := 0
var _hold_jump_until := 0
var _attack_id := -1 ## tick at which the current own move started
var _follow := false
var _cover := -1 ## whether this strike ends in an early guard, -1 until that is decided
var _threat_id := -1
var _threat_slot := -1
var _threat_plan := 0
var _threat_until := 0
var _launch_id := -1
var _launch_bits := 0
var _tech_try := false
var _ledge_wait := 0
var _ledge_pick := 0
var _sloppy := false ## this trip back to the stage is played badly
var _was_off := false
var _chasing := false
var _cross := 0 ## direction of a jump over a gap in the stage, 0 when not crossing
var _cross_y := 0 ## floor height at take-off
var _next_jump := 0
var _recent := PackedInt32Array([-1, -1, -1, -1])
var _recent_at := 0
var _flee_until := 0 ## get away from _flee_x until this tick
var _flee_x := 0
var _flee_range := 560 ## px from _flee_x that is far enough
var _weave_until := 0
var _feint_at := 0
var _feint_until := 0
var _weave_out := false
var _read_at := 0 ## next tick at which a strike is anticipated
var _slide_at := 0 ## next tick at which the evasive step is considered as a way in
var _steady := false ## this plan is carried out at a walk
var _art_seen := PackedInt64Array() ## start tick of the ultimate last judged as a whole, by caster
var _art_will := PackedInt32Array() ## 0..99 when it will be answered, else -1
var _arrow_seen := PackedInt64Array() ## release tick of the arrow last judged, by arrow id
var _shafts := -1 ## where arrows start in the state, -1 when nobody has a bow

# Temperament, 0 for a fighter without a style.
var _evade := 0
var _weave := 0
var _calm := 0
var _slide := 0
var _counter := 0
var _patience := 0
var _spacing := 0
var _sweep := 0

# This tick, in px. `o` values are the guess of where the opponent is now.
var _s: PackedInt64Array = []
var _b := 0
var _x := 0
var _y := 0
var _vx := 0
var _vy := 0
var _mobility := 100
var _attack_rate := 100
var _face := 1
var _ground := false
var _d: PackedInt64Array = [] ## delayed view
var _ob := 0
var _ox := 0
var _oy := 0
var _ovx := 0
var _ovy := 0
var _oground := false
var _ost := 0
var _o_stun := 0 ## ticks the opponent still cannot act, as far as we can tell
var _o_guard := 0 ## ticks the opponent's ultimate still protects them

var _best: Moves.Move = null
var _best_face := 1
var _best_score := 0


func setup(p_slot: int, p_difficulty: String, p_seed: int) -> void:
	slot = p_slot
	difficulty = p_difficulty if LEVELS.has(p_difficulty) else "normal"
	_k = LEVELS[difficulty]
	_delay = _k["delay"]
	_rng = ((p_seed * 48271) ^ (p_slot * 7919 + 12345)) & 0x7fffffff
	_sim = null


func think(sim: RefCounted) -> int:
	if sim != _sim:
		_bind(sim)
	_s = sim.get("S")
	_tick = _s[C.H.TICK]
	# Must be a real copy. Packed arrays are shared by reference, and a shared one would show the present.
	_head = (_head + 1) % HISTORY
	_hist[_head] = _s.duplicate()
	var out := 0
	if _s[C.H.PHASE] == C.Ph.FIGHT:
		_look()
		out = _play()
	# A button only counts when it goes down, so let go for a tick between two presses.
	if _tick >= _hold_jump_until:
		out &= ~(_last & TAPS & ~HEAVY)
	else:
		out &= ~(_last & TAPS & ~HEAVY & ~JUMP)
	if out & LEFT and out & RIGHT:
		out &= ~(LEFT | RIGHT)
	_last = out
	return out


func _bind(sim: RefCounted) -> void:
	_sim = sim
	var rules: Dictionary = sim.get("cfg")
	_weapons = bool(rules.get("weapons", true))
	_ultimates = bool(rules.get("ultimates", true))
	_friendly_fire = bool(rules.get("friendly_fire", false))
	_books.clear()
	for l: Dictionary in sim.get("loadouts"):
		_books.append(Moves.read(l))
	_me = _books[slot]
	_evade = int(_me.style.get("evade", 0))
	_weave = int(_me.style.get("weave", 0))
	_calm = int(_me.style.get("calm", 0))
	_slide = int(_me.style.get("slide", 0))
	_counter = int(_me.style.get("counter", 0))
	_patience = int(_me.style.get("patience", 0))
	_spacing = int(_me.style.get("spacing", 0))
	_sweep = int(_me.style.get("sweep", 0))
	_hist.resize(HISTORY)
	var first: PackedInt64Array = sim.get("S")
	_shafts = Arrows.offset(first[C.H.COUNT]) if Arrows.present(first, first[C.H.COUNT]) else -1
	_arrow_seen.resize(first[C.H.COUNT] * Arrows.SLOTS)
	_arrow_seen.fill(-1)
	_art_seen.resize(first[C.H.COUNT])
	_art_seen.fill(-1)
	_art_will.resize(first[C.H.COUNT])
	for i: int in HISTORY:
		_hist[i] = first.duplicate()
	_floors.clear()
	_solids.clear()
	_ledges.clear()
	_blast.clear()
	var arena: Dictionary = sim.get("arena")
	for r: Array in arena["solids"]:
		_solids.append_array([int(r[0]), int(r[1]), int(r[0]) + int(r[2]), int(r[1]) + int(r[3])])
		_floors.append_array([int(r[0]), int(r[0]) + int(r[2]), int(r[1]), 1])
	for r: Array in arena["platforms"]:
		_floors.append_array([int(r[0]), int(r[0]) + int(r[2]), int(r[1]), 0])
	for r: Array in arena["ledges"]:
		_ledges.append_array([int(r[0]), int(r[1]), int(r[2])])
	for v: Variant in arena["blast"]:
		_blast.append(int(v))
	_script.clear()
	_head = 0
	_last = 0
	_mode = Mode.HOVER
	_mode_until = 0
	_foe_slot = -1
	_next_jump = 0
	_check_at = 0
	_hold_jump_until = 0
	_threat_until = 0
	_threat_id = -1
	_threat_slot = -1
	_recent.fill(-1)
	_recent_at = 0
	_launch_id = -1
	_attack_id = -1
	_sloppy = false
	_was_off = false
	_chasing = false
	_cross = 0
	_flee_until = 0
	_read_at = 0
	_slide_at = 0
	_weave_until = 0
	_feint_at = 0
	_feint_until = 0
	_steady = false


func _rand(n: int) -> int:
	_rng = (_rng * 1103515245 + 12345) & 0x7fffffff
	return (_rng >> 12) % maxi(1, n)


func _chance(percent: int) -> bool:
	return _rand(100) < percent


func _toward(x: int) -> int:
	return RIGHT if x > _x else LEFT


# ---------------------------------------------------------------- seeing

func _look() -> void:
	_b = HS + slot * FS
	_x = _s[_b + X] / SUB
	_y = _s[_b + Y] / SUB
	_vx = _s[_b + VX]
	_vy = _s[_b + VY]
	_mobility = _s[_b + C.F.ULT_AUX2] if _s[_b + C.F.ULT_AUX2] else 100
	# This is the rate of our own body, including Nolan's attack-only slow.
	_attack_rate = _sim.attack_pct(slot)
	_face = _s[_b + FACING]
	_ground = _s[_b + GROUNDED] == 1
	if _s[_b + C.F.WIND_T] > 0 and not _ground:
		_mobility = _mobility * 45 / 100
	_kit = _me.armed if _weapons and _s[_b + C.F.WEAPON] else _me.unarmed
	_d = _hist[posmod(_head - _delay, HISTORY)]
	_pick_foe()
	if _foe_slot < 0:
		_ox = _home_x()
		_oy = _floor_below(_ox, _y)
		return
	_observe_foe(_foe_slot)


## All other fighters, including allies, are read from the same delayed snapshot.
## Team zero is independent FFA, never a shared team.
func _ally(i: int) -> bool:
	var team := _s[_b + C.F.TEAM]
	return i != slot and team > 0 and _d[HS + i * FS + C.F.TEAM] == team


func _active(i: int) -> bool:
	var b := HS + i * FS
	return _d[b + STOCKS] > 0 and _d[b + STATE] < C.St.RESPAWN and not _d[b + FLAGS] & C.FL_ABSOLUTE


func _opponent(i: int) -> bool:
	return i != slot and not _ally(i) and _active(i)


func _observe_foe(i: int) -> void:
	_ob = HS + i * FS
	_foe = _books[i]
	_foe_kit = _foe.armed if _weapons and _d[_ob + C.F.WEAPON] else _foe.unarmed
	_ost = _d[_ob + STATE]
	_oground = _d[_ob + GROUNDED] == 1
	_ovx = _d[_ob + VX]
	_ovy = _d[_ob + VY]
	_o_stun = _stuck_for(_ost)
	_o_guard = maxi(0, _guarded_until(_foe.ult_id) + 1 - _d[_ob + C.F.ULT_AGE] - _delay) if _d[_ob + C.F.ULT_STAGE] else 0
	if _d[_ob + C.F.ULT_STAGE] and SPENT_AFTER.has(_foe.ult_id) and _d[_ob + C.F.ULT_AGE] + _delay > SPENT_AFTER[_foe.ult_id]:
		# Nothing more to fear, and still locked in the pose. A missed Touchdown lasts longer.
		_o_stun = maxi(_o_stun, _d[_ob + C.F.ULT_T] - _delay)
	var now := _foe_at(0)
	_ox = now.x
	_oy = now.y


func _pick_foe() -> void:
	var best := -1
	var best_distance := 1 << 30
	for i: int in _s[C.H.COUNT]:
		var o := HS + i * FS
		if not _opponent(i):
			continue
		var distance := absi(_d[o + X] / SUB - _x) + absi(_d[o + Y] / SUB - _y)
		var nearby := distance < 480
		if i == _foe_slot:
			distance -= 100
		if _mark_left(i) > 0:
			distance -= 200
		if _d[o + INVULN] > _delay + 14:
			distance += 500
		if nearby:
			# Finish vulnerable stocks and respond to a close threat before chasing.
			distance -= mini(100, _d[o + DAMAGE] / 12) * int(_k["punish"]) / 100
			if _d[o + STATE] in [C.St.ATTACK, C.St.GRAB_TRY] and absi(_d[o + X] / SUB - _x) < 240:
				distance -= 120
			distance += _team_priority(i)
		# Strict comparison gives equal scores a stable lower-slot tie break.
		if distance < best_distance:
			best_distance = distance
			best = i
	if best != _foe_slot:
		_foe_slot = best
		_foe = _books[best] if best >= 0 else null
		_script.clear()
		_mode_until = 0
		_check_at = 0


## Help a grabbed/injured teammate, focus a vulnerable opponent, and leave a
## healthy foe already covered by two allies for another teammate to handle.
func _team_priority(enemy: int) -> int:
	if _s[_b + C.F.TEAM] <= 0:
		return 0
	var eb := HS + enemy * FS
	var covering := 0
	var priority := 0
	for i: int in _s[C.H.COUNT]:
		if not _ally(i) or not _active(i):
			continue
		var ab := HS + i * FS
		var gap := (absi(_d[ab + X] - _d[eb + X]) + absi(_d[ab + Y] - _d[eb + Y])) / SUB
		if gap > 300:
			continue
		covering += 1
		if _d[ab + C.F.GRAB_OTHER] == enemy and _d[ab + STATE] == C.St.GRABBED:
			priority -= 260
		elif _d[ab + DAMAGE] >= 900 or _d[ab + STAMINA] < 260:
			priority -= 100
	if covering > 0:
		priority -= 90 if _d[eb + DAMAGE] >= 800 else 0
		if covering > 1 and _d[eb + DAMAGE] < 800:
			priority += 150
	return priority * int(_k["punish"]) / 100


## Knockouts for which our own Holy Mark still lasts on this fighter. Every Kyle keeps a separate count.
func _mark_left(i: int) -> int:
	return (_d[HS + i * FS + C.F.MARKS] >> (2 * slot)) & 3


## How fast a fighter's moves run, in percent. MatchSim.attack_pct() would tell what is true now, so this reads the
## same rules from the delayed view.
func _seen_rate(i: int) -> int:
	var b := HS + i * FS
	var casting := _d[b + C.F.ULT_T] > 0
	if casting and _books[i].ult_id == "gavin":
		return 120
	if _d[b + C.F.SLOW_T] > 0:
		return 75
	for j: int in _s[C.H.COUNT]:
		var o := HS + j * FS
		if j != i and _d[o + C.F.ULT_T] > 0 and _books[j].ult_id == "gavin" and (_d[b + C.F.TEAM] == 0 or _d[o + C.F.TEAM] != _d[b + C.F.TEAM]):
			return 75
	return 115 if casting and _books[i].ult_id == "nolan" and _d[b + C.F.ULT_AGE] >= Sim.SLUR_PULSE else 100


## How long the opponent stays unable to act, from what was seen `delay` ticks ago.
func _stuck_for(st: int) -> int:
	var t := _d[_ob + STATE_T]
	var left := 0
	match st:
		C.St.HITSTUN, C.St.TUMBLE:
			left = _d[_ob + HITSTUN] + _d[_ob + HITLAG]
		C.St.LAND, C.St.GUARDBREAK, C.St.BLOCKSTUN, C.St.GETUP:
			left = _d[_ob + C.F.STATE_D] - t
		C.St.HELPLESS:
			left = 40
		C.St.ATTACK, C.St.GRAB_TRY:
			var mi := _d[_ob + MOVE]
			if mi >= 0:
				var move := _foe.moves[mi]
				var rate := _seen_rate((_ob - HS) / FS)
				# An archer is committed from the moment the string is drawn.
				if _d[_ob + MOVE_T] + _delay * rate / 100 > move.last or move.shot:
					left = (move.free_at - _d[_ob + MOVE_T]) * 100 / rate
	return maxi(0, left - _delay)


## Last age at which a fighter posing in their ultimate cannot be hit. Mirrors MatchSim._can_hit().
static func _guarded_until(id: String) -> int:
	if Arts.has(id):
		return Arts.GUARDED_UNTIL[id]
	if Sim.ULT_INTRO.has(id):
		return int(Sim.ULT_INTRO[id]) - 1
	if Sim.ULT_BOXES.has(id):
		return Sim.ULT_BOXES[id][Sim.HB.TO]
	return {"kaden": Sim.HEAVENFALL_END, "nolan": 41, "owen": Sim.TOUCHDOWN_IMPACT, "jonathan": Sim.JUDGMENT_LAND}.get(id, -1)


## Would an attack that lands `t` ticks from now meet a protected caster, or walk into a waiting counter?
func _ult_shields(t: int) -> bool:
	if not _d[_ob + C.F.ULT_STAGE]:
		return false
	if not Arts.has(_foe.ult_id):
		return t < _o_guard
	var stage := Arts.stage_at(_foe.ult_id, _d[_ob + C.F.ULT_AGE] + _delay + t)
	if _foe.ult_id == "natalie" and stage >= 1 and stage <= 3 and _d[_ob + C.F.ULT_AUX] == 0:
		return true
	return stage > 0 and not Arts.exposed(_foe.ult_id, stage)


## Last age at which it is wiser to watch the ultimate than to start an attack.
static func _strike_until(id: String) -> int:
	if Arts.has(id):
		# Each of the new ones leaves an opening before its end. _ult_shields() times the answer to it.
		return {"jovanni": Arts.FLASH_GATHER - 12, "natalie": 0, "annemarie": 0}.get(id, Arts.LAST_CONTACT[id])
	if Sim.ULT_BOXES.has(id):
		return Sim.ULT_BOXES[id][Sim.HB.TO]
	return {"kaden": Sim.HEAVENFALL_LAND, "nolan": Sim.SLUR_PULSE, "owen": Sim.TOUCHDOWN_LAST, "jonathan": Sim.JUDGMENT_LAND}.get(id, -1)


## Where the opponent should be `t` ticks from now.
func _foe_at(t: int) -> Vector2i:
	var time := (_delay + t) * int(_k["lead"]) / 100
	var x := _d[_ob + X]
	var y := _d[_ob + Y]
	if _d[_ob + C.F.ULT_STAGE] and _foe.ult_id == "kaden":
		# Watch the marked landing point rather than jumping after an invulnerable target.
		return Vector2i(_d[_ob + C.F.ULT_X] / SUB, _d[_ob + C.F.ULT_Y] / SUB)
	if _oground:
		if _ost == C.St.RUN or _ost == C.St.SPRINT or _ost == C.St.WALK or _ost == C.St.ROLL:
			x += _ovx * mini(time, 16)
		else:
			x += _ovx * mini(time, 5)
		return Vector2i(x / SUB, y / SUB)
	if _ost == C.St.LEDGE or _ost == C.St.RESPAWN or _ost == C.St.KO or _ost == C.St.GRABBED:
		return Vector2i(x / SUB, y / SUB)
	x += _ovx * time
	var g := _foe.gravity
	var top := maxi(_foe.fall, _ovy)
	var rise := clampi((top - _ovy) / maxi(1, g), 0, time)
	var end := y + _ovy * rise + g * rise * (rise + 1) / 2 + top * (time - rise)
	if end > y:
		var floor_y := _floor_below(x / SUB, y / SUB)
		if floor_y < 9000:
			end = mini(end, floor_y * SUB)
	return Vector2i(x / SUB, end / SUB)


## The first floor at or under this point, or 9999.
func _floor_below(x: int, y: int) -> int:
	var best := 9999
	for i: int in range(0, _floors.size(), 4):
		if x >= _floors[i] and x <= _floors[i + 1] and _floors[i + 2] >= y - 2 and _floors[i + 2] < best:
			best = _floors[i + 2]
	return best


## Left and right end of the floor under this point, joined with floors that touch it at the same height.
func _floor_span(x: int, y: int) -> Vector2i:
	var span := Vector2i(x, x)
	var found := false
	for pass_index: int in 2:
		for i: int in range(0, _floors.size(), 4):
			if absi(_floors[i + 2] - y) > 3:
				continue
			if (not found and x >= _floors[i] - 3 and x <= _floors[i + 1] + 3) or (found and _floors[i] <= span.y + 3 and _floors[i + 1] >= span.x - 3):
				span = Vector2i(mini(span.x, _floors[i]), maxi(span.y, _floors[i + 1]))
				found = true
	return span


# ---------------------------------------------------------------- top level

func _play() -> int:
	var st := _s[_b + STATE]
	if _s[_b + C.F.ULT_STAGE] > 0:
		# A locked ultimate can look like ordinary idle/air, including Heavenfall's ascent.
		_script.clear()
		_mode_until = 0
		_check_at = 0
		if _me.ult_id == "jonathan" and _foe_slot >= 0:
			var age := _s[_b + C.F.ULT_AGE]
			if age >= 43 and age < Sim.JUDGMENT_LOCK - 1:
				var aim := _foe_at(Sim.JUDGMENT_LAND - age).x
				var landing := _s[_b + C.F.ULT_X] / SUB
				if absi(aim - landing) > 12 + int(_k["aim"]):
					return RIGHT if aim > landing else LEFT
		elif _me.ult_id == "kaden" and _foe_slot >= 0:
			# The assist follows on its own. Steer only to lead a target who is on the way out.
			var age := _s[_b + C.F.ULT_AGE]
			if age >= HEAVENFALL_STEER and age < HEAVENFALL_COMMIT:
				var aim := _foe_at(Sim.HEAVENFALL_LAND - age).x
				var landing := _s[_b + C.F.ULT_X] / SUB
				if absi(aim - landing) > 24 + int(_k["aim"]):
					return RIGHT if aim > landing else LEFT
		return 0
	if st != C.St.HITSTUN and st != C.St.TUMBLE:
		_tech_try = false
	if st != C.St.JUMPSQUAT and st != C.St.AIR:
		_cross = 0
	match st:
		C.St.KO, C.St.VICTORY, C.St.DEFEAT, C.St.THROWN, C.St.THROW, C.St.LEDGE_CLIMB, C.St.GETUP:
			_script.clear()
			return 0
		C.St.RESPAWN:
			_script.clear()
			return _toward(0) if _s[_b + STATE_T] > 25 + _delay * 2 + _rand(12) else 0
		C.St.GRABBED:
			# Struggle. Faster hands on higher levels.
			return [LEFT, RIGHT, UP, DOWN][_rand(4)] if _tick % maxi(2, _delay / 3) == 0 else 0
		C.St.HITSTUN, C.St.TUMBLE:
			_script.clear()
			return _launched(st)
		C.St.DOWN:
			return _on_floor()
		C.St.LEDGE:
			_script.clear()
			return _on_ledge()
		C.St.GRAB_HOLD:
			return _holding()
	if _foe_slot >= 0 and (st == C.St.ATTACK or st == C.St.GRAB_TRY):
		return _attacking()
	if _attack_id != -1:
		_attack_id = -1
		if _evade > 0 and _foe_slot >= 0 and _ground and st <= C.St.CROUCH and _script.is_empty():
			var slip := _slip()
			if slip != 0:
				return slip
	if _cross != 0 and st == C.St.AIR:
		var leap := _leap()
		if leap != 0:
			return leap
	if not _ground and _is_off():
		_was_off = true
		if not _keeps_chasing():
			_script.clear()
			return _recover(st)
	else:
		if _was_off or _ground:
			_was_off = false
			_chasing = false
			_sloppy = false
	if _foe_slot < 0:
		_script.clear()
		# Nobody to fight for a moment: the best time to fetch a weapon.
		if (st <= C.St.CROUCH or st == C.St.AIR) and _s[_b + HITLAG] == 0:
			var errand := _weapon()
			if errand >= 0:
				return errand
		return _mind_edge(_toward(_home_x())) if _ground and absi(_x - _home_x()) > 80 else 0
	if not _script.is_empty():
		return _run_script()
	if _ground:
		return _on_ground(st)
	return _in_air(st)


func _run_script() -> int:
	var entry := _script[0]
	entry[1] -= 1
	if entry[1] <= 0:
		_script.pop_front()
	else:
		_script[0] = entry
	return entry[0]


func _say(bits: int, ticks: int) -> void:
	_script.append(PackedInt32Array([bits, ticks]))


# ---------------------------------------------------------------- being hit

func _launched(st: int) -> int:
	var id := _tick - _s[_b + STATE_T]
	if _s[_b + FLAGS] & C.FL_LAUNCH:
		# Still frozen by the hit: choose a direction once, then hold it until the launch.
		if _launch_id != _s[_b + DAMAGE]:
			_launch_id = _s[_b + DAMAGE]
			_launch_bits = _influence() if _chance(_k["di"]) else 0
			_tech_try = _chance(_k["tech"])
		return _launch_bits
	if _s[_b + HITSTUN] > 0 or id < 0:
		return _tech(_toward(_home_x()))
	if _is_off():
		return _recover(st)
	if st == C.St.TUMBLE and _vy > 0 and _oy > _y - 40 and _chance(20):
		return _toward(_ox) | LIGHT
	return _tech(_toward(_home_x()))


## Presses block just before a tumble lands, which breaks the fall.
func _tech(bits: int) -> int:
	if _tech_try and _s[_b + STATE] == C.St.TUMBLE and _vy > 0:
		var land := _floor_below(_x, _y)
		if land < 9000 and (land - _y) * SUB < _vy * 7:
			_tech_try = false
			return bits | BLOCK
	return bits


## Bends the launch away from the nearest edge of the screen.
func _influence() -> int:
	var kx := _s[_b + C.F.KBX]
	var ky := _s[_b + C.F.KBY]
	if ky == 0:
		return _toward(_home_x())
	var best := 0
	var least := 1 << 40
	for turn: int in [-1, 1]:
		# 16 degrees: cos 0.961, sin 0.276.
		var nx := (kx * 961 - ky * 276 * turn) / 1000
		var ny := (kx * 276 * turn + ky * 961) / 1000
		var side := (_blast[2] - _x) if nx > 0 else (_x - _blast[0])
		var danger := maxi(absi(nx) * 1000 / maxi(80, side), -ny * 1250 / maxi(80, _y - _blast[1]))
		if danger < least:
			least = danger
			var ix := -ky * turn
			var iy := kx * turn
			best = 0
			if absi(ix) * 2 > absi(iy):
				best |= RIGHT if ix > 0 else LEFT
			if absi(iy) * 2 > absi(ix):
				best |= DOWN if iy > 0 else UP
	return best


func _on_floor() -> int:
	if _s[_b + STATE_T] < 10 + _delay / 2 + _rand(6):
		return 0
	var near := absi(_ox - _x) < 150 and absi(_oy - _y) < 120
	var pick := _rand(100)
	if near and pick < 30 + int(_k["mix"]):
		return LIGHT
	if pick < 80:
		var away := LEFT if _ox > _x else RIGHT
		var span := _floor_span(_x, _y)
		if (away == LEFT and _x - span.x < 230) or (away == RIGHT and span.y - _x < 230):
			away = (LEFT | RIGHT) ^ away
		return away
	return UP


func _on_ledge() -> int:
	var t := _s[_b + C.F.LEDGE_T]
	if t <= 1:
		_ledge_wait = 8 + _rand(maxi(4, _delay * 2))
		_ledge_pick = _rand(100)
		if _foe_slot >= 0 and absi(_ox - _x) > 330:
			_ledge_pick = 0
		elif _chance(100 - int(_k["mix"]) * 3):
			_ledge_pick = _rand(45)
	if t < _ledge_wait:
		return 0
	if _ledge_pick < 38:
		return UP
	if _ledge_pick < 62:
		return DODGE
	if _ledge_pick < 80:
		return LIGHT
	_hold_jump_until = _tick + 12
	return JUMP | _toward(0)


func _holding() -> int:
	var t := _s[_b + STATE_T]
	# In a crowd the fighter in our hands is not always the one we were chasing.
	var held := _s[_b + C.F.GRAB_OTHER]
	if t < 6 + _delay / 2 or held < 0:
		return 0
	# Throw toward the nearer side when it can finish the stock or force a recovery, otherwise up for a follow-up.
	var span := _stage_span()
	var out_dir := 1 if span.y - _x < _x - span.x else -1
	var edge := mini(span.y - _x, _x - span.x)
	var hurt := _d[HS + held * FS + DAMAGE] / 10
	if edge < 320 or hurt > 90:
		return RIGHT if out_dir > 0 else LEFT
	if _chance(_k["combo"]):
		return UP if _chance(65) else DOWN
	return [LEFT, RIGHT, UP, DOWN][_rand(4)]


# ---------------------------------------------------------------- getting home

func _stage_span() -> Vector2i:
	var span := Vector2i(_solids[0], _solids[2])
	for i: int in range(4, _solids.size(), 4):
		span = Vector2i(mini(span.x, _solids[i]), maxi(span.y, _solids[i + 2]))
	return span


## The middle of the nearest solid ground.
func _home_x() -> int:
	var best := 0
	var distance := 1 << 30
	for i: int in range(0, _solids.size(), 4):
		var x := clampi(_x, _solids[i] + 60, _solids[i + 2] - 60)
		if absi(x - _x) < distance:
			distance = absi(x - _x)
			best = x
	return best


## True when nothing but the void is below.
func _is_off() -> bool:
	return _floor_below(_x, _y) > 9000


func _keeps_chasing() -> bool:
	if not _chasing or _foe_slot < 0 or _s[_b + STATE] == C.St.HELPLESS:
		return false
	var span := _stage_span()
	var out := maxi(span.x - _x, _x - span.y)
	return _s[_b + JUMPS] > 0 and _s[_b + C.F.RECOVERY_USED] == 0 and _y < 30 and out < 90 + int(_k["edge"]) * 3 and (_vy < 6 * SUB or _y < -150)


func _recover(st: int) -> int:
	if not _sloppy and _s[_b + STATE_T] == 1 and not _chance(_k["recover"]):
		_sloppy = true
	# The nearest ledge, or the nearest gap to rise through.
	var goal := Vector2i(0, 0)
	var out := 0
	var distance := 1 << 30
	for i: int in range(0, _ledges.size(), 3):
		if absi(_x - _ledges[i]) < distance:
			distance = absi(_x - _ledges[i])
			goal = Vector2i(_ledges[i], _ledges[i + 1])
			out = _ledges[i + 2]
	var outside := (_x - goal.x) * out ## px beyond the ledge, negative when under the stage
	var bits := 0
	if outside >= 0:
		bits = LEFT if out > 0 else RIGHT
		if outside < _me.half_w + 4 and _y - _me.height > goal.y - _me.ledge_reach and _y < goal.y + _me.height + _me.ledge_reach:
			bits = 0 # Close enough to hang on. Pushing into the wall does nothing.
	else:
		var gap := _gap_x()
		if gap != 99999:
			bits = 0 if absi(gap - _x) < 30 else _toward(gap)
			distance = absi(gap - _x)
		else:
			bits = RIGHT if out > 0 else LEFT
	if st == C.St.HELPLESS or _s[_b + HITLAG] > 0 or st == C.St.AIRDODGE:
		return bits
	if _s[_b + C.F.LEDGE_CD] > 12 and _vy < 0:
		return bits

	# Will drifting alone arrive before falling past the ledge?
	var low := goal.y + _me.height + _me.ledge_reach * 6 / 10
	var time := _fall_time(_y, low)
	var speed := maxi(_me.air_speed * _mobility * 85 / 10000, 1)
	var arrive := maxi(0, distance - _me.ledge_reach) * SUB / speed + 5
	if outside < 0 and _y > goal.y:
		arrive = 999
	var makes_it := time >= arrive
	if makes_it and not (st == C.St.TUMBLE and _y > low - 90):
		return bits
	if _vy < 0 and not _sloppy:
		return bits
	if _tick < _next_jump:
		return bits
	# Out of reach on this fall: double jump first, the special last.
	if _s[_b + JUMPS] > 0 and (_y > goal.y - 60 or distance > 260 or _sloppy or time < arrive - 6):
		_next_jump = _tick + 14
		_hold_jump_until = _tick + 2
		return bits | JUMP
	if _s[_b + C.F.RECOVERY_USED] == 0:
		var need := _y - (goal.y + _me.height * 7 / 10)
		var must := need + _vy * 9 / SUB > _me.rec_rise * 8 / 10
		if must or distance > _me.rec_travel + _me.ledge_reach + 40 or _y > goal.y + _me.height or _sloppy:
			_next_jump = _tick + 10
			return bits | UP | SPECIAL
		return bits
	if _s[_b + C.F.AIRDODGE_USED] == 0 and (_y > goal.y + _me.height - 20 or distance > 200):
		return bits | UP | DODGE
	return bits


## Ticks until the feet pass `low`, falling from here.
func _fall_time(from_y: int, low: int) -> int:
	var y := from_y * SUB
	var v := _vy
	for t: int in 40:
		if y > low * SUB:
			return t * 3
		v = mini(v + _me.gravity * 3, maxi(_me.fall, _vy))
		y += v * 3
	return 120


## The middle of a pass-through floor between two solids, for coming up from below. 99999 when there is none near.
func _gap_x() -> int:
	for i: int in range(0, _floors.size(), 4):
		if _floors[i + 3] == 1 or _floors[i + 2] >= _y or _x < _floors[i] - 60 or _x > _floors[i + 1] + 60:
			continue
		var middle := (_floors[i] + _floors[i + 1]) / 2
		var blocked := false
		for k: int in range(0, _solids.size(), 4):
			blocked = blocked or (middle > _solids[k] and middle < _solids[k + 2])
		if not blocked:
			return middle
	return 99999


# ---------------------------------------------------------------- attacking

## A move is running: aim it, and continue into the next one when it connects.
func _attacking() -> int:
	var mt := _s[_b + MOVE_T]
	var mi := _s[_b + MOVE]
	if mi < 0:
		return 0
	var move := _me.moves[mi]
	var started := mt <= 1
	var id := _s[_b + C.F.HITS] * 100 + mi
	if started or id != _attack_id:
		if started:
			_follow = _chance(_k["combo"])
			_cover = -1
		_attack_id = id
	if not _script.is_empty():
		return _run_script()
	if move.shot and _ground and mt <= move.shot_at:
		return _aiming(move, mt)
	var bits := 0
	if not _ground:
		if _is_off():
			_was_off = true
			return _toward(_home_x())
		if move.shot:
			# Shoot on the way out, never while falling onto them.
			if absi(_ox - _x) < _kit.shot_spot:
				bits = _safe_drift(LEFT if _ox > _x else RIGHT)
		elif move.kind == Moves.Kind.AIR and absi(_ox - _x) > 24:
			bits = _safe_drift(_toward(_ox))
		if _me.landing_roll and _follow and _vy > 0 and _y > _floor_below(_x, _y) - 60 and mt > move.last:
			bits = _safe_drift(_toward(_ox) if _chance(50) else (LEFT if _ox > _x else RIGHT)) | BLOCK
		return bits
	if _covers(move, mt):
		return BLOCK
	if not _follow or (_s[_b + FLAGS] & C.FL_HIT == 0 and not move.step):
		return bits
	if _s[_b + HITLAG] > 3:
		return bits
	# The regular combo link remains legal when the hit-only branches open.
	var into := move.hit_cancel_into if mt >= move.hit_cancel_from - 2 else PackedInt32Array()
	if mt >= move.cancel_from - 2:
		into += move.cancel_into
	if into.is_empty():
		if move.hit_jump and mt >= move.hit_cancel_from and _oy < _y - 60 and _chance(60):
			_hold_jump_until = _tick + 10
			return _toward(_ox) | JUMP
		return bits
	_best = null
	_best_score = -30
	var dir := 1 if _ox >= _x else -1
	for next: int in into:
		var option := _me.moves[next]
		if _kit == _me.armed:
			option = _me.moves[option.armed_index]
		if option.slot >= 0 and not _can_special(option):
			continue
		if option.recovery and _oy > _y - 80:
			continue
		_score(option, dir, true)
	if _best == null or (_stops_combo(move) and _best_score < 40):
		return bits
	_follow = _chance(_k["combo"])
	return _press(_best, _best_face, true)


## Some strikes can end in a guard once they touch something. Worth it when they were guarded, or when nothing follows
## and the opponent is free before the recovery would be over.
func _covers(move: Moves.Move, mt: int) -> bool:
	if not move.hit_guard or mt < move.hit_cancel_from or _s[_b + FLAGS] & C.FL_HIT == 0 or _s[_b + HITLAG] > 0 or _s[_b + STAMINA] < 380:
		return false
	var guarded := _ost == C.St.BLOCK or _ost == C.St.BLOCKSTUN
	if (_follow and not guarded) or _o_stun >= move.free_at - mt or absi(_ox - _x) > _foe_kit.long_reach + _me.half_w + 40:
		return false
	if _cover < 0:
		_cover = int(_chance(_k["defend"]))
	if _cover == 0:
		return false
	_threat_plan = BLOCK
	_threat_until = _tick + 5
	return true


## A finished chain on a guard is unsafe, so better players stop there.
func _stops_combo(_move: Moves.Move) -> bool:
	return (_ost == C.St.BLOCK or _ost == C.St.BLOCKSTUN) and int(_k["punish"]) > 60


func _can_special(move: Moves.Move) -> bool:
	return _s[_b + C.F.CD_N + move.slot] <= 0 and _s[_b + STAMINA] >= move.stamina + 60


func _find_attack(options: Array[Moves.Move]) -> void:
	_best = null
	_best_score = 24
	if _d[_ob + INVULN] - _delay > 14 or _ost == C.St.KO or _ost == C.St.RESPAWN:
		return
	if _d[_ob + C.F.ULT_STAGE]:
		# Don't commit into an invulnerable windup and lose the chance to defend.
		if _d[_ob + C.F.ULT_AGE] + _delay <= _strike_until(_foe.ult_id):
			return
		if _foe.ult_id == "owen" and _o_guard > 0 and not _d[_ob + C.F.ULT_MASK] & (1 << slot):
			return # the football is still on its way and would land in the middle of any strike
	# Nothing to hit from far away.
	if absi(_ox - _x) > maxi(420, _kit.shot_reach) or absi(_oy - _y) > 420:
		return
	var dir := 1 if _ox >= _x else -1
	var link := _s[_b + C.F.COMBO] if _s[_b + C.F.COMBO_T] > 1 else 0
	for move: Moves.Move in options:
		if move.slot >= 0 and not _can_special(move):
			continue
		if move.counter:
			continue
		if _ground:
			# During a live chain, a sideways light also selects the next link.
			if link > 0 and link < _kit.combo.size() and move.button == LIGHT and move.dirs <= 1:
				if move.index == _kit.opener:
					_score(_kit.combo[link], dir, false)
			else:
				_score(move, dir, false)
		else:
			_score(move, _face if move.kind == Moves.Kind.AIR else dir, false)


## Would this move land, and is it worth it? Keeps the best answer in _best.
func _score(move: Moves.Move, face: int, chain: bool) -> void:
	if move.windows.is_empty() and not move.shot:
		return
	if move.id.begins_with("weapon_") and _s[_b + C.F.DURABILITY_MAX] > 0:
		# Don't start a strike that will be interrupted by a known weapon break.
		if _s[_b + C.F.DURABILITY] <= (move.first * 100 + _attack_rate - 1) / _attack_rate:
			return
	if move.shot and (_score_shot(move, face, chain) or move.windows.is_empty()):
		return
	var gap := (_ox - _x) * face
	# Quick refusal before the exact test.
	if gap > move.reach + 150 or gap < move.back - 150:
		return
	if move.index == _kit.opener and face != _face:
		return
	var grab := move.kind == Moves.Kind.GRAB
	if grab and (not _oground or _o_stun > 0 or _d[_ob + C.F.GRAB_IMM] > _delay):
		return
	var lands := -1
	var score := 0
	var kb := 0
	var hurt := _d[_ob + DAMAGE]
	var marked := _mark_left((_ob - HS) / FS) > 0
	var groups := 0
	for w: PackedInt32Array in move.windows:
		if groups & w[8]:
			continue
		var t := (w[0] * 100 + _attack_rate - 1) / _attack_rate
		var foe := _foe_at(t)
		var mx := _x + face * w[9] * (_mobility - 100) / 100
		var my := _y
		if not move.sets_x:
			mx += _vx * (mini(t, 5) if _ground else t) / SUB
		if not _ground and not move.sets_y:
			var v := mini(_vy + _me.gravity * t / 2, _me.fall)
			my += v * t / SUB
			if _vy >= 0:
				my = mini(my, _floor_below(_x, _y))
		var left := mx + w[1] if face > 0 else mx - w[1] - w[3]
		var hw := _foe.half_w - 3
		var edge := foe.x + _aim
		if left < edge + hw and left + w[3] > edge - hw and my + w[2] < foe.y - 4 and my + w[2] + w[4] > foe.y - _foe.height:
			if lands < 0:
				lands = t
			groups |= w[8]
			var dmg := w[5] * 3 / 2 if marked else w[5]
			score += dmg
			kb = w[6] + w[7] * (hurt + dmg) / 1000
			if kb > 420:
				break
	if lands < 0 or _ult_shields(lands):
		return
	# A later kick may reach Owen after Touchdown, but committing to the
	# opening punch during his protected slam leaves no time to evade it.
	if _o_guard > 0 and _foe.ult_id == "owen" and (move.first * 100 + _attack_rate - 1) / _attack_rate < _o_guard:
		return
	if not _stays_safe(move, face):
		return
	if _friendly_fire and _would_hit_ally(move, face):
		return
	if grab:
		score = 55
	elif not chain:
		# A knock-out move is worth waiting for, an ordinary launch a little.
		var side := (_blast[2] - _ox) if face > 0 else (_ox - _blast[0])
		var way := (_oy - _blast[1]) if move.angle > 60 and move.angle < 120 else side
		if kb * 52 / 100 > way:
			score += 110 + int(_me.style.get("finish", 0))
		else:
			score += kb / 40
	else:
		score += kb / 40
	score -= lands * 3
	score -= maxi(0, move.free_at - move.last) * 6 / 10
	if _o_stun >= lands:
		score += 60
	elif not chain and lands > 7:
		# They can see a slow move coming.
		score -= (lands - 7) * 5
	if move.index == _kit.opener:
		score += _kit.chain_dmg * int(_k["combo"]) * (20 + _me.aggression) / 9000
	# Being predictable gets punished, so the same answer loses value each time.
	if not chain:
		for used: int in _recent:
			if used == move.index:
				score -= int(_k["mix"])
	if _spacing > 0 and not grab and move.reach > 0:
		# Strike with the end of the reach, where the answer falls short.
		var part := gap * 100 / move.reach
		score += _spacing if part >= 62 else (-_spacing / 2 if part < 30 else 0)
	if _sweep > 0 and move.back < -30 and _crowded(face, -move.back):
		score += _sweep
	if _ost == C.St.BLOCK or _ost == C.St.BLOCKSTUN:
		if grab or move.button == HEAVY:
			score += int(_me.style.get("crack", 0)) # held, or beaten until the guard breaks
		score += 110 if grab else (-10 if _d[_ob + STAMINA] < 250 else -55)
	if _me.prefer.has(move.index):
		score += 26
	if move.recovery:
		score -= 45
	score += _rand(int(_k["noise"]) * 2 + 1) - int(_k["noise"])
	if score > _best_score:
		_best_score = score
		_best = move
		_best_face = face


## Somebody else is close behind, so a circular strike does double duty.
func _crowded(face: int, reach: int) -> bool:
	for i: int in _s[C.H.COUNT]:
		if i == _foe_slot or not _opponent(i):
			continue
		var ob := HS + i * FS
		var behind := (_x - _d[ob + X] / SUB) * face
		if behind > 0 and behind < reach + _books[i].half_w and absi(_d[ob + Y] / SUB - _y) < 90:
			return true
	return false


# ---------------------------------------------------------------- bows

## Where a shot released `t` ticks from now meets the opponent, as [ticks in the air, px the shaft passes below the
## middle of the body (above when negative), px flown]. Empty when it cannot arrive.
func _flight(move: Moves.Move, face: int, t: int, tilt: int = 0) -> PackedInt32Array:
	var none := PackedInt32Array()
	var ox := _x + face * move.shot_x
	var oy := _y + move.shot_y
	if _ground:
		ox += _vx * mini(t, 5) / SUB
	else:
		var fallen := _y + mini(_vy + _me.gravity * t / 2, _me.fall) * t / SUB
		if fallen > _floor_below(_x, _y):
			return none # the landing cancels the draw
		oy += fallen - _y
		ox += _vx * t / SUB
	var vx := move.shot_vx
	var vy := move.shot_vy
	if tilt != 0:
		var sine: int = Sim.SIN[absi(tilt)] * signi(tilt)
		var cosine: int = Sim.SIN[90 - absi(tilt)]
		vx = (move.shot_vx * cosine - move.shot_vy * sine) / 4096
		vy = (move.shot_vx * sine + move.shot_vy * cosine) / 4096
	var steep := absi(vy) > vx
	var foe := _foe_at(t)
	var k := 0
	for again: int in 2:
		if steep:
			# Straight up or down: time until the shaft reaches the near end of the body.
			var rise := (oy - foe.y) if vy < 0 else (foe.y - _foe.height - oy)
			if rise < -_foe.height:
				return none
			k = (maxi(0, rise) * SUB + absi(vy) - 1) / absi(vy)
		else:
			var gap := (foe.x + _aim - ox) * face
			if gap < -_foe.half_w:
				return none
			k = (maxi(0, gap - _foe.half_w - move.shot_w / 2) * SUB + maxi(1, vx) - 1) / maxi(1, vx)
		if k >= move.shot_life: # the first tick of its life is spent at the bow
			return none
		foe = _foe_at(t + k)
	var ax := ox + face * vx * k / SUB
	var ay := oy + (vy * k + move.shot_g * k * (k + 1) / 2) / SUB
	var speed := Vector2i(vx, vy).length()
	var flown := int(speed * k) / SUB
	if int(speed * maxi(0, k - 1)) / SUB >= move.shot_range or _behind_wall(ox, oy, ax, ay):
		return none
	if steep:
		if absi(foe.x + _aim - ax) > _foe.half_w + move.shot_w / 2 - 2:
			return none
		return PackedInt32Array([k, 0, flown])
	return PackedInt32Array([k, ay - foe.y + _foe.height / 2, flown])


## Arrows pass through platforms but not through solid ground.
func _behind_wall(x0: int, y0: int, x1: int, y1: int) -> bool:
	for part: int in [1, 2, 3]:
		var x := x0 + (x1 - x0) * part / 4
		var y := y0 + (y1 - y0) * part / 4
		for i: int in range(0, _solids.size(), 4):
			if x > _solids[i] and x < _solids[i + 2] and y > _solids[i + 1] and y < _solids[i + 3]:
				return true
	return false


## Does a shaft that passes this far from the middle of the body go in, with a little to spare? `room` is what can still
## be corrected by aiming.
func _in_line(move: Moves.Move, below: int, room: int = 0) -> bool:
	return absi(below) <= _foe.height / 2 + move.shot_h / 2 - 8 + room


## An ally standing in the line of fire. Only asked when friendly fire is on.
func _shoots_ally(move: Moves.Move, face: int, t: int, flown: int) -> bool:
	for i: int in _s[C.H.COUNT]:
		if not _ally(i) or not _active(i):
			continue
		var ab := HS + i * FS
		var ax := (_d[ab + X] + _d[ab + VX] * mini(_delay + t, 20)) / SUB
		var ay := _d[ab + Y] / SUB
		var gap := (ax - _x) * face
		var line := _y + move.shot_y
		if gap > -_books[i].half_w and gap < flown + move.shot_x and line > ay - _books[i].height - 30 and line < ay + 30:
			return true
	return false


## The bow half of _score(). True when the shot reaches the opponent, whether or not it is the best answer.
func _score_shot(move: Moves.Move, face: int, chain: bool) -> bool:
	var t := (move.shot_at * 100 + _attack_rate - 1) / _attack_rate
	var flight := _flight(move, face, t)
	if flight.is_empty():
		return false
	if not _in_line(move, flight[1], move.tilt * flight[2] / 57 if _ground else 0):
		return false
	var lands := t + flight[0]
	if _ult_shields(lands) or _d[_ob + INVULN] - _delay > lands or (_friendly_fire and _shoots_ally(move, face, t, flight[2])):
		return false
	if _foe.ult_id == "annemarie" and _d[_ob + C.F.ULT_STAGE] >= 1 and _d[_ob + C.F.ULT_STAGE] <= 4:
		return false # the wind would carry it off
	var part := move.falloff_pct if flight[2] > move.falloff_from else 100
	var score := move.shot_dmg * part / 100
	if _mark_left((_ob - HS) / FS) > 0:
		score = score * 3 / 2
	var kb := (move.shot_kb + move.shot_growth * (_d[_ob + DAMAGE] + score) / 1000) * part / 100
	var side := (_blast[2] - _ox) if face > 0 else (_ox - _blast[0])
	var way := (_oy - _blast[1]) if move.shot_angle > 60 and move.shot_angle < 120 else side
	if not chain and kb * 52 / 100 > way:
		score += 110 + int(_me.style.get("finish", 0))
	else:
		score += kb / 40
	# A long flight can be read. So can a long draw while they are near enough to walk in on it.
	score -= flight[0]
	var free := move.free_at * 100 / _attack_rate - _o_stun
	var closing := _foe.run * maxi(0, free) * 6 / (10 * SUB)
	var space := maxi(0, absi(_ox - _x) - _foe_kit.light_reach - _me.half_w)
	if closing > space:
		score -= mini(90, (closing - space) / 3)
	if _o_stun >= lands:
		score += 60
	if not chain:
		for used: int in _recent:
			if used == move.index:
				score -= int(_k["mix"])
	if _ost == C.St.BLOCK or _ost == C.St.BLOCKSTUN:
		score -= 25
	if _me.prefer.has(move.index):
		score += 10
	score += _rand(int(_k["noise"]) * 2 + 1) - int(_k["noise"])
	if score > _best_score:
		_best_score = score
		_best = move
		_best_face = face
	return true


## The string is drawn: hold it while that is safe, walk the line and raise or lower the arrow.
func _aiming(move: Moves.Move, mt: int) -> int:
	var bits := 0
	var gap := absi(_ox - _x)
	var close := _foe_kit.light_reach + _me.half_w + 50
	var tilt := int(_s[_b + C.F.AIM])
	var left := maxi(0, (move.shot_at - mt) * 100 / _attack_rate)
	var flight := _flight(move, _face, left, tilt)
	var lined := not flight.is_empty() and absi(flight[1]) < _foe.height / 2 - 6
	if move.charge_at >= 0 and mt <= move.charge_at and _follow and _s[_b + C.F.CHARGE] < 1000:
		var rush := _foe.run * (move.shot_at - move.charge_at + 10) / SUB
		# Loose while they are still stunned. Otherwise a full draw is worth the wait until they come close.
		var caught := lined and _o_stun > 0 and _o_stun <= left + flight[0] + 4
		if gap > close + rush and not caught:
			bits |= HEAVY
	if mt < move.aim_from or mt > move.aim_to:
		return bits
	if gap < close + 90:
		bits |= _back_step(LEFT if _ox > _x else RIGHT)
	elif gap > move.falloff_from + 40:
		bits |= _back_step(_toward(_ox))
	if move.tilt > 0 and not flight.is_empty() and flight[2] > 40:
		# One degree moves the point of aim by 1/57 of the distance. Misjudged like everything else.
		var off := (flight[1] + _aim) * 57 / flight[2]
		if off >= Sim.AIM_SPEED:
			bits |= UP
		elif off <= -Sim.AIM_SPEED:
			bits |= DOWN
	return bits


## A step that stays on this floor.
func _back_step(bits: int) -> int:
	var span := _floor_span(_x, _y)
	return bits if (span.y - _x if bits & RIGHT else _x - span.x) > 45 else 0


## Keeps the distance at which the bow works. Changes sides when the floor runs out.
func _kite(gap: int) -> int:
	var near := maxi(_foe_kit.light_reach + _me.half_w + 70, _kit.shot_spot * 55 / 100)
	var away := LEFT if _ox > _x else RIGHT
	if gap < near and _o_stun <= 0:
		var span := _floor_span(_x, _y)
		if (_x - span.x if away == LEFT else span.y - _x) > 90:
			return away
		if gap > 210 or _tick < _next_jump:
			return 0
		_next_jump = _tick + 45
		if _s[_b + STAMINA] > 300 and _chance(60):
			return DODGE | _toward(_ox)
		_hold_jump_until = _tick + 14
		return JUMP | _toward(_ox)
	if gap > _kit.shot_spot * 125 / 100:
		return _toward(_ox)
	return 0 if _face == (1 if _ox > _x else -1) else _toward(_ox) | C.IN_WALK


## An arrow in flight is seen late like everything else, and judged once.
func _defend_arrows() -> int:
	for id: int in _arrow_seen.size():
		var o := _shafts + id * Arrows.A.SIZE
		if _d[o + Arrows.A.LIVE] == 0:
			continue
		var owner := id / Arrows.SLOTS
		if owner == slot or (_ally(owner) and not _friendly_fire):
			continue
		var age := _d[o + Arrows.A.AGE] + _delay
		var born := _tick - age
		if _arrow_seen[id] == born:
			continue
		var vx := _d[o + Arrows.A.VX]
		var g := _d[o + Arrows.A.GRAVITY]
		var dir := signi(vx) if vx != 0 else 1
		var ahead := ((_x * SUB - _d[o + X_AT] - vx * _delay) * dir - _d[o + Arrows.A.W]) / SUB
		if ahead < -_me.half_w * 2:
			continue # already past
		var left := maxi(0, ahead - _me.half_w) * SUB / maxi(SUB, absi(vx))
		if left > 16 or age + left > _d[o + Arrows.A.LIFE]:
			continue
		var t := _delay + left
		var y := (_d[o + Y_AT] + _d[o + Arrows.A.VY] * t + g * t * (t + 1) / 2) / SUB
		var half := _d[o + Arrows.A.H] / SUB
		var feet := _y if _ground else _y + _vy * left / SUB
		if y + half < feet - _me.height or y - half > feet:
			continue
		_arrow_seen[id] = born
		if _chance(_k["defend"]):
			var answer := _answer_arrow(left, y - half, y + half, owner)
			if answer != 0:
				return answer
	return 0


## Duck under it, jump over it, slip past it or take it on the guard.
func _answer_arrow(left: int, top: int, bottom: int, owner: int) -> int:
	if not _ground:
		return DODGE if left < 8 and _s[_b + C.F.AIRDODGE_USED] == 0 and _chance(60) else 0
	var archer := RIGHT if _d[HS + owner * FS + X] / SUB > _x else LEFT
	var pick := _rand(100)
	if _me.step != null and _evade > 0 and _can_special(_me.step) and left >= _me.step.inv0 and left < _me.step.inv1 and pick < _evade:
		return _press(_me.step, 1 if archer == RIGHT else -1)
	if left > 2 and pick < 45 and bottom < _y - _me.crouch - 2:
		_threat_plan = DOWN
		_threat_until = _tick + left + 4
		return DOWN
	# The feet have to be above the shaft by the time it arrives.
	if left < _me.rise.size() and _me.rise[left] > _y - top + 6 and pick < 82:
		_hold_jump_until = _tick + left + 2
		return JUMP | _safe_drift(archer)
	if _s[_b + STAMINA] > 120:
		_threat_plan = BLOCK
		_threat_until = _tick + left + 5
		return BLOCK
	return DODGE if left < 7 else 0


# ---------------------------------------------------------------- footwork

## A committed attack is over. Don't stand where the answer will land.
func _slip() -> int:
	var gap := absi(_ox - _x)
	if _o_stun > 6 or gap > 240 or not _chance(_evade * int(_k["act"]) / 100):
		return 0
	var away := LEFT if _ox > _x else RIGHT
	var span := _floor_span(_x, _y)
	var room := _x - span.x if away == LEFT else span.y - _x
	var pick := _rand(100)
	_check_at = 0
	if pick < 45 and gap < 170 and _s[_b + STAMINA] > 320:
		return DODGE | _toward(_ox) # through them, out on the other side
	if pick < 75 and room > 260 and _me.step != null and _can_special(_me.step):
		return _press(_me.step, 1 if away == RIGHT else -1)
	if room > 150:
		_mode = Mode.RETREAT
		_mode_until = _tick + 10
	return 0


## A short step back at the edge of their reach, to draw out a strike that misses.
func _feint(gap: int) -> int:
	if _tick < _feint_until:
		return LEFT if _ox > _x else RIGHT
	var edge := _foe_kit.light_reach + _me.half_w
	if _tick >= _feint_at and _o_stun <= 0 and _oground and gap > edge - 10 and gap < edge + 125:
		_feint_at = _tick + 45
		if _chance(_weave * int(_k["act"]) / 100):
			_feint_until = _tick + 5 + _rand(4)
			_check_at = 0
			return LEFT if _ox > _x else RIGHT
	return 0


## Steps in and out of range while waiting, so the distance is never settled.
func _dance(gap: int, spot: int) -> int:
	if _tick >= _weave_until:
		_weave_out = not _weave_out if _chance(_weave) else gap < spot
		_weave_until = _tick + 6 + _rand(8)
	var out := _weave_out
	if gap > spot + 70:
		out = false
	elif gap < spot - 35:
		out = true
	return (LEFT if _ox > _x else RIGHT) if out else _toward(_ox)


## Conservative friendly-fire check using the same compiled, gear-adjusted
## contact boxes as attack scoring. This never reads an ally's present position.
func _would_hit_ally(move: Moves.Move, face: int) -> bool:
	for i: int in _s[C.H.COUNT]:
		if not _ally(i) or not _active(i):
			continue
		var ab := HS + i * FS
		var ally := _books[i]
		for w: PackedInt32Array in move.windows:
			var t := (w[0] * 100 + _attack_rate - 1) / _attack_rate
			var lead := mini(_delay + t, 20)
			var ax := (_d[ab + X] + _d[ab + VX] * lead) / SUB
			var ay := _d[ab + Y] / SUB
			if not _d[ab + GROUNDED]:
				ay += (_d[ab + VY] * lead + ally.gravity * lead * (lead + 1) / 2) / SUB
				ay = mini(ay, _floor_below(ax, _d[ab + Y] / SUB))
			var mx := _x + face * w[9] * (_mobility - 100) / 100
			var my := _y
			if not move.sets_x:
				mx += _vx * (mini(t, 5) if _ground else t) / SUB
			if not _ground and not move.sets_y:
				my += mini(_vy + _me.gravity * t / 2, _me.fall) * t / SUB
			var left := mx + w[1] if face > 0 else mx - w[1] - w[3]
			if left < ax + ally.half_w and left + w[3] > ax - ally.half_w and my + w[2] < ay and my + w[2] + w[4] > ay - ally.height:
				return true
	return false


## False when the move would carry its user over the edge.
func _stays_safe(move: Moves.Move, face: int) -> bool:
	var travel := move.travel * _mobility / 100 if move.sets_x else 0
	if absi(travel) < 40 and _ground:
		return true
	var end := _x + travel * face
	# A low horizontal charge can hit the far wall of an internal gap
	# before the move ends, even if its full travel would reach dry land.
	if not _ground and not move.sets_y and absi(travel) >= 40 and _solids.size() > 4:
		var floor_y := _floor_below(_x, _y)
		if floor_y < 9000 and _fall_time(_y, floor_y) < move.free_at:
			if _floor_below((_x + end) / 2, _y) > 9000 or _floor_below(end, _y) > 9000:
				return false
	if not _ground and not move.sets_x:
		end += _vx * 14 / SUB
	if _floor_below(end + 30 * (1 if end > _x else -1), _y - 4) < 9000:
		return true
	return _chasing and not move.helpless and _s[_b + JUMPS] > 0 and _y < -20


## Turns a chosen move into button presses.
func _press(move: Moves.Move, face: int, chain: bool = false) -> int:
	var bits := move.button
	var forward := RIGHT if face > 0 else LEFT
	if move.dirs & 1 or (move.kind == Moves.Kind.GROUND and move.button == LIGHT and move.dirs == 0 and move.index != _kit.opener):
		bits |= forward
	if move.dirs & 2:
		bits |= LEFT if face > 0 else RIGHT
	if move.dirs & 4:
		bits |= UP
	if move.dirs & 8:
		bits |= DOWN
	_script.clear()
	if not chain:
		_recent[_recent_at] = move.index
		_recent_at = (_recent_at + 1) % _recent.size()
	if move.chargeable and not move.shot and _o_stun > move.first + 12 and _chance(_k["punish"]):
		_say(bits, mini(move.charge_max, _o_stun - move.first - 6))
	_say(0, 1)
	return bits


# ---------------------------------------------------------------- ultimates

## Choose a direction for a charged ultimate, or save it for a better opening.
func _ultimate() -> int:
	if not _ultimates or _foe_slot < 0 or _s[_b + C.F.ULT_METER] < C.ULT_MAX or _s[_b + C.F.ULT_T]:
		return 0
	if _me.ult_id == "mason":
		# Heal when useful, protect a nearby teammate, or brace for close combat.
		if _s[_b + DAMAGE] >= 280 or _nearby_allies(Sim.ROSARY_RADIUS / SUB) > 0 or absi(_ox - _x) < 360:
			return C.IN_ULTIMATE | _toward(_ox)
		return 0
	if Sim.ULT_INTRO.has(_me.ult_id):
		# Fields affect every enemy. Don't spend Logan's field if every
		# remaining opponent is an immune Gavin, including late team matches.
		if _me.ult_id == "logan":
			var susceptible := false
			for i: int in _s[C.H.COUNT]:
				if _opponent(i) and (_books[i].ult_id != "gavin" or _d[HS + i * FS + C.F.ULT_T] <= _delay):
					susceptible = true
			if not susceptible:
				return 0
		return C.IN_ULTIMATE | _toward(_ox)
	if _ost in [C.St.BLOCK, C.St.BLOCKSTUN, C.St.ROLL, C.St.SPOTDODGE, C.St.AIRDODGE, C.St.LEDGE]:
		return 0
	if _d[_ob + INVULN] > _delay or _d[_ob + C.F.ULT_STAGE]:
		return 0
	if _me.ult_id == "kyle" and _mark_left(_foe_slot) == 2 and not _spin_finishes():
		return 0 # a fresh mark is worth more than a second one
	if Arts.has(_me.ult_id):
		return _ultimate_art()
	if _me.ult_id == "nolan":
		var target := _foe_at(Sim.SLUR_PULSE)
		var radius := Sim.SLUR_RADIUS * 9 / (10 * SUB)
		if target.distance_squared_to(Vector2i(_x, _y)) <= radius * radius:
			return C.IN_ULTIMATE | _toward(target.x)
	elif _me.ult_id == "owen":
		var target := _foe_at(Sim.TOUCHDOWN_START)
		if absi(target.x - _x) <= 560 and absi(target.y - _y) < 110:
			return C.IN_ULTIMATE | _toward(target.x)
	elif _me.ult_id == "jonathan":
		var target := _foe_at(20)
		if absi(target.x - _x) < 900 and _floor_below(target.x, target.y - 4) < 9000:
			return C.IN_ULTIMATE | _toward(target.x)
	elif _me.ult_id == "kaden":
		# The leap covers the ground to them. Land on them, or near enough for the strong part of the wave.
		var target := _foe_at(Sim.HEAVENFALL_LAND)
		var span := _stage_span()
		var assist := Sim.HEAVENFALL_ASSIST / SUB
		var landing := Vector2i(clampi(clampi(target.x, _x - assist, _x + assist), span.x, span.y), 0)
		landing.y = _floor_below(landing.x, target.y - 4)
		if landing.y > 9000:
			landing.y = _y
		var radius := Sim.HEAVENFALL_RADIUS * 7 / (10 * SUB)
		if target.distance_squared_to(landing) <= radius * radius and not _ally_near(landing.x, landing.y, Sim.HEAVENFALL_RADIUS / SUB):
			return C.IN_ULTIMATE | _toward(target.x)
	elif Sim.ULT_BOXES.has(_me.ult_id):
		var box: Array = Sim.ULT_BOXES[_me.ult_id]
		var target := _foe_at(box[Sim.HB.FROM])
		var aim := target.x + _aim
		var top: int = _y + box[Sim.HB.Y]
		if absi(aim - _x) <= box[Sim.HB.X] + box[Sim.HB.W] and target.y > top and target.y - _foe.height < top + box[Sim.HB.H] and not _ally_near((_x + aim) / 2, _y, absi(aim - _x) / 2 + 100):
			return C.IN_ULTIMATE | _toward(aim)
	return 0


## Would Holy Spin Kick take the stock by itself?
func _spin_finishes() -> bool:
	var box: Array = Sim.ULT_BOXES["kyle"]
	var dealt := int(box[Sim.HB.DMG]) * (3 if _mark_left(_foe_slot) > 0 else 2) / 2
	var kb := int(box[Sim.HB.BASE]) + int(box[Sim.HB.GROWTH]) * (_d[_ob + DAMAGE] + dealt) / 1000
	return kb * 52 / 100 > ((_blast[2] - _ox) if _ox > _x else (_ox - _blast[0]))


## The five ultimates of 2.0, each cast for what it does best.
func _ultimate_art() -> int:
	var gap := absi(_ox - _x)
	var rise := absi(_oy - _y)
	match _me.ult_id:
		"jovanni":
			# Five dashes of a fixed length. The first has to arrive, and not over the void.
			var target := _foe_at(Arts.FLASH_START)
			if absi(target.x - _x) <= Arts.FLASH_STRIDE * Arts.FLASH_TRAVEL and absi(target.y - _y) < 260 and _floor_below(target.x, target.y - 4) < 9000:
				return C.IN_ULTIMATE | _toward(target.x)
		"natalie":
			# The stance answers the first attack, so it is best against somebody who is about to make one.
			var swinging := _ost == C.St.ATTACK or _ost == C.St.GRAB_TRY
			if gap < Arts.HONOR_RADIUS * 7 / 10 and rise < 120 and (swinging or _o_stun > 0 or gap < 130 or _s[_b + DAMAGE] >= 700):
				return C.IN_ULTIMATE | _toward(_ox)
		"annemarie":
			# The vortex stands in front of her. Catch them inside the pull, near enough for the pulses.
			var target := _foe_at(Arts.TEMPEST_PULL_FROM)
			if absi(absi(target.x - _x) - Arts.TEMPEST_AHEAD) < Arts.TEMPEST_BURST_RADIUS * 8 / 10 and absi(target.y - _y) < 240:
				return C.IN_ULTIMATE | _toward(target.x)
		"younggeorge":
			# Everything follows from the first hand strike.
			var first: Array = Arts.RISING_STRIKES[0]
			var target := _foe_at(int(first[Sim.HB.FROM]))
			if absi(target.x - _x) <= int(first[Sim.HB.W]) + Arts.RISING_ADVANCE * 3 and target.y > _y + int(first[Sim.HB.Y]) and absi(target.y - _y) < 110:
				return C.IN_ULTIMATE | _toward(target.x)
		"mastergeorge":
			# The wave runs along every floor. Wait until they are standing on one.
			var target := _foe_at(Arts.AUTHORITY_RELEASE)
			if (_oground or _o_stun > 0) and gap < Arts.AUTHORITY_FADE and _floor_below(target.x, target.y - 4) < 9000:
				return C.IN_ULTIMATE | _toward(target.x)
	return 0


func _nearby_allies(radius: int) -> int:
	var count := 0
	for i: int in _s[C.H.COUNT]:
		if _ally(i) and _active(i):
			var ab := HS + i * FS
			var dx := _d[ab + X] / SUB - _x
			var dy := _d[ab + Y] / SUB - _y
			if dx * dx + dy * dy <= radius * radius:
				count += 1
	return count


func _ally_near(x: int, y: int, radius: int) -> bool:
	if not _friendly_fire:
		return false
	for i: int in _s[C.H.COUNT]:
		if _ally(i) and _active(i):
			var ab := HS + i * FS
			var dx := _d[ab + X] / SUB - x
			var dy := _d[ab + Y] / SUB - y
			if dx * dx + dy * dy <= radius * radius:
				return true
	return false


## The opponent's locked pose has no move index. Use the same active windows as combat.
func _defend_ultimate() -> int:
	var age := _d[_ob + C.F.ULT_AGE] + _delay
	var enemy := (_ob - HS) / FS
	var first := 0
	var last := 0
	var evade := false
	var early := 10 ## how long before the danger to answer
	var phase := 0 ## one decision for each part of an ultimate
	var side := 0
	if Arts.has(_foe.ult_id):
		return _defend_art(age, enemy)
	if _foe.ult_id == "kaden":
		return _defend_heavenfall(age, enemy)
	if _foe.ult_id == "nolan":
		first = Sim.SLUR_PULSE
		last = first
		var radius := Sim.SLUR_RADIUS / SUB
		if Vector2i(_x, _y).distance_squared_to(Vector2i(_ox, _oy)) > radius * radius:
			return 0
	elif _foe.ult_id == "owen":
		if age <= Sim.TOUCHDOWN_LAST:
			# The charge follows a known run-up, so work out when it arrives.
			var face := _d[_ob + FACING]
			var charge := _d[_ob + X] / SUB
			for t: int in range(_d[_ob + C.F.ULT_AGE] + 1, age + 1):
				charge += face * Sim.touchdown_speed(t) / SUB
			var gap := (_x - charge) * face
			var level := _y - _d[_ob + Y] / SUB
			# It only takes hold in front of him, and he never turns around.
			if gap < 0 or level < -175 or level - _me.height > 18:
				return 0
			gap -= 145 + _me.half_w
			first = maxi(Sim.TOUCHDOWN_START, age)
			while gap > 0 and first <= Sim.TOUCHDOWN_LAST:
				gap -= Sim.touchdown_speed(first) / SUB
				first += 1
			if gap > 0:
				return 0 # it stops short
			last = Sim.TOUCHDOWN_LAST
			early = 7 # The roll is safe from its third tick and closes the distance itself.
			evade = true # The tackle grabs through a guard.
			side = LEFT if face > 0 else RIGHT # Roll past them, not along with them.
		else:
			if _d[_ob + C.F.ULT_MASK] & (1 << slot):
				return 0
			first = Sim.TOUCHDOWN_IMPACT
			last = first
			phase = 1000
	elif _foe.ult_id == "jonathan":
		# The dive reaches the floor only in its last few ticks. Dodging at the lock
		# would end the roll's protection before the landing.
		first = Sim.JUDGMENT_LAND if _ground else Sim.JUDGMENT_LOCK + 6
		last = Sim.JUDGMENT_LAND
		early = 11 if _ground else 4
		var landing := _d[_ob + C.F.ULT_X] / SUB
		if absi(_x - landing) > Sim.JUDGMENT_RADIUS / SUB + _me.half_w:
			return 0
		evade = true
	elif Sim.ULT_BOXES.has(_foe.ult_id):
		var box: Array = Sim.ULT_BOXES[_foe.ult_id]
		first = box[Sim.HB.FROM]
		last = box[Sim.HB.TO]
		var dx := (_x - _ox) * _d[_ob + FACING]
		var top: int = _oy + box[Sim.HB.Y]
		if dx < box[Sim.HB.X] - _me.half_w or dx > box[Sim.HB.X] + box[Sim.HB.W] + _me.half_w:
			return 0
		if _y < top or _y - _me.height > top + box[Sim.HB.H]:
			return 0
	else:
		return 0
	# Include the active tick of a single-frame pulse. Slot is part of threat
	# identity: simultaneous ultimates are separate decisions.
	var id := _tick - age + phase
	if age < first - early or age > last or (_threat_slot == enemy and _threat_id == id):
		return 0
	_threat_id = id
	_threat_slot = enemy
	if not _chance(_k["defend"]):
		return 0
	if not _ground:
		return DODGE if _s[_b + C.F.AIRDODGE_USED] == 0 else 0
	if evade:
		return DODGE | (side if side else _roll_side()) # rolls stop at the end of the floor
	if _s[_b + STAMINA] > 120:
		_threat_plan = BLOCK
		_threat_until = _tick + last - age + 1
		return BLOCK
	return DODGE


## Touchdown is winding up or on its way, and we stand in its path. Hold still: a roll is the answer, and walking or
## jumping into him leaves no time for one. Whether this cast is read at all is settled once.
func _faces_charge() -> bool:
	if _foe.ult_id != "owen" or not _d[_ob + C.F.ULT_STAGE] or _d[_ob + C.F.ULT_TARGET] >= 0:
		return false
	var age := _d[_ob + C.F.ULT_AGE] + _delay
	if age > Sim.TOUCHDOWN_LAST or (_x - _d[_ob + X] / SUB) * _d[_ob + FACING] <= 0 or absi(_y - _d[_ob + Y] / SUB) > 185:
		return false
	_first_look(_tick - age, _foe_slot)
	return _art_will[_foe_slot] >= 0


## The landing point is marked from the start: walk out from under it, then meet the wave when it arrives. The wave
## touches everybody once, so a guard or a dodge only has to last for that moment.
func _defend_heavenfall(age: int, enemy: int) -> int:
	var id := _tick - age
	var away := int(Vector2i(_x - _ox, _y - _oy).length())
	var core := Sim.HEAVENFALL_CORE / SUB
	if age < Sim.HEAVENFALL_LAND and away < core + 70 and _first_look(id, enemy) and _art_will[enemy] >= 0:
		_run_from(_ox, Sim.HEAVENFALL_LAND - age, core + 130)
	var arrives := Sim.HEAVENFALL_LAND
	while arrives <= Sim.HEAVENFALL_END and Sim.heavenfall_radius(arrives) < away * SUB:
		arrives += 1
	if arrives > Sim.HEAVENFALL_END:
		return 0
	# The centre is worth a dodge, the wave can be held on a guard.
	var under := away < core + 20
	return _brace(id, enemy, 0, age, arrives, arrives, under, 5 if not _ground else (6 if under else 10))


## Reads the timeline the simulation uses. Every part of a long ultimate is a decision of its own.
func _defend_art(age: int, enemy: int) -> int:
	var id := _tick - age
	var vx := _d[_ob + C.F.ULT_X] / SUB
	match _foe.ult_id:
		"jovanni":
			if age < Arts.FLASH_GATHER - 3:
				# He appears beside one target after another. Only those near the next stop are in danger.
				if _d[_ob + C.F.ULT_TARGET] != slot and absi(_x - vx) > int(Arts.FLASH_HIT[4]) / 2 + _me.half_w + 30:
					return 0
				var last := Arts.FLASH_START + (Arts.FLASH_DASHES - 1) * Arts.FLASH_STEP + Arts.FLASH_STRIKE + 1
				return _brace(id, enemy, 0, age, Arts.FIRST_CONTACT.jovanni, last, false)
			if absi(_x - _ox) > int(Arts.FLASH_FINISH[4]) / 2 + _me.half_w + 20:
				return 0
			return _brace(id, enemy, 1, age, Arts.FLASH_FINISH[0], Arts.FLASH_FINISH[1], false, 5)
		"natalie":
			var gap := absi(_x - _ox)
			if age < Arts.HONOR_RADIAL_AGE and gap < Arts.HONOR_RADIUS + 40 and _first_look(id, enemy) and _art_will[enemy] >= 0:
				_run_from(_ox, Arts.HONOR_RADIAL_AGE - age)
			for k: int in Arts.HONOR_SWEEPS.size():
				var sweep: Array = Arts.HONOR_SWEEPS[k]
				if age <= int(sweep[1]):
					return _brace(id, enemy, k + 1, age, sweep[0], sweep[1], false, 6) if gap < int(sweep[2]) + int(sweep[4]) + _me.half_w else 0
			return _brace(id, enemy, 4, age, Arts.HONOR_RADIAL_AGE, Arts.HONOR_RADIAL_AGE, false, 7) if gap < Arts.HONOR_RADIUS + 10 else 0
		"annemarie":
			var dx := _x - vx
			var dy := _y - _d[_ob + C.F.ULT_Y] / SUB + Arts.TEMPEST_CENTER
			var reach := dx * dx + dy * dy
			var pull := Arts.TEMPEST_PULL_RADIUS + 40
			if age < Arts.TEMPEST_BURST_AGE and reach < pull * pull and _first_look(id, enemy) and _art_will[enemy] >= 0:
				_run_from(vx, Arts.TEMPEST_BURST_AGE - age, Arts.TEMPEST_BURST_RADIUS + 130)
			var burst := age > int(Arts.TEMPEST_PULSES[-1])
			var radius := (Arts.TEMPEST_BURST_RADIUS if burst else Arts.TEMPEST_PULSE_RADIUS) + 10
			if reach > radius * radius:
				return 0
			if burst:
				return _brace(id, enemy, 9, age, Arts.TEMPEST_BURST_AGE, Arts.TEMPEST_BURST_AGE, false, 7)
			for k: int in Arts.TEMPEST_PULSES.size():
				if age <= Arts.TEMPEST_PULSES[k]:
					return _brace(id, enemy, k + 1, age, Arts.TEMPEST_PULSES[k], Arts.TEMPEST_PULSES[k], false, 5)
		"younggeorge":
			var gap := absi(_x - _ox)
			if gap > 300 or absi(_y - _oy) > 200:
				return 0
			for part: Array in [[0, 3], [4, 6], [7, 7]]:
				var last: int = Arts.RISING_STRIKES[part[1]][1]
				if age <= last:
					# The hands and kicks can be held on a guard. The cane is worth getting away from.
					return _brace(id, enemy, part[0], age, Arts.RISING_STRIKES[part[0]][0], last, part[0] == 7, 6 if part[0] == 7 else 9)
		"mastergeorge":
			var arrives := Arts.AUTHORITY_RELEASE + maxi(0, absi(_x - vx) - 1) / Arts.AUTHORITY_SPEED
			var left := arrives - age
			if left < 0 or arrives > Arts.AUTHORITY_LAST:
				return 0
			_first_look(id, enemy)
			if _art_will[enemy] < 0 or (_threat_slot == enemy and _threat_id == id):
				return 0
			var answer := _over_wave(left, _art_will[enemy])
			if answer != 0:
				_threat_id = id
				_threat_slot = enemy
			return answer
	return 0


## True the first time this cast is seen. Whether to react to it at all is settled here, once.
func _first_look(id: int, enemy: int) -> bool:
	if _art_seen[enemy] == id:
		return false
	_art_seen[enemy] = id
	_art_will[enemy] = _rand(100) if _chance(_k["defend"]) else -1
	return true


## Absolute Authority runs along the floors: be high above them when it passes, or hold a guard.
func _over_wave(left: int, will: int) -> int:
	var clear := Arts.AUTHORITY_HEIGHT + 8
	if not _ground:
		var above := _floor_below(_x, _y) - _y
		if left > 14 or above > 9000 or above > clear + 60:
			return 0
		if _s[_b + JUMPS] > 0 and left > 4:
			_hold_jump_until = _tick + left + 2
			return JUMP
		return DODGE if left < 5 and _s[_b + C.F.AIRDODGE_USED] == 0 else 0
	if will < 75 and left + 1 < _me.rise.size() and mini(_me.rise[left], _me.rise[left + 1]) > clear:
		_hold_jump_until = _tick + left + 3
		return JUMP
	if left > 6:
		return 0
	if _s[_b + STAMINA] > 260:
		_threat_plan = BLOCK
		_threat_until = _tick + left + 4
		return BLOCK
	return DODGE | _roll_side()


## One decision for one part of an ultimate: guard through it, or roll clear of it.
func _brace(id: int, enemy: int, part: int, age: int, first: int, last: int, evade: bool, early: int = 10) -> int:
	var key := id + (part + 1) * 100000
	if age < first - early or age > last or (_threat_slot == enemy and _threat_id == key):
		return 0
	_threat_id = key
	_threat_slot = enemy
	if not _chance(_k["defend"]):
		return 0
	if not _ground:
		return DODGE if _s[_b + C.F.AIRDODGE_USED] == 0 and age >= first - 5 else 0
	if evade and _s[_b + STAMINA] > 260:
		# Slip the last cane stroke in place, close enough to answer during recovery.
		return DODGE if absi(_ox - _x) < _kit.long_reach else DODGE | _toward(_ox)
	if _s[_b + STAMINA] > 120:
		_threat_plan = BLOCK
		_threat_until = _tick + last - age + 1
		return BLOCK
	return DODGE


func _run_from(x: int, ticks: int, distance: int = 560) -> void:
	_flee_x = x
	_flee_range = distance
	_flee_until = _tick + ticks


# ---------------------------------------------------------------- defence

## Answers an attack that was seen to start. Returns 0 when there is nothing to answer.
func _defend(st: int) -> int:
	if _tick < _threat_until:
		if _threat_plan == BLOCK:
			return BLOCK if _s[_b + STAMINA] > 120 else 0
		return DOWN if _threat_plan == DOWN and _ground else 0
	if _shafts >= 0:
		var parry := _defend_arrows()
		if parry != 0:
			return parry
	var answer := _defend_seen(st)
	if answer != 0:
		return answer
	# Six-player fights can threaten from either side. Defend against every
	# observed enemy, then restore the selected offensive target.
	for i: int in _s[C.H.COUNT]:
		if i == _foe_slot or not _opponent(i):
			continue
		var eb := HS + i * FS
		if not _d[eb + C.F.ULT_STAGE] and _d[eb + STATE] not in [C.St.ATTACK, C.St.GRAB_TRY]:
			continue
		_observe_foe(i)
		answer = _defend_seen(st)
		if answer != 0:
			break
	_observe_foe(_foe_slot)
	return answer


func _ult_ready() -> bool:
	return _ultimates and _s[_b + C.F.ULT_METER] >= C.ULT_MAX and _s[_b + C.F.ULT_T] == 0


func _defend_seen(st: int) -> int:
	if _d[_ob + C.F.ULT_STAGE]:
		return _defend_ultimate()
	if _ost != C.St.ATTACK and _ost != C.St.GRAB_TRY:
		return 0
	var mi := _d[_ob + MOVE]
	if mi < 0:
		return 0
	var move := _foe.moves[mi]
	var enemy := (_ob - HS) / FS
	# Nolan's shout and Reality Manipulation change how soon a strike arrives.
	var rate := _seen_rate(enemy)
	var mt := _d[_ob + MOVE_T] + _delay * rate / 100
	if move.windows.is_empty() or mt > move.last:
		return 0
	var id := _tick - _delay - _d[_ob + MOVE_T] * 100 / rate
	if _threat_slot == enemy and absi(id - _threat_id) <= (2 if rate == 100 else 4):
		return 0
	# One decision for each attack.
	var face := _d[_ob + FACING]
	var gap := (_x - _ox) * face
	var travel := maxi(0, move.travel * maxi(0, move.last - mt) / maxi(1, move.free_at)) if move.sets_x else 0
	if gap > move.reach + travel + _me.half_w + 20 or gap < move.back - _me.half_w - 20:
		return 0
	if _y - _me.height > _oy + move.bottom + 20 or _y < _oy + move.top - 20:
		return 0
	_threat_id = id
	_threat_slot = enemy
	if not _chance(_k["defend"]):
		return 0
	var left := (maxi(0, move.first - mt) * 100 + rate - 1) / rate
	# High Honor can also be cast straight from a guard.
	if _me.ult_id == "natalie" and (st <= C.St.CROUCH or st == C.St.BLOCK) and _ult_ready() and left > 0 and gap < Arts.HONOR_COUNTER_REACH and _s[_b + HITLAG] == 0:
		return C.IN_ULTIMATE | _toward(_ox) # High Honor answers the first attack
	if not _ground:
		if _s[_b + C.F.AIRDODGE_USED] == 0 and left < 8 and _chance(55):
			return DODGE | _safe_drift(LEFT if _ox > _x else RIGHT)
		return 0
	var pick := _rand(100)
	if _ost == C.St.GRAB_TRY:
		_hold_jump_until = _tick + 8
		return JUMP if pick < 70 else DODGE
	for special: Moves.Move in _kit.ground:
		if special.counter and _can_special(special) and left < 9 and left >= _open_at(special) and pick < 35 + _counter:
			return _press(special, 1 if _ox >= _x else -1)
	if _me.step != null and _evade + _calm > 0 and _can_special(_me.step) and left >= _me.step.inv0 and left + move.last - move.first <= _me.step.inv1 + 1:
		# Gone for exactly as long as the strike is out. Away from a long weapon, past a short one.
		if _chance(25 + _evade / 2):
			var past := absi(_ox - _x) + 40 < _me.step.travel
			return _press(_me.step, (1 if _ox >= _x else -1) * (1 if past else -1))
	if pick < 62 and _s[_b + STAMINA] > 320:
		_threat_plan = BLOCK
		_threat_until = _tick + maxi(5, (move.last - mt) * 100 / rate + 3)
		return BLOCK
	if left > 8 and pick < 82 + _patience / 2 and gap > 60 and int(_k["punish"]) > 50:
		# Step out of range and hit the miss.
		_mode = Mode.RETREAT
		_mode_until = _tick + left + 4
		return 0
	if _s[_b + STAMINA] > 260 and st != C.St.BLOCK:
		if left < 7:
			return DODGE | (0 if _chance(45) else _roll_side())
	return 0


## A counter has to be pressed at least this many ticks before the strike lands.
func _open_at(move: Moves.Move) -> int:
	return (move.counter_at * 100 + _attack_rate - 1) / _attack_rate + 1


## Through the opponent when the edge is close, otherwise away.
func _roll_side() -> int:
	var span := _floor_span(_x, _y)
	var away := LEFT if _ox > _x else RIGHT
	var room := _x - span.x if away == LEFT else span.y - _x
	if room < 240 or _chance(35):
		return LEFT if away == RIGHT else RIGHT
	return away


# ---------------------------------------------------------------- weapons

## A negative result leaves the usual combat plan in control. Use the delayed arena
## view too, so another player collecting an item doesn't give away their position.
func _weapon() -> int:
	if not _weapons or _chasing:
		return -1
	var busy := _foe_slot >= 0
	var gap := absi(_ox - _x)
	var level := busy and absi(_oy - _y) < 120
	# Isaiah keeps his staff for spacing and crowd control. In a duel he can
	# put it away to finish a damaged opponent with his stronger bare kicks.
	if busy and _me.taught == "isaiah" and _kit.shots.is_empty() and _s[C.H.COUNT] == 2 and _d[_ob + DAMAGE] >= 950:
		if _kit == _me.armed and _ground and level and gap <= _me.unarmed.long_reach:
			return C.IN_WEAPON
		return -1
	if _kit == _me.armed:
		return -1
	var item := _seen_pickup()
	if item.is_empty():
		return -1
	var timer: int = item.timer
	var px: int = item.x
	var py: int = item.y
	var dx := px - _s[_b + X]
	var dy := py - _s[_b + Y]
	var radius := C.PICKUP_RADIUS * SUB
	if dx * dx + dy * dy <= radius * radius:
		if timer == 0:
			return C.IN_WEAPON
		# Don't give up a chance to attack just to wait for the spawn.
		return -1 if level and gap < 300 else 0
	if level and gap < _foe_kit.light_reach + _me.half_w + 65 and _ost != C.St.KO and _ost != C.St.RESPAWN:
		return -1
	var x := px / SUB
	var rise := _y - py / SUB
	if _ground and rise > _me.jump_height + _me.djump_height - 40:
		# Too high for one climb: go by way of the highest platform within reach.
		var step := _step_toward(x, py / SUB)
		if step.y < _y:
			x = step.x
			rise = _y - step.y
	var distance := absi(x - _x)
	# A nearly broken drop is worth taking within reach, but not a long detour.
	if int(item.durability) > 0 and int(item.durability) < distance * SUB / maxi(1, _me.run) + 45:
		return -1
	# Stop measuring the detour at the edge of the pickup radius.
	if distance > 600 + C.PICKUP_RADIUS or rise > _me.jump_height + _me.djump_height + C.PICKUP_RADIUS:
		return -1
	if _ground:
		if absi(rise) > 70:
			var climb := _change_height(x, rise)
			if climb:
				return climb
		if distance < 20:
			return 0
		var run := C.IN_SPRINT if distance > 260 and _s[_b + STAMINA] > 500 else 0
		return _mind_edge(_toward(x) | run, x)
	# Brake before crossing a narrow platform. Only drop through when there
	# is another surface below and the item is below that first platform.
	var bits := 0
	if _calm > 0 and py < 0:
		bits = _safe_drift(_land_at(x))
	elif distance > 16 or absi(_vx) > 2 * SUB:
		bits = _safe_drift(_toward(x - _vx * 7 / SUB))
	if _tick < _hold_jump_until:
		return bits | JUMP
	if rise > 100 and distance < 200 and _vy > -2 * SUB and _s[_b + JUMPS] > 0 and _tick >= _next_jump:
		_next_jump = _tick + 24
		return bits | JUMP
	var land := _floor_below(_x, _y)
	if _vy > 0 and py / SUB > land + 40 and _floor_below(_x, land + 6) < 9000:
		bits |= DOWN
	return bits


## The highest floor one climb can reach on the way up to a point, and where to
## stand on it. Returns our own position when there is none.
func _step_toward(x: int, y: int) -> Vector2i:
	var best := Vector2i(_x, _y)
	for i: int in range(0, _floors.size(), 4):
		var top := _floors[i + 2]
		# Allow the full double-jump arc with an eight-pixel landing margin.
		# A larger margin skips the Observatory's reachable middle deck.
		if top <= y or top >= best.y or _y - top > _me.jump_height + _me.djump_height - 8:
			continue
		var at := clampi(x, _floors[i] + 30, _floors[i + 1] - 30)
		if absi(at - _x) <= 600:
			best = Vector2i(at, top)
	return best


## Mirror pickup eligibility against history, not sim.nearest_pickup(): that
## live query would reveal an item another fighter has only just collected.
## PICKUP_SLOT is an offset, so this also covers all equipped weapon variants.
func _seen_pickup() -> Dictionary:
	var site := _d[_b + C.F.PICKUP_SLOT]
	var timer := _d[C.H.PICKUP_T + site]
	var best := {}
	var distance := 1 << 62
	if timer >= 0 and timer <= _delay + 30:
		var px := _d[C.H.PICKUP_X + site]
		var py := _d[C.H.PICKUP_Y + site]
		var dx := px - _s[_b + X]
		var dy := py - _s[_b + Y]
		distance = dx * dx + dy * dy
		best = {"x": px, "y": py, "timer": timer, "durability": 0, "owner": -1}
	for i: int in _s[C.H.COUNT]:
		var db := HS + i * FS
		if _d[db + C.F.PICKUP_SLOT] != site or _d[db + C.F.WEAPON_DROP_DUR] <= 0:
			continue
		var px := _d[db + C.F.WEAPON_DROP_X]
		var py := _d[db + C.F.WEAPON_DROP_Y]
		var dx := px - _s[_b + X]
		var dy := py - _s[_b + Y]
		var d := dx * dx + dy * dy
		if d < distance:
			distance = d
			best = {"x": px, "y": py, "timer": 0, "durability": _d[db + C.F.WEAPON_DROP_DUR], "owner": i}
	return best


# ---------------------------------------------------------------- on the ground

func _on_ground(st: int) -> int:
	if st == C.St.JUMPSQUAT or st == C.St.ROLL or st == C.St.SPOTDODGE or st == C.St.GUARDBREAK or st == C.St.LAND or st == C.St.BLOCKSTUN:
		if st == C.St.BLOCKSTUN and _tick < _threat_until:
			if _counter > 0:
				_check_at = 0 # look for the answer as soon as the guard comes down
			return BLOCK
		return _last & (LEFT | RIGHT | JUMP) if st == C.St.JUMPSQUAT else 0
	var guard := _defend(st)
	if guard != 0:
		return guard
	if _faces_charge():
		return 0
	if _tick < _flee_until and st <= C.St.CROUCH and absi(_x - _flee_x) < _flee_range:
		var flee := _mind_edge((LEFT if _flee_x > _x else RIGHT) | (C.IN_SPRINT if _s[_b + STAMINA] > 350 else 0), _x)
		if flee & (LEFT | RIGHT):
			return flee
	if st <= C.St.CROUCH and _s[_b + HITLAG] == 0:
		if _tick >= _check_at:
			var ult := _ultimate()
			if ult and _chance(_k["act"]):
				return ult
		var weapon := _weapon()
		if weapon >= 0:
			return weapon
		# Close to grab range instead of feeding light hits into a held guard.
		if (_ost == C.St.BLOCK and _oground and _y == _oy and _me.style.has("crack")
				and _d[_ob + C.F.GRAB_IMM] <= _delay and _kit.shots.is_empty()):
			var reach: int = _me.by_id.grab.reach + _foe.half_w - 8
			if absi(_ox - _x) > reach:
				return _mind_edge(_toward(_ox))
	if _tick >= _check_at:
		_check_at = _tick + int(_k["check"])
		_aim = _rand(int(_k["aim"]) * 2 + 1) - int(_k["aim"])
		var stance := _stance()
		if stance != 0:
			return stance
		_find_attack(_kit.ground)
		var eager := maxi(int(_k["act"]), int(_k["punish"]) if _o_stun > 0 else 0)
		if _best != null and _chance(eager):
			return _press(_best, _best_face)
		if _slide > 0 and _best == null:
			var slide := _slide_in()
			if slide != 0:
				return slide
	if _tick >= _mode_until:
		_plan()
	return _walk()


## Glides in through whatever they put in the way. The step can be cancelled into a strike as it ends, which
## _attacking() does, so it is only worth it from where that strike will reach.
func _slide_in() -> int:
	if _tick < _slide_at or not _oground or not _ground or absi(_oy - _y) > 50 or _d[_ob + INVULN] > _delay or _d[_ob + C.F.ULT_STAGE]:
		return 0
	if _me.step == null or not _can_special(_me.step) or _s[_b + STAMINA] < 400:
		return 0
	var dir := 1 if _ox > _x else -1
	var after := absi(_foe_at(_me.step.cancel_from).x - _x) - _me.step.travel
	if after < _me.half_w or after > _kit.light_reach * 85 / 100 or not _stays_safe(_me.step, dir):
		return 0
	_slide_at = _tick + 24
	# Best into a miss, or through a strike that will be out while the step cannot be touched. Otherwise a surprise.
	var odds := _slide / 5
	if _o_stun >= _me.step.cancel_from - 4:
		odds = _slide + 40
	elif _ost == C.St.ATTACK and _d[_ob + MOVE] >= 0:
		var strike := _foe.moves[_d[_ob + MOVE]]
		var mt := _d[_ob + MOVE_T] + _delay
		if strike.first - mt >= _me.step.inv0 and strike.last - mt <= _me.step.inv1:
			odds = _slide + 30
	return _press(_me.step, dir) if _chance(odds * int(_k["act"]) / 100) else 0


## A counter taken before the strike can be seen, by those who like to be attacked. Quick strikes are over before
## anybody can react, so this is a read: the opponent is free, faces this way and has come into their own reach.
func _stance() -> int:
	if _counter == 0 or _tick < _read_at or _me.parry == null or _o_stun > 0 or _ost > C.St.SPRINT or _d[_ob + C.F.ULT_STAGE] or not _can_special(_me.parry):
		return 0
	var gap := absi(_ox - _x)
	var toward := 1 if _x > _ox else -1
	if gap > _foe_kit.light_reach + 45 or absi(_oy - _y) > 60 or _d[_ob + FACING] != toward or _ovx * toward < -SUB:
		return 0
	_read_at = _tick + 30 # one read for each time they come in
	return _press(_me.parry, -toward) if _chance(_counter * int(_k["defend"]) / 100) else 0


func _plan() -> void:
	_mode_until = _tick + int(_k["think"]) + _rand(int(_k["think"]))
	var gap := absi(_ox - _x)
	var level := absi(_oy - _y) < 70
	var pick := _rand(100)
	if _d[_ob + INVULN] > _delay + 20 or _ost == C.St.RESPAWN or _ost == C.St.KO:
		_mode = Mode.RETREAT if gap < 330 and _chance(_k["defend"]) else Mode.HOVER
		return
	if not _kit.shots.is_empty() and not (_o_stun > 8 and gap < _kit.light_reach + 60):
		# With a bow in hand the distance is the plan.
		_steady = false
		_mode = Mode.HOVER if pick < (100 - int(_k["act"])) * 4 / 10 else Mode.KITE
		return
	_steady = _calm > 0 and _chance(_calm)
	if _o_stun > 8 and _chance(_k["punish"]):
		_mode = Mode.APPROACH
		_mode_until = _tick + _o_stun
		return
	if gap < _foe_kit.light_reach + 70 and level and _s[_b + STAMINA] > 420 and _chance(int(_k["defend"]) * (100 + _patience * 3) / 300):
		_mode = Mode.GUARD
		_mode_until = _tick + 9 + _rand(14)
		return
	var lazy := (100 - int(_k["act"])) * 6 / 10
	if pick < lazy:
		_mode = Mode.IDLE if _chance(55) else Mode.HOVER
		return
	pick = _rand(100)
	var push := 30 + _me.aggression * 45 / 100 + (_d[_ob + DAMAGE] - _s[_b + DAMAGE]) / 120
	if gap > 420:
		push += 25
	push += int(_me.style.get("press", 0))
	if _s[_b + C.F.ULT_T] > 0 and (_me.ult_id == "nolan" or _me.ult_id == "mason"):
		push += 18 # faster or sturdier for a few seconds: use them
	if not _foe_kit.shots.is_empty():
		push += 22 # standing off only helps the archer
	if pick < push:
		_mode = Mode.JUMP_IN if _chance(_me.air_love * (80 if level else 50) / 100) else Mode.APPROACH
	elif pick < push + int(_k["mix"]) and gap < 190:
		_mode = Mode.GUARD if _chance(65) else Mode.RETREAT
		_mode_until = _tick + 10 + _rand(12)
	elif pick < 94:
		_mode = Mode.HOVER
	else:
		_mode = Mode.RETREAT


func _walk() -> int:
	var foe_off := not _oground and _floor_below(_ox, _oy) > 9000
	if foe_off or _ost == C.St.LEDGE:
		return _guard_edge(foe_off)
	var gap := absi(_ox - _x)
	var bits := 0
	var rise := _y - _oy ## positive when the opponent is higher
	# A target directly above the bow can be too steep even at full tilt.
	# Make room for the shot on this floor before committing to a climb.
	if _mode == Mode.KITE and _oground and rise > 70 and gap < _kit.shot_spot:
		for shot: Moves.Move in _kit.shots:
			if shot.tilt > 0 and rise + shot.shot_y < (_kit.shot_spot - shot.shot_x) * shot.tilt / 57:
				var back := _back_step(LEFT if _ox > _x else RIGHT)
				if back:
					return _mind_edge(back, _x)
	# Another height: go where they stand or will land.
	if absi(rise) > 70 and _mode != Mode.RETREAT and _mode != Mode.IDLE and (_oground or rise > 0):
		var climb := _change_height(_ox, rise)
		if climb != 0:
			return climb
	match _mode:
		Mode.IDLE:
			return 0
		Mode.GUARD:
			return BLOCK if _s[_b + STAMINA] > 380 else 0
		Mode.RETREAT:
			bits = LEFT if _ox > _x else RIGHT
			if gap > 380:
				bits = 0
		Mode.HOVER:
			# Stand just outside their reach, close enough to step in and strike.
			var spot := maxi(_foe_kit.light_reach + _me.half_w + 24, _me.style_range)
			# Give a long weapon room for a thrust, including one reaction's
			# worth of closing distance before the next step can be seen.
			if _me.style.has("stand_off"):
				spot = maxi(spot, _kit.long_reach + _foe.half_w + _foe.run * _delay / SUB)
			if gap > spot + 45:
				bits = _toward(_ox)
			elif _weave > 0:
				bits = _dance(gap, spot)
				if _chance(10):
					_mode = Mode.APPROACH
					_mode_until = _tick + 14
			elif gap < spot - (60 if _steady else 25):
				bits = LEFT if _ox > _x else RIGHT
			elif _chance(12):
				_mode = Mode.APPROACH
				_mode_until = _tick + 14
			elif _face != (1 if _ox > _x else -1):
				bits = _toward(_ox) | C.IN_WALK
		Mode.APPROACH:
			var back := _feint(gap) if _weave > 0 else 0
			if back != 0:
				bits = back
			elif gap > maxi(34, _kit.light_reach * _kit.carry / 100):
				bits = _toward(_ox)
			elif _face != (1 if _ox > _x else -1):
				bits = _toward(_ox) | C.IN_WALK
		Mode.JUMP_IN:
			var leap := _me.air_speed * _mobility * 24 / (100 * SUB)
			if gap < leap + 60 and gap > 40:
				_mode = Mode.HOVER
				_mode_until = _tick + 30
				# A short hop keeps the attack low. A full jump lands on top of them.
				_hold_jump_until = _tick + (3 if _chance(45) else 14)
				return _toward(_ox) | JUMP
			bits = _toward(_ox) if gap >= leap else (LEFT if _ox > _x else RIGHT)
		Mode.KITE:
			bits = _kite(gap)
			if bits & (JUMP | DODGE):
				return bits
	if bits & (LEFT | RIGHT):
		# Slow down before running past the tip of a thrust. Keep running
		# against an archer or while there is an opening to punish.
		var thrust := (_me.style.has("stand_off") and _oground and absi(rise) < 70
				and _foe_kit.shots.is_empty() and bits == _toward(_ox)
				and gap < _kit.long_reach + _me.run * _delay / SUB + 80)
		if _o_stun == 0 and (thrust or (_steady and gap < 300)):
			bits |= C.IN_WALK
		elif gap > 340 and _mode != Mode.HOVER and _mode != Mode.KITE and _s[_b + STAMINA] > 620:
			bits |= C.IN_SPRINT
		bits = _mind_edge(bits)
	return bits


## Never walks off the stage. Walking off a platform with ground below is fine.
## A gap in the stage is jumped when `goal` (the opponent unless given) is on the far side.
func _mind_edge(bits: int, goal: int = _ox) -> int:
	var span := _floor_span(_x, _y)
	var dir := 1 if bits & RIGHT else -1
	var margin := 26 + absi(_vx) * 5 / SUB
	var room := span.y - _x if dir > 0 else _x - span.x
	if room > margin:
		return bits
	var edge := span.y if dir > 0 else span.x
	if _floor_below(edge + dir * 70, _y) < 9000:
		return bits
	if (goal - edge) * dir > 20 and _tick >= _next_jump and _can_cross(edge, dir):
		_cross = dir
		_cross_y = _y
		_next_jump = _tick + 24
		_hold_jump_until = _tick + 16
		return JUMP | (RIGHT if dir > 0 else LEFT)
	return (LEFT if dir > 0 else RIGHT) if _vx * dir > 3 * SUB else 0


## Is there another floor past this edge that a jump and a double jump reach?
func _can_cross(edge: int, dir: int) -> bool:
	var reach := _me.air_speed * _mobility * 50 / (100 * SUB)
	for i: int in range(0, _floors.size(), 4):
		var near := (_floors[i] if dir > 0 else _floors[i + 1]) - edge
		var far := (_floors[i + 1] if dir > 0 else _floors[i]) - edge
		if far * dir > 60 and near * dir < reach and _floors[i + 2] > _y - _me.jump_height + 20 and _floors[i + 2] < _y + 200:
			return true
	return false


## Over a gap on purpose. Returns 0 once there is floor below again or the jump
## fell short, and the usual air or recovery play takes over.
func _leap() -> int:
	var bits := RIGHT if _cross > 0 else LEFT
	if _tick < _hold_jump_until:
		return bits | JUMP
	if _y > _cross_y + 30 or (_vy >= 0 and not _is_off()) or not _floor_ahead(_cross):
		_cross = 0
		return 0
	if _vy >= 0 and _y > _cross_y - 60 and _s[_b + JUMPS] > 0 and _tick >= _next_jump:
		_next_jump = _tick + 14
		_hold_jump_until = _tick + 10
		return bits | JUMP
	return bits


## False beyond the outermost floor. A platform that reaches past the stage edge can be overshot.
func _floor_ahead(dir: int) -> bool:
	for i: int in range(0, _floors.size(), 4):
		if ((_floors[i + 1] if dir > 0 else _floors[i]) - _x) * dir > 0:
			return true
	return false


func _change_height(target_x: int, rise: int) -> int:
	if rise > 0:
		var gap := absi(target_x - _x)
		if gap > 170:
			var bits := _mind_edge(_toward(target_x), target_x)
			# When the destination is a platform over the gap, let the normal
			# air controls aim for it instead of forcing a leap to the far rim.
			if _calm > 0 and bits & JUMP and _floor_below(target_x, _y - rise) == _y - rise:
				_cross = 0
			return bits
		if _tick < _next_jump or _me.jump_height + _me.djump_height < rise - 40:
			return 0
		_next_jump = _tick + 20 + _rand(int(_k["think"]) / 2)
		_hold_jump_until = _tick + 16
		return JUMP | (_toward(target_x) if gap > 30 else 0)
	if _s[_b + PLATFORM] >= 0 and _floor_below(_x, _y + 6) < 9000 and _tick >= _next_jump:
		_next_jump = _tick + 20
		return DOWN | JUMP
	return 0


## The opponent is off the stage or hanging on the ledge.
func _guard_edge(foe_off: bool) -> int:
	var span := _stage_span()
	var inside := _ox > span.x and _ox < span.y
	if inside: # over a gap in the stage: wait on our own side of it
		span = _floor_span(_x, _y)
	var side := 1 if _ox > (span.x + span.y) / 2 else -1
	var post := (span.y if side > 0 else span.x) - side * (70 if foe_off else 105)
	var out := maxi(span.x - _ox, _ox - span.y)
	if foe_off and not inside and _tick >= _mode_until and absi(_x - post) < 130:
		_mode_until = _tick + 30
		if _chance(_k["edge"]) and _ost != C.St.HELPLESS and out < 250 and _oy > -260 and _oy < 110 and _s[_b + JUMPS] > 1 and _s[_b + DAMAGE] < 1300:
			_chasing = true
			_hold_jump_until = _tick + 8
			return JUMP | (RIGHT if side > 0 else LEFT)
	if absi(_x - post) > 34:
		return _mind_edge(_toward(post), post)
	if _face != side:
		return _mind_edge((RIGHT if side > 0 else LEFT) | C.IN_WALK)
	return 0


# ---------------------------------------------------------------- in the air

func _in_air(st: int) -> int:
	if st == C.St.HELPLESS or st == C.St.AIRDODGE:
		return _safe_drift(_toward(_home_x()))
	var hold := JUMP if _tick < _hold_jump_until else 0
	var guard := _defend(st)
	if guard != 0:
		return guard
	if st == C.St.AIR and _s[_b + HITLAG] == 0:
		var weapon := _weapon()
		if weapon >= 0:
			return weapon
	if _tick >= _check_at:
		_check_at = _tick + int(_k["check"])
		_aim = _rand(int(_k["aim"]) * 2 + 1) - int(_k["aim"])
		_find_attack(_kit.air)
		if _best != null and _chance(_k["act"]):
			return _press(_best, _best_face) | (hold & _last)
	var bits := 0
	if _tick >= _mode_until and _mode != Mode.HOVER:
		_plan()
	if absi(_ox - _x) > 26:
		bits = _toward(_ox) if _mode != Mode.RETREAT and not (_mode == Mode.KITE and absi(_ox - _x) < _kit.shot_spot / 2) else (LEFT if _ox > _x else RIGHT)
	if _calm > 0 and _oground and _d[_ob + PLATFORM] >= 0 and not _chasing and _mode not in [Mode.KITE, Mode.RETREAT]:
		bits = _land_at(_ox)
	bits = _safe_drift(bits)
	# A second jump to reach someone higher up.
	if hold == 0 and _vy > -2 * SUB and _oy < _y - 110 and absi(_ox - _x) < 210 and _s[_b + JUMPS] > 0 and _tick >= _next_jump and not _chasing:
		if _oground or _o_stun > 6 or _chance(_me.air_love / 4):
			_next_jump = _tick + 30
			_hold_jump_until = _tick + 6
			return bits | JUMP
	var land := _floor_below(_x, _y)
	if _vy > 0:
		if _me.landing_roll and land - _y < 70 and _chance(_me.air_love):
			return _safe_drift(_toward(_ox) if absi(_ox - _x) > 110 else (LEFT if _ox > _x else RIGHT)) | BLOCK
		# Pass through platforms, or drop fast, when the opponent is below.
		if _oy > _y + 90 and land < 9000 and _oy > land + 40 and absi(_ox - _x) < 260 and not _chasing:
			bits |= DOWN
	return bits | hold


## Steer for a landing using the distance needed to brake. At high speed that
## can be half a platform, long before the fighter is directly above the goal.
func _land_at(x: int) -> int:
	var stop := _x + _vx * absi(_vx) / (2 * maxi(1, _me.air_accel) * SUB)
	return 0 if absi(stop - x) < 12 else (RIGHT if stop < x else LEFT)


## Stops drifting toward the void.
func _safe_drift(bits: int) -> int:
	if _chasing or bits & (LEFT | RIGHT) == 0:
		return bits
	var dir := 1 if bits & RIGHT else -1
	var ahead := _x + dir * 90 + _vx * 10 / SUB
	if _floor_below(ahead, _y - 4) < 9000:
		return bits
	return (bits & ~(LEFT | RIGHT)) | _toward(_home_x())
