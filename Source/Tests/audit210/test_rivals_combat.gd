extends "res://Tests/sim/sim_test.gd"
@warning_ignore_start("integer_division")
## 2.1 Rivals & Legacy, independent combat audit. Fighters are driven through step() with player inputs.
## Fixture writes only arrange spacing, meters, damage and deliberately adverse states.
## The 2.0 hit vectors below exist to measure ratios against the same victim in the same tick.
##
## Pass section names after "--" to run only those, or "all" to add the slow CPU sample. New fields are looked up by name, so the same file
## loads on the 2.0 tree, where the reworked sections are expected to fail.

const Arts = MatchSim.Arts
const Brain = preload("res://Scripts/ai/ai_brain.gd")
const SECTIONS := ["kyle_launch", "mark_life", "mark_bonus", "mark_owners", "mark_ends", "mason_values", "mason_blessing",
	"nolan", "heavenfall_miss", "heavenfall_core", "heavenfall_safety", "heavenfall_evade", "owen_guarantee", "owen_nerf", "tempest", "mirror_launch", "simultaneous",
	"pair_matrix", "slot_fairness", "rollback", "result_stats", "snapshot_rules", "peer_sync"]
const OPT_IN := ["rival_duels"]
const ALL := ["gavin", "logan", "kyle", "kaden", "isaiah", "noel", "nolan", "mason", "owen", "jonathan",
	"jovanni", "natalie", "annemarie", "younggeorge", "mastergeorge"]
const RIVALS := ["kaden", "jovanni", "jonathan"]
const PROTO := "res://Networking/protocol.gd"
const SESSION := "res://Networking/rollback_session.gd"

# [from, to, x, y, w, h, damage tenths, angle, base, growth, hitstun, group] as shipped in 2.0.0
const OLD_SPIN := [12, 19, -115, -179, 320, 150, 265, 32, 1060, 1380, 15, 0]
const OLD_PULSE := [0, 0, 0, 0, 0, 0, 120, 38, 650, 650, 20, 0]
const OLD_FOOTBALL := [0, 0, 0, 0, 0, 0, 250, 42, 1250, 1250, 18, 0]
const OLD_BURST := [114, 114, 0, 0, 0, 0, 185, 45, 1200, 1450, 18, 0]

var MARKS: int = C.F.get("MARKS", -1)
var MARK_FADE: int = C.Ev.get("MARK_FADE", -1)
var BLESSING: int = C.Ev.get("BLESSING", -1)
var EVADE: int = C.Ev.get("EVADE", -1)
var duels: Array[Dictionary] = []


func run() -> void:
	var only := OS.get_cmdline_user_args()
	for section: String in SECTIONS + OPT_IN:
		if only.has(section) or only.has("all") or (only.is_empty() and not OPT_IN.has(section)):
			printerr("-- ", section) # flushes the log, so a stall names its section
			var began := Time.get_ticks_msec()
			call(section)
			print("   %s took %d ms" % [section, Time.get_ticks_msec() - began])


# ---------------------------------------------------------------- helpers

func fight(ids: Array, opt: Dictionary = {}) -> MatchSim:
	var cfg := {"seed": 210, "arena": "dojo", "stocks": 5, "time": 0, "mode": "local", "weapons": false}
	cfg.merge(opt, true)
	var teams: Array = opt.get("teams", [])
	var players: Array = []
	for i in ids.size():
		players.append({"name": "Q%d" % i, "char": ids[i], "rarity": opt.get("rarity", "standard"), "team": teams[i] if i < teams.size() else 0,
			"gear": opt.get("gear", {}) if i == 0 else {}})
	cfg["players"] = players
	var sim := MatchSim.new()
	sim.setup(cfg, content.loadouts_for(cfg), content.arena(cfg.arena))
	tick(sim, {}, MatchSim.COUNTDOWN_TICKS)
	return sim


func tick(sim: MatchSim, held: Dictionary = {}, count: int = 1) -> void:
	var row := PackedInt32Array()
	row.resize(sim.n)
	for i: int in held:
		row[i] = held[i]
	for t in count:
		sim.step(row)


## Steps `count` ticks and returns every event as [tick from 1, type, fighter, x, y, a, b, c].
func watch(sim: MatchSim, count: int, held: Dictionary = {}) -> Array:
	var out: Array = []
	for t in count:
		tick(sim, held)
		for e: Array in sim.events:
			out.append([t + 1] + e)
	return out


func pick(log: Array, type: int, fighter: int = -99) -> Array:
	return log.filter(func(e: Array) -> bool: return type >= 0 and e[1] == type and (fighter == -99 or e[2] == fighter))


## A standing, controllable fighter, whatever happened to them before.
func calm(sim: MatchSim, i: int, x: int, facing: int, damage: int = 0) -> void:
	place(sim, i, x, facing, damage)
	put(sim, i, C.F.STATE, C.St.IDLE)
	put(sim, i, C.F.MOVE, -1)
	put(sim, i, C.F.GRAB_OTHER, -1)
	for f: int in [C.F.STATE_T, C.F.STATE_D, C.F.HITSTUN, C.F.HITLAG, C.F.FLAGS, C.F.INVULN, C.F.VX, C.F.VY, C.F.KBX, C.F.KBY,
			C.F.BUF_T, C.F.IN_PREV, C.F.WIND_T, C.F.SLOW_T, C.F.GRAB_IMM, C.F.COMBO, C.F.COMBO_T, C.F.CD_N, C.F.CD_S, C.F.CD_U, C.F.CD_D]:
		put(sim, i, f, 0)
	put(sim, i, C.F.STAMINA, int(sim.loadouts[i].stamina_max))


func ready_up(sim: MatchSim, i: int) -> void:
	put(sim, i, C.F.ULT_METER, C.ULT_MAX)
	put(sim, i, C.F.IN_PREV, 0)


## Caster is at age 0 afterwards.
func cast(sim: MatchSim, i: int, extra: int = 0) -> void:
	ready_up(sim, i)
	tick(sim, {i: C.IN_ULTIMATE | extra})


func duel(a: String, b: String, gap: int = 90, damage: int = 0, opt: Dictionary = {}) -> MatchSim:
	var sim := fight([a, b], opt)
	calm(sim, 0, 0, 1)
	calm(sim, 1, gap, -1, damage)
	return sim


func remaining(sim: MatchSim, victim: int, owner: int) -> int:
	if sim.has_method("mark_remaining"):
		return sim.call("mark_remaining", victim, owner)
	return int(g(sim, victim, C.F.MARK) == owner + 1) # 2.0: one visible mark without a duration


func unmark(sim: MatchSim, i: int) -> void:
	put(sim, i, C.F.MARK, 0)
	if MARKS >= 0:
		put(sim, i, MARKS, 0)


func ring(sim: MatchSim, age: int) -> int:
	if sim.has_method("heavenfall_radius"):
		return sim.call("heavenfall_radius", age)
	return MatchSim.HEAVENFALL_RADIUS if age == MatchSim.HEAVENFALL_LAND else 0


func rule(name: String, fallback: int) -> int:
	return int((MatchSim as GDScript).get_script_constant_map().get(name, fallback))


func power(sim: MatchSim, i: int) -> float:
	return Vector2(g(sim, i, C.F.KBX), g(sim, i, C.F.KBY)).length()


## Steps until `v` is hit. Returns the state just before that tick, or an empty array.
func before_hit(sim: MatchSim, v: int, limit: int, held: Dictionary = {}) -> PackedInt64Array:
	for t in limit:
		var saved := sim.save_state()
		tick(sim, held)
		if has_event(sim, C.Ev.HIT, v):
			return saved
	return PackedInt64Array()


## [new/old launch speed, new/old hitstun, new damage, old damage] of the hit that `v` just took.
func against_old(sim: MatchSim, a: int, v: int, saved: PackedInt64Array, old: Array, dir: int = 0) -> Array:
	var now := [power(sim, v), g(sim, v, C.F.HITSTUN), g(sim, v, C.F.DAMAGE)]
	var after := sim.save_state()
	var events: Array = sim.events # callers may be going through them right now
	sim.events = []
	sim.load_state(saved)
	var had := g(sim, v, C.F.DAMAGE)
	sim._damage(a, v, PackedInt64Array(old), 1000, MatchSim.ULT_HIT, dir)
	var out := [now[0] / maxf(1.0, power(sim, v)), float(now[1]) / maxi(1, g(sim, v, C.F.HITSTUN)), now[2] - had, g(sim, v, C.F.DAMAGE) - had]
	sim.load_state(after)
	sim.events = events
	return out


## A launch strong enough to cross any blast line, delivered by fighter `a`. Not a guaranteed throw.
func launch(sim: MatchSim, a: int, v: int, angle: int, dir: int) -> void:
	sim._damage(a, v, PackedInt64Array([0, 0, 0, 0, 0, 0, 60, angle, 90000, 0, 60, 0]), 1000, MatchSim.ULT_HIT, dir)


func fall(sim: MatchSim, i: int) -> Array:
	put(sim, i, C.F.LAST_HIT_T, 0)
	air(sim, i, 1500, -100)
	return watch(sim, 1)


## Falls, KO events and stocks have to agree, and nobody keeps a cast after a knockout.
func consistent(sim: MatchSim, log: Array, stocks: int) -> bool:
	for i in sim.n:
		var falls := pick(log, C.Ev.KO, i).size()
		if g(sim, i, C.F.FALLS) != falls or g(sim, i, C.F.STOCKS) != stocks - falls:
			return false
	return true


func revive(sim: MatchSim, i: int) -> void:
	var guard := 0
	while g(sim, i, C.F.STATE) in [C.St.KO, C.St.RESPAWN] and guard < 400:
		tick(sim, {i: C.IN_DOWN if g(sim, i, C.F.STATE) == C.St.RESPAWN and guard % 2 == 0 else 0})
		guard += 1


# ---------------------------------------------------------------- Kyle

