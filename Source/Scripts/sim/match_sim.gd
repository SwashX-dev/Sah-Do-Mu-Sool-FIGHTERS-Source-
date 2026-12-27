extends RefCounted
## Deterministic platform-fighter simulation. Integer-only: no nodes, floats, engine random numbers or clocks.
## The whole match lives in `S`, so a copy of `S` is a complete save state.
##
## Conventions other systems rely on:
## - PLATFORM is the index of the pass-through platform a fighter stands on, or -1 (solid ground or airborne).
## - arena ledges are [x, y, dir] with dir = the outward side: -1 for a left edge, 1 for a right edge.
## - MOVE/MOVE_T are valid in ATTACK, GRAB_TRY and THROW. A move shows frame `keys` for the current MOVE_T.
## - KNOCKBACK: launch speed in px/s = (base_kb + growth * percent / 100) * stats. HIT events carry it as c = speed / 3, max 1000.
## - Hold DOWN + JUMP, or tap DOWN twice, to drop through a platform. DOWN while falling is a fast fall.
@warning_ignore_start("integer_division")

const C = preload("res://Scripts/sim/sim_const.gd")
const L = preload("res://Scripts/sim/loadout.gd")
const SUB: int = C.SUB

const COUNTDOWN_TICKS := 180
const GAME_SET_TICKS := 150
const KO_TICKS := 55
const RESPAWN_TICKS := 150
const RESPAWN_INVULN := 100
const BUFFER := 8
const TECH_WINDOW := 14
const TUMBLE_KB := 1050 ## px/s
const LIFT_KB := 620 ## weaker hits keep a grounded victim on the floor
const MAX_KB := 5200
const CREDIT_TICKS := 480
const SUDDEN_DAMAGE := 3000
const SUDDEN_TICKS := 1800
const CLANK_RANGE := 90

const IN_LEFT: int = C.IN_LEFT
const IN_RIGHT: int = C.IN_RIGHT
const IN_UP: int = C.IN_UP
const IN_DOWN: int = C.IN_DOWN
const IN_JUMP: int = C.IN_JUMP
const IN_LIGHT: int = C.IN_LIGHT
const IN_HEAVY: int = C.IN_HEAVY
const IN_SPECIAL: int = C.IN_SPECIAL
const IN_BLOCK: int = C.IN_BLOCK
const IN_GRAB: int = C.IN_GRAB
const IN_DODGE: int = C.IN_DODGE
const IN_DIRS: int = C.IN_LEFT | C.IN_RIGHT | C.IN_UP | C.IN_DOWN
const IN_ACTIONS: int = C.IN_JUMP | C.IN_LIGHT | C.IN_HEAVY | C.IN_SPECIAL | C.IN_GRAB | C.IN_DODGE
const IN_ATTACKS: int = C.IN_LIGHT | C.IN_HEAVY | C.IN_SPECIAL | C.IN_GRAB

const H_TICK: int = C.H.TICK
const H_PHASE: int = C.H.PHASE
const H_PHASE_T: int = C.H.PHASE_T
const H_TIME: int = C.H.TIME_LEFT
const H_WINNER: int = C.H.WINNER
const H_HITSTOP: int = C.H.HITSTOP
const H_SUDDEN: int = C.H.R0
const H_REASON: int = C.H.R1
const HS: int = C.H.SIZE
const FS: int = C.F.SIZE

const F_X: int = C.F.X
const F_Y: int = C.F.Y
const F_VX: int = C.F.VX
const F_VY: int = C.F.VY
const F_FACING: int = C.F.FACING
const F_STATE: int = C.F.STATE
const F_STATE_T: int = C.F.STATE_T
const F_MOVE: int = C.F.MOVE
const F_MOVE_T: int = C.F.MOVE_T
const F_CHARGE: int = C.F.CHARGE
const F_DAMAGE: int = C.F.DAMAGE
const F_STOCKS: int = C.F.STOCKS
const F_STAMINA: int = C.F.STAMINA
const F_GROUNDED: int = C.F.GROUNDED
const F_PLATFORM: int = C.F.PLATFORM
const F_JUMPS: int = C.F.JUMPS_LEFT
const F_FASTFALL: int = C.F.FASTFALL
const F_DROP_T: int = C.F.DROP_T
const F_HITLAG: int = C.F.HITLAG
const F_HITSTUN: int = C.F.HITSTUN
const F_INVULN: int = C.F.INVULN
const F_COMBO: int = C.F.COMBO
const F_COMBO_T: int = C.F.COMBO_T
const F_HIT_MASK: int = C.F.HIT_MASK
const F_KBX: int = C.F.KBX
const F_KBY: int = C.F.KBY
const F_LAST_BY: int = C.F.LAST_HIT_BY
const F_LAST_T: int = C.F.LAST_HIT_T
const F_GRAB_OTHER: int = C.F.GRAB_OTHER
const F_GRAB_T: int = C.F.GRAB_T
const F_LEDGE: int = C.F.LEDGE_ID
const F_LEDGE_T: int = C.F.LEDGE_T
const F_RECOVERY: int = C.F.RECOVERY_USED
const F_AIRDODGE: int = C.F.AIRDODGE_USED
const F_CD: int = C.F.CD_N
const F_IN_PREV: int = C.F.IN_PREV
const F_BUF: int = C.F.BUF_BTN
const F_BUF_T: int = C.F.BUF_T
const F_TAP_DIR: int = C.F.TAP_DIR
const F_TAP_T: int = C.F.TAP_T
const F_KOS: int = C.F.KOS
const F_FALLS: int = C.F.FALLS
const F_DEALT: int = C.F.DMG_DEALT
const F_HITS: int = C.F.HITS
const F_MAX_COMBO: int = C.F.MAX_COMBO
const F_CHITS: int = C.F.COMBO_HITS
const F_CHITS_T: int = C.F.COMBO_HITS_T
const F_TEAM: int = C.F.TEAM
const F_DUR: int = C.F.STATE_D
const F_FLAGS: int = C.F.FLAGS
const F_LEDGE_CD: int = C.F.LEDGE_CD
const F_LEDGE_N: int = C.F.LEDGE_N
const F_TECH: int = C.F.TECH_T
const F_REGEN: int = C.F.REGEN_T
const F_BUF_DIR: int = C.F.BUF_DIR
const F_GRAB_IMM: int = C.F.GRAB_IMM

const IDLE: int = C.St.IDLE
const WALK: int = C.St.WALK
const RUN: int = C.St.RUN
const SPRINT: int = C.St.SPRINT
const CROUCH: int = C.St.CROUCH
const JUMPSQUAT: int = C.St.JUMPSQUAT
const AIR: int = C.St.AIR
const LAND: int = C.St.LAND
const ATTACK: int = C.St.ATTACK
const BLOCK: int = C.St.BLOCK
const BLOCKSTUN: int = C.St.BLOCKSTUN
const GUARDBREAK: int = C.St.GUARDBREAK
const GRAB_TRY: int = C.St.GRAB_TRY
const GRAB_HOLD: int = C.St.GRAB_HOLD
const GRABBED: int = C.St.GRABBED
const THROW: int = C.St.THROW
const THROWN: int = C.St.THROWN
const HITSTUN: int = C.St.HITSTUN
const TUMBLE: int = C.St.TUMBLE
const DOWN: int = C.St.DOWN
const GETUP: int = C.St.GETUP
const ROLL: int = C.St.ROLL
const SPOTDODGE: int = C.St.SPOTDODGE
const AIRDODGE: int = C.St.AIRDODGE
const LEDGE: int = C.St.LEDGE
const LEDGE_CLIMB: int = C.St.LEDGE_CLIMB
const HELPLESS: int = C.St.HELPLESS
const RESPAWN: int = C.St.RESPAWN
const KO: int = C.St.KO
const VICTORY: int = C.St.VICTORY
const DEFEAT: int = C.St.DEFEAT

# Compiled move header, one PackedInt64Array per move.
enum M {
	TOTAL, IASA, CANCEL, CANCEL_MASK, HCANCEL, HCANCEL_MASK, CH_AT, CH_MAX, CH_DMG, CH_KB, INV0, INV1, CTR0, CTR1,
	LAND_CANCEL, LAND_LAG, COOLDOWN, STAMINA, HOLD, BR_ON, BR_AT, BR_TOTAL, BR_IASA, HELPLESS, FLOAT0, FLOAT1, FLOAT_PCT,
	DRIFT, RUN_OFF, BOUNCE, IMPACT, GLIDE0, GLIDE1, KIND, SLOT, FIRST, LAST, RECOVERY, SIZE
}
enum HB { FROM, TO, X, Y, W, H, DMG, ANGLE, BASE, GROWTH, STUN, GROUP }
const K_GROUND := 0
const K_AIR := 1
const K_SPECIAL := 2
const K_GRAB := 3
const K_THROW := 4
const BR_NONE := 0
const BR_LAND := 1
const BR_COUNTER := 2
const BR_HIT := 3
const TOK_JUMP := 1 << 60
const TOK_DODGE := 1 << 61
const TOK_BLOCK := 1 << 62

## sin(0..90 degrees) * 4096. cos(a) = sin(90 - a).
const SIN: PackedInt32Array = [
	0, 71, 143, 214, 286, 357, 428, 499, 570, 641, 711, 782, 852, 921, 991, 1060, 1129, 1198, 1266, 1334, 1401, 1468, 1534,
	1600, 1666, 1731, 1796, 1860, 1923, 1986, 2048, 2110, 2171, 2231, 2290, 2349, 2408, 2465, 2522, 2578, 2633, 2687, 2741,
	2793, 2845, 2896, 2946, 2996, 3044, 3091, 3138, 3183, 3228, 3271, 3314, 3355, 3396, 3435, 3474, 3511, 3547, 3582, 3617,
	3650, 3681, 3712, 3742, 3770, 3798, 3824, 3849, 3873, 3896, 3917, 3937, 3956, 3974, 3991, 4006, 4021, 4034, 4046, 4056,
	4065, 4074, 4080, 4086, 4090, 4094, 4095, 4096]

var events: Array = []
var S: PackedInt64Array = PackedInt64Array()
var loadouts: Array[Dictionary] = []
var cfg: Dictionary = {}
var arena: Dictionary = {}
var n := 0

var _training := false
var _has_time := false
var _p: Array[PackedInt32Array] = []
var _mh: Array = [] ## [fighter][move] -> PackedInt64Array indexed by M
var _hits: Array = [] ## [fighter][move] -> Array[PackedInt64Array indexed by HB]
var _motion: Array = [] ## [fighter][move] -> PackedInt64Array of [at, flags, vx, vy]*
var _idx: Array = [] ## [fighter] -> {move id: index}
var _combo: Array = [] ## [fighter] -> PackedInt32Array of move indices
var _hurt: Array = [] ## [fighter][pose 0..3] -> PackedInt64Array of [x, y, w, h]*
var _solids: PackedInt64Array = PackedInt64Array() ## l, t, r, b
var _plats: PackedInt64Array = PackedInt64Array() ## l, t, r
var _ledges: PackedInt64Array = PackedInt64Array() ## x, y, dir
var _spawns: PackedInt64Array = PackedInt64Array()
var _blast: PackedInt64Array = PackedInt64Array()
var _respawn_x := 0
var _respawn_y := 0
var _respawn_invuln := RESPAWN_INVULN


# ---------------------------------------------------------------- setup

