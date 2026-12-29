extends RefCounted
## Temporary modifiers of an Endless Dojo run. Integers only, no randomness outside MatchSim.S.
##
## They exist only in a match whose config carries `endless` and whose players carry `mods`. Every hook in MatchSim
## sits behind `if _run > 0`, so any other match keeps its state layout, its checksums and its results.
##
## - `dress` turns a compiled loadout into this wave's copy (speed, jumps, reach, weapon life). The original is never changed.
## - `K` are the constants of one fighter for this wave. LIMITS bounds each of them, whatever a run adds up.
## - `R` is what changes during the fight. It lives at the end of S, behind the arrows, so snapshots and rollback carry it.
@warning_ignore_start("integer_division")

const C := preload("res://Scripts/sim/sim_const.gd")
const L := preload("res://Scripts/sim/loadout.gd")
const Arrows := preload("res://Scripts/sim/arrows.gd")
const SUB: int = C.SUB
const HS: int = C.H.SIZE
const FS: int = C.F.SIZE

enum K {
	# read by MatchSim while the wave runs
	DAMAGE, RATE, LAUNCH, AERIAL, FINISHER, WEAPON, CRIT, CRIT_POWER, ULT_DAMAGE, ECHO, CHARGE,
	DEFENSE, POISE, SHIELD, COUNTER, BARRIER, EMERGENCY, TENACITY,
	DODGE_RECOVERY, HANDLING, PICKUP, REINFORCE, BURN, FROST, STORM,
	ULT_RATE, ULT_TIME, ULT_AREA, ULT_RECOVERY, RESERVE,
	SECOND_WIND, DIVINE, PERFECT, SHIFT, UNBREAKABLE, LAST_STAND, MOMENTUM, MEND,
	# compiled into the loadout by dress()
	SPEED, ACCEL, AIR, JUMP_HEIGHT, JUMPS, DODGE_DISTANCE, LEDGE, GUARD, GRAVITY, FRICTION, DURABILITY, REACH, WEAPON_REACH,
	SIZE
}
## Lowest and highest total of each modifier, in K order. Percent unless the note says otherwise.
const LIMITS := {
	"damage": [-60, 120], "rate": [-30, 45], "launch": [-40, 60], "aerial": [0, 80], "finisher": [0, 80], "weapon": [0, 80],
	"crit": [0, 50], "crit_power": [0, 100], "ult_damage": [0, 80], "echo": [0, 120], "charge": [0, 90],
	"defense": [-40, 45], "poise": [-30, 45],
	"shield": [0, 300], ## tenths of a percent, returns when the fighter is left alone
	"counter": [0, 150],
	"barrier": [0, 1200], ## tenths, once per wave
	"emergency": [0, 3], ## uses per wave
	"tenacity": [0, 40],
	"dodge_recovery": [0, 6], ## ticks
	"handling": [0, 30], "pickup": [0, 120],
	"reinforce": [0, 150], ## ticks of weapon life per hit
	"burn": [0, 40], ## tenths per pulse
	"frost": [0, 180], ## ticks
	"storm": [0, 120], ## tenths
	"ult_rate": [-50, 80], "ult_time": [0, 60], "ult_area": [0, 40], "ult_recovery": [0, 60],
	"reserve": [0, 2], ## full charges
	"second_wind": [0, 1200], ## ticks
	"divine": [0, 3], "perfect": [0, 1], "shift": [0, 1], "unbreakable": [0, 1],
	"last_stand": [0, 60], "momentum": [0, 6], ## percent per stack
	"mend": [0, 400], ## tenths per knockout
	"speed": [-30, 35], "accel": [-30, 60], "air": [-30, 60], "jump_height": [-20, 35],
	"jumps": [0, 2], "dodge_distance": [0, 40], "ledge": [0, 60], "guard": [0, 50],
	"gravity": [-40, 30], "friction": [-80, 0], "durability": [-50, 150], "reach": [0, 25], "weapon_reach": [0, 30]
}