func kyle_launch() -> void:
	var low := 9.0
	var high := 0.0
	var same_damage := true
	for id: String in ["noel", "owen", "jovanni", "gavin"]:
		for hurt: int in [0, 300]:
			var sim := duel("kyle", id, 90, hurt)
			cast(sim, 0)
			var saved := before_hit(sim, 1, 20)
			if saved.is_empty():
				check(false, "Holy Spin connects on " + id)
				continue
			var r := against_old(sim, 0, 1, saved, OLD_SPIN)
			low = minf(low, r[0])
			high = maxf(high, r[0])
			same_damage = same_damage and r[2] == r[3]
	check(low >= 1.28 and high <= 1.42, "Holy Spin launches 30-40%% harder than 2.0 (%.2f to %.2f)" % [low, high])
	check(same_damage, "its damage is unchanged")
	# A legitimate knockout threat, but not from zero.
	var kos := {}
	for hurt: int in [0, 1200]:
		var sim := duel("kyle", "noel", 90, hurt)
		cast(sim, 0)
		kos[hurt] = pick(watch(sim, 150), C.Ev.KO, 1).size()
	check(kos == {0: 0, 1200: 1}, "it knocks out at 120%% and not at 0%% %s" % [kos])


## One attack from slot 0 on a standing slot 1: [damage of the first hit, MARK_USED events before or with it].
func swing(sim: MatchSim, from: PackedInt64Array, bits: int, a: int = 0, v: int = 1, gap: int = 55) -> Array:
	sim.load_state(from)
	calm(sim, a, 0, 1)
	calm(sim, v, gap, -1)
	var used: Array = []
	for t in 120:
		var held := bits if t == 0 else 0
		if bits == C.IN_GRAB and t == 14:
			held = C.IN_RIGHT
		tick(sim, {a: held})
		for e: Array in sim.events:
			if e[0] == C.Ev.MARK_USED and e[1] == v:
				used.append(e)
			if e[0] == C.Ev.HIT and e[1] == v and e[4] == a:
				return [e[5], used]
	return [0, used]


func boosted(sim: MatchSim, from: PackedInt64Array, bits: int, a: int = 0, v: int = 1, gap: int = 55) -> Array:
	var with_mark := swing(sim, from, bits, a, v, gap)
	sim.load_state(from)
	unmark(sim, v)
	var plain := swing(sim, sim.save_state(), bits, a, v, gap)
	return [plain[0], with_mark[0], with_mark[1].size()]


func is_half_more(r: Array) -> bool:
	return r[0] > 0 and r[1] == r[0] * 3 / 2 and r[2] == 1


func mark_life() -> void:
	# The kick itself takes the first stock. Nothing is staged until the opponent is back.
	var sim := duel("kyle", "noel", 90, 2500)
	cast(sim, 0)
	var log := watch(sim, 43)
	var marks := pick(log, C.Ev.MARK, 1)
	check(marks.size() == 1 and marks[0][5] == 0 and remaining(sim, 1, 0) == 2, "a landed Holy Spin marks for two knockouts")
	log += watch(sim, 100)
	var fades := pick(log, MARK_FADE, 1)
	check(pick(log, C.Ev.KO, 1).size() == 1 and g(sim, 0, C.F.KOS) == 1, "the kick knocks out")
	check(remaining(sim, 1, 0) == 1 and g(sim, 1, C.F.MARK) == 1 and fades.size() == 1 and fades[0].slice(5, 7) == [0, 1],
		"that knockout counts towards the two")
	revive(sim, 1)
	check(g(sim, 1, C.F.STOCKS) == 4 and g(sim, 1, C.F.MARK) == 1 and remaining(sim, 1, 0) == 1, "the Bible is back after the respawn")
	var second := sim.save_state()
	var r := boosted(sim, second, C.IN_LIGHT)
	check(is_half_more(r), "and still gives 50%% (%d to %d tenths)" % [r[0], r[1]])
	sim.load_state(second)
	log = fall(sim, 1)
	fades = pick(log, MARK_FADE, 1)
	check(remaining(sim, 1, 0) == 0 and g(sim, 1, C.F.MARK) == 0 and fades.size() == 1 and fades[0].slice(5, 7) == [0, 0],
		"the second knockout ends it, credited or not")
	revive(sim, 1)
	r = boosted(sim, sim.save_state(), C.IN_LIGHT)
	check(r[0] > 0 and r[0] == r[1] and r[2] == 0, "the third life takes normal damage")
	log = fall(sim, 1)
	check(pick(log, MARK_FADE).is_empty() and g(sim, 1, C.F.STOCKS) == 2, "later knockouts have nothing left to count")

	# Refresh, in every remaining state, never a stronger bonus.
	for used_up: int in [0, 1]:
		sim = duel("kyle", "noel")
		cast(sim, 0)
		tick(sim, {}, 43)
		if used_up:
			fall(sim, 1)
			revive(sim, 1)
		calm(sim, 0, 0, 1)
		calm(sim, 1, 90, -1)
		cast(sim, 0)
		tick(sim, {}, 43)
		check(remaining(sim, 1, 0) == 2, "another spin refreshes a mark with %d left to 2" % (2 - used_up))
		r = boosted(sim, sim.save_state(), C.IN_LIGHT)
		check(is_half_more(r), "and does not stack (%d to %d)" % [r[0], r[1]])


func mark_bonus() -> void:
	var sim := duel("kyle", "noel")
	cast(sim, 0)
	tick(sim, {}, 43)
	var marked := sim.save_state()
	var kinds := {"light": C.IN_LIGHT, "heavy": C.IN_HEAVY, "side heavy": C.IN_HEAVY | C.IN_RIGHT, "low": C.IN_LIGHT | C.IN_DOWN,
		"special": C.IN_SPECIAL, "side special": C.IN_SPECIAL | C.IN_RIGHT, "throw": C.IN_GRAB, "ultimate": C.IN_ULTIMATE}
	for kind: String in kinds:
		sim.load_state(marked)
		if kind == "ultimate":
			put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
		var r := boosted(sim, sim.save_state(), kinds[kind], 0, 1, 230 if kind == "side special" else 55)
		check(is_half_more(r), "%s: exactly 50%% more (%d to %d)" % [kind, r[0], r[1]])
	# Armed strikes and arrows are Kyle's hits too.
	for weapon: String in ["", "short_bow", "longbow"]:
		sim = duel("kyle", "noel", 90, 0, {"weapons": true, "gear": {"weapon": weapon} if weapon else {}})
		sim._equip(0, 1)
		cast(sim, 0)
		tick(sim, {}, 43)
		var gap := 260 if weapon else 60
		var r := boosted(sim, sim.save_state(), C.IN_LIGHT | (C.IN_RIGHT if weapon else 0), 0, 1, gap)
		check(is_half_more(r) and g(sim, 0, C.F.WEAPON) == 1 and (weapon == "" or sim.loadouts[0].weapon.kind == weapon),
			"%s: 50%% more as well (%d to %d)" % [sim.loadouts[0].weapon.kind, r[0], r[1]])
	sim = duel("kyle", "noel")
	# Eight hits in a row, all of them.
	sim.load_state(marked)
	var hits: Array = []
	for k in 8:
		var r := swing(sim, sim.save_state(), C.IN_LIGHT)
		hits.append([r[0], r[1].size()])
	check(hits.all(func(h: Array) -> bool: return h == hits[0] and h[1] == 1) and remaining(sim, 1, 0) == 2, "eight hits in a row are all boosted %s" % [hits])
	# Rarity and defence stay ordinary factors.
	for id: String in ["mason", "owen", "natalie"]:
		sim = duel("kyle", id, 90, 0, {"rarity": "rare"})
		cast(sim, 0)
		tick(sim, {}, 43)
		if id == "mason":
			calm(sim, 1, 500, -1)
			cast(sim, 1)
			tick(sim, {}, 31)
		var r := boosted(sim, sim.save_state(), C.IN_HEAVY)
		check(is_half_more(r), "%s%s: 50%% on top of their own defence (%d to %d)" % [id, " with Holy Rosary" if id == "mason" else "", r[0], r[1]])
	# Blocked and dodged attacks do nothing to it.
	sim = duel("kyle", "noel")
	cast(sim, 0)
	tick(sim, {}, 43)
	calm(sim, 0, 0, 1)
	calm(sim, 1, 55, -1)
	tick(sim, {1: C.IN_BLOCK}, 5)
	var log := watch(sim, 20, {0: C.IN_LIGHT, 1: C.IN_BLOCK})
	check(pick(log, C.Ev.BLOCKED, 1).size() == 1 and pick(log, C.Ev.MARK_USED).is_empty() and g(sim, 1, C.F.DAMAGE) == 0 and remaining(sim, 1, 0) == 2,
		"a guard neither takes bonus damage nor touches the mark")
	sim = duel("kyle", "noel")
	tick(sim, {1: C.IN_BLOCK}, 5)
	ready_up(sim, 0)
	log = watch(sim, 43, {0: C.IN_ULTIMATE, 1: C.IN_BLOCK})
	check(pick(log, C.Ev.BLOCKED, 1).size() == 1 and remaining(sim, 1, 0) == 0 and g(sim, 1, C.F.MARK) == 0, "a blocked Holy Spin does not mark")


