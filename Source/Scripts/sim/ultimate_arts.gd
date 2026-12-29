extends RefCounted
## The five ultimates added in 2.0: Flashstep, High Honor, Twin Tempest, Rising Master, Absolute Authority.
## Timelines and contact shapes are public, so effects and CPUs read the same numbers the simulation uses.
## `sim` is the MatchSim. Everything that changes during a cast is stored in sim.S, never here.
##
## Ages are 60 Hz fight ticks since activation, hitlag included. Lengths are pixels unless they say SUB.
@warning_ignore_start("integer_division")

const C = preload("res://Scripts/sim/sim_const.gd")
const SUB: int = C.SUB

const DURATION := {"jovanni": 132, "natalie": 480, "annemarie": 168, "younggeorge": 150, "mastergeorge": 150}
## [first age, ULT_STAGE] in order. Stage 5 is the recovery an opponent can punish, stage 0 leaves the fighter free.
const STAGES := {
	"jovanni": [[0, 1], [18, 2], [78, 3], [90, 4], [98, 5]],
	"natalie": [[0, 1], [30, 2], [102, 3], [120, 4], [132, 5], [168, 0]],
	"annemarie": [[0, 1], [24, 2], [102, 3], [114, 4], [126, 5]],
	"younggeorge": [[0, 1], [16, 2], [52, 3], [90, 4], [104, 5]],
	"mastergeorge": [[0, 1], [30, 2], [60, 3], [100, 5]]}
## First and last age with a contact, last age at which the caster cannot be hit at all (-1: never protected).
const FIRST_CONTACT := {"jovanni": 25, "natalie": 36, "annemarie": 44, "younggeorge": 20, "mastergeorge": 60}
const LAST_CONTACT := {"jovanni": 95, "natalie": 120, "annemarie": 114, "younggeorge": 100, "mastergeorge": 99}
const GUARDED_UNTIL := {"jovanni": 97, "natalie": -1, "annemarie": 23, "younggeorge": 103, "mastergeorge": 99}

# Strikes: [from, to, x, y, w, h, damage tenths, launch angle, base, growth, hitstun, group], relative to the feet.
# ---- Flashstep
const FLASH_DASHES := 5
const FLASH_START := 18
const FLASH_STEP := 12 ## ticks between two dashes
const FLASH_TRAVEL := 6
const FLASH_STRIKE := 7 ## strike, ticks after the dash began
const FLASH_STRIDE := 72 ## px per tick at most, so a dash covers 432 px
const FLASH_SIDE := 70 ## he comes out this far behind his target
const FLASH_GATHER := 78 ## open to a counterattack until FLASH_FINAL
const FLASH_FINAL := 90
const FLASH_HIT := [0, 0, -130, -185, 260, 200, 42, 70, 230, 0, 24, 0]
const FLASH_FINISH := [90, 95, -150, -205, 300, 220, 175, 38, 1180, 1500, 20, 0]
# ---- High Honor
const HONOR_SWEEPS := [
	[36, 39, -70, -155, 310, 170, 62, 62, 300, 150, 22, 0],
	[58, 61, -215, -165, 430, 180, 62, 60, 320, 150, 22, 0],
	[80, 83, 0, -150, 300, 130, 70, 50, 380, 200, 26, 0]]