enum R {
	BARRIER, SHIELD, SHIELD_T, ## tenths left, tenths left, ticks until the shield returns
	DIVINE, EMERGENCY, RESERVE, ## uses left
	STACKS, STACK_T, SURGE_T, COUNTER_T, ARMOR_CD, SHIFT_CD,
	BURN_T, BURN_DMG, BURN_BY,
	ECHO_T, ECHO_DMG, ECHO_BY,
	LUCK, ## private generator, the header's RNG stays untouched
	SIZE
}
## b of a BOON event, a is one of these.
enum Boon { CRIT, BARRIER, SHIELD, DIVINE, EMERGENCY, RESERVE, SURGE, ARMOR, BURN, FROST, STORM, ECHO, SHIFT, PERFECT, MEND }

const STACK_MAX := 10
const STACK_TICKS := 240
const COUNTER_TICKS := 90
const SHIELD_DELAY := 360
const ARMOR_COOLDOWN := 360
const SHIFT_COOLDOWN := 420
const BURN_PULSE := 30
const BURN_TICKS := 180
const ECHO_DELAY := 9
const STORM_RANGE := 460 * SUB
const EMERGENCY_AT := 1000
const EMERGENCY_HEAL := 450
const SURGE_DAMAGE := 20
const SURGE_SPEED := 115 ## one of the movement profiles MatchSim compiles
const CRIT_BASE := 50
const STRIKE_MAX := 400 ## percent, all bonuses of one hit together
const COMBO_LIMIT := 12 ## hits after which each further one stuns for less
const OVERTIME := 150 * C.TICK_RATE ## launches grow from here on, for everybody
const DURATION_MAX := 180 * C.TICK_RATE
## Ultimates whose length is an active effect. The others return part of the meter instead.
const LASTING := ["gavin", "mason", "nolan"]
const ULT_TICKS_MAX := 30 * C.TICK_RATE
## Age after which nothing of the ultimate can connect any more. Only what follows is recovery.
const SPENT := {"kyle": 20, "isaiah": 31, "noel": 25, "kaden": 69, "owen": 113, "jonathan": 73,
	"jovanni": 97, "natalie": 132, "annemarie": 126, "younggeorge": 104, "mastergeorge": 101}


static func names() -> PackedStringArray:
	return PackedStringArray(LIMITS.keys())


## Whitelisted and bounded copy of a modifier dictionary.
static func clean(raw: Variant) -> Dictionary:
	var out := {}
	if raw is Dictionary:
		for key: String in LIMITS:
			var v: Variant = raw.get(key)
			if (v is int or (v is float and is_finite(v))) and int(v) != 0:
				out[key] = clampi(int(v), LIMITS[key][0], LIMITS[key][1])
	return out


static func compile(raw: Variant) -> PackedInt32Array:
	var mods := clean(raw)
	var k := PackedInt32Array()
	k.resize(K.SIZE)
	var at := 0
	for key: String in LIMITS:
		k[at] = mods.get(key, 0)
		at += 1
	return k


static func _pct(v: int, add: int) -> int:
	return v * (100 + add) / 100