func mark_owners() -> void:
	# Slots 1 and 3 are different Kyles, slot 4 is on the first one's team.
	var sim := fight(["noel", "kyle", "mason", "kyle", "owen"], {"teams": [0, 1, 0, 2, 1]})
	for i in 5:
		calm(sim, i, [0, -80, 80, 500, -140][i], 1 if i != 0 else -1)
	cast(sim, 1)
	tick(sim, {}, 43)
	check(remaining(sim, 0, 1) == 2 and remaining(sim, 2, 1) == 2 and remaining(sim, 4, 1) == 0 and remaining(sim, 3, 1) == 0,
		"one spin marks both opponents and spares the ally")
	calm(sim, 2, 560, -1)
	fall(sim, 0)
	revive(sim, 0)
	check(remaining(sim, 0, 1) == 1 and remaining(sim, 2, 1) == 2 and g(sim, 2, C.F.FALLS) == 0, "each target counts its own knockouts")
	calm(sim, 0, 0, -1)
	calm(sim, 1, -500, 1)
	calm(sim, 2, 560, -1)
	calm(sim, 3, -80, 1)
	calm(sim, 4, -560, 1)
	cast(sim, 3)
	tick(sim, {}, 43)
	check(remaining(sim, 0, 3) == 2 and remaining(sim, 0, 1) == 1, "a second Kyle starts his own count and leaves the first alone (%d and %d)" % [remaining(sim, 0, 3), remaining(sim, 0, 1)])
	calm(sim, 2, 600, -1)
	calm(sim, 4, -600, 1)
	var both := sim.save_state()
	for owner: int in [1, 3]:
		sim.load_state(both)
		calm(sim, 4 - owner, 400, -1)
		var r := boosted(sim, sim.save_state(), C.IN_LIGHT, owner, 0)
		check(is_half_more(r), "Kyle in slot %d gets 50%% and not both bonuses (%d to %d)" % [owner, r[0], r[1]])
	sim.load_state(both)
	calm(sim, 1, 400, -1)
	calm(sim, 3, 440, -1)
	var other := boosted(sim, sim.save_state(), C.IN_LIGHT, 2, 0)
	check(other[0] > 0 and other[0] == other[1] and other[2] == 0, "nobody else benefits")
	sim.load_state(both)
	var log := fall(sim, 0)
	var fades := pick(log, MARK_FADE, 0).map(func(e: Array) -> Array: return e.slice(5, 7))
	fades.sort()
	check(remaining(sim, 0, 1) == 0 and remaining(sim, 0, 3) == 1 and g(sim, 0, C.F.MARK) == 4 and fades == [[1, 0], [3, 1]],
		"one knockout ends the older mark only, and the visible Bible belongs to the other %s" % [fades])
	fall(sim, 1)
	check(remaining(sim, 2, 1) == 2, "Kyle losing a stock keeps his marks")
	revive(sim, 1)
	put(sim, 1, C.F.STOCKS, 1)
	fall(sim, 1)
	check(remaining(sim, 2, 1) == 0 and g(sim, 2, C.F.MARK) == 0 and remaining(sim, 0, 3) == 1, "Kyle leaving the match takes only his own marks along")
	# Two Kyles against each other in the same tick.
	sim = duel("kyle", "kyle")
	ready_up(sim, 0)
	ready_up(sim, 1)
	log = watch(sim, 60, {0: C.IN_ULTIMATE, 1: C.IN_ULTIMATE})
	check(remaining(sim, 0, 1) == remaining(sim, 1, 0) and remaining(sim, 0, 0) == 0 and remaining(sim, 1, 1) == 0
		and g(sim, 0, C.F.DAMAGE) == g(sim, 1, C.F.DAMAGE), "a mirror match treats both Kyles alike")


func mark_ends() -> void:
	for ending: String in ["last stock", "time", "kyle eliminated"]:
		var sim := duel("kyle", "noel", 90, 0, {"stocks": 2, "time": 60})
		cast(sim, 0)
		tick(sim, {}, 43)
		check(remaining(sim, 1, 0) == 2, "marked before the end by " + ending)
		match ending:
			"last stock":
				put(sim, 1, C.F.STOCKS, 1)
				fall(sim, 1)
			"time":
				put(sim, 1, C.F.STOCKS, 1)
				sim.S[C.H.TIME_LEFT] = 1
				tick(sim, {}, 2)
			"kyle eliminated":
				put(sim, 0, C.F.STOCKS, 1)
				fall(sim, 0)
		check(sim.S[C.H.PHASE] == C.Ph.GAME_SET and g(sim, 1, C.F.MARK) == 0 and remaining(sim, 1, 0) == 0 and (MARKS < 0 or g(sim, 1, MARKS) == 0),
			"the match ending by %s clears the mark" % ending)
		sim.setup(sim.cfg, sim.loadouts, sim.arena)
		check(g(sim, 1, C.F.MARK) == 0 and remaining(sim, 1, 0) == 0, "and a rematch starts without it")
	# An eliminated opponent in a longer match.
	var sim := fight(["kyle", "noel", "owen"], {"stocks": 1})
	for i in 3:
		calm(sim, i, [0, 90, 560][i], 1 if i == 0 else -1)
	cast(sim, 0)
	tick(sim, {}, 43)
	fall(sim, 1)
	check(sim.S[C.H.PHASE] == C.Ph.FIGHT and g(sim, 1, C.F.MARK) == 0 and remaining(sim, 1, 0) == 0, "no Bible stays with somebody who is out")
	# Training never takes a stock. The knockouts still count.
	sim = duel("kyle", "noel", 90, 0, {"mode": "training"})
	cast(sim, 0)
	tick(sim, {}, 43)
	var left: Array = [remaining(sim, 1, 0)]
	for k in 2:
		fall(sim, 1)
		left.append(remaining(sim, 1, 0))
		revive(sim, 1)
	check(left == [2, 1, 0], "training counts two knockouts as well %s" % [left])


# ---------------------------------------------------------------- Mason

func mason_values() -> void:
	for hurt: int in [900, 200]:
		var sim := duel("mason", "noel", 500)
		put(sim, 0, C.F.DAMAGE, hurt)
		cast(sim, 0)
		check(g(sim, 0, C.F.DAMAGE) == maxi(0, hurt - 350), "Holy Rosary heals 35 points from %d%%, never below zero (%d)" % [hurt / 10, g(sim, 0, C.F.DAMAGE)])
	var sim := duel("mason", "noel", 500)
	cast(sim, 0)
	check(g(sim, 0, C.F.ULT_T) == 1080 and sim.resistance_pct(0) == 55 and sim.resistance_pct(0, true) == 60 and sim.movement_pct(0) == 115,
		"18 s, 45%% damage and 40%% launch resistance, 15%% speed (%d, %d, %d, %d)" % [g(sim, 0, C.F.ULT_T), sim.resistance_pct(0), sim.resistance_pct(0, true), sim.movement_pct(0)])
	tick(sim, {}, 1079)
	var last := [g(sim, 0, C.F.ULT_T), sim.resistance_pct(0), sim.movement_pct(0)]
	tick(sim)
	check(last == [1, 55, 115] and g(sim, 0, C.F.ULT_T) == 0 and sim.resistance_pct(0) == 100 and sim.resistance_pct(0, true) == 100 and sim.movement_pct(0) == 100,
		"protection holds through its last tick and then ends %s" % [last])
	# What it does to a real hit and a real run.
	var got: Array = []
	for protected_: bool in [false, true]:
		sim = duel("mason", "owen", 500)
		if protected_:
			cast(sim, 0)
			tick(sim, {}, 31)
		calm(sim, 0, 0, 1)
		calm(sim, 1, 60, -1)
		tick(sim, {1: C.IN_HEAVY})
		before_hit(sim, 0, 60)
		var row := [g(sim, 0, C.F.DAMAGE)]
		calm(sim, 0, 0, 1)
		calm(sim, 1, 500, -1)
		launch(sim, 1, 0, 40, -1)
		var hard := power(sim, 0)
		calm(sim, 0, -300, 1)
		tick(sim, {0: C.IN_RIGHT}, 25)
		got.append(row + [hard, g(sim, 0, C.F.VX)])
	check(got[0][0] > 0 and got[1][0] == got[0][0] * 55 / 100, "a heavy takes %d instead of %d" % [got[1][0], got[0][0]])
	check(got[1][2] == got[0][2] * 115 / 100 or absi(got[1][2] - got[0][2] * 115 / 100) <= 2, "he runs 15%% faster (%d, %d)" % [got[0][2], got[1][2]])
	check(content.character("mason").stats.values().max() <= 5, "Mason has no six-star statistic")


func mason_blessing() -> void:
	# angle, side to launch to, expected blast side
	for way: Array in [[5, 1, 1], [5, -1, 0], [90, 1, 2]]:
		var plain := duel("mason", "noel", 500, 0)
		launch(plain, 1, 0, way[0], way[1])
		var control := _decided(plain, 0)
		var sim := duel("mason", "noel", 500, 0)
		cast(sim, 0)
		tick(sim, {}, 31)
		calm(sim, 0, 0, 1)
		var armed := g(sim, 0, C.F.ULT_AUX)
		launch(sim, 1, 0, way[0], way[1])
		var log := _decided(sim, 0)
		var saves := pick(log, BLESSING, 0)
		check(armed == 1 and pick(control, C.Ev.KO, 0).size() == 1 and pick(log, C.Ev.KO, 0).is_empty() and saves.size() == 1
			and saves[0][5] == way[2] and g(sim, 0, C.F.ULT_AUX) == 0 and g(sim, 0, C.F.STOCKS) == 5,
			"a launch that kills an ordinary Mason over side %d is stopped once" % way[2])
		check(g(sim, 0, C.F.ULT_T) > 0 and sim.resistance_pct(0) == 55, "his other protection carries on")
		calm(sim, 0, 0, 1)
		launch(sim, 1, 0, way[0], way[1])
		log = _decided(sim, 0)
		check(pick(log, C.Ev.KO, 0).size() == 1 and pick(log, BLESSING).is_empty() and g(sim, 0, C.F.KOS) == 0 and g(sim, 1, C.F.KOS) == 1,
			"the second one is a normal, credited knockout")
	# Saved is not safe: he is hittable at once and has to come back himself.
	var sim := duel("mason", "noel", 500)
	cast(sim, 0)
	tick(sim, {}, 31)
	calm(sim, 0, 0, 1)
	launch(sim, 1, 0, 5, 1)
	var guard := 0
	while not (BLESSING >= 0 and has_event(sim, BLESSING, 0)) and guard < 90:
		tick(sim)
		guard += 1
	var saved := sim.save_state()
	check(guard < 90 and g(sim, 0, C.F.INVULN) == 0 and sim._can_hit(C.H.SIZE + C.F.SIZE, 0, C.H.SIZE), "no invincibility comes with it")
	var idle := watch(sim, 240)
	sim.load_state(saved)
	var back := _come_home(sim, 0, 300)
	check(pick(idle, C.Ev.KO, 0).size() == 1 and back and g(sim, 0, C.F.FALLS) == 0, "doing nothing still loses the stock, recovering saves it (back %s)" % back)
	# What must not spend it.
	sim = duel("mason", "noel", 500)
	cast(sim, 0)
	tick(sim, {}, 31)
	air(sim, 0, 900, 700)
	var log := watch(sim, 3)
	check(pick(log, C.Ev.KO, 0).size() == 1 and pick(log, BLESSING).is_empty(), "falling off the stage is not a launch")
	sim = duel("mason", "noel", 500)
	cast(sim, 0)
	tick(sim, {}, 1080)
	launch(sim, 1, 0, 5, 1)
	check(pick(watch(sim, 90), C.Ev.KO, 0).size() == 1, "an expired Rosary saves nobody")
	calm(sim, 0, 0, 1)
	revive(sim, 0)
	calm(sim, 0, 0, 1)
	cast(sim, 0)
	check(g(sim, 0, C.F.ULT_AUX) == 1 and g(sim, 0, C.F.ULT_T) == 1080, "the next Rosary brings a new blessing")
	# The ally in his circle keeps the smaller guard only.
	sim = fight(["mason", "noel", "owen"], {"teams": [1, 1, 2]})
	for i in 3:
		calm(sim, i, [0, 100, 560][i], 1)
	cast(sim, 0)
	launch(sim, 2, 1, 5, 1)
	check(g(sim, 1, C.F.GUARD_T) > 0 and pick(watch(sim, 90), C.Ev.KO, 1).size() == 1, "allies are guarded, not blessed")