func setup(config: Dictionary, loads: Array[Dictionary], arena_def: Dictionary) -> void:
	cfg = config
	loadouts = loads
	arena = arena_def
	n = mini(loads.size(), C.MAX_FIGHTERS)
	_training = str(config.get("mode", "")) == "training"
	_compile_arena()
	_p.clear()
	_mh.clear()
	_hits.clear()
	_motion.clear()
	_idx.clear()
	_combo.clear()
	_hurt.clear()
	for l in loads:
		_compile_loadout(l)
	S = PackedInt64Array()
	S.resize(HS + n * FS)
	S[C.H.RNG] = int(config.get("seed", 1)) & 0x7fffffff
	S[C.H.COUNT] = n
	S[H_WINNER] = -1
	S[H_PHASE] = C.Ph.COUNTDOWN
	S[H_TIME] = int(config.get("time", 0)) * C.TICK_RATE
	_has_time = S[H_TIME] > 0
	var players: Array = config.get("players", [])
	for i in n:
		var b := HS + i * FS
		S[b + F_X] = _spawns[i * 2]
		S[b + F_Y] = _spawns[i * 2 + 1]
		S[b + F_FACING] = 1 if _spawns[i * 2] <= 0 else -1
		S[b + F_STOCKS] = maxi(1, int(config.get("stocks", 3)))
		S[b + F_STAMINA] = 1000
		S[b + F_MOVE] = -1
		S[b + F_LAST_BY] = -1
		S[b + F_GRAB_OTHER] = -1
		S[b + F_LEDGE] = -1
		S[b + F_JUMPS] = _p[i][L.P.JUMPS]
		S[b + F_TEAM] = int(players[i].get("team", i)) if i < players.size() else i
		S[b + F_GROUNDED] = 1
		S[b + F_PLATFORM] = _platform_at(S[b + F_X], S[b + F_Y])
	events = []


func _compile_arena() -> void:
	_solids.clear()
	_plats.clear()
	_ledges.clear()
	_spawns.clear()
	_blast.clear()
	for s: Array in arena["solids"]:
		_solids.append_array([int(s[0]) * SUB, int(s[1]) * SUB, (int(s[0]) + int(s[2])) * SUB, (int(s[1]) + int(s[3])) * SUB])
	for s: Array in arena["platforms"]:
		_plats.append_array([int(s[0]) * SUB, int(s[1]) * SUB, (int(s[0]) + int(s[2])) * SUB])
	for s: Array in arena["ledges"]:
		_ledges.append_array([int(s[0]) * SUB, int(s[1]) * SUB, int(s[2])])
	for s: Array in arena["spawns"]:
		_spawns.append_array([int(s[0]) * SUB, int(s[1]) * SUB])
	for v: Variant in arena["blast"]:
		_blast.append(int(v) * SUB)
	_respawn_x = int(arena["respawn"][0]) * SUB
	_respawn_y = int(arena["respawn"][1]) * SUB


func _mask(list: Array, index: Dictionary) -> int:
	var m := 0
	for id: String in list:
		if id == "jump":
			m |= TOK_JUMP
		elif id == "dodge":
			m |= TOK_DODGE
		elif id == "block":
			m |= TOK_BLOCK
		elif index.has(id):
			m |= 1 << int(index[id])
	return m


func _compile_loadout(l: Dictionary) -> void:
	_p.append(l["p"])
	var index: Dictionary = l["move_index"]
	_idx.append(index)
	var chain := PackedInt32Array()
	for id: String in l["combo"]:
		chain.append(index[id])
	_combo.append(chain)
	var hurt: Array = []
	for pose: String in ["stand", "crouch", "air", "down"]:
		var boxes := PackedInt64Array()
		for q: Array in l["hurt"][pose]:
			boxes.append_array([int(q[0]) * SUB, int(q[1]) * SUB, int(q[2]) * SUB, int(q[3]) * SUB])
		hurt.append(boxes)
	_hurt.append(hurt)
	var mh: Array = []
	var mhits: Array = []
	var mmotion: Array = []
	for m: Dictionary in l["moves"]:
		var id: String = m["id"]
		var ex: Dictionary = m["extra"]
		var h := PackedInt64Array()
		h.resize(M.SIZE)
		h[M.TOTAL] = m["total"]
		h[M.IASA] = m["iasa"]
		h[M.CANCEL] = 9999
		h[M.HCANCEL] = 9999
		if m.has("cancel"):
			h[M.CANCEL] = m["cancel"]["from"]
			h[M.CANCEL_MASK] = _mask(m["cancel"]["into"], index)
			h[M.HCANCEL] = m["cancel"]["hit_from"]
			h[M.HCANCEL_MASK] = _mask(m["cancel"]["hit_into"], index)
		h[M.CH_AT] = -1
		if m.has("charge"):
			h[M.CH_AT] = m["charge"]["at"]
			h[M.CH_MAX] = maxi(1, m["charge"]["max"])
			h[M.CH_DMG] = m["charge"]["dmg"]
			h[M.CH_KB] = m["charge"]["kb"]
		h[M.INV0] = -1
		h[M.INV1] = -1
		if m.has("invuln"):
			h[M.INV0] = m["invuln"][0]
			h[M.INV1] = m["invuln"][1]
		h[M.CTR0] = -1
		h[M.CTR1] = -1
		if m.has("counter"):
			h[M.CTR0] = m["counter"][0]
			h[M.CTR1] = m["counter"][1]
		h[M.LAND_CANCEL] = int(m["land_cancel"])
		h[M.LAND_LAG] = m["landing_lag"]
		h[M.COOLDOWN] = m["cooldown"]
		h[M.STAMINA] = m["stamina"]
		h[M.HOLD] = int(ex.get("hold_air", -1))
		h[M.BR_AT] = 9999
		h[M.BR_TOTAL] = 9999
		h[M.BR_IASA] = 9999
		if ex.has("branch"):
			var br: Dictionary = ex["branch"]
			h[M.BR_ON] = {"land": BR_LAND, "counter": BR_COUNTER, "hit": BR_HIT}[br["on"]]
			h[M.BR_AT] = br["at"]
			h[M.BR_TOTAL] = br["total"]
			h[M.BR_IASA] = br.get("iasa", br["total"])
		h[M.HELPLESS] = int(bool(ex.get("helpless", false)))
		h[M.FLOAT0] = -1
		h[M.FLOAT1] = -1
		if ex.has("float"):
			h[M.FLOAT0] = ex["float"][0]
			h[M.FLOAT1] = ex["float"][1]
			h[M.FLOAT_PCT] = int(ex["float"][2])
		h[M.GLIDE0] = -1
		h[M.GLIDE1] = -1
		if ex.has("glide"):
			h[M.GLIDE0] = ex["glide"][0]
			h[M.GLIDE1] = ex["glide"][1]
		h[M.RUN_OFF] = int(bool(ex.get("run_off", false)))
		h[M.BOUNCE] = int(ex.get("bounce", 0)) * SUB / 60
		h[M.IMPACT] = int(ex.get("impact", 0))
		h[M.RECOVERY] = int(bool(ex.get("recovery", false)))
		h[M.SLOT] = -1
		if id.begins_with("air_"):
			h[M.KIND] = K_AIR
		elif id.begins_with("special_"):
			h[M.KIND] = K_SPECIAL
			h[M.SLOT] = "nsud".find(id.substr(8, 1))
		elif id == "grab":
			h[M.KIND] = K_GRAB
		elif id.begins_with("throw_"):
			h[M.KIND] = K_THROW
		h[M.DRIFT] = int(ex.get("drift", 100 if h[M.KIND] == K_AIR else 35))
		h[M.FIRST] = 9999
		h[M.LAST] = -1
		var hl: Array[PackedInt64Array] = []
		for q: Dictionary in m["hits"]:
			var bx: Array = q["box"]
			hl.append(PackedInt64Array([q["from"], q["to"], int(bx[0]) * SUB, int(bx[1]) * SUB, int(bx[2]) * SUB, int(bx[3]) * SUB,
				q["dmg"], q["angle"], q["base_kb"], q["growth"], q["hitstun"], q["group"]]))
			h[M.FIRST] = mini(h[M.FIRST], q["from"])
			h[M.LAST] = maxi(h[M.LAST], q["to"])
		var mo := PackedInt64Array()
		for q: Dictionary in m["motion"]:
			var fl := (1 if q["set"] else 0) | (2 if q["keep_x"] else 0) | (4 if q["keep_y"] else 0)
			mo.append_array([q["at"], fl, int(q["vx"]) * SUB / 60, int(q["vy"]) * SUB / 60])
		mh.append(h)
		mhits.append(hl)
		mmotion.append(mo)
	_mh.append(mh)
	_hits.append(mhits)
	_motion.append(mmotion)


# ---------------------------------------------------------------- public API

func save_state() -> PackedInt64Array:
	return S.duplicate()


func load_state(s: PackedInt64Array) -> void:
	S = s.duplicate()


func checksum() -> int:
	var h := 2166136261
	for v in S:
		h = ((h ^ (v & 0xffffffff)) * 16777619) & 0xffffffff
	return h


func move_def(i: int) -> Dictionary:
	var m := S[HS + i * FS + F_MOVE]
	return loadouts[i]["moves"][m] if m >= 0 else {}


func debug_boxes(i: int) -> Dictionary:
	var b := HS + i * FS
	var hurt: Array = []
	var hit: Array = []
	var x := S[b + F_X]
	var y := S[b + F_Y]
	var f := S[b + F_FACING]
	if S[b + F_STATE] != KO:
		var hb: PackedInt64Array = _hurt[i][_pose(b)]
		for k in range(0, hb.size(), 4):
			var l := x + hb[k] if f > 0 else x - hb[k] - hb[k + 2]
			hurt.append([l / SUB, (y + hb[k + 1]) / SUB, hb[k + 2] / SUB, hb[k + 3] / SUB])
	var st := S[b + F_STATE]
	if S[b + F_MOVE] >= 0 and (st == ATTACK or st == GRAB_TRY):
		for h: PackedInt64Array in _hits[i][S[b + F_MOVE]]:
			if S[b + F_MOVE_T] >= h[HB.FROM] and S[b + F_MOVE_T] <= h[HB.TO]:
				var hl := x + h[HB.X] if f > 0 else x - h[HB.X] - h[HB.W]
				hit.append([hl / SUB, (y + h[HB.Y]) / SUB, h[HB.W] / SUB, h[HB.H] / SUB])
	return {"hurt": hurt, "hit": hit}


func step(inputs: PackedInt32Array) -> void:
	events = []
	S[H_TICK] += 1
	S[H_PHASE_T] += 1
	S[H_HITSTOP] = 0
	var ph := S[H_PHASE]
	if ph == C.Ph.DONE:
		return
	if ph == C.Ph.COUNTDOWN:
		_countdown(inputs)
		return
	for i in n:
		_fighter(i, inputs[i] & C.IN_MASK if ph == C.Ph.FIGHT and i < inputs.size() else 0)
	_push_apart()
	_resolve_hits()
	_blast_check()
	for i in n:
		var hl := S[HS + i * FS + F_HITLAG]
		if hl > S[H_HITSTOP]:
			S[H_HITSTOP] = hl
	if ph == C.Ph.FIGHT:
		_match_flow()
	else:
		_game_set()


# ---------------------------------------------------------------- match flow

func _countdown(inputs: PackedInt32Array) -> void:
	var t := S[H_PHASE_T]
	if t % 60 == 1 and t < COUNTDOWN_TICKS:
		events.append([C.Ev.COUNTDOWN, -1, 0, 0, 3 - t / 60, 0, 0])
	for i in n:
		var b := HS + i * FS
		S[b + F_STATE_T] += 1
		if i < inputs.size():
			S[b + F_IN_PREV] = inputs[i] & C.IN_MASK
	if t >= COUNTDOWN_TICKS:
		S[H_PHASE] = C.Ph.FIGHT
		S[H_PHASE_T] = 0
		events.append([C.Ev.COUNTDOWN, -1, 0, 0, 0, 0, 0])