## This wave's copy of a compiled loadout.
static func dress(source: Dictionary, raw: Variant) -> Dictionary:
	var k := compile(raw)
	var out := source.duplicate()
	out["run_mods"] = k
	var p: PackedInt32Array = (source["p"] as PackedInt32Array).duplicate()
	for f: int in [L.P.WALK, L.P.RUN, L.P.SPRINT, L.P.AIR_SPEED]:
		p[f] = _pct(p[f], k[K.SPEED])
	p[L.P.ACCEL] = _pct(p[L.P.ACCEL], k[K.ACCEL])
	p[L.P.FRICTION] = maxi(1, _pct(_pct(p[L.P.FRICTION], k[K.ACCEL] / 2), k[K.FRICTION]))
	p[L.P.AIR_ACCEL] = _pct(p[L.P.AIR_ACCEL], k[K.AIR])
	if k[K.JUMP_HEIGHT] != 0:
		# Jump speeds scale with the root of the height. Solve them again instead of guessing.
		var g := maxi(1, p[L.P.GRAVITY])
		for f: int in [L.P.JUMP_V, L.P.SHORT_V, L.P.DJUMP_V]:
			p[f] = L.jump_velocity(_pct(L.apex(p[f], g), k[K.JUMP_HEIGHT]) / SUB, g)
		p[L.P.JUMP_HEIGHT] = _pct(p[L.P.JUMP_HEIGHT], k[K.JUMP_HEIGHT])
	p[L.P.JUMPS] = mini(6, p[L.P.JUMPS] + k[K.JUMPS])
	p[L.P.ROLL_V] = _pct(p[L.P.ROLL_V], k[K.DODGE_DISTANCE])
	p[L.P.AIRDODGE_V] = _pct(p[L.P.AIRDODGE_V], k[K.DODGE_DISTANCE])
	p[L.P.LEDGE_REACH] = _pct(p[L.P.LEDGE_REACH], k[K.LEDGE])
	p[L.P.LEDGE_INVULN] = _pct(p[L.P.LEDGE_INVULN], k[K.LEDGE] / 2)
	p[L.P.BLOCK_HIT_PCT] = maxi(1, _pct(p[L.P.BLOCK_HIT_PCT], -k[K.GUARD]))
	p[L.P.BLOCK_DRAIN] = maxi(1, _pct(p[L.P.BLOCK_DRAIN], -k[K.GUARD]))
	p[L.P.GRAVITY] = maxi(1, _pct(p[L.P.GRAVITY], k[K.GRAVITY]))
	p[L.P.FALL] = maxi(1, _pct(p[L.P.FALL], k[K.GRAVITY] / 2))
	p[L.P.FASTFALL] = maxi(p[L.P.FALL], _pct(p[L.P.FASTFALL], k[K.GRAVITY] / 2))
	out["p"] = p
	for key: String in L.P.keys():
		if key != "SIZE":
			out[key.to_lower()] = p[L.P[key]]
	if source.has("duration"):
		out["duration"] = clampi(_pct(source["duration"], k[K.DURABILITY]), C.TICK_RATE, DURATION_MAX)
	if k[K.REACH] != 0 or k[K.WEAPON_REACH] != 0:
		var moves: Array = []
		for m: Dictionary in source["moves"]:
			var add := k[K.REACH] + (k[K.WEAPON_REACH] if str(m["id"]).begins_with("weapon_") else 0)
			moves.append(_reach(m, mini(add, 40)) if not str(m["id"]).begins_with("throw_") else m)
		out["moves"] = moves
	return out


## Boxes grow away from the body, as in the loadout compiler. A throw's box is the release point and stays.
static func _reach(m: Dictionary, add: int) -> Dictionary:
	if add == 0:
		return m
	var out := m.duplicate()
	var hits: Array = []
	for h: Dictionary in m["hits"]:
		var row := h.duplicate()
		var b: Array = h["box"]
		var l: int = b[0]
		var r: int = b[0] + b[2]
		l = _pct(l, add) if l < 0 else l
		r = _pct(r, add) if r > 0 else r
		row["box"] = [l, b[1], r - l, b[3]]
		hits.append(row)
	out["hits"] = hits
	if (m["extra"] as Dictionary).has("projectile"):
		var extra: Dictionary = m["extra"].duplicate()
		var shot: Dictionary = extra["projectile"].duplicate()
		shot["range"] = _pct(shot["range"], add)
		shot["falloff_from"] = _pct(shot["falloff_from"], add)
		shot["life"] = _pct(shot["life"], add) + 1
		extra["projectile"] = shot
		out["extra"] = extra
	return out


# ---------------------------------------------------------------- state region

static func active(loads: Array) -> bool:
	for l: Dictionary in loads:
		if l.has("run_mods"):
			return true
	return false


static func region_size(count: int) -> int:
	return count * R.SIZE


## Called at the end of MatchSim.setup, after the region has been appended to S.
static func begin(sim: RefCounted, players: Array) -> void:
	var S: PackedInt64Array = sim.S
	for i: int in sim.n:
		var k: PackedInt32Array = sim.boons[i]
		var o: int = sim._run + i * R.SIZE
		S[o + R.BARRIER] = k[K.BARRIER]
		S[o + R.SHIELD] = k[K.SHIELD]
		S[o + R.DIVINE] = k[K.DIVINE]
		S[o + R.EMERGENCY] = k[K.EMERGENCY]
		S[o + R.RESERVE] = k[K.RESERVE]
		S[o + R.BURN_BY] = -1
		S[o + R.ECHO_BY] = -1
		S[o + R.LUCK] = (S[C.H.RNG] ^ (0x2f6b3a1 * (i + 1))) & 0x7fffffff
		var start: Variant = players[i].get("start") if i < players.size() else null
		if not start is Dictionary:
			continue
		var b := HS + i * FS
		S[b + C.F.STOCKS] = clampi(int(start.get("stocks", S[b + C.F.STOCKS])), 1, 99)
		S[b + C.F.DAMAGE] = clampi(int(start.get("damage", 0)), 0, 9990)
		if bool(sim.cfg.get("ultimates", true)):
			S[b + C.F.ULT_METER] = clampi(int(start.get("meter", 0)), 0, C.ULT_MAX)
		if bool(sim.cfg.get("weapons", true)) and bool(start.get("armed", false)):
			# `life` is the least percent it begins with, `durability` what was left of it.
			var whole: int = sim._weapon_duration(i)
			var most := clampi(int(start.get("durability_max", whole)), 1, whole)
			var least := whole * clampi(int(start.get("life", 0 if start.has("durability") else 100)), 0, 100) / 100
			if int(start.get("durability", 0)) < least:
				most = whole
			S[b + C.F.WEAPON] = 1
			S[b + C.F.DURABILITY_MAX] = most
			S[b + C.F.DURABILITY] = clampi(maxi(int(start.get("durability", 0)), least), 1, most)