## Events up to and including the tick that decides a launch: rescued, knocked out, or neither within 90 ticks.
func _decided(sim: MatchSim, v: int) -> Array:
	var log: Array = []
	for t in 90:
		log += watch(sim, 1)
		if has_event(sim, C.Ev.KO, v) or (BLESSING >= 0 and has_event(sim, BLESSING, v)):
			break
	return log


## Steers back like a player: towards the stage, double jump, then the upward special.
func _come_home(sim: MatchSim, i: int, limit: int) -> bool:
	for t in limit:
		if g(sim, i, C.F.STATE) in [C.St.KO, C.St.RESPAWN]:
			return false
		if g(sim, i, C.F.GROUNDED) == 1:
			return true
		var bits := 0
		if g(sim, i, C.F.STATE) == C.St.LEDGE:
			bits = C.IN_UP if t % 2 else 0
		else:
			bits = C.IN_LEFT if g(sim, i, C.F.X) > 0 else C.IN_RIGHT
			if g(sim, i, C.F.VY) > 0 and t % 2 == 0:
				if g(sim, i, C.F.JUMPS_LEFT) > 0:
					bits |= C.IN_JUMP
				elif g(sim, i, C.F.Y) > 60 * C.SUB:
					bits |= C.IN_UP | C.IN_SPECIAL
		tick(sim, {i: bits})
	return false


# ---------------------------------------------------------------- Nolan

func nolan() -> void:
	var sim := fight(["nolan", "noel", "owen", "kyle", "gavin"], {"teams": [1, 0, 0, 1, 0]})
	for i in 5:
		calm(sim, i, [0, 549, -551, 100, -300][i], 1 if i % 2 else -1)
	cast(sim, 0)
	var early := watch(sim, 29)
	var before := [sim.movement_pct(0), sim.attack_pct(0), pick(early, C.Ev.HIT).size()]
	var saved := sim.save_state()
	tick(sim)
	check(before == [100, 100, 0] and has_event(sim, C.Ev.ULT_IMPACT, 0), "the pulse and his own boost wait for age 30 %s" % [before])
	check(g(sim, 1, C.F.SLOW_T) == 600 and g(sim, 4, C.F.SLOW_T) == 600 and g(sim, 2, C.F.SLOW_T) == 0 and g(sim, 3, C.F.SLOW_T) == 0,
		"550 px reach, ten seconds of slow, allies spared (%d, %d, %d, %d)" % [g(sim, 1, C.F.SLOW_T), g(sim, 4, C.F.SLOW_T), g(sim, 2, C.F.SLOW_T), g(sim, 3, C.F.SLOW_T)])
	var r := against_old(sim, 0, 4, saved, OLD_PULSE)
	check(r[0] > 1.1 and r[0] < 1.8 and r[1] > 1.0, "it launches %.2f times and staggers %.2f times as much as 2.0" % [r[0], r[1]])
	check(sim.movement_pct(0) == 120 and sim.attack_pct(0) == 115 and sim.attack_pct(1) == 75, "faster himself, slower opponents (%d, %d, %d)" % [sim.movement_pct(0), sim.attack_pct(0), sim.attack_pct(1)])
	for i in range(1, 5):
		calm(sim, i, 500 + i * 20, -1)
	put(sim, 1, C.F.SLOW_T, 600)
	tick(sim, {}, 599)
	var last := [sim.movement_pct(0), sim.attack_pct(0), sim.attack_pct(1), g(sim, 0, C.F.ULT_T), g(sim, 1, C.F.SLOW_T)]
	tick(sim)
	check(last == [120, 115, 75, 1, 1] and sim.movement_pct(0) == 100 and sim.attack_pct(0) == 100 and sim.attack_pct(1) == 100 and g(sim, 0, C.F.ULT_T) == 0,
		"both sides end together at age 630 %s" % [last])
	# The numbers reach real attacks, in ticks.
	var ticks := {}
	for who: String in ["plain", "boosted", "slowed"]:
		sim = duel("nolan", "noel", 500)
		if who == "boosted":
			cast(sim, 0)
			tick(sim, {}, 45)
		calm(sim, 0, 0, 1)
		calm(sim, 1, 50, -1)
		if who == "slowed":
			put(sim, 0, C.F.SLOW_T, 300)
		ticks[who] = 0
		var hits := 0
		for t in 400:
			tick(sim, {0: C.IN_HEAVY if t % 2 == 0 else 0})
			calm(sim, 1, g(sim, 0, C.F.X) / C.SUB + 50, -1)
			hits += int(has_event(sim, C.Ev.HIT, 1))
			if hits == 4:
				ticks[who] = t
				break
	check(ticks.boosted > 0 and ticks.boosted < ticks.plain and ticks.plain < ticks.slowed, "four heavies take %s ticks" % [ticks])
	check(content.character("nolan").stats.values().max() <= 5, "Nolan has no six-star statistic")


# ---------------------------------------------------------------- Kaden

func heavenfall_miss() -> void:
	# Nobody within the core. Opponents stand on both sides at four distances, one just outside.
	var sim := fight(["kaden", "noel", "owen", "gavin", "logan", "kyle"], {"arena": "summit"})
	var spots := [0, 200, -330, 480, -600, 655]
	for i in 6:
		calm(sim, i, spots[i], -signi(spots[i]) if i else 1)
	cast(sim, 0)
	var log: Array = []
	var x := 0
	for age in range(1, 80):
		# The approach is not the subject here. Keep him over the middle.
		if age < MatchSim.HEAVENFALL_LAND:
			put(sim, 0, C.F.ULT_X, 0)
			put(sim, 0, C.F.X, 0)
		log += watch(sim, 1).map(func(e: Array) -> Array: return [age] + e.slice(1))
		if age == MatchSim.HEAVENFALL_LAND:
			x = g(sim, 0, C.F.X) / C.SUB
	var impacts := pick(log, C.Ev.ULT_IMPACT, 0)
	check(impacts.size() == 1 and impacts[0][0] == 56 and g(sim, 0, C.F.FALLS) == 0, "a missed dive lands at 56 with one impact, at %d px" % x)
	var reached: Array = []
	var single := true
	for i in range(1, 6):
		var hits := pick(log, C.Ev.HIT, i)
		single = single and hits.size() == 1
		reached.append(hits[0][0] if hits.size() == 1 else -1)
	check(single, "the aftershock still hits every opponent, exactly once each (ages %s)" % [reached])
	check(reached[0] >= 56 and reached[0] < reached[2] and reached[1] <= reached[3] and reached[4] <= 68 and reached[4] > reached[0], "nearer ones first, all within 56 to 68")
	var outward := true
	var damage: Array = []
	for i in range(1, 6):
		outward = outward and signi(g(sim, i, C.F.X) - x * C.SUB) == signi(spots[i])
		damage.append(g(sim, i, C.F.DMG_TAKEN))
	check(outward, "it throws outward on both sides")
	check(damage.min() >= 100, "splash damage is substantial even at the edge %s" % [damage])
	# The ring itself.
	var radii: Array = []
	for age in range(56, 69):
		radii.append(ring(sim, age) / C.SUB)
	var grows := true
	for k in range(1, radii.size()):
		grows = grows and radii[k] >= radii[k - 1]
	check(grows and radii[0] > 0 and radii[0] < 680 and radii[-1] == 680, "the ring grows to 680 px %s" % [radii])
	check(ring(sim, 55) == 0 and rule("HEAVENFALL_CORE", 0) == 135 * C.SUB, "nothing before the landing, 135 px core")
	# Whoever arrives behind the front is not hit by it.
	sim = duel("kaden", "noel", 600, 0, {"arena": "summit"})
	place(sim, 1, 640, -1)
	cast(sim, 0)
	for age in range(1, 63):
		put(sim, 0, C.F.ULT_X, 0)
		put(sim, 0, C.F.X, 0)
		tick(sim)
	calm(sim, 1, 60, -1)
	check(pick(watch(sim, 12), C.Ev.HIT, 1).is_empty(), "the ring is a front and not a field")


func heavenfall_core() -> void:
	# Direct hit against everybody at 100 percent.
	var survivors: Array = []
	var multiple: Array = []
	for id: String in ALL:
		if id in ["kaden", "mastergeorge"]:
			continue
		var sim := duel("kaden", id, 50, 1000)
		cast(sim, 0)
		var log := watch(sim, 230)
		if pick(log, C.Ev.KO, 1).size() != 1:
			survivors.append(id)
		if pick(log, C.Ev.HIT, 1).size() != 1 or pick(log, C.Ev.KO, 1).size() > 1 or g(sim, 0, C.F.KOS) > 1 or not consistent(sim, log, 5):
			multiple.append(id)
	check(survivors.is_empty(), "a direct hit at 100%% knocks out every ordinary fighter (survived: %s)" % [survivors])
	check(multiple.is_empty(), "as one hit and one credited knockout (wrong: %s)" % [multiple])
	# Direct against splash.
	var rows: Array = []
	for gap: int in [40, 300, 600]:
		var sim := duel("kaden", "noel", gap, 0, {"arena": "summit"})
		cast(sim, 0)
		for age in range(1, 72):
			if age < MatchSim.HEAVENFALL_LAND:
				put(sim, 0, C.F.ULT_X, 0)
				put(sim, 0, C.F.X, 0)
			tick(sim)
			if has_event(sim, C.Ev.HIT, 1):
				rows.append([g(sim, 1, C.F.DMG_TAKEN), roundi(power(sim, 1) / C.SUB * 60)])
				break
	check(rows.size() == 3 and rows[0][0] > rows[1][0] and rows[1][0] >= rows[2][0] and rows[0][1] > rows[1][1] and rows[1][1] > rows[2][1],
		"centre beats splash in damage and launch %s" % [rows])
	# The same impact on several opponents standing together.
	var sim := fight(["kaden", "noel", "owen", "gavin"])
	for i in 4:
		calm(sim, i, [0, 30, 60, 90][i], 1 if i == 0 else -1, 0 if i == 0 else 1500)
	cast(sim, 0)
	var log := watch(sim, 230)
	check([1, 2, 3].all(func(i: int) -> bool: return pick(log, C.Ev.KO, i).size() == 1 and pick(log, C.Ev.HIT, i).size() == 1) and g(sim, 0, C.F.KOS) == 3,
		"three in the core are three knockouts, no more (%d)" % g(sim, 0, C.F.KOS))