const HONOR_RADIAL_AGE := 120
const HONOR_RADIUS := 330
const HONOR_RADIAL := [120, 120, 0, 0, 0, 0, 205, 42, 1200, 1450, 18, 0]
const HONOR_COUNTER_UNTIL := 119 ## the first attack up to this age is answered
const HONOR_COUNTER_REACH := 340
const HONOR_COUNTER := [0, 0, 0, 0, 0, 0, 120, 48, 760, 500, 20, 0]
# ---- Twin Tempest
const TEMPEST_AHEAD := 160 ## vortex foot in front of her
const TEMPEST_CENTER := 90 ## vortex centre above the floor
const TEMPEST_PULL_FROM := 30
const TEMPEST_PULL_TO := 113
const TEMPEST_PULL_RADIUS := 570
const TEMPEST_PULL := 7 ## px per tick at full strength
const TEMPEST_PULSES := [44, 58, 72, 86, 100]
const TEMPEST_PULSE_RADIUS := 220
const TEMPEST_PULSE := [0, 0, 0, 0, 0, 0, 30, 78, 180, 0, 16, 0]
const TEMPEST_BURST_AGE := 114
const TEMPEST_BURST_RADIUS := 345
const TEMPEST_BURST := [114, 114, 0, 0, 0, 0, 185, 45, 1340, 1610, 18, 0]
const TEMPEST_ARROW_RADIUS := 220
# ---- Rising Master
const RISING_STRIKES := [
	[20, 22, 0, -170, 150, 115, 26, 75, 200, 0, 20, 0],
	[28, 30, 0, -170, 150, 115, 26, 75, 200, 0, 20, 0],
	[36, 38, 0, -170, 150, 115, 26, 75, 200, 0, 20, 0],
	# The longest pause before the kicks needs enough lift to hold a four-star weight in the air.
	[44, 46, 0, -170, 155, 120, 28, 72, 280, 0, 22, 0],
	[58, 60, 0, -180, 175, 150, 46, 72, 260, 0, 24, 0],
	[70, 72, 0, -180, 175, 150, 46, 72, 260, 0, 24, 0],
	[82, 84, -10, -195, 195, 180, 56, 78, 420, 0, 28, 0],
	[96, 100, -40, -220, 285, 240, 230, 40, 1350, 1700, 20, 0]]
const RISING_REACH := 75 ## distance he keeps from the opponent he follows
const RISING_FOLLOW := 14
const RISING_ADVANCE := 5
# ---- Absolute Authority
const AUTHORITY_RELEASE := 60
const AUTHORITY_LAST := 99
const AUTHORITY_SPEED := 64 ## px per tick
const AUTHORITY_HEIGHT := 170 ## higher above their floor than this, and the wave passes below them
const AUTHORITY_WAVE := [60, 99, 0, 0, 0, 0, 260, 48, 1450, 1750, 24, 0]
const AUTHORITY_NEAR := 120 ## extra damage at the centre, gone at AUTHORITY_FADE
const AUTHORITY_FADE := 1200


static func has(id: String) -> bool:
	return DURATION.has(id)


static func stage_at(id: String, age: int) -> int:
	var stage := 0
	for row: Array in STAGES[id]:
		if age >= int(row[0]):
			stage = row[1]
	return stage


## The strike that is out at this age as [box, index], or []. Area effects are not boxes.
static func strike_at(id: String, age: int) -> Array:
	match id:
		"jovanni":
			if age >= int(FLASH_FINISH[0]) and age <= int(FLASH_FINISH[1]):
				return [FLASH_FINISH, FLASH_DASHES]
			var t := age - FLASH_START
			if t >= 0 and t < FLASH_DASHES * FLASH_STEP and t % FLASH_STEP in [FLASH_STRIKE, FLASH_STRIKE + 1]:
				return [FLASH_HIT, t / FLASH_STEP]
		"natalie", "younggeorge":
			var strikes: Array = HONOR_SWEEPS if id == "natalie" else RISING_STRIKES
			for k in strikes.size():
				if age >= int(strikes[k][0]) and age <= int(strikes[k][1]):
					return [strikes[k], k]
	return []


## Front of the Absolute Authority shockwave in px from its origin.
static func wave_radius(age: int) -> int:
	return clampi(age - AUTHORITY_RELEASE + 1, 0, AUTHORITY_LAST - AUTHORITY_RELEASE + 1) * AUTHORITY_SPEED


# ---------------------------------------------------------------- timeline