func _match_flow() -> void:
	if _training:
		return
	var alive := 0
	var last_team := -1
	var last := -1
	for i in n:
		var b := HS + i * FS
		if S[b + F_STOCKS] > 0:
			if S[b + F_TEAM] != last_team:
				alive += 1
			last_team = S[b + F_TEAM]
			last = i
	if n > 1 and alive <= 1:
		_end_match(last, 0)
		return
	if not _has_time:
		return
	S[H_TIME] -= 1
	if S[H_TIME] > 0:
		return
	# Most stocks, then least damage. An exact tie goes to sudden death once.
	var best := -1
	var tied := false
	for i in n:
		var b := HS + i * FS
		if S[b + F_STOCKS] <= 0:
			continue
		if best < 0:
			best = i
			continue
		var c := HS + best * FS
		var d := (S[b + F_STOCKS] - S[c + F_STOCKS]) * 100000 + S[c + F_DAMAGE] - S[b + F_DAMAGE]
		if d > 0:
			best = i
			tied = false
		elif d == 0:
			tied = true
	if not tied:
		_end_match(best, 1)
	elif S[H_SUDDEN] == 0:
		S[H_SUDDEN] = 1
		S[H_TIME] = SUDDEN_TICKS
		var c := HS + best * FS
		var stocks := S[c + F_STOCKS]
		var dmg := S[c + F_DAMAGE]
		for i in n:
			var b := HS + i * FS
			if S[b + F_STOCKS] == stocks and S[b + F_DAMAGE] == dmg:
				S[b + F_DAMAGE] = SUDDEN_DAMAGE
				S[b + F_STOCKS] = 1
			else:
				S[b + F_STOCKS] = 0
				_enter(b, KO, 0)
		events.append([C.Ev.SUDDEN_DEATH, -1, 0, 0, 0, 0, 0])
	else:
		_end_match(-1, 1)


func _end_match(winner: int, reason: int) -> void:
	S[H_WINNER] = winner
	S[H_REASON] = reason
	S[H_PHASE] = C.Ph.GAME_SET
	S[H_PHASE_T] = 0
	events.append([C.Ev.GAME_SET, winner, 0, 0, winner, 0, 0])


func _game_set() -> void:
	for i in n:
		var b := HS + i * FS
		var st := S[b + F_STATE]
		if S[b + F_GROUNDED] == 1 and (st == IDLE or st == RUN or st == WALK or st == CROUCH or st == SPRINT):
			_enter(b, VICTORY if i == S[H_WINNER] else DEFEAT, 0)
	if S[H_PHASE_T] >= GAME_SET_TICKS:
		S[H_PHASE] = C.Ph.DONE
		S[H_PHASE_T] = 0


func _blast_check() -> void:
	for i in n:
		var b := HS + i * FS
		var st := S[b + F_STATE]
		if st == KO or st == RESPAWN or st == GRABBED or st == THROWN:
			continue
		var x := S[b + F_X]
		var y := S[b + F_Y] - _p[i][L.P.HEIGHT] / 2
		var side := -1
		if x < _blast[0]:
			side = 0
		elif x > _blast[2]:
			side = 1
		elif y > _blast[3]:
			side = 3
		elif y < _blast[1] and (st == TUMBLE or st == HITSTUN):
			side = 2
		if side >= 0:
			_ko(i, b, side)


func _ko(i: int, b: int, side: int) -> void:
	var by := S[b + F_LAST_BY] if S[b + F_LAST_T] > 0 else -1
	if not _training and S[H_PHASE] == C.Ph.FIGHT:
		S[b + F_STOCKS] -= 1
	S[b + F_FALLS] += 1
	if by >= 0:
		S[HS + by * FS + F_KOS] += 1
	events.append([C.Ev.KO, i, S[b + F_X], S[b + F_Y], side, by, S[b + F_STOCKS]])
	_release_grab(i, b)
	_enter(b, KO, KO_TICKS)
	S[b + F_VX] = 0
	S[b + F_VY] = 0
	S[b + F_GROUNDED] = 0
	S[b + F_PLATFORM] = -1
	S[b + F_HITLAG] = 0
	S[b + F_HITSTUN] = 0
	S[b + F_FLAGS] = 0
	S[b + F_BUF_T] = 0


# ---------------------------------------------------------------- helpers

func _ev(type: int, i: int, a: int = 0, c: int = 0, d: int = 0) -> void:
	var b := HS + i * FS
	events.append([type, i, S[b + F_X], S[b + F_Y], a, c, d])


func _enter(b: int, st: int, dur: int) -> void:
	S[b + F_STATE] = st
	S[b + F_STATE_T] = 0
	S[b + F_DUR] = dur
	S[b + F_MOVE] = -1
	S[b + F_MOVE_T] = 0
	S[b + F_CHARGE] = 0


func _platform_at(x: int, y: int) -> int:
	for k in range(0, _plats.size(), 3):
		if y == _plats[k + 1] and x >= _plats[k] and x <= _plats[k + 2]:
			return k / 3
	return -1


func _pose(b: int) -> int:
	var st := S[b + F_STATE]
	if st == DOWN:
		return 3
	if S[b + F_GROUNDED] == 0:
		return 2
	if st == CROUCH or st == ROLL or st == JUMPSQUAT:
		return 1
	return 0


func _spend(b: int, cost: int) -> void:
	S[b + F_STAMINA] = maxi(0, S[b + F_STAMINA] - cost)
	S[b + F_REGEN] = 36


func _isqrt(v: int) -> int:
	if v <= 0:
		return 0
	var x := v
	var y := (x + 1) / 2
	while y < x:
		x = y
		y = (x + v / x) / 2
	return x


func _sin(a: int) -> int:
	a = ((a % 360) + 360) % 360
	if a <= 90:
		return SIN[a]
	if a <= 180:
		return SIN[180 - a]
	if a <= 270:
		return -SIN[a - 180]
	return -SIN[360 - a]


func _cos(a: int) -> int:
	return _sin(a + 90)


# ---------------------------------------------------------------- per-fighter update

func _fighter(i: int, inp: int) -> void:
	var b := HS + i * FS
	var p := _p[i]
	var prev := S[b + F_IN_PREV]
	var pressed := inp & ~prev
	S[b + F_IN_PREV] = inp

	# Buffer: the latest press wins, presses close together are kept together.
	if S[b + F_BUF_T] > 0:
		S[b + F_BUF_T] -= 1
		if S[b + F_BUF_T] == 0:
			S[b + F_BUF] = 0
	if pressed & IN_ACTIONS:
		S[b + F_BUF] = (S[b + F_BUF] | (pressed & IN_ACTIONS)) if S[b + F_BUF_T] > BUFFER - 3 else pressed & IN_ACTIONS
		S[b + F_BUF_T] = BUFFER
		S[b + F_BUF_DIR] = inp & IN_DIRS
	var double := 0
	if S[b + F_TAP_T] > 0:
		S[b + F_TAP_T] -= 1
	var pd := pressed & IN_DIRS
	if pd:
		if S[b + F_TAP_T] > 0 and S[b + F_TAP_DIR] == pd:
			double = pd
			S[b + F_TAP_T] = 0
		else:
			S[b + F_TAP_T] = 14
		S[b + F_TAP_DIR] = pd

	# Timers
	if S[b + F_INVULN] > 0:
		S[b + F_INVULN] -= 1
	if S[b + F_GRAB_IMM] > 0:
		S[b + F_GRAB_IMM] -= 1
	if S[b + F_LEDGE_CD] > 0:
		S[b + F_LEDGE_CD] -= 1
	if S[b + F_DROP_T] > 0:
		S[b + F_DROP_T] -= 1
	if S[b + F_TECH] > 0:
		S[b + F_TECH] -= 1
	if pressed & (IN_BLOCK | IN_DODGE):
		S[b + F_TECH] = TECH_WINDOW
	if S[b + F_CHITS_T] > 0:
		S[b + F_CHITS_T] -= 1
		if S[b + F_CHITS_T] == 0:
			S[b + F_CHITS] = 0
	if S[b + F_COMBO_T] > 0:
		S[b + F_COMBO_T] -= 1
		if S[b + F_COMBO_T] == 0:
			S[b + F_COMBO] = 0

	if S[b + F_HITLAG] > 0:
		S[b + F_HITLAG] -= 1
		if S[b + F_HITLAG] == 0 and S[b + F_FLAGS] & C.FL_LAUNCH:
			_apply_launch(b, inp)
		return

	if S[b + F_LAST_T] > 0:
		S[b + F_LAST_T] -= 1
	for k in 4:
		if S[b + F_CD + k] > 0:
			S[b + F_CD + k] -= 1
	if S[b + F_REGEN] > 0:
		S[b + F_REGEN] -= 1
	elif S[b + F_STAMINA] < 1000:
		var tk := S[H_TICK]
		S[b + F_STAMINA] = mini(1000, S[b + F_STAMINA] + (tk + 1) * p[L.P.REGEN] / 100 - tk * p[L.P.REGEN] / 100)
		if S[b + F_STAMINA] > 250:
			S[b + F_FLAGS] &= ~C.FL_EXHAUSTED

	S[b + F_STATE_T] += 1
	var st := S[b + F_STATE]
	if st <= CROUCH:
		_st_ground(i, b, p, inp, double)
	elif st == AIR or st == HELPLESS:
		_st_air(i, b, p, inp, pressed)
	elif st == ATTACK or st == GRAB_TRY or st == THROW:
		_st_move(i, b, p, inp, pressed)
	else:
		_st_other(i, b, p, inp, pressed)


func _st_ground(i: int, b: int, p: PackedInt32Array, inp: int, double: int) -> void:
	var pl := S[b + F_PLATFORM]
	if pl >= 0 and double == IN_DOWN:
		_drop(i, b)
		_air_move(i, b, p, true)
		return
	if S[b + F_BUF_T] > 0 and _ground_action(i, b, p, inp, -1):
		if S[b + F_GROUNDED] == 1:
			_ground_move(b, p, false)
		return
	if inp & IN_BLOCK and S[b + F_STAMINA] > 40:
		_enter(b, BLOCK, 0)
		_friction(b, p, 100)
		_ground_move(b, p, false)
		return
	var dir := (1 if inp & IN_RIGHT else 0) - (1 if inp & IN_LEFT else 0)
	var st := S[b + F_STATE]
	var ns := IDLE
	if inp & IN_DOWN:
		ns = CROUCH
		_friction(b, p, 100)
	elif dir == 0:
		_friction(b, p, 100)
	else:
		S[b + F_FACING] = dir
		var top := p[L.P.RUN]
		ns = RUN
		if inp & C.IN_WALK:
			top = p[L.P.WALK]
			ns = WALK
		else:
			if double == (IN_RIGHT if dir > 0 else IN_LEFT):
				S[b + F_FLAGS] |= C.FL_TAP_SPRINT
			var want := inp & C.IN_SPRINT or S[b + F_FLAGS] & C.FL_TAP_SPRINT
			if want and not S[b + F_FLAGS] & C.FL_EXHAUSTED:
				top = p[L.P.SPRINT]
				ns = SPRINT
				var tk := S[H_TICK]
				_spend(b, (tk + 1) * p[L.P.SPRINT_DRAIN] / 100 - tk * p[L.P.SPRINT_DRAIN] / 100)
				if S[b + F_STAMINA] == 0:
					S[b + F_FLAGS] |= C.FL_EXHAUSTED
		var v := S[b + F_VX] * dir
		if v < 0:
			v = mini(v + p[L.P.ACCEL] + p[L.P.FRICTION], p[L.P.ACCEL])
		elif v <= top:
			v = mini(v + p[L.P.ACCEL], top)
		else:
			v = maxi(v - p[L.P.FRICTION], top)
		S[b + F_VX] = v * dir
	if ns != SPRINT and dir == 0:
		S[b + F_FLAGS] &= ~C.FL_TAP_SPRINT
	if ns != st:
		_enter(b, ns, 0)
	if not _ground_move(b, p, true):
		_enter(b, AIR, 0)