func heavenfall_safety() -> void:
	# From every floor of every arena, from its middle and both ends, holding each direction all the way.
	var worst: Array = []
	var casts := 0
	for arena: String in content.arena_ids():
		var info: Dictionary = content.arena(arena)
		for s: Array in info.solids + info.platforms:
			for spot: int in [int(s[0]) + 6, int(s[0]) + int(s[2]) / 2, int(s[0]) + int(s[2]) - 6]:
				for held: int in [0, C.IN_LEFT, C.IN_RIGHT]:
					var sim := duel("kaden", "noel", 0, 0, {"arena": arena})
					calm(sim, 0, spot, 1)
					put(sim, 0, C.F.Y, int(s[1]) * C.SUB)
					put(sim, 0, C.F.PLATFORM, sim._platform_at(g(sim, 0, C.F.X), g(sim, 0, C.F.Y)))
					# Steered casts are unassisted, the others lean towards somebody hanging over the nearer edge.
					if held:
						put(sim, 1, C.F.INVULN, 9999)
					air(sim, 1, spot + (-300 if spot < 0 else 300), int(s[1]) - 200)
					cast(sim, 0)
					if g(sim, 0, C.F.ULT_T) == 0:
						continue
					casts += 1
					var top := 0
					for age in range(1, 80):
						tick(sim, {0: held})
						top = mini(top, g(sim, 0, C.F.Y) - int(sim.loadouts[0].height) / 2)
						if age == MatchSim.HEAVENFALL_LAND and (g(sim, 0, C.F.GROUNDED) != 1 or not sim._surface(g(sim, 0, C.F.X), g(sim, 0, C.F.Y))):
							worst.append([arena, spot, held, "not on a floor"])
					if g(sim, 0, C.F.FALLS) != 0 or top <= int(info.blast[1]) * C.SUB:
						worst.append([arena, spot, held, "blast line"])
	check(casts > 100 and worst.is_empty(), "%d casts from every floor and edge never cost Kaden a stock %s" % [casts, worst.slice(0, 4)])
	# He cannot be hit on the way, and can be punished afterwards.
	var sim := duel("kaden", "noel", 60)
	cast(sim, 0)
	put(sim, 1, C.F.INVULN, 9999)
	var hurt_early := false
	for age in range(1, 57):
		tick(sim)
		hurt_early = hurt_early or sim._can_hit(C.H.SIZE + C.F.SIZE, 0, C.H.SIZE)
	var open := -1
	for age in range(57, 80):
		tick(sim)
		if sim._can_hit(C.H.SIZE + C.F.SIZE, 0, C.H.SIZE):
			open = age
			break
	check(not hurt_early and open > 56 and open < 78, "protected until he lands, punishable from age %d" % open)


func heavenfall_evade() -> void:
	# Assistance leans towards somebody near, only so far, and the player can lean too.
	var land := {}
	for key: String in ["alone", "near", "far", "left", "right"]:
		var sim := duel("kaden", "noel", 0, 0, {"arena": "summit"})
		calm(sim, 0, 0, 1)
		calm(sim, 1, {"near": 250, "far": 640}.get(key, -650), -1)
		if not key in ["near", "far"]:
			put(sim, 1, C.F.INVULN, 9999) # assistance ignores somebody it could not hit
		cast(sim, 0)
		tick(sim, {0: {"left": C.IN_LEFT, "right": C.IN_RIGHT}.get(key, 0)}, 56)
		land[key] = g(sim, 0, C.F.X) / C.SUB
	check(land.near > 0 and land.near <= 260, "it leans towards an opponent 250 px away %s" % [land])
	check(absi(land.far) < 505 and land.left < land.alone and land.right > land.alone, "within limits, and the player steers it %s" % [land])
	# The marker is honest: once the dive has begun it stops following, and running clears the core.
	var sim := duel("kaden", "noel", 60, 0, {"arena": "summit"})
	cast(sim, 0)
	tick(sim, {}, 20)
	var shown := g(sim, 0, C.F.ULT_X)
	check(shown != 0 or g(sim, 0, C.F.ULT_Y) == 0, "a landing point is shown from the start (%d px)" % (shown / C.SUB))
	var core := rule("HEAVENFALL_CORE", 135 * C.SUB)
	var clear: Array = []
	for id: String in ["noel", "owen", "gavin", "jonathan"]:
		sim = duel("kaden", id, 60, 0, {"arena": "summit"})
		cast(sim, 0)
		tick(sim, {}, 24)
		tick(sim, {1: C.IN_RIGHT}, 31)
		clear.append((g(sim, 1, C.F.X) - g(sim, 0, C.F.ULT_X)) / C.SUB)
	check(clear.min() * C.SUB > core, "running from age 25 leaves the core in time %s px" % [clear])
	for id: String in ["noel", "owen"]:
		var dodged := false
		for start in range(44, 57):
			sim = duel("kaden", id, 40, 0, {"arena": "summit"})
			cast(sim, 0)
			tick(sim, {}, start)
			tick(sim, {1: C.IN_DODGE})
			dodged = dodged or pick(watch(sim, 24), C.Ev.HIT, 1).is_empty()
		check(dodged, "%s can dodge the landing on the spot" % id)
	sim = duel("kaden", "noel", 40)
	cast(sim, 0)
	var log := watch(sim, 79, {1: C.IN_BLOCK})
	check(pick(log, C.Ev.HIT, 1).is_empty() and pick(log, C.Ev.BLOCKED, 1).size() == 1, "and it can be blocked, once")


# ---------------------------------------------------------------- Owen

func owen_guarantee() -> void:
	var wrong: Array = []
	for id: String in ALL:
		for facing: int in [-1, 1]:
			var sim := fight(["owen", id] if facing > 0 else [id, "owen"], {"stocks": 5})
			var o := 0 if facing > 0 else 1
			calm(sim, o, 0, facing)
			calm(sim, 1 - o, facing * 130, -facing)
			cast(sim, o)
			var log := watch(sim, 230)
			if pick(log, C.Ev.KO, 1 - o).size() != 1 or pick(log, C.Ev.THROW, o).size() != 1 or g(sim, o, C.F.KOS) != 1 or g(sim, o, C.F.FALLS) != 0 or not consistent(sim, log, 5):
				wrong.append([id, facing, pick(log, C.Ev.KO, 1 - o).size()])
	check(wrong.is_empty(), "a connected tackle is exactly one knockout for all fifteen, both ways, from 0%% (wrong: %s)" % [wrong])
	# The blessing must not take the guarantee away, and is not spent on it either.
	var sim := duel("owen", "mason", 500)
	cast(sim, 1)
	tick(sim, {}, 31)
	calm(sim, 0, 0, 1)
	calm(sim, 1, 130, -1)
	cast(sim, 0)
	var log := watch(sim, 150)
	check(pick(log, C.Ev.KO, 1).size() == 1 and pick(log, BLESSING).is_empty() and g(sim, 0, C.F.KOS) == 1, "Touchdown still takes a stock from a blessed Mason")
	sim = duel("isaiah", "mason", 500)
	cast(sim, 1)
	tick(sim, {}, 31)
	calm(sim, 0, 0, 1)
	calm(sim, 1, 90, -1)
	cast(sim, 0)
	check(pick(watch(sim, 100), C.Ev.KO, 1).size() == 1, "and so does Absolute Impact")
	# Arenas with gaps and platforms.
	wrong = []
	for arena: String in content.arena_ids():
		sim = duel("owen", "noel", 130, 0, {"arena": arena})
		var s: Array = sim.arena.solids[0]
		calm(sim, 0, int(s[0]) + int(s[2]) / 2 - 65, 1)
		calm(sim, 1, int(s[0]) + int(s[2]) / 2 + 65, -1)
		for i in 2:
			put(sim, i, C.F.Y, int(s[1]) * C.SUB)
		cast(sim, 0)
		log = watch(sim, 170)
		if pick(log, C.Ev.KO, 1).size() != 1 or g(sim, 0, C.F.FALLS) != 0:
			wrong.append(arena)
	check(wrong.is_empty(), "in every arena (wrong: %s)" % [wrong])


func owen_nerf() -> void:
	# Later start, in contact from the first charging tick.
	var sim := duel("owen", "noel", 45)
	cast(sim, 0)
	var log := watch(sim, 40)
	var grabs := pick(log, C.Ev.GRAB)
	check(grabs.size() == 1 and grabs[0][0] == 24, "the earliest catch is age 24, six ticks later than 2.0 (%s)" % [grabs.map(func(e: Array) -> int: return e[0])])
	# Somebody who gets behind him is not followed.
	sim = duel("owen", "noel", 60)
	cast(sim, 0)
	tick(sim, {}, 20)
	calm(sim, 1, -120, 1)
	log = watch(sim, 60)
	check(pick(log, C.Ev.GRAB).is_empty() and g(sim, 0, C.F.FACING) == 1 and g(sim, 0, C.F.X) > 0, "he does not turn after a target that got behind him")
	# A miss: stage 4, longer recovery, football anyway and only ordinary knockback.
	sim = duel("owen", "noel", 600, 0, {"arena": "summit"})
	calm(sim, 0, 200, 1)
	calm(sim, 1, -300, 1)
	cast(sim, 0)
	var stages := {}
	var saved := PackedInt64Array()
	var ratio: Array = []
	var falls_at: Array = []
	var length := 0
	for age in range(1, 175):
		if g(sim, 0, C.F.ULT_T) == 0:
			break
		saved = sim.save_state()
		tick(sim)
		length = age
		stages[age] = g(sim, 0, C.F.ULT_STAGE)
		for e: Array in sim.events:
			if e[0] == C.Ev.ULT_IMPACT and e[4] == -1:
				falls_at.append(age)
			if e[0] == C.Ev.HIT and e[1] == 1:
				ratio = against_old(sim, 0, 1, saved, OLD_FOOTBALL)
	check(falls_at == [112] and ratio.size() == 4 and not g(sim, 1, C.F.FLAGS) & C.FL_ABSOLUTE, "the football falls at 112 after a miss and hits")
	if ratio.size() == 4:
		check(ratio[0] >= 0.845 and ratio[0] <= 0.905, "with 10-15%% less knockback (%.3f of 2.0)" % ratio[0])
		check(ratio[2] == ratio[3], "and the same damage (%d, %d)" % [ratio[2], ratio[3]])
	check(stages.get(53) == 2 and stages.get(54) == 4, "the charge is over after age 53 (%s then %s)" % [stages.get(53), stages.get(54)])
	check(length == 162, "a miss costs twelve more ticks of recovery (%d)" % length)
	sim = duel("owen", "noel", 130)
	cast(sim, 0)
	length = 0
	while g(sim, 0, C.F.ULT_T) > 0 and length < 200:
		tick(sim)
		length += 1
	check(length == 150, "a hit does not (%d)" % length)
	# The football never takes a second stock from whoever was tackled.
	sim = duel("owen", "noel", 130)
	cast(sim, 0)
	tick(sim, {}, 111)
	calm(sim, 1, g(sim, 0, C.F.ULT_X) / C.SUB, -1, 3000)
	check(pick(watch(sim, 60), C.Ev.HIT, 1).is_empty(), "the tackled opponent is excluded from the football")