static func start(sim: RefCounted, i: int, b: int, id: String, inp: int) -> void:
	var S: PackedInt64Array = sim.S
	match id:
		"annemarie":
			var foot: PackedInt64Array = sim._landing_point(S[b + C.F.X] + S[b + C.F.FACING] * TEMPEST_AHEAD * SUB, S[b + C.F.Y], false)
			S[b + C.F.ULT_X] = foot[0]
			S[b + C.F.ULT_Y] = foot[1]
		"jovanni", "younggeorge":
			S[b + C.F.ULT_TARGET] = _nearest(sim, i, b, inp, 0) if id == "jovanni" else -1


static func advance(sim: RefCounted, i: int, b: int, id: String, age: int, inp: int) -> void:
	var S: PackedInt64Array = sim.S
	S[b + C.F.ULT_STAGE] = stage_at(id, age)
	match id:
		"jovanni":
			_flashstep(sim, i, b, age, inp)
		"natalie":
			_high_honor(sim, i, b, age)
		"younggeorge":
			_rising_master(sim, i, b, age)
		"mastergeorge":
			S[b + C.F.ULT_AUX] = wave_radius(age) * SUB if age <= AUTHORITY_LAST else 0


static func _flashstep(sim: RefCounted, i: int, b: int, age: int, inp: int) -> void:
	var S: PackedInt64Array = sim.S
	var t := age - FLASH_START
	if t < 0:
		return
	var final := age >= FLASH_GATHER
	t = age - FLASH_GATHER if final else t % FLASH_STEP
	if t == 0 and age < FLASH_FINAL:
		_aim_dash(sim, i, b, final, inp)
		S[b + C.F.ULT_MASK] = 0
	if t < FLASH_TRAVEL and age < FLASH_FINAL:
		var left := FLASH_TRAVEL - t
		var stride := FLASH_STRIDE * SUB
		S[b + C.F.X] += clampi((S[b + C.F.ULT_X] - S[b + C.F.X]) / left, -stride, stride)
		S[b + C.F.Y] += clampi((S[b + C.F.ULT_Y] - S[b + C.F.Y]) / left, -stride, stride)
		_stand(sim, b)
		var v := S[b + C.F.ULT_TARGET]
		if t == FLASH_TRAVEL - 1 and v >= 0:
			_turn_to(S, b, C.H.SIZE + v * C.F.SIZE)
	elif age > int(FLASH_FINISH[1]) and S[b + C.F.GROUNDED] == 0:
		_settle(sim, b)


## Fix the destination of one dash. He passes his target and comes out on the other side.
static func _aim_dash(sim: RefCounted, i: int, b: int, final: bool, inp: int) -> void:
	var S: PackedInt64Array = sim.S
	var v := S[b + C.F.ULT_TARGET]
	if not final:
		v = _nearest(sim, i, b, inp, S[b + C.F.ULT_AUX])
		if v < 0 and S[b + C.F.ULT_AUX] != 0:
			# Everybody had a turn. Start over with the closest one.
			S[b + C.F.ULT_AUX] = 0
			v = _nearest(sim, i, b, inp, 0)
	elif v < 0 or not sim.can_target(i, v):
		v = _nearest(sim, i, b, inp, 0)
	S[b + C.F.ULT_TARGET] = v
	var x := S[b + C.F.X]
	var y := S[b + C.F.Y]
	if v >= 0:
		S[b + C.F.ULT_AUX] |= 1 << v
		var vb := C.H.SIZE + v * C.F.SIZE
		var side := 1 if S[vb + C.F.X] >= x else -1
		x = S[vb + C.F.X] + (-side if final else side) * FLASH_SIDE * SUB
		y = S[vb + C.F.Y]
	else:
		sim._face(b, inp)
		x += S[b + C.F.FACING] * (0 if final else 220) * SUB
	# Never off the stage: over solid support, at the height of the target or on the floor below it.
	var floor_point: PackedInt64Array = sim._landing_point(x, y)
	S[b + C.F.ULT_X] = floor_point[0]
	S[b + C.F.ULT_Y] = floor_point[1] if final and floor_point[1] - y < 150 * SUB else mini(y, floor_point[1])