## Range check for a snapshot from another machine. The same answer as Arrows.valid without modifiers.
static func valid(S: PackedInt64Array, count: int, loads: Array, _rules: Dictionary = {}) -> bool:
	if not active(loads):
		return Arrows.valid(S, count)
	var from := S.size() - region_size(count)
	if from < Arrows.offset(count) or not Arrows.valid(S.slice(0, from), count):
		return false
	var top := {R.BARRIER: 1200, R.SHIELD: 300, R.SHIELD_T: SHIELD_DELAY, R.DIVINE: 3, R.EMERGENCY: 3, R.RESERVE: 2,
		R.STACKS: STACK_MAX, R.STACK_T: STACK_TICKS, R.SURGE_T: 1200, R.COUNTER_T: COUNTER_TICKS, R.ARMOR_CD: ARMOR_COOLDOWN,
		R.SHIFT_CD: SHIFT_COOLDOWN, R.BURN_T: BURN_TICKS, R.BURN_DMG: 40, R.ECHO_T: ECHO_DELAY, R.ECHO_DMG: 9990, R.LUCK: 0x7fffffff}
	for i in count:
		var o := from + i * R.SIZE
		for f: int in top:
			if S[o + f] < 0 or S[o + f] > int(top[f]):
				return false
		for f: int in [R.BURN_BY, R.ECHO_BY]:
			if S[o + f] < -1 or S[o + f] >= count:
				return false
	return true


static func _boon(sim: RefCounted, i: int, kind: int, value: int = 0) -> void:
	sim._ev(C.Ev.BOON, i, kind, value)


static func _roll(S: PackedInt64Array, o: int, chance: int) -> bool:
	if chance <= 0:
		return false
	S[o + R.LUCK] = (S[o + R.LUCK] * 1103515245 + 12345) & 0x7fffffff
	return (S[o + R.LUCK] >> 16) % 100 < chance


## What a view shows about one fighter.
static func status(sim: RefCounted, i: int) -> Dictionary:
	if sim._run <= 0 or i >= sim.n:
		return {}
	var S: PackedInt64Array = sim.S
	var o: int = sim._run + i * R.SIZE
	return {"barrier": S[o + R.BARRIER] + S[o + R.SHIELD], "divine": S[o + R.DIVINE], "emergency": S[o + R.EMERGENCY],
		"reserve": S[o + R.RESERVE], "stacks": S[o + R.STACKS], "surge": S[o + R.SURGE_T], "counter": S[o + R.COUNTER_T],
		"burning": S[o + R.BURN_T], "shift": S[o + R.SHIFT_CD] == 0 and sim.boons[i][K.SHIFT] > 0,
		"armor": S[o + R.ARMOR_CD] == 0 and sim.boons[i][K.UNBREAKABLE] > 0}


# ---------------------------------------------------------------- hooks in MatchSim