# ---------------------------------------------------------------- Anne Marie

func tempest() -> void:
	var sim := duel("annemarie", "noel", 500, 0, {"arena": "summit"})
	calm(sim, 0, -300, 1)
	cast(sim, 0)
	var foot := g(sim, 0, C.F.ULT_X) / C.SUB
	# Reach is measured from a centre 90 px above the floor.
	var rows := {}
	for kind: Array in [["pull", 570, 31, 3], ["pulse", 220, 44, 9], ["burst", 345, 114, 3]]:
		for off: int in [-int(kind[3]), int(kind[3])]:
			var wide := roundi(sqrt(float((kind[1] + off) * (kind[1] + off) - 90 * 90)))
			sim = duel("annemarie", "noel", 500, 0, {"arena": "summit"})
			calm(sim, 0, -300, 1)
			calm(sim, 1, 640, -1)
			put(sim, 1, C.F.INVULN, 9999)
			cast(sim, 0)
			tick(sim, {}, int(kind[2]) - 1)
			calm(sim, 1, foot + wide, -1)
			tick(sim)
			rows["%s %s" % [kind[0], "in" if off < 0 else "out"]] = g(sim, 1, C.F.WIND_T) > 0 if kind[0] == "pull" else has_event(sim, C.Ev.HIT, 1)
	check(rows == {"pull in": true, "pull out": false, "pulse in": true, "pulse out": false, "burst in": true, "burst out": false},
		"570 px pull, 220 px pulses, 345 px finish %s" % [rows])
	sim = duel("annemarie", "noel", 420, 300)
	cast(sim, 0)
	var log := watch(sim, 113)
	var ages := pick(log, C.Ev.ULT_IMPACT, 0).map(func(e: Array) -> int: return e[0])
	check(ages == [44, 58, 72, 86, 100], "pulse timing is untouched %s" % [ages])
	var saved := sim.save_state()
	tick(sim)
	check(has_event(sim, C.Ev.HIT, 1), "somebody drawn in from 420 px does not escape the finish")
	var r := against_old(sim, 0, 1, saved, OLD_BURST)
	check(r[0] >= 1.05 and r[0] <= 1.3, "which launches moderately harder than 2.0 (%.2f)" % r[0])
	# No unintended escapes: from any starting point in the circle, standing or walking out, the finish connects.
	# In 2.0 somebody walking away from 400 px was never touched. Running out stays possible.
	var lost: Array = []
	for gap: int in [120, 200, 300, 400]:
		for way: int in [0, C.IN_RIGHT | C.IN_WALK, C.IN_LEFT | C.IN_WALK]:
			sim = duel("annemarie", "noel", gap, 0, {"arena": "summit"})
			cast(sim, 0)
			var hits := pick(watch(sim, 115, {1: way}), C.Ev.HIT, 1)
			if hits.is_empty() or hits[-1][0] != 114:
				lost.append([gap, way, hits.map(func(e: Array) -> int: return e[0]), "ends %d px out" % (absi(g(sim, 1, C.F.X) - foot_x(sim)) / C.SUB), g(sim, 1, C.F.STATE)])
	check(lost.is_empty(), "it holds whoever does not run %s" % [lost])


func foot_x(sim: MatchSim) -> int:
	return g(sim, 0, C.F.ULT_X)


# ---------------------------------------------------------------- launch direction

## The same cast to the right and to the left. The launch has to be mirrored with it.
func mirror_launch() -> void:
	var lopsided: Array = []
	for id: String in ALL:
		var rows: Array = []
		for way: int in [1, -1]:
			var sim := fight([id, "noel"], {"arena": "summit"})
			calm(sim, 0, 0, way)
			calm(sim, 1, 90 * way, -way)
			cast(sim, 0)
			var row: Array = []
			for t in 170:
				tick(sim)
				if has_event(sim, C.Ev.HIT, 1):
					row.append([t + 1, signi(g(sim, 1, C.F.KBX)) * way])
				if has_event(sim, C.Ev.KO, 1):
					row.append([t + 1, "KO"])
			rows.append(row)
		if rows[0] != rows[1]:
			lopsided.append([id, rows[0], rows[1]])
	check(lopsided.is_empty(), "every ultimate launches the same way seen from its caster [who, cast right, cast left]: %s" % [lopsided])


# ---------------------------------------------------------------- simultaneous effects

func simultaneous() -> void:
	# Owen and somebody else on the same opponent in the same tick.
	var wrong: Array = []
	var refused: Array = []
	for id: String in ALL:
		var sim := fight(["owen", "noel", id])
		calm(sim, 0, 0, 1)
		calm(sim, 1, 130, -1)
		calm(sim, 2, 230, -1)
		ready_up(sim, 0)
		ready_up(sim, 2)
		var log := watch(sim, 1, {0: C.IN_ULTIMATE, 2: C.IN_ULTIMATE})
		log += watch(sim, 180)
		if pick(log, C.Ev.KO, 1).size() > 1 or not consistent(sim, log, 5):
			wrong.append([id, pick(log, C.Ev.KO, 1).size()])
		if pick(log, C.Ev.GRAB).size() == 1 and pick(log, C.Ev.KO, pick(log, C.Ev.GRAB)[0][5]).size() != 1:
			refused.append(id)
	check(wrong.is_empty(), "two ultimates on one opponent never take two stocks (%s)" % [wrong])
	check(refused.is_empty(), "and never lose the tackle's guaranteed one (%s)" % [refused])
	# Two landings in the same tick on the same opponent.
	var sim := fight(["kaden", "noel", "kaden"])
	for i in 3:
		calm(sim, i, [-60, 0, 60][i], 1 if i == 0 else -1, 1500 if i == 1 else 0)
	ready_up(sim, 0)
	ready_up(sim, 2)
	var log := watch(sim, 1, {0: C.IN_ULTIMATE, 2: C.IN_ULTIMATE})
	log += watch(sim, 180)
	check(pick(log, C.Ev.KO, 1).size() == 1 and g(sim, 0, C.F.KOS) + g(sim, 2, C.F.KOS) == 1 and pick(log, C.Ev.ULT_IMPACT).size() == 2 and consistent(sim, log, 5),
		"two Heavenfalls together: two impacts, one knockout, one credit")
	# Kyle's mark on a blessed Mason: rescue is not a knockout.
	sim = duel("kyle", "mason", 500)
	cast(sim, 1)
	tick(sim, {}, 31)
	calm(sim, 0, 0, 1)
	calm(sim, 1, 90, -1)
	cast(sim, 0)
	tick(sim, {}, 43)
	calm(sim, 0, -300, 1)
	calm(sim, 1, 0, -1)
	launch(sim, 0, 1, 5, 1)
	log = _decided(sim, 1)
	check(pick(log, BLESSING, 1).size() == 1 and pick(log, C.Ev.KO, 1).is_empty() and pick(log, MARK_FADE).is_empty() and remaining(sim, 1, 0) == 2,
		"a blessing keeps the stock and does not count against the mark")
	calm(sim, 1, 0, -1)
	launch(sim, 0, 1, 5, 1)
	tick(sim, {}, 60)
	check(g(sim, 1, C.F.STOCKS) == 4 and remaining(sim, 1, 0) == 1, "the real knockout after it does")
	# Status effects from three casters on one opponent, each with its own clock.
	sim = fight(["noel", "kyle", "nolan", "gavin", "mason"])
	for i in 5:
		calm(sim, i, [0, -80, 200, 560, -560][i], 1 if i in [1, 4] else -1)
	for i in range(1, 5):
		ready_up(sim, i)
	tick(sim, {1: C.IN_ULTIMATE, 2: C.IN_ULTIMATE, 3: C.IN_ULTIMATE, 4: C.IN_ULTIMATE})
	tick(sim, {}, 45)
	check(remaining(sim, 0, 1) == 2 and g(sim, 0, C.F.SLOW_T) > 0 and sim.movement_pct(0) == 60 and sim.attack_pct(0) == 75 and sim.damage_pct(0) == 75,
		"mark, attack slow and Reality Manipulation hold together")
	check(sim.attack_pct(3) == 120 and sim.movement_pct(3) == 130, "Gavin stays immune to Nolan")
	fall(sim, 0)
	check(remaining(sim, 0, 1) == 1 and g(sim, 0, C.F.SLOW_T) == 0, "a knockout ends the slow and keeps the mark")
	# All three rivals open their ultimate protected.
	for id: String in RIVALS:
		sim = duel("kyle", id)
		ready_up(sim, 0)
		ready_up(sim, 1)
		log = watch(sim, 1, {0: C.IN_ULTIMATE, 1: C.IN_ULTIMATE})
		log += watch(sim, 140)
		check(pick(log, C.Ev.MARK).is_empty() and g(sim, 1, C.F.MARK) == 0 and consistent(sim, log, 5),
			"Holy Spin into %s's protected opening neither hits nor marks" % id)