static func _high_honor(sim: RefCounted, i: int, b: int, age: int) -> void:
	var S: PackedInt64Array = sim.S
	if age > int(HONOR_SWEEPS[-1][1]):
		return
	for sweep: Array in HONOR_SWEEPS:
		var before := int(sweep[0]) - age
		if before == 6:
			S[b + C.F.ULT_MASK] = 0
		if before > 0 and before <= 6:
			var v := _nearest(sim, i, b, 0, 0)
			S[b + C.F.ULT_TARGET] = v
			if v >= 0:
				var vb := C.H.SIZE + v * C.F.SIZE
				_turn_to(S, b, vb)
				_walk_to(sim, b, vb, 90, 7)


static func _rising_master(sim: RefCounted, i: int, b: int, age: int) -> void:
	var S: PackedInt64Array = sim.S
	for strike: Array in RISING_STRIKES:
		if age == int(strike[0]):
			S[b + C.F.ULT_MASK] = 0
	if age < int(RISING_STRIKES[0][0]) - 4 or age >= int(RISING_STRIKES[-1][0]):
		return
	var v := S[b + C.F.ULT_TARGET]
	if v >= 0 and sim.can_target(i, v):
		_walk_to(sim, b, C.H.SIZE + v * C.F.SIZE, RISING_REACH, RISING_FOLLOW)
	elif S[b + C.F.ULT_STAGE] == 2:
		_step(sim, b, S[b + C.F.FACING] * RISING_ADVANCE * SUB)


# ---------------------------------------------------------------- contacts

static func contacts(sim: RefCounted, a: int, ab: int, id: String) -> void:
	var S: PackedInt64Array = sim.S
	var age := S[ab + C.F.ULT_AGE]
	var strike := strike_at(id, age)
	if not strike.is_empty():
		_strike(sim, a, ab, id, strike[0], strike[1])
	elif id == "natalie" and age == HONOR_RADIAL_AGE:
		sim._ev(C.Ev.ULT_IMPACT, a, -1, 3)
		S[ab + C.F.ULT_MASK] = 0
		_area(sim, a, ab, S[ab + C.F.X], S[ab + C.F.Y], HONOR_RADIUS, HONOR_RADIAL, false)
	elif id == "annemarie":
		_tempest(sim, a, ab, age)
	elif id == "mastergeorge" and age >= AUTHORITY_RELEASE and age <= AUTHORITY_LAST:
		_authority(sim, a, ab, age)


static func _strike(sim: RefCounted, a: int, ab: int, id: String, box: Array, index: int) -> void:
	var S: PackedInt64Array = sim.S
	var h := PackedInt64Array(box)
	if sim._run > 0:
		for k in range(2, 6):
			h[k] = sim.ult_length(a, h[k])
	var l := S[ab + C.F.X] + (h[2] if S[ab + C.F.FACING] > 0 else -h[2] - h[4]) * SUB
	var t := S[ab + C.F.Y] + h[3] * SUB
	for v: int in sim.n:
		var vb := C.H.SIZE + v * C.F.SIZE
		if S[ab + C.F.ULT_MASK] & (1 << v) or not sim.are_opponents(a, v):
			continue
		if not sim._overlaps_hurt(v, vb, l, t, l + h[4] * SUB, t + h[5] * SUB) or not sim._contact(ab, v, vb):
			continue
		S[ab + C.F.ULT_MASK] |= 1 << v
		if sim._damage(a, v, h, 1000, sim.ULT_HIT, _away(S, ab, vb, S[ab + C.F.X])):
			sim._ev(C.Ev.ULT_IMPACT, a, v, index)
			if id == "younggeorge":
				S[ab + C.F.ULT_AUX] += 1
				S[ab + C.F.ULT_TARGET] = v