func _st_air(i: int, b: int, p: PackedInt32Array, inp: int, pressed: int) -> void:
	var helpless := S[b + F_STATE] == HELPLESS
	if not helpless and S[b + F_BUF_T] > 0 and _air_action(i, b, p, inp, -1):
		if S[b + F_STATE] != AIR:
			_air_move(i, b, p, false)
			return
	if S[b + F_FLAGS] & C.FL_JUMP_CUT:
		if S[b + F_STATE_T] > 5 or S[b + F_VY] >= 0:
			S[b + F_FLAGS] &= ~C.FL_JUMP_CUT
		elif not inp & IN_JUMP:
			S[b + F_FLAGS] &= ~C.FL_JUMP_CUT
			S[b + F_VY] = maxi(S[b + F_VY], -p[L.P.SHORT_V])
	if not helpless and pressed & IN_DOWN and S[b + F_FASTFALL] == 0 and S[b + F_VY] > -3 * SUB:
		_fastfall(i, b, p)
	_drift(b, p, inp, 75 if helpless else 100)
	_gravity(b, p, 100)
	if _air_move(i, b, p, inp & IN_DOWN and not helpless):
		if p[L.P.LANDING_ROLL] == 1 and inp & IN_BLOCK and inp & (IN_LEFT | IN_RIGHT):
			_landing_roll(i, b, p, inp)
		else:
			_enter(b, LAND, 18 if helpless else p[L.P.LAND_LAG])
		return
	_try_ledge(i, b, p, inp)


func _st_move(i: int, b: int, p: PackedInt32Array, inp: int, pressed: int) -> void:
	var mi := S[b + F_MOVE]
	var h: PackedInt64Array = _mh[i][mi]
	var mt := S[b + F_MOVE_T]
	var grounded := S[b + F_GROUNDED] == 1
	var holding := false
	if mt == h[M.CH_AT] and inp & IN_HEAVY and S[b + F_CHARGE] < 1000:
		S[b + F_CHARGE] = mini(1000, S[b + F_CHARGE] + (1000 + h[M.CH_MAX] - 1) / h[M.CH_MAX])
		holding = true
	elif mt == h[M.HOLD] and not grounded and S[b + F_STATE_T] < 70:
		holding = true
	else:
		mt += 1
		S[b + F_MOVE_T] = mt
	var branch := mt >= h[M.BR_AT]
	if mt >= (h[M.BR_TOTAL] if branch else h[M.TOTAL]) or (h[M.BR_ON] != BR_NONE and not branch and mt >= h[M.TOTAL]):
		_end_move(i, b, p, inp, h)
		return
	var kind := h[M.KIND]
	if not holding:
		if mt >= (h[M.BR_IASA] if branch else h[M.IASA]) and kind < K_GRAB:
			if _act(i, b, p, inp, -1):
				_after_act(i, b, p)
				return
			if grounded and inp & (IN_LEFT | IN_RIGHT | IN_BLOCK):
				_enter(b, IDLE, 0)
				_ground_move(b, p, true)
				return
		var mask := 0
		if mt >= h[M.CANCEL]:
			mask |= h[M.CANCEL_MASK]
		if mt >= h[M.HCANCEL] and S[b + F_FLAGS] & C.FL_HIT:
			mask |= h[M.HCANCEL_MASK]
		if mask and S[b + F_BUF_T] > 0:
			if _act(i, b, p, inp, mask):
				_after_act(i, b, p)
				return
		if mask & TOK_BLOCK and inp & IN_BLOCK and grounded:
			_enter(b, BLOCK, 0)
			return
		_run_motion(i, b, mi, mt)
		grounded = S[b + F_GROUNDED] == 1
	if mt >= h[M.INV0] and mt <= h[M.INV1]:
		S[b + F_INVULN] = maxi(S[b + F_INVULN], 1)
	if kind == K_THROW:
		_throw_tick(i, b, mi, mt)

	if grounded:
		if not (mt >= h[M.GLIDE0] and mt <= h[M.GLIDE1]):
			_friction(b, p, 65)
		if not _ground_move(b, p, h[M.RUN_OFF] == 1):
			if kind == K_SPECIAL:
				S[b + F_FLAGS] |= C.FL_AIR_START
			_enter(b, AIR, 0)
		return
	if kind == K_AIR and pressed & IN_DOWN and S[b + F_FASTFALL] == 0 and S[b + F_VY] > -3 * SUB:
		_fastfall(i, b, p)
	if h[M.DRIFT] > 0:
		_drift(b, p, inp, h[M.DRIFT])
	_gravity(b, p, h[M.FLOAT_PCT] if mt >= h[M.FLOAT0] and mt <= h[M.FLOAT1] else 100)
	if _air_move(i, b, p, false):
		_land_move(i, b, p, inp, h, mt)
		return
	if h[M.RECOVERY] == 1 and mt > h[M.FIRST]:
		_try_ledge(i, b, p, inp)


func _land_move(i: int, b: int, p: PackedInt32Array, inp: int, h: PackedInt64Array, mt: int) -> void:
	if h[M.IMPACT] > 0 and mt >= h[M.FIRST]:
		_ev(C.Ev.GROUND_IMPACT, i, h[M.IMPACT])
	if h[M.BR_ON] == BR_LAND and mt < h[M.BR_AT]:
		S[b + F_MOVE_T] = h[M.BR_AT]
		S[b + F_VX] = S[b + F_VX] / 3
		return
	if p[L.P.LANDING_ROLL] == 1 and h[M.KIND] == K_AIR and inp & IN_BLOCK and inp & (IN_LEFT | IN_RIGHT):
		_landing_roll(i, b, p, inp)
		return
	if h[M.KIND] == K_AIR:
		var soft := h[M.LAND_CANCEL] == 1 or mt < h[M.FIRST] or mt >= h[M.IASA]
		_enter(b, LAND, p[L.P.LAND_LAG] if soft else maxi(h[M.LAND_LAG], p[L.P.LAND_LAG]))
	elif h[M.LAND_LAG] > 0:
		_enter(b, LAND, h[M.LAND_LAG])


func _end_move(i: int, b: int, p: PackedInt32Array, inp: int, h: PackedInt64Array) -> void:
	if S[b + F_GROUNDED] == 1:
		_enter(b, IDLE, 0)
		_st_ground(i, b, p, inp, 0)
	elif h[M.HELPLESS] == 1:
		_enter(b, HELPLESS, 0)
		_st_air(i, b, p, inp, 0)
	else:
		_enter(b, AIR, 0)
		_st_air(i, b, p, inp, 0)


func _after_act(i: int, b: int, p: PackedInt32Array) -> void:
	if S[b + F_GROUNDED] == 1:
		_ground_move(b, p, false)
	else:
		_air_move(i, b, p, false)


func _act(i: int, b: int, p: PackedInt32Array, inp: int, mask: int) -> bool:
	if S[b + F_BUF_T] <= 0:
		return false
	return _ground_action(i, b, p, inp, mask) if S[b + F_GROUNDED] == 1 else _air_action(i, b, p, inp, mask)


func _st_other(i: int, b: int, p: PackedInt32Array, inp: int, pressed: int) -> void:
	var st := S[b + F_STATE]
	var t := S[b + F_STATE_T]
	var d := S[b + F_DUR]
	match st:
		JUMPSQUAT:
			if t >= d:
				_enter(b, AIR, 0)
				S[b + F_GROUNDED] = 0
				S[b + F_PLATFORM] = -1
				S[b + F_JUMPS] -= 1
				var short := not inp & IN_JUMP
				S[b + F_VY] = -(p[L.P.SHORT_V] if short else p[L.P.JUMP_V])
				S[b + F_FLAGS] |= C.FL_JUMP_CUT
				var dir := (1 if inp & IN_RIGHT else 0) - (1 if inp & IN_LEFT else 0)
				var cap := p[L.P.AIR_SPEED] * 115 / 100
				if dir != 0 and S[b + F_VX] * dir < p[L.P.AIR_SPEED] / 2:
					S[b + F_VX] = p[L.P.AIR_SPEED] / 2 * dir
				S[b + F_VX] = clampi(S[b + F_VX], -cap, cap)
				_ev(C.Ev.JUMP, i, 500 if short else 1000)
				if S[b + F_BUF_T] > 0:
					_air_action(i, b, p, inp, ~TOK_JUMP)
				_gravity(b, p, 100)
				_air_move(i, b, p, false)
			else:
				# Up-special straight out of the crouch.
				if S[b + F_BUF_T] > 0 and S[b + F_BUF] & IN_SPECIAL and (inp | S[b + F_BUF_DIR]) & IN_UP:
					if _ground_action(i, b, p, inp, -1):
						return
				_ground_move(b, p, false)
		LAND, GUARDBREAK, BLOCKSTUN:
			_friction(b, p, 60 if st == LAND else 45)
			if not _ground_move(b, p, false):
				_enter(b, AIR, 0)
			elif t >= d:
				if st == GUARDBREAK:
					S[b + F_STAMINA] = maxi(S[b + F_STAMINA], 350)
				if st == BLOCKSTUN and inp & IN_BLOCK:
					_enter(b, BLOCK, 0)
					S[b + F_STATE_T] = 10
				else:
					_enter(b, IDLE, 0)
		BLOCK:
			_friction(b, p, 100)
			_ground_move(b, p, false)
			if S[b + F_BUF_T] > 0 and _ground_action(i, b, p, inp, TOK_JUMP | TOK_DODGE | (1 << int(_idx[i]["grab"])) | (1 << int(_idx[i]["special_u"]))):
				return
			var dir := (1 if inp & IN_RIGHT else 0) - (1 if inp & IN_LEFT else 0)
			if dir != 0:
				S[b + F_FACING] = dir
			var tk := S[H_TICK]
			_spend(b, (tk + 1) * p[L.P.BLOCK_DRAIN] / 100 - tk * p[L.P.BLOCK_DRAIN] / 100)
			if S[b + F_STAMINA] <= 0:
				_guard_break(i, b, p)
			elif not inp & IN_BLOCK and t >= 4:
				_enter(b, LAND, 4)
		GRAB_HOLD:
			_grab_hold(i, b, inp, pressed)
		GRABBED, THROWN:
			var o := S[b + F_GRAB_OTHER]
			if o < 0 or S[HS + o * FS + F_GRAB_OTHER] != i:
				S[b + F_GRAB_OTHER] = -1
				_enter(b, AIR if S[b + F_GROUNDED] == 0 else IDLE, 0)
				return
			if st == GRABBED and pressed & (IN_ACTIONS | IN_DIRS | IN_BLOCK):
				S[HS + o * FS + F_GRAB_T] -= 5
		HITSTUN, TUMBLE:
			_st_launched(i, b, p, inp, pressed)
		DOWN:
			_friction(b, p, 80)
			_ground_move(b, p, false)
			if t < 10:
				return
			if inp & (IN_LEFT | IN_RIGHT):
				S[b + F_FLAGS] &= ~C.FL_LAND_ROLL
				_start_roll(i, b, p, 1 if inp & IN_RIGHT else -1)
			elif pressed & (IN_LIGHT | IN_HEAVY) or (S[b + F_BUF_T] > 0 and S[b + F_BUF] & (IN_LIGHT | IN_HEAVY)):
				S[b + F_BUF_T] = 0
				_start_move(i, b, _idx[i]["light_down"])
				S[b + F_INVULN] = 10
			elif inp & (IN_UP | IN_JUMP | IN_BLOCK | IN_DODGE) or t >= 55:
				_enter(b, GETUP, 22)
				S[b + F_INVULN] = 16
		GETUP:
			_friction(b, p, 100)
			_ground_move(b, p, false)
			if t >= d:
				_enter(b, IDLE, 0)
		ROLL:
			_st_roll(i, b, p, inp)
		SPOTDODGE:
			_friction(b, p, 100)
			_ground_move(b, p, false)
			if t >= 2 and t <= d - 8:
				S[b + F_INVULN] = maxi(S[b + F_INVULN], 1)
			if t >= d:
				_enter(b, IDLE, 0)
		AIRDODGE:
			if t >= 2 and t <= d * 2 / 3:
				S[b + F_INVULN] = maxi(S[b + F_INVULN], 1)
			if t > 8:
				S[b + F_VX] -= S[b + F_VX] / 10
				S[b + F_VY] -= S[b + F_VY] / 10
			if t > d / 2:
				_gravity(b, p, 100)
			if _air_move(i, b, p, false):
				_enter(b, LAND, 9)
			elif t >= d:
				_enter(b, AIR, 0)
			elif t > d / 2:
				_try_ledge(i, b, p, inp)
		LEDGE:
			_st_ledge(i, b, p, inp, pressed)
		LEDGE_CLIMB:
			_st_climb(i, b, p, t, d)
		RESPAWN:
			S[b + F_INVULN] = 2
			if t >= d or (t > 20 and inp & (IN_DIRS | IN_ACTIONS | IN_BLOCK)):
				_enter(b, AIR, 0)
				S[b + F_INVULN] = _respawn_invuln
				S[b + F_LEDGE_CD] = 0
		KO:
			if t >= d and S[b + F_STOCKS] > 0 and S[H_PHASE] == C.Ph.FIGHT:
				_do_respawn(i, b, p)
		VICTORY, DEFEAT:
			_friction(b, p, 100)