## Every pairing at once, twice: as it is, and on a peer that keeps predicting wrong inputs.
func pair_matrix() -> void:
	var broken: Array = []
	var apart: Array = []
	var pairs := 0
	for a in ALL.size():
		for b in range(a, ALL.size()):
			var sims: Array[MatchSim] = []
			for k in 2:
				var sim := duel(ALL[a], ALL[b], 110, 600)
				put(sim, 0, C.F.DAMAGE, 600)
				ready_up(sim, 0)
				ready_up(sim, 1)
				sims.append(sim)
			var log: Array = []
			var same := true
			for t in 190:
				if t % 7 == 3:
					var saved := sims[1].save_state()
					tick(sims[1], {0: C.IN_HEAVY | C.IN_LEFT, 1: C.IN_JUMP | C.IN_LIGHT}, 5)
					sims[1].load_state(saved)
				var held := {0: C.IN_ULTIMATE, 1: C.IN_ULTIMATE} if t == 0 else {}
				tick(sims[0], held)
				tick(sims[1], held)
				same = same and sims[0].S == sims[1].S and sims[0].events == sims[1].events
				for e: Array in sims[0].events:
					log.append([t] + e)
			pairs += 1
			if not same:
				apart.append([ALL[a], ALL[b]])
			if pick(log, C.Ev.ULTIMATE).size() != 2 or not consistent(sims[0], log, 5) or pick(log, C.Ev.KO, 0).size() > 1 or pick(log, C.Ev.KO, 1).size() > 1:
				broken.append([ALL[a], ALL[b]])
	check(broken.is_empty(), "%d simultaneous pairings activate both and cost at most one stock each (%s)" % [pairs, broken])
	check(apart.is_empty(), "and survive wrong predictions exactly (%s)" % [apart])


## The same fight with the two seats exchanged, and mirrored. Update order must not decide it.
func slot_fairness() -> void:
	var seat: Array = []
	var side: Array = []
	for a in ALL.size():
		for b in range(a + 1, ALL.size()):
			var rows: Array = []
			for form in 3: # as is, seats exchanged, mirrored
				var ids := [ALL[a], ALL[b]] if form != 1 else [ALL[b], ALL[a]]
				var first := 0 if form != 1 else 1
				var way := 1 if form != 2 else -1
				var sim := fight(ids, {"arena": "summit"})
				calm(sim, first, -60 * way, way)
				calm(sim, 1 - first, 60 * way, -way)
				ready_up(sim, 0)
				ready_up(sim, 1)
				tick(sim, {0: C.IN_ULTIMATE, 1: C.IN_ULTIMATE})
				tick(sim, {}, 170)
				var row: Array = []
				for i: int in [first, 1 - first]:
					row.append([g(sim, i, C.F.DMG_TAKEN), g(sim, i, C.F.FALLS), g(sim, i, C.F.KOS)])
				rows.append(row)
			if rows[0] != rows[1]:
				seat.append([ALL[a], ALL[b], rows[0], rows[1]])
			if rows[0] != rows[2]:
				side.append([ALL[a], ALL[b], rows[0], rows[2]])
	var rival := func(r: Array) -> bool: return r[0] in RIVALS and r[1] in RIVALS
	print("INFO seat-dependent pairings %d: %s" % [seat.size(), seat])
	print("INFO side-dependent pairings %d: %s" % [side.size(), side])
	check(seat.filter(rival).is_empty(), "Kaden, Jovanni and Jonathan casting together do not depend on the seat")
	check(side.filter(rival).is_empty(), "nor on the starting side")


# ---------------------------------------------------------------- rollback

## One live match and one peer that never keeps its instance: every tick continues from a copied state on a simulation
## that was just somewhere else. Anything remembered outside S shows up as a difference.
func rollback() -> void:
	var plans := {"kyle": 260, "mason": 1150, "nolan": 660, "kaden": 200, "owen": 230, "annemarie": 200, "jovanni": 170, "jonathan": 170, "natalie": 200}
	for id: String in plans:
		var live := duel(id, "mason", 90, 900, {"weapons": true})
		var peer := duel(id, "mason", 90, 900, {"weapons": true})
		var bad := -1
		var seen := {}
		for t in int(plans[id]):
			var a := C.IN_ULTIMATE if t == 0 or t == 170 else (C.IN_LIGHT if t % 41 == 40 else (C.IN_RIGHT if t % 90 > 60 else 0))
			var b := C.IN_ULTIMATE if t == 100 else (C.IN_LEFT if t % 80 > 50 else 0)
			for sim: MatchSim in [live, peer]:
				if t in [0, 170]: put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
				if t == 100: put(sim, 1, C.F.ULT_METER, C.ULT_MAX)
			var from := live.save_state()
			if t % 3 == 0:
				tick(peer, {0: C.IN_DODGE | C.IN_RIGHT, 1: C.IN_ULTIMATE | C.IN_LIGHT}, 4)
			peer.load_state(from)
			tick(live, {0: a, 1: b})
			tick(peer, {0: a, 1: b})
			for e: Array in live.events:
				seen[e[0]] = true
			if live.S != peer.S or live.events != peer.events or live.checksum() != peer.checksum():
				bad = t
				break
		check(bad == -1 and seen.has(C.Ev.ULTIMATE), "%s: %d ticks identical after wrong predictions (first difference %d)" % [id, plans[id], bad])
	# Rewind across the moments that change the new fields.
	var sim := duel("kyle", "noel", 90, 2500)
	cast(sim, 0)
	var start := sim.save_state()
	var once := _replay(sim, 330)
	sim.load_state(start)
	tick(sim, {0: C.IN_LEFT, 1: C.IN_LEFT | C.IN_JUMP}, 9)
	sim.load_state(start)
	check(_replay(sim, 330) == once and once[0].size() >= 2, "mark, knockout and fade replay to the same %d events and checksum" % once[0].size())
	sim = duel("mason", "noel", 500)
	cast(sim, 0)
	tick(sim, {}, 31)
	calm(sim, 0, 0, 1)
	launch(sim, 1, 0, 5, 1)
	start = sim.save_state()
	once = _replay(sim, 120)
	sim.load_state(start)
	tick(sim, {0: C.IN_DOWN}, 30)
	sim.load_state(start)
	check(_replay(sim, 120) == once and once[0].any(func(e: Array) -> bool: return e[1] == BLESSING), "so does a blessing")
	# A checksum that ignored a field could never find the difference.
	var blind: Array = []
	var sum := sim.checksum()
	for name: String in ["MARK", "MARKS", "ULT_AUX", "ULT_X", "SLOW_T", "AERIAL_KOS", "RECOVERIES", "DODGES", "AERIAL_HIT", "OFFSTAGE", "EVADED", "AIR_SHOTS"]:
		if not C.F.has(name):
			blind.append(name)
			continue
		var f: int = C.F[name]
		put(sim, 1, f, g(sim, 1, f) + 1)
		if sim.checksum() == sum:
			blind.append(name)
		put(sim, 1, f, g(sim, 1, f) - 1)
	check(blind.is_empty(), "every new field is in the snapshot and its checksum (missing: %s)" % [blind])


func _replay(sim: MatchSim, count: int) -> Array:
	var log := watch(sim, count)
	return [log.filter(func(e: Array) -> bool: return e[1] in [C.Ev.MARK, MARK_FADE, C.Ev.KO, C.Ev.RESPAWN, BLESSING]), sim.checksum()]


# ---------------------------------------------------------------- result statistics

func result_stats() -> void:
	var sim := duel("kaden", "noel")
	if not sim.has_method("stats"):
		check(false, "sim.stats() exists")
		return
	check(sim.call("stats", 0) == {"aerial_kos": 0, "recoveries": 0, "dodges": 0, "longest_combo": 0}, "a match starts from zero")
	# Knockouts from the air and from the floor.
	for airborne: bool in [true, false]:
		sim = duel("kaden", "noel", 60, 6000)
		if airborne:
			air(sim, 0, 0, -60)
		var log := watch(sim, 1, {0: C.IN_LIGHT if airborne else C.IN_HEAVY})
		log += watch(sim, 150)
		check(pick(log, C.Ev.KO, 1).size() == 1 and sim.call("stats", 0).aerial_kos == int(airborne), "a knockout %s counts %d aerial" % ["from the air" if airborne else "from the floor", int(airborne)])
	# Dodge: an attack has to be there, and it counts once.
	for attacked: bool in [true, false]:
		sim = duel("noel", "kyle", 55)
		var startup := -1
		var probe := sim.save_state()
		for t in 20:
			tick(sim, {1: C.IN_LIGHT if t == 0 else 0})
			if has_event(sim, C.Ev.HIT, 0):
				startup = t
				break
		sim.load_state(probe)
		var log: Array = []
		for t in 40:
			log += watch(sim, 1, {0: C.IN_DODGE if t == maxi(0, startup - 4) else 0, 1: C.IN_LIGHT if attacked and t == 0 else 0})
		check(sim.call("stats", 0).dodges == int(attacked) and pick(log, EVADE, 0).size() == int(attacked) and g(sim, 0, C.F.DAMAGE) == 0,
			"%s counts %d" % ["a dodged jab" if attacked else "an empty dodge", int(attacked)])
	# Recovery: out over the edge and back. Jumping on the stage is none.
	sim = duel("kaden", "noel", -300)
	calm(sim, 0, 0, 1)
	watch(sim, 1, {0: C.IN_JUMP})
	tick(sim, {}, 70)
	check(sim.call("stats", 0).recoveries == 0, "a jump over the stage is no recovery")
	air(sim, 0, 760, -40)
	var back := _come_home(sim, 0, 300)
	tick(sim, {}, 30)
	check(back and sim.call("stats", 0).recoveries == 1, "returning from offstage is one (%d)" % sim.call("stats", 0).recoveries)
	air(sim, 0, 1000, 300)
	tick(sim, {}, 200)
	check(g(sim, 0, C.F.FALLS) == 1 and sim.call("stats", 0).recoveries == 1, "not returning is none, and the respawn is none either (%d)" % sim.call("stats", 0).recoveries)


# ---------------------------------------------------------------- multiplayer