static func _area(sim: RefCounted, a: int, ab: int, x: int, y: int, radius: int, hit: Array, inward: bool) -> int:
	var S: PackedInt64Array = sim.S
	var struck := 0
	radius = sim.ult_length(a, radius)
	for v: int in sim.n:
		var vb := C.H.SIZE + v * C.F.SIZE
		if not sim.are_opponents(a, v) or not _within(S, vb, x, y, radius) or not sim._contact(ab, v, vb):
			continue
		var dir := _away(S, ab, vb, x)
		if sim._damage(a, v, PackedInt64Array(hit), 1000, sim.ULT_HIT, -dir if inward else dir):
			struck |= 1 << v
	return struck


static func _tempest(sim: RefCounted, a: int, ab: int, age: int) -> void:
	var S: PackedInt64Array = sim.S
	var x := S[ab + C.F.ULT_X]
	var y := S[ab + C.F.ULT_Y] - TEMPEST_CENTER * SUB
	if age >= TEMPEST_PULL_FROM and age <= TEMPEST_PULL_TO:
		var pull := TEMPEST_PULL * SUB * mini(30, age - TEMPEST_PULL_FROM + 6) / 30
		for v: int in sim.n:
			var vb := C.H.SIZE + v * C.F.SIZE
			if sim.are_opponents(a, v) and sim._can_hit(ab, v, vb) and _within(S, vb, x, y, TEMPEST_PULL_RADIUS):
				_draw_in(sim, vb, x, pull)
	if age in TEMPEST_PULSES:
		sim._ev(C.Ev.ULT_IMPACT, a, -1, TEMPEST_PULSES.find(age))
		_area(sim, a, ab, x, y, TEMPEST_PULSE_RADIUS, TEMPEST_PULSE, true)
	elif age == TEMPEST_BURST_AGE:
		sim._ev(C.Ev.ULT_IMPACT, a, -1, TEMPEST_PULSES.size())
		var struck := _area(sim, a, ab, x, y, TEMPEST_BURST_RADIUS, TEMPEST_BURST, false)
		for v: int in sim.n:
			if struck & (1 << v):
				S[C.H.SIZE + v * C.F.SIZE + C.F.WIND_T] = 30


## The wind moves a standing fighter along their floor, never over its edge, and bends a flight.
static func _draw_in(sim: RefCounted, vb: int, x: int, pull: int) -> void:
	var S: PackedInt64Array = sim.S
	var st := S[vb + C.F.STATE]
	if S[vb + C.F.ULT_STAGE] or S[vb + C.F.HITLAG] > 0 or st in [C.St.LEDGE, C.St.LEDGE_CLIMB, C.St.GRABBED]:
		return
	S[vb + C.F.WIND_T] = maxi(S[vb + C.F.WIND_T], 12)
	var gap := x - S[vb + C.F.X]
	if absi(gap) <= 24 * SUB:
		return
	var dir := 1 if gap > 0 else -1
	if S[vb + C.F.GROUNDED] == 1:
		if st == C.St.BLOCK or st == C.St.BLOCKSTUN:
			pull /= 2
		var nx := S[vb + C.F.X] + dir * mini(pull, absi(gap))
		if sim._surface(nx, S[vb + C.F.Y]):
			S[vb + C.F.X] = nx
			S[vb + C.F.PLATFORM] = -1 if sim._on_solid(nx, S[vb + C.F.Y]) else sim._platform_at(nx, S[vb + C.F.Y])
	elif S[vb + C.F.VX] * dir < TEMPEST_PULL * SUB:
		S[vb + C.F.VX] += dir * mini(pull / 12, TEMPEST_PULL * SUB - S[vb + C.F.VX] * dir)