## Clocks and delayed damage, once per fight tick before any input is read.
static func tick(sim: RefCounted) -> void:
	var S: PackedInt64Array = sim.S
	for i: int in sim.n:
		var b := HS + i * FS
		var o: int = sim._run + i * R.SIZE
		if S[b + C.F.STATE] >= C.St.RESPAWN:
			continue
		for f: int in [R.SURGE_T, R.COUNTER_T, R.ARMOR_CD, R.SHIFT_CD]:
			if S[o + f] > 0:
				S[o + f] -= 1
		if S[o + R.STACK_T] > 0:
			S[o + R.STACK_T] -= 1
			if S[o + R.STACK_T] == 0:
				S[o + R.STACKS] = 0
		if S[o + R.SHIELD_T] > 0:
			S[o + R.SHIELD_T] -= 1
			if S[o + R.SHIELD_T] == 0:
				S[o + R.SHIELD] = sim.boons[i][K.SHIELD]
				_boon(sim, i, Boon.SHIELD, S[o + R.SHIELD])
		if S[o + R.BURN_T] > 0:
			S[o + R.BURN_T] -= 1
			if S[o + R.BURN_T] % BURN_PULSE == 0:
				_sap(sim, S[o + R.BURN_BY], i, S[o + R.BURN_DMG], Boon.BURN)
			if S[o + R.BURN_T] == 0:
				S[o + R.BURN_BY] = -1
				S[o + R.BURN_DMG] = 0
		if S[o + R.ECHO_T] > 0:
			S[o + R.ECHO_T] -= 1
			if S[o + R.ECHO_T] == 0:
				_sap(sim, S[o + R.ECHO_BY], i, S[o + R.ECHO_DMG], Boon.ECHO)
				S[o + R.ECHO_BY] = -1
				S[o + R.ECHO_DMG] = 0


## Damage that is not a hit: it never launches, stuns, charges a meter or sets off another effect.
static func _sap(sim: RefCounted, a: int, v: int, amount: int, kind: int) -> void:
	if a < 0 or amount <= 0 or not sim.are_opponents(a, v):
		return
	var S: PackedInt64Array = sim.S
	var vb := HS + v * FS
	if S[vb + C.F.STATE] >= C.St.RESPAWN or S[vb + C.F.STOCKS] <= 0:
		return
	amount = _absorb(sim, v, amount)
	S[vb + C.F.DAMAGE] = mini(9990, S[vb + C.F.DAMAGE] + amount)
	S[vb + C.F.DMG_TAKEN] += amount
	S[HS + a * FS + C.F.DMG_DEALT] += amount
	_boon(sim, v, kind, amount)
	_breathe(sim, v)


static func _absorb(sim: RefCounted, v: int, amount: int) -> int:
	var S: PackedInt64Array = sim.S
	var o: int = sim._run + v * R.SIZE
	if sim.boons[v][K.SHIELD] > 0:
		S[o + R.SHIELD_T] = SHIELD_DELAY
	for f: int in [R.SHIELD, R.BARRIER]:
		if S[o + f] > 0 and amount > 1:
			var held := mini(S[o + f], amount - 1)
			S[o + f] -= held
			amount -= held
			S[HS + v * FS + C.F.DMG_AVOIDED] += held
			_boon(sim, v, Boon.SHIELD if f == R.SHIELD else Boon.BARRIER, S[o + f])
	return amount


static func _breathe(sim: RefCounted, v: int) -> void:
	var S: PackedInt64Array = sim.S
	var o: int = sim._run + v * R.SIZE
	var vb := HS + v * FS
	if S[o + R.EMERGENCY] > 0 and S[vb + C.F.DAMAGE] >= EMERGENCY_AT:
		S[o + R.EMERGENCY] -= 1
		S[vb + C.F.DAMAGE] = maxi(0, S[vb + C.F.DAMAGE] - EMERGENCY_HEAL)
		_boon(sim, v, Boon.EMERGENCY, EMERGENCY_HEAL)