## A host snapshot with live effects has to be accepted, and impossible ones refused.
func snapshot_rules() -> void:
	if not ResourceLoader.exists(PROTO):
		print("INFO no network code in this tree, skipped")
		return
	var proto: GDScript = load(PROTO)
	var sim := fight(["kyle", "mason", "kyle", "nolan", "kaden", "owen"])
	for i in 6:
		calm(sim, i, [-60, 0, 60, 300, -300, 500][i], 1 if i in [0, 4] else -1)
		ready_up(sim, i)
	var rules := {"weapons": false, "stocks": 5}
	var reference := sim.save_state()
	var refused: Array = []
	for t in 1200:
		tick(sim, {0: C.IN_ULTIMATE, 1: C.IN_ULTIMATE, 2: C.IN_ULTIMATE, 3: C.IN_ULTIMATE, 4: C.IN_ULTIMATE, 5: C.IN_ULTIMATE} if t == 0 else {})
		if t % 5 == 0 or not sim.events.is_empty():
			if not proto.call("state_ok", sim.S, reference, sim.loadouts, sim.arena, rules):
				refused.append(t)
	check(refused.is_empty(), "every state of a six-ultimate match is a valid snapshot (refused %d, first %s)" % [refused.size(), refused.slice(0, 3)])
	var bytes: PackedByteArray = proto.call("encode_state", 7, 3, sim.S[C.H.TICK], sim.S)
	check(proto.call("decode_state", bytes, sim.S.size()).get("state") == sim.S, "and travels unchanged")
	sim = duel("kyle", "noel")
	reference = sim.save_state()
	cast(sim, 0)
	tick(sim, {}, 43)
	check(proto.call("state_ok", sim.S, reference, sim.loadouts, sim.arena, rules), "a marked opponent is valid")
	# field, fighter, value
	var bad := {"three knockouts left": ["MARKS", 1, 3], "own mark": ["MARKS", 0, 1], "mark from an empty seat": ["MARKS", 1, 2 | 1 << 4], "negative": ["MARKS", 1, -1],
		"visible without a duration": ["MARKS", 1, 0], "more aerial knockouts than knockouts": ["AERIAL_KOS", 0, 50], "negative dodges": ["DODGES", 0, -1],
		"endless recoveries": ["RECOVERIES", 0, 1 << 40], "evaded twice": ["EVADED", 0, 2]}
	var let_in: Array = []
	for what: String in bad:
		var saved := sim.save_state()
		if C.F.has(bad[what][0]):
			put(sim, bad[what][1], C.F[bad[what][0]], bad[what][2])
			if proto.call("state_ok", sim.S, reference, sim.loadouts, sim.arena, rules):
				let_in.append(what)
		else:
			let_in.append(what)
		sim.load_state(saved)
	check(let_in.is_empty(), "impossible effect states are refused (accepted: %s)" % [let_in])


## Two real rollback sessions over a lossy link. Kyle marks, two knockouts follow, Mason is blessed.
func peer_sync() -> void:
	if not ResourceLoader.exists(SESSION):
		print("INFO no network code in this tree, skipped")
		return
	var confirmed: Array = (load(SESSION) as GDScript).get_script_constant_map().get("HELD_EVENTS", [])
	check([MARK_FADE, BLESSING, EVADE].all(func(e: int) -> bool: return e in confirmed), "one-time effects wait for confirmed input before they are shown")
	for damaged: bool in [false, true]:
		_play_peers(damaged)


func _play_peers(damaged: bool) -> void:
	var label := "resync" if damaged else "80 ms, 10% loss"
	var rng := RandomNumberGenerator.new()
	rng.seed = 2101
	var wire: Array = []
	var now := [0]
	var sims: Array = []
	var peers: Array = []
	var shown := [[], []]
	var post := func(to: int, reliable: bool, payload: Variant) -> void:
		var lost := rng.randf() < 0.1
		if lost and not reliable:
			return
		wire.append([now[0] + 80 + rng.randi() % 25 + (160 if lost else 0), to, reliable, payload, wire.size()])
	for p in 3: # the third one is the reference
		var sim := duel("kyle", "mason", 90, 2200)
		put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
		put(sim, 1, C.F.ULT_METER, C.ULT_MAX)
		sim.S[C.H.TICK] = 0 # a session counts from its own first tick
		sim.S[C.H.PHASE_T] = 0
		sims.append(sim)
	# The scripted players: Kyle spins, both press forward, Mason prays after his respawn.
	var plan := func(p: int, t: int) -> int:
		if p == 0:
			if t == 20: return C.IN_ULTIMATE
			return C.IN_RIGHT if t % 50 > 30 and t > 300 else (C.IN_HEAVY if t % 50 == 5 and t > 300 else 0)
		if t == 330: return C.IN_ULTIMATE
		return C.IN_DOWN if t in [200, 230, 260] else (C.IN_LEFT if t % 60 > 40 and t > 300 else 0)
	var cfg: Dictionary = sims[0].cfg
	for p in 2:
		var s: RefCounted = (load(SESSION) as GDScript).new()
		s.configure(5, p, 2, p == 0)
		s.clock = func() -> int: return now[0]
		s.adaptive_delay = false
		s.delay = 2
		s.send_unreliable = func(b: PackedByteArray) -> void: post.call(1 - p, false, b)
		s.send_reliable = func(v: Variant) -> void: post.call(1 - p, true, v)
		peers.append(s)
	for p in 2:
		peers[p].start(sims[p], cfg)
	var frames := 0
	var hurt := not damaged
	var given := [{}, {}] # what each session really scheduled, catch-up ticks included
	while (peers[0].tick < 700 or peers[1].tick < 700) and frames < 4000:
		frames += 1
		now[0] = frames * 1000 / 60
		_deliver(wire, now[0], peers)
		for p in 2:
			if peers[p].tick < 700:
				if p == 1 and not hurt and peers[1].tick >= 120:
					hurt = true
					var state: PackedInt64Array = sims[1].save_state()
					var b := C.H.SIZE + C.F.SIZE
					state[b + C.F.MARK] = 0
					if MARKS >= 0:
						state[b + MARKS] = 0
					sims[1].load_state(state)
				peers[p].advance(PackedInt32Array([plan.call(p, peers[p].tick + 2)]))
			else:
				peers[p]._send_inputs()
			shown[p].append_array(peers[p].poll_events())
			var newest: int = peers[p]._last[p]
			for t in range(maxi(0, newest - 6), newest + 1):
				given[p][t] = peers[p]._inputs[p][t % 512]
	for k in 200:
		now[0] += 17
		for p in 2:
			peers[p]._send_inputs()
		_deliver(wire, now[0], peers)
		for p in 2:
			peers[p]._correct()
			peers[p]._exchange_checks()
	var truth: MatchSim = sims[2]
	var expected: Array = []
	var kinds := [C.Ev.MARK, MARK_FADE, C.Ev.KO, BLESSING, C.Ev.ULTIMATE]
	var brief := func(e: Array) -> Array: return e.slice(0, 2) + e.slice(4, 6)
	for p in 2:
		shown[p].append_array(peers[p].poll_events())
	for t in maxi(peers[0].tick, peers[1].tick) + 1:
		for p in 2:
			if peers[p].tick == t:
				check(sims[p].S == truth.S and sims[p].checksum() == truth.checksum(), "%s: peer %d ends on the offline state after %d ticks" % [label, p, t])
				var got: Array = shown[p].filter(func(e: Array) -> bool: return e[0] in kinds).map(brief)
				check(got == expected, "%s: peer %d shows each mark, fade, knockout and blessing once, in order (%d of %d)" % [label, p, got.size(), expected.size()])
		tick(truth, {0: given[0].get(t, 0), 1: given[1].get(t, 0)})
		for e: Array in truth.events:
			if e[0] in kinds:
				expected.append(brief.call(e))
	check(peers[1].stats.rollbacks > 5 and expected.any(func(e: Array) -> bool: return e[0] == MARK_FADE) and not peers[1].desynced
		and peers[1].stats.resyncs == int(damaged) and peers[1].stats.bad_packets == 0,
		"%s: %d corrections, %d resyncs, %d refused packets" % [label, peers[1].stats.rollbacks, peers[1].stats.resyncs, peers[1].stats.bad_packets])


func _deliver(wire: Array, now: int, peers: Array) -> void:
	var due := wire.filter(func(w: Array) -> bool: return w[0] <= now)
	if due.is_empty():
		return
	for w: Array in due:
		wire.erase(w)
	due.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0] or (a[0] == b[0] and a[4] < b[4]))
	for w: Array in due:
		var s: RefCounted = peers[w[1]]
		if not w[2]:
			s.on_input_packet(1 - w[1], w[3])
		elif w[3] is PackedByteArray:
			s.on_state_packet(w[3])
		elif w[3].t == "resync":
			s.on_resync_request(w[3].req)


# ---------------------------------------------------------------- the three rivals (opt-in, slow)

## A small CPU sample from both seats. The full tables are in balance210.gd; this only catches a rival who cannot compete.
func rival_duels() -> void:
	duels = []
	for a in 3:
		for b in range(a + 1, 3):
			for seed_ in 4:
				for ids: Array in [[RIVALS[a], RIVALS[b]], [RIVALS[b], RIVALS[a]]]:
					var cfg := {"seed": 900 + seed_, "arena": "summit" if seed_ % 2 else "dojo", "stocks": 1, "time": 90, "mode": "local", "weapons": false,
						"players": [{"name": "A", "char": ids[0], "rarity": "standard"}, {"name": "B", "char": ids[1], "rarity": "standard"}]}
					duels.append({"ids": ids, "cfg": cfg, "loads": content.loadouts_for(cfg), "arena": content.arena(cfg.arena), "winner": -2})
	WorkerThreadPool.wait_for_group_task_completion(WorkerThreadPool.add_group_task(_duel, duels.size(), 3))
	var wins := {"kaden": 0, "jovanni": 0, "jonathan": 0}
	var decided := 0
	for d: Dictionary in duels:
		if d.winner >= 0:
			decided += 1
			wins[d.ids[d.winner]] += 1
	print("INFO rival wins of 16 each: %s, decided %d of %d" % [wins, decided, duels.size()])
	check(decided == duels.size() and wins.values().min() >= 2, "every rival wins some of a small CPU sample %s" % [wins])


func _duel(k: int) -> void:
	var d: Dictionary = duels[k]
	var sim := MatchSim.new()
	sim.setup(d.cfg, d.loads, d.arena)
	var brains := [Brain.new(), Brain.new()]
	for i in 2:
		brains[i].setup(i, "hard", int(d.cfg.seed) * 3 + i)
	var row := PackedInt32Array([0, 0])
	for t in 180 + 130 * 60:
		if sim.S[C.H.PHASE] == C.Ph.FIGHT:
			row[0] = brains[0].think(sim)
			row[1] = brains[1].think(sim)
		elif sim.S[C.H.PHASE] >= C.Ph.GAME_SET:
			break
		sim.step(row)
	d.winner = sim.S[C.H.WINNER]