static func _authority(sim: RefCounted, a: int, ab: int, age: int) -> void:
	var S: PackedInt64Array = sim.S
	if age == AUTHORITY_RELEASE:
		sim._ev(C.Ev.ULT_IMPACT, a, -1, 0)
	var front := wave_radius(age) * SUB
	var back := front - (AUTHORITY_SPEED + 24) * SUB
	for v: int in sim.n:
		var vb := C.H.SIZE + v * C.F.SIZE
		if S[ab + C.F.ULT_MASK] & (1 << v) or not sim.are_opponents(a, v):
			continue
		var d := absi(S[vb + C.F.X] - S[ab + C.F.ULT_X])
		if d > front or d < back:
			continue
		if S[vb + C.F.GROUNDED] == 0:
			# It runs along the floors. Off the stage or high enough above one, it misses.
			var below: PackedInt64Array = sim._landing_point(S[vb + C.F.X], S[vb + C.F.Y], false)
			var height := below[1] - S[vb + C.F.Y]
			if absi(below[0] - S[vb + C.F.X]) > 40 * SUB or height < 0 or height > AUTHORITY_HEIGHT * SUB:
				continue
		if not sim._contact(ab, v, vb):
			continue
		S[ab + C.F.ULT_MASK] |= 1 << v
		var h := PackedInt64Array(AUTHORITY_WAVE)
		h[6] += AUTHORITY_NEAR * maxi(0, AUTHORITY_FADE * SUB - d) / (AUTHORITY_FADE * SUB)
		if sim._damage(a, v, h, 1000, sim.ULT_HIT, _away(S, ab, vb, S[ab + C.F.ULT_X])):
			sim._ev(C.Ev.ULT_IMPACT, a, v, 1)


# ---------------------------------------------------------------- defence

## Can the caster be hit right now? Only asked while ULT_STAGE > 0.
static func exposed(id: String, stage: int) -> bool:
	match id:
		"jovanni":
			return stage == 3 or stage == 5
		"natalie":
			return true
		"annemarie":
			return stage >= 2
	return stage == 5


## A held stance takes a hit without being launched, unless the hit is strong enough to tumble.
static func armored(id: String, stage: int) -> bool:
	return (id == "natalie" and stage >= 1 and stage <= 4) or (id == "annemarie" and stage >= 2 and stage <= 4)


## Percent of incoming damage or knockback.
static func resistance(id: String, stage: int, knockback: bool) -> int:
	if id == "natalie":
		return 50 if stage >= 1 and stage <= 4 else 80
	if id == "annemarie" and stage >= 2 and stage <= 4:
		return 60 if knockback else 70
	return 100


## High Honor answers the first attack, whatever it is. Returns true when `v` just did.
static func answer(sim: RefCounted, v: int, a: int) -> bool:
	var S: PackedInt64Array = sim.S
	var vb := C.H.SIZE + v * C.F.SIZE
	var stage := S[vb + C.F.ULT_STAGE]
	if stage < 1 or stage > 3 or S[vb + C.F.ULT_AUX] != 0 or sim.ultimate_id(v) != "natalie":
		return false
	S[vb + C.F.ULT_AUX] = 1
	var ab := C.H.SIZE + a * C.F.SIZE
	_turn_to(S, vb, ab)
	sim._ev(C.Ev.COUNTER, v, a)
	if _within(S, ab, S[vb + C.F.X], S[vb + C.F.Y], HONOR_COUNTER_REACH) and sim._contact(vb, a, ab):
		if sim._damage(v, a, PackedInt64Array(HONOR_COUNTER), 1000, sim.ULT_HIT, _away(S, vb, ab, S[vb + C.F.X])):
			sim._ev(C.Ev.ULT_IMPACT, v, a, 4)
	return true


## Twin Tempest blows enemy arrows away.
static func repels_arrow(S: PackedInt64Array, b: int, id: String, x: int, y: int) -> bool:
	if id != "annemarie" or S[b + C.F.ULT_STAGE] < 2 or S[b + C.F.ULT_STAGE] > 4:
		return false
	var dx := x - S[b + C.F.ULT_X]
	var dy := y - S[b + C.F.ULT_Y] + TEMPEST_CENTER * SUB
	return dx * dx + dy * dy <= TEMPEST_ARROW_RADIUS * TEMPEST_ARROW_RADIUS * SUB * SUB