func _do_respawn(i: int, b: int, p: PackedInt32Array) -> void:
	var off := 0
	for j in n:
		if j != i and S[HS + j * FS + F_STATE] == RESPAWN:
			off += 1
	_enter(b, RESPAWN, RESPAWN_TICKS)
	S[b + F_X] = _respawn_x + ((off + 1) / 2) * (170 if off % 2 == 1 else -170) * SUB
	S[b + F_Y] = _respawn_y
	S[b + F_VX] = 0
	S[b + F_VY] = 0
	S[b + F_DAMAGE] = SUDDEN_DAMAGE if S[H_SUDDEN] == 1 else 0
	S[b + F_STAMINA] = 1000
	S[b + F_JUMPS] = p[L.P.JUMPS] - 1
	S[b + F_RECOVERY] = 0
	S[b + F_AIRDODGE] = 0
	S[b + F_LEDGE_N] = 0
	S[b + F_FASTFALL] = 0
	S[b + F_LAST_BY] = -1
	S[b + F_LAST_T] = 0
	S[b + F_GRAB_OTHER] = -1
	S[b + F_FACING] = 1 if S[b + F_X] <= 0 else -1
	for k in 4:
		S[b + F_CD + k] = 0
	_ev(C.Ev.RESPAWN, i)


# ---------------------------------------------------------------- movement

func _friction(b: int, p: PackedInt32Array, pct: int) -> void:
	var v := S[b + F_VX]
	if v == 0:
		return
	var f := p[L.P.FRICTION] * pct / 100
	S[b + F_VX] = maxi(0, v - f) if v > 0 else mini(0, v + f)


func _drift(b: int, p: PackedInt32Array, inp: int, pct: int) -> void:
	var dir := (1 if inp & IN_RIGHT else 0) - (1 if inp & IN_LEFT else 0)
	var v := S[b + F_VX]
	if dir == 0:
		var f := p[L.P.AIR_FRICTION]
		S[b + F_VX] = maxi(0, v - f) if v > 0 else mini(0, v + f)
		return
	var top := p[L.P.AIR_SPEED]
	var s := v * dir
	if s < top:
		s = mini(s + p[L.P.AIR_ACCEL] * pct / 100, top)
	else:
		s = maxi(s - p[L.P.AIR_FRICTION] * 2, top)
	S[b + F_VX] = s * dir


func _gravity(b: int, p: PackedInt32Array, pct: int) -> void:
	if S[b + F_FASTFALL] == 1:
		S[b + F_VY] = p[L.P.FASTFALL]
		return
	var v := S[b + F_VY]
	var top := p[L.P.FALL]
	if v < top:
		S[b + F_VY] = mini(v + p[L.P.GRAVITY] * pct / 100, top)


func _fastfall(i: int, b: int, p: PackedInt32Array) -> void:
	S[b + F_FASTFALL] = 1
	S[b + F_VY] = p[L.P.FASTFALL]
	S[b + F_FLAGS] &= ~C.FL_JUMP_CUT
	_ev(C.Ev.FASTFALL, i)


func _drop(i: int, b: int) -> void:
	_enter(b, AIR, 0)
	S[b + F_GROUNDED] = 0
	S[b + F_PLATFORM] = -1
	S[b + F_DROP_T] = 10
	S[b + F_VY] = 3 * SUB
	S[b + F_JUMPS] = mini(S[b + F_JUMPS], maxi(1, _p[i][L.P.JUMPS] - 1))
	_ev(C.Ev.DROP, i)


## Moves along the floor. Returns false when the fighter left the ground (only if `fall_off`).
func _ground_move(b: int, p: PackedInt32Array, fall_off: bool) -> bool:
	var v := S[b + F_VX]
	if v == 0:
		return true
	var x := S[b + F_X]
	var y := S[b + F_Y]
	var nx := x + v
	var l := 0
	var r := 0
	var found := false
	for k in range(0, _solids.size(), 4):
		if y == _solids[k + 1] and x >= _solids[k] and x <= _solids[k + 2]:
			l = _solids[k]
			r = _solids[k + 2]
			found = true
	for k in range(0, _plats.size(), 3):
		if y == _plats[k + 1] and x >= _plats[k] and x <= _plats[k + 2]:
			# A platform level with solid ground continues it.
			l = mini(l, _plats[k]) if found else _plats[k]
			r = maxi(r, _plats[k + 2]) if found else _plats[k + 2]
			found = true
	if nx < l or nx > r:
		if _surface(nx, y):
			pass
		elif fall_off:
			S[b + F_X] = nx
			S[b + F_GROUNDED] = 0
			S[b + F_PLATFORM] = -1
			S[b + F_FASTFALL] = 0
			S[b + F_JUMPS] = maxi(1, p[L.P.JUMPS] - 1)
			return false
		else:
			nx = clampi(nx, l, r)
			S[b + F_VX] = 0
	S[b + F_X] = nx
	S[b + F_PLATFORM] = -1 if _on_solid(nx, y) else _platform_at(nx, y)
	return true


func _on_solid(x: int, y: int) -> bool:
	for k in range(0, _solids.size(), 4):
		if y == _solids[k + 1] and x >= _solids[k] and x <= _solids[k + 2]:
			return true
	return false


func _surface(x: int, y: int) -> bool:
	return _on_solid(x, y) or _platform_at(x, y) >= 0


## Moves through the air. Returns true on the tick the fighter lands.
func _air_move(i: int, b: int, p: PackedInt32Array, pass_plat: bool) -> bool:
	var x0 := S[b + F_X]
	var y0 := S[b + F_Y]
	var x1 := x0 + S[b + F_VX]
	var y1 := y0 + S[b + F_VY]
	if S[b + F_VY] >= 0:
		var top := 1 << 40
		for k in range(0, _solids.size(), 4):
			var t := _solids[k + 1]
			if y0 <= t and y1 >= t and x1 >= _solids[k] and x1 <= _solids[k + 2] and t < top:
				top = t
		if not pass_plat and S[b + F_DROP_T] == 0:
			for k in range(0, _plats.size(), 3):
				var t := _plats[k + 1]
				if y0 <= t and y1 >= t and x1 >= _plats[k] and x1 <= _plats[k + 2] and t < top:
					top = t
		if top < 1 << 40:
			var speed := S[b + F_VY]
			S[b + F_X] = x1
			S[b + F_Y] = top
			S[b + F_VY] = 0
			S[b + F_GROUNDED] = 1
			S[b + F_PLATFORM] = -1 if _on_solid(x1, top) else _platform_at(x1, top)
			S[b + F_JUMPS] = p[L.P.JUMPS]
			S[b + F_RECOVERY] = 0
			S[b + F_AIRDODGE] = 0
			S[b + F_LEDGE_N] = 0
			S[b + F_FASTFALL] = 0
			S[b + F_FLAGS] &= ~C.FL_JUMP_CUT
			_ev(C.Ev.LAND, i, mini(1000, speed * 1000 / maxi(1, p[L.P.FASTFALL])))
			return true
	var hw := p[L.P.HALF_W]
	var ht := p[L.P.HEIGHT]
	for k in range(0, _solids.size(), 4):
		var l := _solids[k]
		var r := _solids[k + 2]
		if y1 > _solids[k + 1] and y1 - ht < _solids[k + 3] and x1 + hw > l and x1 - hw < r:
			if y0 - ht >= _solids[k + 3]:
				y1 = _solids[k + 3] + ht
				S[b + F_VY] = maxi(0, S[b + F_VY])
			elif x0 * 2 < l + r:
				x1 = l - hw
				S[b + F_VX] = mini(0, S[b + F_VX])
			else:
				x1 = r + hw
				S[b + F_VX] = maxi(0, S[b + F_VX])
	S[b + F_X] = x1
	S[b + F_Y] = y1
	return false


func _start_roll(i: int, b: int, p: PackedInt32Array, dir: int) -> void:
	_enter(b, ROLL, p[L.P.ROLL_TICKS])
	S[b + F_FACING] = dir
	S[b + F_VX] = p[L.P.ROLL_V] * dir
	_ev(C.Ev.ROLL, i)


## Kaden only: hold BLOCK and a direction while landing to roll out of it with the momentum kept.
func _landing_roll(i: int, b: int, p: PackedInt32Array, inp: int) -> void:
	var dir := 1 if inp & IN_RIGHT else -1
	var keep := maxi(S[b + F_VX] * dir, p[L.P.ROLL_V])
	_enter(b, ROLL, p[L.P.ROLL_TICKS] - 5)
	S[b + F_FLAGS] |= C.FL_LAND_ROLL
	S[b + F_FACING] = dir
	S[b + F_VX] = mini(keep, p[L.P.SPRINT]) * dir
	_spend(b, p[L.P.ROLL_COST] / 2)
	_ev(C.Ev.ROLL, i, 1)


func _st_roll(i: int, b: int, p: PackedInt32Array, inp: int) -> void:
	var t := S[b + F_STATE_T]
	var d := S[b + F_DUR]
	if t >= 3 and t <= d - 9:
		S[b + F_INVULN] = maxi(S[b + F_INVULN], 1)
	if S[b + F_FLAGS] & C.FL_LAND_ROLL and t >= d - 9:
		if S[b + F_BUF_T] > 0 and _ground_action(i, b, p, inp, -1):
			S[b + F_FLAGS] &= ~C.FL_LAND_ROLL
			return
	elif t >= d - 6:
		_friction(b, p, 100)
	_ground_move(b, p, false)
	if t >= d:
		S[b + F_FLAGS] &= ~C.FL_LAND_ROLL
		_enter(b, IDLE, 0)


func _st_launched(i: int, b: int, p: PackedInt32Array, inp: int, pressed: int) -> void:
	if S[b + F_HITSTUN] > 0:
		S[b + F_HITSTUN] -= 1
	var free := S[b + F_HITSTUN] <= 0
	var tumble := S[b + F_STATE] == TUMBLE
	if S[b + F_GROUNDED] == 1:
		_friction(b, p, 55)
		if not _ground_move(b, p, true):
			return
		if free:
			_enter(b, IDLE, 0)
			_st_ground(i, b, p, inp, 0)
		return
	if free:
		if S[b + F_BUF_T] > 0 and _air_action(i, b, p, inp, -1):
			S[b + F_FLAGS] &= ~C.FL_TUMBLE
			if S[b + F_STATE] != TUMBLE and S[b + F_STATE] != HITSTUN:
				_air_move(i, b, p, false)
				return
		if not tumble:
			_enter(b, AIR, 0)
			_st_air(i, b, p, inp, pressed)
			return
		if S[b + F_VY] > 0 and pressed & IN_DOWN:
			_enter(b, AIR, 0)
			_fastfall(i, b, p)
			_air_move(i, b, p, false)
			return
		_drift(b, p, inp, 80)
		_gravity(b, p, 100)
	else:
		S[b + F_VX] -= S[b + F_VX] / 46
		if S[b + F_VY] < 0:
			S[b + F_VY] -= S[b + F_VY] / 46
		_gravity(b, p, 72)
	var speed := S[b + F_VY]
	if not _air_move(i, b, p, false):
		if free:
			_try_ledge(i, b, p, inp)
		return
	S[b + F_HITSTUN] = 0
	S[b + F_FLAGS] &= ~C.FL_TUMBLE
	if not tumble:
		_enter(b, LAND, p[L.P.LAND_LAG] + 2)
		return
	if S[b + F_TECH] > 0:
		S[b + F_TECH] = 0
		var dir := (1 if inp & IN_RIGHT else 0) - (1 if inp & IN_LEFT else 0)
		_ev(C.Ev.TECH, i, absi(dir))
		if dir != 0:
			_start_roll(i, b, p, dir)
		else:
			_enter(b, GETUP, 18)
			S[b + F_VX] = 0
		S[b + F_INVULN] = 14
	else:
		_enter(b, DOWN, 55)
		S[b + F_VX] = S[b + F_VX] / 2
		_ev(C.Ev.GROUND_IMPACT, i, mini(1000, speed * 1000 / p[L.P.FASTFALL]))