## Outgoing damage with every bonus of the attacker. Returns damage * 2 + critical.
static func strike(sim: RefCounted, a: int, v: int, dmg: int, charge: int, mode: int, aerial: int) -> int:
	var S: PackedInt64Array = sim.S
	var k: PackedInt32Array = sim.boons[a]
	var ab := HS + a * FS
	var o: int = sim._run + a * R.SIZE
	var pct := 100 + k[K.DAMAGE]
	if mode == sim.ULT_HIT:
		pct += k[K.ULT_DAMAGE]
	else:
		if aerial == 1 or (aerial < 0 and S[ab + C.F.GROUNDED] == 0):
			pct += k[K.AERIAL]
		if mode != 0 and S[ab + C.F.WEAPON]:
			pct += k[K.WEAPON]
		if S[ab + C.F.COMBO_HITS] >= 2 and S[ab + C.F.COMBO_HITS_T] > 0 and S[ab + C.F.COMBO_TARGET] == v:
			pct += k[K.FINISHER]
		pct += k[K.CHARGE] * clampi(charge, 0, 1000) / 1000
	pct += S[o + R.STACKS] * k[K.MOMENTUM]
	if S[ab + C.F.STOCKS] == 1:
		pct += k[K.LAST_STAND]
	if S[o + R.SURGE_T] > 0:
		pct += SURGE_DAMAGE
	var chance := k[K.CRIT]
	if S[o + R.COUNTER_T] > 0:
		pct += k[K.COUNTER]
		if k[K.PERFECT] > 0:
			chance = 100
	var crit := _roll(S, o, chance)
	if crit:
		pct = pct * (100 + CRIT_BASE + k[K.CRIT_POWER]) / 100
	return maxi(1, dmg * clampi(pct, 20, STRIKE_MAX) / 100) * 2 + int(crit)


## Incoming damage after armour and barriers. At least one tenth always arrives.
static func soften(sim: RefCounted, v: int, dmg: int) -> int:
	var S: PackedInt64Array = sim.S
	var k: PackedInt32Array = sim.boons[v]
	var less := k[K.DEFENSE]
	if S[HS + v * FS + C.F.STOCKS] == 1:
		less += k[K.LAST_STAND] / 4
	return _absorb(sim, v, maxi(1, dmg * (100 - mini(less, 60)) / 100))


static func launch(sim: RefCounted, a: int, v: int, kb: int) -> int:
	# A wave that drags on ends sooner for everybody: one percent per second.
	var late: int = clampi((sim.S[C.H.PHASE_T] - OVERTIME) / C.TICK_RATE, 0, 150)
	return kb * (100 + sim.boons[a][K.LAUNCH] + late) / 100 * (100 - sim.boons[v][K.POISE]) / 100


## Unbreakable: stand through one hit that would only have staggered.
static func braced(sim: RefCounted, v: int, st: int) -> bool:
	var S: PackedInt64Array = sim.S
	var o: int = sim._run + v * R.SIZE
	if sim.boons[v][K.UNBREAKABLE] == 0 or S[o + R.ARMOR_CD] > 0:
		return false
	if st > C.St.ATTACK and st != C.St.BLOCK and st != C.St.BLOCKSTUN:
		return false
	S[o + R.ARMOR_CD] = ARMOR_COOLDOWN
	_boon(sim, v, Boon.ARMOR)
	return true


## Shorter stun for the tenacious, and for anybody caught in a very long combo. No chain can hold a fighter forever.
static func stagger(sim: RefCounted, a: int, v: int, ticks: int) -> int:
	var over: int = maxi(0, sim.S[HS + a * FS + C.F.COMBO_HITS] - COMBO_LIMIT)
	return maxi(4, ticks * (100 - sim.boons[v][K.TENACITY]) / 100 * maxi(40, 100 - over * 8) / 100)