# ---------------------------------------------------------------- helpers

## Closest opponent that is not in `skip`. Held left or right prefers that side.
static func _nearest(sim: RefCounted, i: int, b: int, inp: int, skip: int) -> int:
	var S: PackedInt64Array = sim.S
	var dir := (1 if inp & C.IN_RIGHT else 0) - (1 if inp & C.IN_LEFT else 0)
	var best := -1
	var distance := 1 << 62
	for v: int in sim.n:
		if skip & (1 << v) or not sim.can_target(i, v):
			continue
		var vb := C.H.SIZE + v * C.F.SIZE
		var dx := S[vb + C.F.X] - S[b + C.F.X]
		var d := absi(dx) + absi(S[vb + C.F.Y] - S[b + C.F.Y])
		if dir != 0 and dx * dir < 0:
			d += 1600 * SUB
		if d < distance:
			distance = d
			best = v
	return best


## Body centre of a fighter within `radius` px of a point.
static func _within(S: PackedInt64Array, vb: int, x: int, y: int, radius: int) -> bool:
	var dx := S[vb + C.F.X] - x
	var dy := S[vb + C.F.Y] - y
	return dx * dx + dy * dy <= radius * radius * SUB * SUB


static func _away(S: PackedInt64Array, ab: int, vb: int, x: int) -> int:
	var dx := S[vb + C.F.X] - x
	return S[ab + C.F.FACING] if dx == 0 else (1 if dx > 0 else -1)


static func _turn_to(S: PackedInt64Array, b: int, vb: int) -> void:
	if S[vb + C.F.X] != S[b + C.F.X]:
		S[b + C.F.FACING] = 1 if S[vb + C.F.X] > S[b + C.F.X] else -1


static func _walk_to(sim: RefCounted, b: int, vb: int, keep: int, speed: int) -> void:
	var S: PackedInt64Array = sim.S
	var gap := S[vb + C.F.X] - S[b + C.F.X]
	var room := absi(gap) - keep * SUB
	if room > 0:
		_step(sim, b, (1 if gap > 0 else -1) * mini(room, speed * SUB))


## One step along the current floor. Stops at its edge.
static func _step(sim: RefCounted, b: int, dx: int) -> void:
	var S: PackedInt64Array = sim.S
	var nx := S[b + C.F.X] + dx
	if S[b + C.F.GROUNDED] == 1 and sim._surface(nx, S[b + C.F.Y]):
		S[b + C.F.X] = nx
		S[b + C.F.PLATFORM] = -1 if sim._on_solid(nx, S[b + C.F.Y]) else sim._platform_at(nx, S[b + C.F.Y])


## Match state and support to where a scripted move put the fighter.
static func _stand(sim: RefCounted, b: int) -> void:
	var S: PackedInt64Array = sim.S
	var x := S[b + C.F.X]
	var y := S[b + C.F.Y]
	var held: bool = sim._surface(x, y)
	S[b + C.F.GROUNDED] = 1 if held else 0
	S[b + C.F.PLATFORM] = sim._platform_at(x, y) if held and not sim._on_solid(x, y) else -1
	S[b + C.F.STATE] = C.St.IDLE if held else C.St.AIR
	S[b + C.F.VX] = 0
	S[b + C.F.VY] = 0


static func _settle(sim: RefCounted, b: int) -> void:
	var S: PackedInt64Array = sim.S
	sim._touchdown_settle(b, sim._landing_point(S[b + C.F.X], S[b + C.F.Y], false)[1])
	S[b + C.F.STATE] = C.St.IDLE if S[b + C.F.GROUNDED] == 1 else C.St.AIR