# ---------------------------------------------------------------- ledges

func _try_ledge(i: int, b: int, p: PackedInt32Array, inp: int) -> void:
	if S[b + F_LEDGE_CD] > 0 or inp & IN_DOWN or S[b + F_VY] < -2 * SUB or S[b + F_STATE] == LAND:
		return
	var x := S[b + F_X]
	var hand := S[b + F_Y] - p[L.P.HEIGHT]
	var reach := p[L.P.LEDGE_REACH]
	for k in range(0, _ledges.size(), 3):
		var dx := (x - _ledges[k]) * _ledges[k + 2]
		var dy := hand - _ledges[k + 1]
		if dx < 0 or dx > reach + p[L.P.HALF_W] or dy < -reach * 3 / 2 or dy > reach:
			continue
		var id := k / 3
		for j in n:
			var o := HS + j * FS
			if j != i and S[o + F_STATE] == LEDGE and S[o + F_LEDGE] == id:
				# The newcomer takes the ledge.
				_enter(o, AIR, 0)
				S[o + F_LEDGE] = -1
				S[o + F_LEDGE_CD] = 40
				S[o + F_VY] = -4 * SUB
				S[o + F_VX] = _ledges[k + 2] * 3 * SUB
		_enter(b, LEDGE, 0)
		S[b + F_LEDGE] = id
		S[b + F_LEDGE_T] = 0
		S[b + F_X] = _ledges[k] + _ledges[k + 2] * p[L.P.HALF_W]
		S[b + F_Y] = _ledges[k + 1] + p[L.P.HEIGHT]
		S[b + F_VX] = 0
		S[b + F_VY] = 0
		S[b + F_FACING] = -_ledges[k + 2]
		S[b + F_FASTFALL] = 0
		S[b + F_HITSTUN] = 0
		S[b + F_FLAGS] &= ~(C.FL_TUMBLE | C.FL_LEDGE_ROLL | C.FL_LEDGE_ATTACK | C.FL_JUMP_CUT)
		S[b + F_JUMPS] = maxi(1, p[L.P.JUMPS] - 1)
		S[b + F_RECOVERY] = 0
		S[b + F_AIRDODGE] = 0
		S[b + F_LEDGE_N] += 1
		# Full protection on the first grab, half on the second, none after that until landing.
		S[b + F_INVULN] = p[L.P.LEDGE_INVULN] / S[b + F_LEDGE_N] if S[b + F_LEDGE_N] <= 2 else 0
		_ev(C.Ev.LEDGE_GRAB, i)
		return


func _st_ledge(i: int, b: int, p: PackedInt32Array, inp: int, pressed: int) -> void:
	S[b + F_LEDGE_T] += 1
	var t := S[b + F_LEDGE_T]
	if t < 7:
		return
	var k := S[b + F_LEDGE] * 3
	var out := _ledges[k + 2]
	var toward := IN_LEFT if out > 0 else IN_RIGHT
	var away := IN_RIGHT if out > 0 else IN_LEFT
	var buf := S[b + F_BUF] if S[b + F_BUF_T] > 0 else 0
	if buf & IN_JUMP:
		_leave_ledge(b, 24)
		S[b + F_VY] = -p[L.P.JUMP_V]
		S[b + F_VX] = -out * p[L.P.AIR_SPEED] / 3
		S[b + F_FLAGS] |= C.FL_JUMP_CUT
		S[b + F_INVULN] = maxi(S[b + F_INVULN], 6)
		_ev(C.Ev.JUMP, i, 1000)
	elif buf & (IN_DODGE | IN_GRAB) or pressed & IN_BLOCK:
		_climb(i, b, C.FL_LEDGE_ROLL, 34)
	elif buf & (IN_LIGHT | IN_HEAVY):
		_climb(i, b, C.FL_LEDGE_ATTACK, 20)
	elif buf & IN_SPECIAL:
		_leave_ledge(b, 24)
		S[b + F_VY] = 0
		S[b + F_BUF_T] = BUFFER
		_air_action(i, b, p, inp | IN_UP, -1)
	elif pressed & (IN_UP | toward) or (t > 14 and inp & (IN_UP | toward)):
		_climb(i, b, 0, 28)
	elif pressed & (IN_DOWN | away) or t > 240:
		_leave_ledge(b, 24)
		S[b + F_VY] = 2 * SUB


func _leave_ledge(b: int, cd: int) -> void:
	_enter(b, AIR, 0)
	S[b + F_LEDGE] = -1
	S[b + F_LEDGE_CD] = cd
	S[b + F_BUF_T] = 0
	S[b + F_GROUNDED] = 0


func _climb(i: int, b: int, flag: int, ticks: int) -> void:
	_enter(b, LEDGE_CLIMB, ticks)
	S[b + F_BUF_T] = 0
	S[b + F_FLAGS] = (S[b + F_FLAGS] & ~(C.FL_LEDGE_ROLL | C.FL_LEDGE_ATTACK)) | flag
	S[b + F_INVULN] = maxi(S[b + F_INVULN], ticks - 7)
	_ev(C.Ev.LEDGE_CLIMB, i)


func _st_climb(i: int, b: int, p: PackedInt32Array, t: int, d: int) -> void:
	var k := S[b + F_LEDGE] * 3
	var lx := _ledges[k]
	var ly := _ledges[k + 1]
	var out := _ledges[k + 2]
	var up := d * 55 / 100
	var ht := p[L.P.HEIGHT]
	var far := (190 if S[b + F_FLAGS] & C.FL_LEDGE_ROLL else 46) * SUB
	if t <= up:
		S[b + F_Y] = ly + ht - ht * t / up
	else:
		S[b + F_Y] = ly
		S[b + F_X] = lx + out * p[L.P.HALF_W] - out * (far + p[L.P.HALF_W]) * (t - up) / (d - up)
	if t < d:
		return
	S[b + F_X] = lx - out * far
	S[b + F_Y] = ly
	S[b + F_GROUNDED] = 1
	S[b + F_PLATFORM] = -1
	S[b + F_LEDGE] = -1
	S[b + F_LEDGE_N] = 0
	S[b + F_LEDGE_CD] = 20
	S[b + F_JUMPS] = p[L.P.JUMPS]
	S[b + F_VX] = 0
	S[b + F_VY] = 0
	_enter(b, IDLE, 0)
	if S[b + F_FLAGS] & C.FL_LEDGE_ATTACK:
		_start_move(i, b, _idx[i]["light_side"])
	S[b + F_FLAGS] &= ~(C.FL_LEDGE_ROLL | C.FL_LEDGE_ATTACK)


# ---------------------------------------------------------------- starting actions

## `mask` limits which actions are allowed (bit per move index plus TOK_*). -1 allows everything.
func _ground_action(i: int, b: int, p: PackedInt32Array, inp: int, mask: int) -> bool:
	var buf := S[b + F_BUF]
	var dirs := S[b + F_BUF_DIR]
	if dirs == 0:
		dirs = inp & IN_DIRS
	var idx: Dictionary = _idx[i]
	if buf & IN_SPECIAL:
		var id := "special_n"
		if dirs & IN_UP:
			id = "special_u"
		elif dirs & IN_DOWN:
			id = "special_d"
		elif dirs & (IN_LEFT | IN_RIGHT):
			id = "special_s"
		if _try_special(i, b, idx[id], dirs, mask):
			return true
	if buf & IN_JUMP and mask & TOK_JUMP:
		if (dirs | inp) & IN_DOWN and S[b + F_PLATFORM] >= 0:
			S[b + F_BUF_T] = 0
			_drop(i, b)
			return true
		S[b + F_BUF] &= ~IN_JUMP
		if S[b + F_BUF] == 0:
			S[b + F_BUF_T] = 0
		_enter(b, JUMPSQUAT, p[L.P.JUMPSQUAT])
		return true
	if buf & IN_GRAB and mask & (1 << int(idx["grab"])):
		_face(b, dirs)
		_start_move(i, b, idx["grab"])
		return true
	if buf & IN_DODGE and mask & TOK_DODGE:
		var dir := (1 if dirs & IN_RIGHT else 0) - (1 if dirs & IN_LEFT else 0)
		var cost := p[L.P.ROLL_COST] if dir != 0 else p[L.P.SPOTDODGE_COST]
		if S[b + F_STAMINA] >= cost:
			_spend(b, cost)
			S[b + F_BUF_T] = 0
			if dir != 0:
				_start_roll(i, b, p, dir)
			else:
				_enter(b, SPOTDODGE, p[L.P.SPOTDODGE_TICKS])
				_ev(C.Ev.DODGE, i)
			return true
	if buf & IN_HEAVY:
		var mi: int = idx["heavy_up"] if dirs & IN_UP else (idx["heavy_down"] if dirs & IN_DOWN else idx["heavy_side"])
		if mask & (1 << mi):
			_face(b, dirs)
			_start_move(i, b, mi)
			return true
	if buf & IN_LIGHT:
		var chain: PackedInt32Array = _combo[i]
		var link := S[b + F_COMBO] if S[b + F_COMBO_T] > 0 else 0
		var mi := -1
		if dirs & IN_UP:
			mi = idx["light_up"]
		elif dirs & IN_DOWN:
			mi = idx["light_down"]
		elif link > 0 and link < chain.size():
			mi = chain[link]
		elif dirs & (IN_LEFT | IN_RIGHT):
			mi = idx["light_side"]
		else:
			mi = chain[0]
		if mask & (1 << mi):
			_face(b, dirs)
			_start_move(i, b, mi)
			if link < chain.size() and mi == chain[link]:
				S[b + F_COMBO] = link + 1 if link + 1 < chain.size() else 0
				S[b + F_COMBO_T] = 0 if S[b + F_COMBO] == 0 else _mh[i][mi][M.TOTAL] + 14
			return true
	return false


func _air_action(i: int, b: int, p: PackedInt32Array, inp: int, mask: int) -> bool:
	var buf := S[b + F_BUF]
	var dirs := S[b + F_BUF_DIR]
	if dirs == 0:
		dirs = inp & IN_DIRS
	var idx: Dictionary = _idx[i]
	if buf & IN_SPECIAL:
		var id := "special_n"
		if dirs & IN_UP:
			id = "special_u"
		elif dirs & IN_DOWN:
			id = "special_d"
		elif dirs & (IN_LEFT | IN_RIGHT):
			id = "special_s"
		if _try_special(i, b, idx[id], dirs, mask):
			return true
	if buf & IN_JUMP and mask & TOK_JUMP and S[b + F_JUMPS] > 0:
		S[b + F_BUF_T] = 0
		S[b + F_JUMPS] -= 1
		S[b + F_VY] = -p[L.P.DJUMP_V]
		S[b + F_FASTFALL] = 0
		var dir := (1 if inp & IN_RIGHT else 0) - (1 if inp & IN_LEFT else 0)
		if dir != 0:
			S[b + F_FACING] = dir
			S[b + F_VX] = maxi(S[b + F_VX] * dir, p[L.P.AIR_SPEED] * 3 / 4) * dir
		_enter(b, AIR, 0)
		S[b + F_FLAGS] &= ~(C.FL_JUMP_CUT | C.FL_TUMBLE)
		_ev(C.Ev.DJUMP, i, 1000)
		return true
	if buf & IN_DODGE and mask & TOK_DODGE and S[b + F_AIRDODGE] == 0:
		S[b + F_BUF_T] = 0
		S[b + F_AIRDODGE] = 1
		_spend(b, p[L.P.AIRDODGE_COST])
		var dx := (1 if dirs & IN_RIGHT else 0) - (1 if dirs & IN_LEFT else 0)
		var dy := (1 if dirs & IN_DOWN else 0) - (1 if dirs & IN_UP else 0)
		var v := p[L.P.AIRDODGE_V]
		if dx != 0 and dy != 0:
			v = v * 181 / 256
		if dx != 0 or dy != 0:
			S[b + F_VX] = dx * v
			S[b + F_VY] = dy * v
		else:
			S[b + F_VX] = S[b + F_VX] / 3
			S[b + F_VY] = mini(S[b + F_VY], 0) / 3
		S[b + F_FASTFALL] = 0
		_enter(b, AIRDODGE, p[L.P.AIRDODGE_TICKS])
		_ev(C.Ev.DODGE, i, 1)
		return true
	if buf & (IN_LIGHT | IN_HEAVY | IN_GRAB):
		var id := "air_n"
		if dirs & IN_UP:
			id = "air_u"
		elif dirs & IN_DOWN:
			id = "air_d"
		elif dirs & (IN_LEFT | IN_RIGHT):
			id = "air_f" if (dirs & IN_RIGHT != 0) == (S[b + F_FACING] > 0) else "air_b"
		elif buf & IN_HEAVY:
			id = "air_f"
		if mask & (1 << int(idx[id])):
			_start_move(i, b, idx[id])
			return true
	return false