## Effects of a damaging hit, after its launch has been decided.
static func landed(sim: RefCounted, a: int, v: int, dmg: int, mode: int, crit: bool) -> void:
	var S: PackedInt64Array = sim.S
	if crit:
		_boon(sim, v, Boon.CRIT, dmg)
	_breathe(sim, v)
	if not sim.are_opponents(a, v):
		return
	var k: PackedInt32Array = sim.boons[a]
	var ab := HS + a * FS
	var o: int = sim._run + a * R.SIZE
	var t: int = sim._run + v * R.SIZE
	S[o + R.COUNTER_T] = 0
	if k[K.MOMENTUM] > 0:
		S[o + R.STACKS] = mini(STACK_MAX, S[o + R.STACKS] + 1)
		S[o + R.STACK_T] = STACK_TICKS
	S[t + R.STACKS] = S[t + R.STACKS] / 2
	if mode == 0 or mode == sim.ULT_HIT:
		return
	if k[K.ECHO] > 0 and S[ab + C.F.COMBO_HITS] % 3 == 0:
		S[t + R.ECHO_T] = ECHO_DELAY
		S[t + R.ECHO_DMG] = clampi(dmg * k[K.ECHO] / 100, 1, 9990)
		S[t + R.ECHO_BY] = a
	if not S[ab + C.F.WEAPON]:
		return
	if k[K.REINFORCE] > 0:
		S[ab + C.F.DURABILITY] = mini(S[ab + C.F.DURABILITY_MAX], S[ab + C.F.DURABILITY] + k[K.REINFORCE])
	if k[K.BURN] > 0:
		S[t + R.BURN_T] = BURN_TICKS
		S[t + R.BURN_DMG] = k[K.BURN]
		S[t + R.BURN_BY] = a
	if k[K.FROST] > 0:
		var vb := HS + v * FS
		if S[vb + C.F.SLOW_T] == 0:
			_boon(sim, v, Boon.FROST, k[K.FROST])
		S[vb + C.F.SLOW_T] = maxi(S[vb + C.F.SLOW_T], k[K.FROST])
	if k[K.STORM] > 0:
		var near := -1
		var best := STORM_RANGE * STORM_RANGE
		for j: int in sim.n:
			var jb := HS + j * FS
			if j == v or not sim.can_target(a, j):
				continue
			var dx := S[jb + C.F.X] - S[HS + v * FS + C.F.X]
			var dy := S[jb + C.F.Y] - S[HS + v * FS + C.F.Y]
			if dx * dx + dy * dy < best:
				best = dx * dx + dy * dy
				near = j
		# Nobody else around: the charge stays in the target, weaker.
		_sap(sim, a, near if near >= 0 else v, k[K.STORM] if near >= 0 else k[K.STORM] / 2, Boon.STORM)


## A block, a perfect block or a technique counter. Returns extra stop for the attacker.
static func parried(sim: RefCounted, v: int, perfect: bool) -> int:
	var S: PackedInt64Array = sim.S
	var k: PackedInt32Array = sim.boons[v]
	var o: int = sim._run + v * R.SIZE
	if k[K.COUNTER] > 0 or (perfect and k[K.PERFECT] > 0):
		S[o + R.COUNTER_T] = COUNTER_TICKS
	if not perfect or k[K.PERFECT] == 0:
		return 0
	sim._charge_meter(HS + v * FS, 60)
	_boon(sim, v, Boon.PERFECT)
	return 14


## Reality Shift: a dodge through an attack slows the attacker and opens a counter.
static func evaded(sim: RefCounted, v: int, a: int) -> void:
	var S: PackedInt64Array = sim.S
	var o: int = sim._run + v * R.SIZE
	if sim.boons[v][K.SHIFT] == 0 or S[o + R.SHIFT_CD] > 0:
		return
	S[o + R.SHIFT_CD] = SHIFT_COOLDOWN
	S[o + R.COUNTER_T] = COUNTER_TICKS
	S[HS + a * FS + C.F.SLOW_T] = maxi(S[HS + a * FS + C.F.SLOW_T], 150)
	sim._charge_meter(HS + v * FS, 80)
	_boon(sim, v, Boon.SHIFT)


static func fallen(sim: RefCounted, v: int, by: int) -> void:
	var S: PackedInt64Array = sim.S
	var o: int = sim._run + v * R.SIZE
	for f: int in [R.STACKS, R.STACK_T, R.COUNTER_T, R.BURN_T, R.BURN_DMG, R.ECHO_T, R.ECHO_DMG, R.SURGE_T]:
		S[o + f] = 0
	S[o + R.BURN_BY] = -1
	S[o + R.ECHO_BY] = -1
	if S[HS + v * FS + C.F.STOCKS] > 0 and sim.boons[v][K.SECOND_WIND] > 0:
		S[o + R.SURGE_T] = sim.boons[v][K.SECOND_WIND]
		_boon(sim, v, Boon.SURGE, S[o + R.SURGE_T])
	if by >= 0 and sim.boons[by][K.MEND] > 0 and S[HS + by * FS + C.F.STATE] < C.St.RESPAWN:
		var ab := HS + by * FS
		var healed := mini(S[ab + C.F.DAMAGE], sim.boons[by][K.MEND])
		S[ab + C.F.DAMAGE] -= healed
		if healed > 0:
			_boon(sim, by, Boon.MEND, healed)