func _face(b: int, dirs: int) -> void:
	if dirs & IN_RIGHT:
		S[b + F_FACING] = 1
	elif dirs & IN_LEFT:
		S[b + F_FACING] = -1


func _try_special(i: int, b: int, mi: int, dirs: int, mask: int) -> bool:
	if not mask & (1 << mi):
		return false
	var h: PackedInt64Array = _mh[i][mi]
	var cd := b + F_CD + h[M.SLOT]
	var recovery := h[M.RECOVERY] == 1
	if recovery:
		# The way home is never locked by stamina or cooldown, only once per airtime.
		if S[b + F_RECOVERY] == 1:
			return false
	elif S[cd] > 0 or S[b + F_STAMINA] < h[M.STAMINA]:
		return false
	_face(b, dirs)
	_start_move(i, b, mi)
	S[cd] = h[M.COOLDOWN]
	_spend(b, h[M.STAMINA])
	if recovery:
		S[b + F_RECOVERY] = 1
	_ev(C.Ev.SPECIAL, i, mi)
	return true


func _start_move(i: int, b: int, mi: int) -> void:
	var h: PackedInt64Array = _mh[i][mi]
	var kind := h[M.KIND]
	_enter(b, GRAB_TRY if kind == K_GRAB else (THROW if kind == K_THROW else ATTACK), h[M.TOTAL])
	S[b + F_MOVE] = mi
	S[b + F_HIT_MASK] = 0
	S[b + F_BUF_T] = 0
	S[b + F_BUF] = 0
	S[b + F_COMBO] = 0
	S[b + F_FLAGS] &= ~(C.FL_HIT | C.FL_AIR_START | C.FL_TAP_SPRINT | C.FL_TUMBLE | C.FL_JUMP_CUT)
	if S[b + F_GROUNDED] == 0:
		S[b + F_FLAGS] |= C.FL_AIR_START
	if kind != K_AIR:
		S[b + F_FASTFALL] = 0
	_run_motion(i, b, mi, 0)
	_ev(C.Ev.SWING, i, mi)


func _run_motion(i: int, b: int, mi: int, mt: int) -> void:
	var mo: PackedInt64Array = _motion[i][mi]
	for k in range(0, mo.size(), 4):
		if mo[k] != mt:
			continue
		var fl := mo[k + 1]
		if not fl & 2:
			var vx := mo[k + 2] * S[b + F_FACING]
			S[b + F_VX] = vx if fl & 1 else S[b + F_VX] + vx
		if not fl & 4:
			S[b + F_VY] = mo[k + 3] if fl & 1 else S[b + F_VY] + mo[k + 3]
			S[b + F_FASTFALL] = 0
			if S[b + F_VY] < 0 and S[b + F_GROUNDED] == 1:
				S[b + F_GROUNDED] = 0
				S[b + F_PLATFORM] = -1
				S[b + F_JUMPS] = maxi(1, _p[i][L.P.JUMPS] - 1)


# ---------------------------------------------------------------- grabs

func _grab_start(a: int, v: int) -> void:
	var ab := HS + a * FS
	var vb := HS + v * FS
	_release_grab(v, vb)
	_enter(ab, GRAB_HOLD, 0)
	_enter(vb, GRABBED, 0)
	S[ab + F_GRAB_OTHER] = v
	S[vb + F_GRAB_OTHER] = a
	S[ab + F_GRAB_T] = 55 + S[vb + F_DAMAGE] / 25
	S[ab + F_VX] = 0
	S[vb + F_VX] = 0
	S[vb + F_VY] = 0
	S[vb + F_HITSTUN] = 0
	S[vb + F_FASTFALL] = 0
	S[vb + F_FLAGS] = 0
	S[vb + F_FACING] = -S[ab + F_FACING]
	_carry(ab, vb)
	_ev(C.Ev.GRAB, a, v)


func _carry(ab: int, vb: int) -> void:
	S[vb + F_X] = S[ab + F_X] + S[ab + F_FACING] * 48 * SUB
	S[vb + F_Y] = S[ab + F_Y]
	S[vb + F_GROUNDED] = S[ab + F_GROUNDED]
	S[vb + F_PLATFORM] = S[ab + F_PLATFORM]


func _grab_hold(i: int, b: int, inp: int, pressed: int) -> void:
	var v := S[b + F_GRAB_OTHER]
	if v < 0:
		_enter(b, IDLE, 0)
		return
	var vb := HS + v * FS
	_carry(b, vb)
	S[b + F_GRAB_T] -= 1
	var f := S[b + F_FACING]
	var id := ""
	if S[b + F_STATE_T] >= 6:
		if inp & IN_UP:
			id = "throw_u"
		elif inp & IN_DOWN:
			id = "throw_d"
		elif inp & (IN_LEFT | IN_RIGHT):
			id = "throw_f" if (inp & IN_RIGHT != 0) == (f > 0) else "throw_b"
		elif pressed & IN_ATTACKS:
			id = "throw_f"
	if id != "":
		if id == "throw_b":
			S[b + F_FACING] = -f
		_start_move(i, b, _idx[i][id])
		_enter(vb, THROWN, 0)
		S[vb + F_FACING] = -S[b + F_FACING]
		_carry(b, vb)
	elif S[b + F_GRAB_T] <= 0:
		_release_grab(i, b)
		_enter(b, LAND, 14)
		S[b + F_VX] = -f * 5 * SUB
		_enter(vb, LAND, 10)
		S[vb + F_VX] = f * 5 * SUB
		S[vb + F_GRAB_IMM] = 50
		_ev(C.Ev.GRAB_BREAK, v, i)


func _throw_tick(i: int, b: int, mi: int, mt: int) -> void:
	var v := S[b + F_GRAB_OTHER]
	if v < 0:
		return
	var vb := HS + v * FS
	var h: PackedInt64Array = _hits[i][mi][0]
	# The victim travels along with the technique: h.X/h.Y is where it is let go.
	var k := clampi(mt, 0, h[HB.FROM])
	S[vb + F_X] = S[b + F_X] + S[b + F_FACING] * (48 * SUB + (h[HB.X] - 48 * SUB) * k / maxi(1, h[HB.FROM]))
	S[vb + F_Y] = S[b + F_Y] + h[HB.Y] * k / maxi(1, h[HB.FROM])
	S[vb + F_GROUNDED] = 0
	if mt < h[HB.FROM]:
		return
	S[b + F_GRAB_OTHER] = -1
	S[vb + F_GRAB_OTHER] = -1
	S[vb + F_GRAB_IMM] = 45
	S[vb + F_PLATFORM] = -1
	_ev(C.Ev.THROW, i, v)
	_damage(i, v, h, 1000, 0)


func _release_grab(i: int, b: int) -> void:
	var o := S[b + F_GRAB_OTHER]
	S[b + F_GRAB_OTHER] = -1
	if o < 0:
		return
	var ob := HS + o * FS
	if S[ob + F_GRAB_OTHER] != i:
		return
	S[ob + F_GRAB_OTHER] = -1
	var st := S[ob + F_STATE]
	if st == GRAB_HOLD or st == GRABBED or st == THROW or st == THROWN:
		_enter(ob, LAND if S[ob + F_GROUNDED] == 1 else AIR, 8)
		S[ob + F_GRAB_IMM] = 30


# ---------------------------------------------------------------- hits

func _push_apart() -> void:
	for i in n - 1:
		var a := HS + i * FS
		if S[a + F_GROUNDED] == 0 or not _solid_body(a):
			continue
		for j in range(i + 1, n):
			var b := HS + j * FS
			if S[b + F_GROUNDED] == 0 or S[a + F_Y] != S[b + F_Y] or not _solid_body(b):
				continue
			var dx := S[b + F_X] - S[a + F_X]
			var need := (_p[i][L.P.HALF_W] + _p[j][L.P.HALF_W]) * 4 / 5
			if absi(dx) >= need:
				continue
			var push := mini(need - absi(dx), 5 * SUB) / 2
			var s := 1 if dx > 0 or (dx == 0 and S[a + F_FACING] > 0) else -1
			if _surface(S[a + F_X] - s * push, S[a + F_Y]):
				S[a + F_X] -= s * push
			if _surface(S[b + F_X] + s * push, S[b + F_Y]):
				S[b + F_X] += s * push


func _solid_body(b: int) -> bool:
	var st := S[b + F_STATE]
	return st <= CROUCH or st == LAND or st == ATTACK or st == BLOCK or st == BLOCKSTUN or st == GUARDBREAK


func _resolve_hits() -> void:
	var active := 0
	for i in n:
		var b := HS + i * FS
		var st := S[b + F_STATE]
		if (st == ATTACK or st == GRAB_TRY) and S[b + F_HITLAG] == 0:
			var h: PackedInt64Array = _mh[i][S[b + F_MOVE]]
			if S[b + F_MOVE_T] >= h[M.FIRST] and S[b + F_MOVE_T] <= h[M.LAST]:
				active |= 1 << i
	if active == 0:
		return
	if active & (active - 1):
		active = _clank(active)
	var found: Array[PackedInt64Array] = []
	for a in n:
		if active & (1 << a):
			_find_hits(a, found)
	for q in found:
		var a := q[0]
		var v := q[1]
		if q[3] == 1:
			var ast := S[HS + a * FS + F_STATE]
			if ast == GRAB_TRY and S[HS + v * FS + F_GRAB_OTHER] < 0 and S[HS + v * FS + F_HITSTUN] == 0:
				_grab_start(a, v)
			continue
		_damage(a, v, _hits[a][q[2]][q[4]], 1000 + S[HS + a * FS + F_CHARGE], 1)


func _find_hits(a: int, found: Array[PackedInt64Array]) -> void:
	var ab := HS + a * FS
	var mi := S[ab + F_MOVE]
	var mt := S[ab + F_MOVE_T]
	var f := S[ab + F_FACING]
	var ax := S[ab + F_X]
	var ay := S[ab + F_Y]
	var grab := S[ab + F_STATE] == GRAB_TRY
	var hits: Array = _hits[a][mi]
	for v in n:
		var vb := HS + v * FS
		if v == a or S[vb + F_TEAM] == S[ab + F_TEAM] or S[vb + F_INVULN] > 0:
			continue
		var vst := S[vb + F_STATE]
		if vst == KO or vst == RESPAWN or vst == THROWN or vst >= VICTORY:
			continue
		if grab and (S[vb + F_GRAB_IMM] > 0 or vst == GRABBED or vst == HITSTUN or vst == TUMBLE or vst == DOWN or vst == LEDGE):
			continue
		var hb: PackedInt64Array = _hurt[v][_pose(vb)]
		var vx := S[vb + F_X]
		var vy := S[vb + F_Y]
		var vf := S[vb + F_FACING]
		var used := 0
		for hk in hits.size():
			var h: PackedInt64Array = hits[hk]
			if mt < h[HB.FROM] or mt > h[HB.TO]:
				continue
			var bit := 1 << (v + 4 * h[HB.GROUP])
			if (S[ab + F_HIT_MASK] | used) & bit:
				continue
			var l := ax + h[HB.X] if f > 0 else ax - h[HB.X] - h[HB.W]
			var r := l + h[HB.W]
			var t := ay + h[HB.Y]
			var d := t + h[HB.H]
			for k in range(0, hb.size(), 4):
				var hl := vx + hb[k] if vf > 0 else vx - hb[k] - hb[k + 2]
				var ht := vy + hb[k + 1]
				if hl < r and hl + hb[k + 2] > l and ht < d and ht + hb[k + 3] > t:
					used |= bit
					found.append(PackedInt64Array([a, v, mi, 1 if grab else 0, hk]))
					break
		S[ab + F_HIT_MASK] |= used


## Two grounded attacks that meet cancel each other when their damage is close. Otherwise the stronger one goes through.
func _clank(active: int) -> int:
	for a in n - 1:
		if not active & (1 << a):
			continue
		for v in range(a + 1, n):
			if not active & (1 << v):
				continue
			var ab := HS + a * FS
			var vb := HS + v * FS
			if S[ab + F_GROUNDED] == 0 or S[vb + F_GROUNDED] == 0 or S[ab + F_STATE] != ATTACK or S[vb + F_STATE] != ATTACK:
				continue
			if S[ab + F_TEAM] == S[vb + F_TEAM]:
				continue
			var da := _box_meet(a, ab, v, vb)
			if da < 0:
				continue
			var dv := da & 0xffff
			da >>= 16
			if da - dv <= CLANK_RANGE:
				_rebound(a, ab, v)
				active &= ~(1 << a)
			if dv - da <= CLANK_RANGE:
				_rebound(v, vb, a)
				active &= ~(1 << v)
	return active


## Returns (damage a << 16 | damage v) of the first pair of live, unused hit boxes that overlap, or -1.
func _box_meet(a: int, ab: int, v: int, vb: int) -> int:
	for h: PackedInt64Array in _hits[a][S[ab + F_MOVE]]:
		if S[ab + F_MOVE_T] < h[HB.FROM] or S[ab + F_MOVE_T] > h[HB.TO] or S[ab + F_HIT_MASK] & (1 << (v + 4 * h[HB.GROUP])):
			continue
		var l := S[ab + F_X] + h[HB.X] if S[ab + F_FACING] > 0 else S[ab + F_X] - h[HB.X] - h[HB.W]
		var t := S[ab + F_Y] + h[HB.Y]
		for g: PackedInt64Array in _hits[v][S[vb + F_MOVE]]:
			if S[vb + F_MOVE_T] < g[HB.FROM] or S[vb + F_MOVE_T] > g[HB.TO] or S[vb + F_HIT_MASK] & (1 << (a + 4 * g[HB.GROUP])):
				continue
			var gl := S[vb + F_X] + g[HB.X] if S[vb + F_FACING] > 0 else S[vb + F_X] - g[HB.X] - g[HB.W]
			var gt := S[vb + F_Y] + g[HB.Y]
			if gl < l + h[HB.W] and gl + g[HB.W] > l and gt < t + h[HB.H] and gt + g[HB.H] > t:
				return (h[HB.DMG] << 16) | g[HB.DMG]
	return -1


func _rebound(i: int, b: int, other: int) -> void:
	_enter(b, LAND, 12)
	S[b + F_HITLAG] = 6
	S[b + F_VX] = -S[b + F_FACING] * 4 * SUB
	_ev(C.Ev.CLANK, i, other)


func _guard_break(i: int, b: int, p: PackedInt32Array) -> void:
	_enter(b, GUARDBREAK, p[L.P.GUARDBREAK_TICKS])
	S[b + F_STAMINA] = 0
	S[b + F_REGEN] = p[L.P.GUARDBREAK_TICKS]
	_ev(C.Ev.GUARDBREAK, i)


## Applies one hit. `charge` is 1000..2000. `mode` 1 = strike, 0 = throw (cannot be blocked or countered).
func _damage(a: int, v: int, h: PackedInt64Array, charge: int, mode: int) -> void:
	var ab := HS + a * FS
	var vb := HS + v * FS
	var ap := _p[a]
	var vp := _p[v]
	var mh: PackedInt64Array = _mh[a][maxi(0, S[ab + F_MOVE])]
	var ch := charge - 1000
	var dmg := maxi(1, h[HB.DMG] * ap[L.P.DAMAGE_PCT] * (100000 + mh[M.CH_DMG] * ch) / 10000000)
	var lag := clampi(2 + dmg / 18, 3, 13)
	var side := S[ab + F_FACING]
	var st := S[vb + F_STATE]

	if mode == 1:
		S[ab + F_FLAGS] |= C.FL_HIT
		if st == ATTACK and S[vb + F_MOVE] >= 0:
			var vm: PackedInt64Array = _mh[v][S[vb + F_MOVE]]
			if S[vb + F_MOVE_T] >= vm[M.CTR0] and S[vb + F_MOVE_T] <= vm[M.CTR1]:
				S[vb + F_MOVE_T] = vm[M.BR_AT]
				S[vb + F_FACING] = 1 if S[ab + F_X] >= S[vb + F_X] else -1
				S[vb + F_INVULN] = 16
				S[vb + F_HITLAG] = 5
				S[vb + F_HIT_MASK] = 0
				S[ab + F_HITLAG] = 16
				_ev(C.Ev.COUNTER, v, a)
				return
		if (st == BLOCK or st == BLOCKSTUN) and S[vb + F_GROUNDED] == 1:
			var perfect := st == BLOCK and S[vb + F_STATE_T] < 4
			var stun := 5 + dmg / 11
			if not perfect:
				_spend(vb, dmg * vp[L.P.BLOCK_HIT_PCT] / 100)
			S[vb + F_FACING] = 1 if S[ab + F_X] >= S[vb + F_X] else -1
			S[ab + F_HITLAG] = lag
			S[vb + F_HITLAG] = lag
			var shove := (3 * SUB + dmg * SUB / 26) * 100 / (vp[L.P.MASS] / 10)
			var away := -S[vb + F_FACING]
			S[vb + F_VX] = away * (shove / 2 if perfect else shove)
			if S[ab + F_GROUNDED] == 1:
				S[ab + F_VX] -= away * shove / 2
			_ev(C.Ev.BLOCKED, v, a, dmg, 1 if perfect else 0)
			if S[vb + F_STAMINA] <= 0:
				_guard_break(v, vb, vp)
			else:
				_enter(vb, BLOCKSTUN, stun / 2 if perfect else stun)
			return

	dmg = maxi(1, dmg * vp[L.P.TAKEN_PCT] / 100)
	S[vb + F_DAMAGE] = mini(9990, S[vb + F_DAMAGE] + dmg)
	var kb := h[HB.BASE] + h[HB.GROWTH] * S[vb + F_DAMAGE] / 1000
	kb = kb * ap[L.P.LAUNCH_PCT] / 100 * (100000 + mh[M.CH_KB] * ch) / 100000 * 1000 / vp[L.P.MASS]
	if S[vb + F_STATE] == CROUCH:
		kb = kb * 85 / 100
	kb = mini(kb, MAX_KB)

	# Combo bookkeeping: a hit counts on if the victim never regained control.
	var stunned := S[vb + F_HITSTUN] > 0 or st == GRABBED or st == THROWN or (st == TUMBLE and S[vb + F_STATE_T] < 4)
	S[ab + F_CHITS] = S[ab + F_CHITS] + 1 if stunned and S[vb + F_LAST_BY] == a else 1
	S[ab + F_CHITS_T] = 90
	S[ab + F_MAX_COMBO] = maxi(S[ab + F_MAX_COMBO], S[ab + F_CHITS])
	S[ab + F_HITS] += 1
	S[ab + F_DEALT] += dmg
	S[vb + F_LAST_BY] = a
	S[vb + F_LAST_T] = CREDIT_TICKS

	_release_grab(v, vb)
	var tumble := kb >= TUMBLE_KB
	var ang := h[HB.ANGLE]
	var speed := kb * SUB / 60
	var kx := _cos(ang) * speed / 4096 * side
	var ky := -_sin(ang) * speed / 4096
	var stay := S[vb + F_GROUNDED] == 1 and mode == 1 and (kb < LIFT_KB or ky >= 0) and not tumble
	if ky > 0 and S[vb + F_GROUNDED] == 1:
		ky = -ky * 3 / 4 # spiked into the floor: bounce
	if S[ab + F_MOVE] >= 0 and mh[M.KIND] != K_THROW and S[ab + F_GROUNDED] == 0 and mh[M.BOUNCE] > 0 and mode == 1:
		S[ab + F_VY] = -mh[M.BOUNCE]
		S[ab + F_VX] = S[ab + F_VX] / 3
		S[ab + F_FASTFALL] = 0
		if mh[M.HOLD] >= 0:
			S[ab + F_MOVE_T] = mh[M.LAST] if mh[M.BR_ON] == BR_NONE else mh[M.HOLD] + 1
	_enter(vb, TUMBLE if tumble else HITSTUN, 0)
	S[vb + F_COMBO] = 0
	S[vb + F_KBX] = kx
	S[vb + F_KBY] = 0 if stay else ky
	S[vb + F_VX] = 0
	S[vb + F_VY] = 0
	S[vb + F_HITSTUN] = h[HB.STUN] + kb * 21 / 1000
	S[vb + F_DUR] = S[vb + F_HITSTUN]
	S[vb + F_FASTFALL] = 0
	S[vb + F_LEDGE] = -1
	S[vb + F_LEDGE_CD] = 0
	S[vb + F_RECOVERY] = 0
	S[vb + F_AIRDODGE] = 0
	S[vb + F_FACING] = -side
	S[vb + F_FLAGS] = C.FL_LAUNCH | (C.FL_TUMBLE if tumble else 0) | (S[vb + F_FLAGS] & C.FL_EXHAUSTED)
	if not stay:
		S[vb + F_GROUNDED] = 0
		S[vb + F_PLATFORM] = -1
	S[vb + F_HITLAG] = lag
	S[ab + F_HITLAG] = lag if mode == 1 else 0
	_ev(C.Ev.HIT, v, a, dmg, mini(1000, kb / 3))
	if S[ab + F_MOVE] >= 0 and mh[M.BR_ON] == BR_HIT and S[ab + F_MOVE_T] < mh[M.BR_AT] and mode == 1:
		S[ab + F_MOVE_T] = mh[M.BR_AT]
		S[ab + F_HIT_MASK] = 0


## End of hitlag: directional influence bends the launch by up to 16 degrees, then the victim flies.
func _apply_launch(b: int, inp: int) -> void:
	S[b + F_FLAGS] &= ~C.FL_LAUNCH
	var kx := S[b + F_KBX]
	var ky := S[b + F_KBY]
	var ix := (1 if inp & IN_RIGHT else 0) - (1 if inp & IN_LEFT else 0)
	var iy := (1 if inp & IN_DOWN else 0) - (1 if inp & IN_UP else 0)
	if (ix != 0 or iy != 0) and ky != 0:
		var mag := _isqrt(kx * kx + ky * ky)
		var cross := (kx * iy - ky * ix) * 16
		if ix != 0 and iy != 0:
			cross = cross * 181 / 256
		var turn := clampi(cross / maxi(1, mag), -16, 16)
		var c := _cos(turn)
		var s := _sin(turn)
		var nx := (kx * c - ky * s) / 4096
		ky = (kx * s + ky * c) / 4096
		kx = nx
	S[b + F_VX] = kx
	S[b + F_VY] = ky
	S[b + F_KBX] = 0
	S[b + F_KBY] = 0
	S[b + F_STATE_T] = 0