## Divine Intervention: a limited number of falls per wave end above the stage instead.
static func rescued(sim: RefCounted, i: int, b: int) -> bool:
	var S: PackedInt64Array = sim.S
	var o: int = sim._run + i * R.SIZE
	if S[o + R.DIVINE] <= 0 or S[C.H.PHASE] != C.Ph.FIGHT or S[b + C.F.STOCKS] <= 0:
		return false
	S[o + R.DIVINE] -= 1
	sim._release_grab(i, b)
	if S[b + C.F.ULT_STAGE] > 0:
		sim._clear_ultimate(b)
	sim._enter(b, C.St.AIR, 0)
	S[b + C.F.X] = sim._respawn_x
	S[b + C.F.Y] = sim._respawn_y
	for f: int in [C.F.VX, C.F.VY, C.F.KBX, C.F.KBY, C.F.GROUNDED, C.F.HITLAG, C.F.HITSTUN, C.F.FASTFALL,
			C.F.RECOVERY_USED, C.F.AIRDODGE_USED, C.F.LEDGE_N, C.F.BUF_T, C.F.OFFSTAGE, C.F.LAST_HIT_T]:
		S[b + f] = 0
	S[b + C.F.LAST_HIT_BY] = -1
	S[b + C.F.PLATFORM] = -1
	S[b + C.F.LEDGE_ID] = -1
	S[b + C.F.FLAGS] &= C.FL_EXHAUSTED
	S[b + C.F.JUMPS_LEFT] = maxi(1, sim._p[i][L.P.JUMPS] - 1)
	S[b + C.F.INVULN] = 90
	_boon(sim, i, Boon.DIVINE, S[o + R.DIVINE])
	return true


static func meter_gain(sim: RefCounted, i: int, gain: int) -> int:
	return maxi(1, gain * (100 + sim.boons[i][K.ULT_RATE]) / 100)


## After an ultimate has started: the spare charge, and a longer effect or part of the meter back.
static func cast(sim: RefCounted, i: int, b: int, id: String) -> void:
	var S: PackedInt64Array = sim.S
	var k: PackedInt32Array = sim.boons[i]
	var o: int = sim._run + i * R.SIZE
	if k[K.ULT_TIME] > 0:
		if id in LASTING:
			S[b + C.F.ULT_T] = mini(ULT_TICKS_MAX, _pct(S[b + C.F.ULT_T], k[K.ULT_TIME]))
		else:
			S[b + C.F.ULT_METER] = C.ULT_MAX * k[K.ULT_TIME] / 200
	if S[o + R.RESERVE] > 0:
		S[o + R.RESERVE] -= 1
		S[b + C.F.ULT_METER] = C.ULT_MAX
		_boon(sim, i, Boon.RESERVE, S[o + R.RESERVE])


## Skips ticks in the recovery of an ultimate, never while it can still connect.
static func hurry(sim: RefCounted, i: int, b: int, id: String) -> void:
	var S: PackedInt64Array = sim.S
	var pct: int = sim.boons[i][K.ULT_RECOVERY]
	var age := S[b + C.F.ULT_AGE]
	if pct == 0 or S[b + C.F.ULT_STAGE] == 0 or age <= int(SPENT.get(id, 1 << 30)):
		return
	var skip := age * pct / 100 - (age - 1) * pct / 100
	if id == "natalie":
		S[b + C.F.ULT_AGE] += skip # her guard outlasts the recovery and keeps its full length
	else:
		S[b + C.F.ULT_T] -= skip


static func area(sim: RefCounted, i: int, length: int) -> int:
	return length * (100 + sim.boons[i][K.ULT_AREA]) / 100


## Attack rate. The clamp keeps every contact window at least one tick long.
static func tempo(sim: RefCounted, i: int, pct: int) -> int:
	var k: PackedInt32Array = sim.boons[i]
	var add := k[K.RATE]
	if sim.S[HS + i * FS + C.F.WEAPON]:
		add += k[K.HANDLING]
	return clampi(pct * (100 + add) / 100, 40, 185)


static func pickup_reach(sim: RefCounted, i: int) -> int:
	return C.PICKUP_RADIUS * SUB * (100 + sim.boons[i][K.PICKUP]) / 100


## The safety clock ran out: the first hero still standing, or -1.
static func survivor(sim: RefCounted) -> int:
	for i: int in sim.n:
		var b := HS + i * FS
		if sim.S[b + C.F.TEAM] == 1 and sim.S[b + C.F.STOCKS] > 0:
			return i
	return -1
