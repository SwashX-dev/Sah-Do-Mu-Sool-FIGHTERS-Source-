extends SceneTree
## Computer players against the 2.1 rules: the travelling Heavenfall wave, the later Touchdown charge, two-knockout
## marks, attack rates, counters that open sooner and High Honor from a guard. Everything is still seen late.
@warning_ignore_start("integer_division")
const C = preload("res://Scripts/sim/sim_const.gd")
const Sim = preload("res://Scripts/sim/match_sim.gd")
const Brain = preload("res://Scripts/ai/ai_brain.gd")
const Moves = preload("res://Scripts/ai/ai_moves.gd")
const H: int = C.H.SIZE
const F: int = C.F.SIZE
const SUB: int = C.SUB
const ROSTER := ["noel", "kyle", "kaden", "gavin", "isaiah", "logan", "nolan", "mason", "owen", "jonathan",
	"jovanni", "natalie", "annemarie", "younggeorge", "mastergeorge"]

var content: Node
var failed := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("PASS " if ok else "FAIL ", what)
	failed += 0 if ok else 1


func run() -> void:
	await process_frame
	content = root.get_node("/root/Content")
	for part: Callable in [_counters, _reaction, _heavenfall_defence, _heavenfall_cast, _touchdown, _marks, _buffs, _guard_cancels]:
		var start := Time.get_ticks_msec()
		part.call()
		print("  %s took %d ms" % [part.get_method(), Time.get_ticks_msec() - start])
	quit(1 if failed else 0)


func make(chars: Array, rules: Dictionary = {}) -> Sim:
	var cfg := {"seed": 210, "arena": "summit", "stocks": 3, "time": 0, "balanced": false, "mode": "solo", "weapons": false}
	cfg.merge(rules, true)
	var players: Array = []
	for id: String in chars:
		players.append({"name": "CPU", "char": id, "rarity": "standard", "kind": "cpu", "team": 0, "gear": {}})
	cfg.players = players
	var loads: Array[Dictionary] = content.call("loadouts_for", cfg)
	var sim := Sim.new()
	sim.setup(cfg, loads, content.call("arena", cfg.arena))
	sim.S[C.H.PHASE] = C.Ph.FIGHT
	sim.S[C.H.TICK] = Sim.COUNTDOWN_TICKS
	return sim


func place(sim: Sim, slot: int, x: int, face: int = 1) -> void:
	var b := H + slot * F
	for f: int in [C.F.VX, C.F.VY, C.F.Y, C.F.INVULN, C.F.STATE_T]:
		sim.S[b + f] = 0
	sim.S[b + C.F.X] = x * SUB
	sim.S[b + C.F.FACING] = face
	sim.S[b + C.F.STATE] = C.St.IDLE
	sim.S[b + C.F.GROUNDED] = 1


func at(sim: Sim, slot: int, field: int) -> int:
	return sim.S[H + slot * F + field]


func put(sim: Sim, slot: int, field: int, value: int) -> void:
	sim.S[H + slot * F + field] = value


func brain(slot: int, level: String = "nightmare", changes: Dictionary = {}, seed: int = 11) -> Brain:
	var cpu := Brain.new()
	cpu.setup(slot, level, seed)
	cpu._k = cpu._k.duplicate()
	cpu._k.merge(changes, true)
	return cpu


func happened(sim: Sim, type: int, slot: int) -> bool:
	return sim.events.any(func(e: Array) -> bool: return e[0] == type and e[1] == slot)


## The CPU trusts Move.counter_at. Pressed that long and one tick before the strike it answers, any later it does not.
func _counters() -> void:
	var wrong: Array[String] = []
	var seen := 0
	for id: String in ROSTER:
		var parry: Moves.Move = Moves.read(content.call("loadout", id, "standard", false)).parry
		if parry == null:
			continue
		seen += 1
		for late: int in 2:
			var sim := make([id, "noel"])
			place(sim, 0, 0)
			place(sim, 1, 70, -1)
			var swings := Moves.read(sim.loadouts[1]).moves
			var answered := false
			for t: int in 40:
				var bits := 0
				if at(sim, 1, C.F.STATE) == C.St.ATTACK:
					if swings[at(sim, 1, C.F.MOVE)].first - at(sim, 1, C.F.MOVE_T) == parry.counter_at + 1 - late:
						bits = C.IN_SPECIAL | C.IN_DOWN
				sim.step(PackedInt32Array([bits, C.IN_HEAVY | C.IN_LEFT if t == 0 else 0]))
				answered = answered or happened(sim, C.Ev.COUNTER, 0)
			if answered != (late == 0):
				wrong.append("%s %s" % [id, "late" if late else "on time"])
	check(seen == 10 and wrong.is_empty(), "the counter startup read from ten compiled moves is exact: %s" % [wrong])


## Twin matches that differ only in something about the opponent. Nothing may change before the reaction time is over.
func _reaction() -> void:
	for level: String in Brain.LEVELS:
		var early: Array[String] = []
		var noticed := {}
		for what: String in ["cast", "landing", "mark", "slow"]:
			for trial: int in 12:
				var foe := "kaden" if what == "cast" or what == "landing" else "nolan"
				var sims: Array[Sim] = []
				var cpus: Array[Brain] = []
				for k: int in 2:
					var sim := make(["kyle", foe])
					place(sim, 0, 0)
					place(sim, 1, 150, -1)
					if what == "landing":
						put(sim, 1, C.F.ULT_METER, C.ULT_MAX)
						sim.step(PackedInt32Array([0, C.IN_ULTIMATE | C.IN_LEFT]))
					sims.append(sim)
					cpus.append(brain(0, level, {"defend": 100, "act": 100}, 31 * trial + 5))
				# Early enough that even Easy can see the marker move before the landing.
				var surprise := (14 if what == "landing" else 34) + trial / 4
				for t: int in surprise + Brain.LEVELS[level].delay + 30:
					if t == surprise:
						match what:
							"cast":
								put(sims[1], 1, C.F.ULT_METER, C.ULT_MAX)
							"landing": put(sims[1], 1, C.F.ULT_X, at(sims[1], 1, C.F.ULT_X) + 300 * SUB)
							"mark": put(sims[1], 1, C.F.MARKS, 2)
							"slow": put(sims[1], 1, C.F.SLOW_T, 300)
					# A hit or a shove changes its own body, which it may feel at once.
					if sims[0].S.slice(H, H + F) != sims[1].S.slice(H, H + F):
						break
					var one := cpus[0].think(sims[0])
					var two := cpus[1].think(sims[1])
					# Compare what was understood as well as what was pressed.
					var differs := one != two or cpus[0]._ox != cpus[1]._ox or cpus[0]._o_guard != cpus[1]._o_guard
					if cpus[0]._foe_slot == 1 and cpus[1]._foe_slot == 1:
						differs = differs or cpus[0]._mark_left(1) != cpus[1]._mark_left(1) or cpus[0]._seen_rate(1) != cpus[1]._seen_rate(1)
					if differs:
						noticed[what] = true
						if t < surprise + cpus[0]._delay:
							early.append("%s at %d, changed at %d" % [what, t, surprise])
						break
					var cast := C.IN_ULTIMATE if what == "cast" and t == surprise else 0
					sims[0].step(PackedInt32Array([0, 0]))
					sims[1].step(PackedInt32Array([0, cast]))
		check(early.is_empty() and noticed.size() == 4, "%s notices a cast, a moved landing point, a mark and a slow no sooner than %d ticks: %s, noticed %s" % [level, Brain.LEVELS[level].delay, early, noticed.keys()])


func _drop(victim: String, gap: int, smart: bool) -> Dictionary:
	var sim := make(["kaden", victim])
	place(sim, 0, 0)
	place(sim, 1, gap, -1)
	put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
	var cpu := brain(1, "nightmare", {"defend": 100}, 7 + gap)
	var out := {"damage": 0, "direct": false, "early": 0, "guard": false}
	for t: int in 84:
		var bits := cpu.think(sim)
		sim.step(PackedInt32Array([C.IN_ULTIMATE | C.IN_RIGHT if t == 0 else 0, bits if smart and t > cpu._delay else 0]))
		var age := at(sim, 0, C.F.ULT_AGE)
		if age == Sim.HEAVENFALL_LAND and at(sim, 1, C.F.DAMAGE) > 0:
			out.direct = true
		if age >= Sim.HEAVENFALL_LAND and age <= Sim.HEAVENFALL_END:
			out.guard = out.guard or happened(sim, C.Ev.BLOCKED, 1) or happened(sim, C.Ev.EVADE, 1)
		for e: Array in sim.events:
			if e[0] == C.Ev.SWING and e[1] == 1 and at(sim, 0, C.F.ULT_STAGE) and age + int(cpu._me.moves[e[4]].first) <= Sim.HEAVENFALL_END:
				out.early += 1
	out.damage = at(sim, 1, C.F.DAMAGE)
	return out


func _heavenfall_defence() -> void:
	var taken := [0, 0]
	var direct := [0, 0]
	var early := 0
	var met := 0
	var cases := 0
	for victim: String in ROSTER:
		for gap: int in [60, 180, 320, 460, 600]:
			cases += 1
			for smart: int in 2:
				var r := _drop(victim, gap, smart == 1)
				taken[smart] += int(r.damage)
				direct[smart] += int(r.direct)
				if smart:
					early += int(r.early)
					met += int(r.guard)
	print("  Heavenfall on %d: direct hits %d standing, %d defending. Average damage %d and %d. Guarded or dodged %d" % [cases, direct[0], direct[1], taken[0] / cases / 10, taken[1] / cases / 10, met])
	check(direct[0] * 2 > cases, "the assisted landing hits most fighters who stand still")
	check(direct[1] * 4 <= cases, "a CPU that reads the marker usually leaves the centre")
	check(taken[1] * 2 <= taken[0], "a CPU that reads Heavenfall takes at most half the damage")
	check(early == 0, "it never swings at Kaden while he is protected (%d)" % early)


func _heavenfall_cast() -> void:
	var missed: Array[String] = []
	var stray := 0
	for gap: int in [-480, -340, -90, 90, 340, 480]:
		var sim := make(["kaden", "noel"])
		place(sim, 0, 0)
		place(sim, 1, gap)
		put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
		var cpu := brain(0)
		for t: int in 110:
			var bits := cpu.think(sim)
			var age := at(sim, 0, C.F.ULT_AGE)
			if at(sim, 0, C.F.ULT_STAGE) and bits and (bits & ~(C.IN_LEFT | C.IN_RIGHT) or age < Brain.HEAVENFALL_STEER or age >= Brain.HEAVENFALL_COMMIT):
				stray += 1
			sim.step(PackedInt32Array([bits, 0]))
			if at(sim, 0, C.F.ULT_AGE) == Sim.HEAVENFALL_END:
				break
		if at(sim, 0, C.F.ULT_USES) != 1 or at(sim, 1, C.F.DAMAGE) == 0:
			missed.append(str(gap))
	check(missed.is_empty(), "Kaden leaps at targets on both sides and connects, missed from %s" % [missed])
	check(stray == 0, "he steers only while the landing point can still move (%d)" % stray)
	var far := make(["kaden", "noel"])
	place(far, 0, -500)
	place(far, 1, 500)
	put(far, 0, C.F.ULT_METER, C.ULT_MAX)
	check(brain(0).think(far) & C.IN_ULTIMATE == 0, "Heavenfall is saved while the target is out of reach")
	# The assist trails a runner. Leading them moves the marker further than leaving the stick alone.
	var lead := [0, 0]
	for steer: int in 2:
		var sim := make(["kaden", "nolan"])
		place(sim, 0, -200)
		place(sim, 1, -120)
		put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
		var cpu := brain(0)
		for t: int in 58:
			var bits := cpu.think(sim)
			sim.step(PackedInt32Array([(C.IN_ULTIMATE | C.IN_RIGHT) if t == 0 else (bits if steer else 0), C.IN_RIGHT if t > 24 else 0]))
			if at(sim, 0, C.F.ULT_AGE) == Sim.HEAVENFALL_LAND:
				break
		lead[steer] = absi(at(sim, 1, C.F.X) - at(sim, 0, C.F.ULT_X)) / SUB
	check(lead[1] < lead[0], "steering lands closer to a runner (%d px, %d px without)" % [lead[1], lead[0]])


func _touchdown() -> void:
	var rolled := 0
	var punished := 0
	var caught := 0
	for victim: String in ROSTER:
		for gap: int in [120, 260, 420, 560]:
			var sim := make(["owen", victim])
			place(sim, 0, 0)
			place(sim, 1, gap, -1)
			put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
			var cpu := brain(1, "nightmare", {"defend": 100}, gap)
			for t: int in Sim.TOUCHDOWN_LAST + 2:
				var bits := cpu.think(sim)
				sim.step(PackedInt32Array([C.IN_ULTIMATE | C.IN_RIGHT if t == 0 else 0, bits if t > cpu._delay else 0]))
			caught += int(at(sim, 0, C.F.ULT_TARGET) == 1)
	check(caught * 10 <= ROSTER.size() * 4, "a CPU that reads the windup is ready to roll when the charge comes (%d of %d caught)" % [caught, ROSTER.size() * 4])
	for victim: String in ROSTER:
		var sim := make(["owen", victim])
		place(sim, 0, 0)
		place(sim, 1, -120)
		put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
		var cpu := brain(1, "nightmare", {"defend": 100})
		for t: int in Sim.TOUCHDOWN_LAST + 1:
			var bits := cpu.think(sim)
			rolled += int(t > cpu._delay and bits & C.IN_DODGE != 0)
			# Stand still: the point is what they would press.
			sim.step(PackedInt32Array([C.IN_ULTIMATE | C.IN_RIGHT if t == 0 else 0, 0]))
		var miss := make(["owen", victim])
		place(miss, 0, 0)
		place(miss, 1, 420, -1)
		put(miss, 0, C.F.ULT_METER, C.ULT_MAX)
		var hunter := brain(1, "nightmare", {"defend": 100}, 3)
		for t: int in 164:
			var bits := hunter.think(miss)
			miss.step(PackedInt32Array([C.IN_ULTIMATE | C.IN_RIGHT if t == 0 else 0, bits if t > hunter._delay else 0]))
			if not at(miss, 0, C.F.ULT_T) and t > 1:
				break
		punished += int(at(miss, 0, C.F.DAMAGE) > 0)
	check(rolled == 0, "nobody behind Owen dodges a charge that runs the other way (%d)" % rolled)
	print("  A finished Touchdown is punished by %d of %d" % [punished, ROSTER.size()])
	check(punished * 3 >= ROSTER.size(), "the recovery after Touchdown is used")


func _marks() -> void:
	var sim := make(["kyle", "noel", "kyle"])
	place(sim, 0, 0)
	place(sim, 1, 60)
	place(sim, 2, 500)
	put(sim, 1, C.F.MARK, 3) # the other Kyle's book is the visible one
	put(sim, 1, C.F.MARKS, 1 << 4 | 2)
	var first := brain(0)
	var other := brain(2)
	first.think(sim)
	other.think(sim)
	check(first._mark_left(1) == 2 and other._mark_left(1) == 1, "two Kyles read their own remaining knockouts")
	check(other._foe_slot == 1, "a marked fighter stays the preferred target")
	var scores := [0, 0]
	for marked: int in 2:
		var duel := make(["kyle", "noel"])
		place(duel, 0, 0)
		place(duel, 1, 60, -1)
		put(duel, 1, C.F.MARKS, marked)
		var kyle := brain(0, "nightmare", {"noise": 0})
		kyle.think(duel)
		kyle._best = null
		kyle._best_score = -10000
		kyle._score(kyle._me.by_id.heavy_side, 1, false)
		scores[marked] = kyle._best_score
	check(scores[1] > scores[0], "strikes on a marked fighter are worth more (%d, %d)" % [scores[0], scores[1]])
	var casts: Array[bool] = []
	for state: Array in [[0, 0], [2, 0], [1, 0], [2, 1900]]:
		var duel := make(["kyle", "noel"])
		place(duel, 0, 0)
		place(duel, 1, 90, -1)
		put(duel, 0, C.F.ULT_METER, C.ULT_MAX)
		put(duel, 1, C.F.MARKS, state[0])
		put(duel, 1, C.F.DAMAGE, state[1])
		casts.append(brain(0).think(duel) & C.IN_ULTIMATE != 0)
	check(casts == [true, false, true, true], "Holy Spin is cast to mark, to renew the last mark or to finish: %s" % [casts])


func _buffs() -> void:
	var duel := make(["noel", "nolan", "gavin"])
	place(duel, 0, 0)
	place(duel, 1, 100)
	place(duel, 2, 400)
	var wrong: Array[String] = []
	for state: Array in [[0, 0, 0, 0], [500, 40, 0, 0], [500, 10, 0, 0], [500, 40, 90, 0], [0, 0, 0, 300]]:
		put(duel, 1, C.F.ULT_T, state[0])
		put(duel, 1, C.F.ULT_AGE, state[1])
		put(duel, 1, C.F.SLOW_T, state[2])
		put(duel, 2, C.F.ULT_T, state[3])
		var cpu := brain(0)
		cpu.think(duel)
		for i: int in 3:
			if cpu._seen_rate(i) != duel.attack_pct(i):
				wrong.append("%s slot %d" % [state, i])
	check(wrong.is_empty(), "attack rates read from the delayed view follow the simulation's rules: %s" % [wrong])
	# Three quarters of the way to the threshold there is not enough to heal.
	var casts: Array[bool] = []
	for hurt: int in [100, 350]:
		var sim := make(["mason", "noel"])
		place(sim, 0, -500)
		place(sim, 1, 300)
		put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
		put(sim, 0, C.F.DAMAGE, hurt)
		casts.append(brain(0).think(sim) & C.IN_ULTIMATE != 0)
	check(casts == [false, true], "Mason saves the rosary until the healing counts: %s" % [casts])
	var honor := make(["natalie", "noel"])
	place(honor, 0, 0)
	place(honor, 1, 80, -1)
	put(honor, 0, C.F.ULT_METER, C.ULT_MAX)
	var natalie := brain(0, "nightmare", {"defend": 100, "act": 0, "punish": 0})
	var countered := false
	for t: int in 60:
		var bits := natalie.think(honor)
		# Hold a guard until she decides to answer from it.
		honor.step(PackedInt32Array([bits if bits & C.IN_ULTIMATE else (0 if at(honor, 0, C.F.ULT_STAGE) else C.IN_BLOCK), C.IN_HEAVY | C.IN_LEFT if t == 12 else 0]))
		countered = countered or (at(honor, 0, C.F.ULT_USES) == 1 and happened(honor, C.Ev.COUNTER, 0))
	check(countered, "Natalie answers a strike with High Honor straight from her guard")


## Mason's kick and palm and the spear lunge can end in a guard, but only after touching something.
func _guard_cancels() -> void:
	var found := 0
	var wrong: Array[String] = []
	for entry: Array in [["mason", "light_side", false], ["mason", "special_n", false], ["natalie", "weapon_light_side", true], ["natalie", "weapon_heavy_side", true]]:
		var sim := make([entry[0], "noel"], {"weapons": true})
		if entry[2]:
			sim._equip(0, 1)
		var start := sim.save_state()
		var move: Moves.Move = Moves.read(sim.loadouts[0]).by_id[entry[1]]
		if not move.hit_guard:
			continue
		found += 1
		for contact: int in 2:
			sim.load_state(start)
			place(sim, 0, 0)
			place(sim, 1, 95 if contact else 420, -1)
			var cpu := brain(0, "nightmare", {"defend": 100, "combo": 0})
			var guard_at := -1
			for t: int in move.free_at + 14:
				var bits := cpu.think(sim)
				if t < 7:
					bits = 0
				elif t == 7:
					bits = cpu._press(move, 1)
				sim.step(PackedInt32Array([bits, C.IN_BLOCK if contact else 0]))
				if t > 7 and guard_at < 0 and at(sim, 0, C.F.STATE) == C.St.BLOCK:
					guard_at = t - 7
			if contact and (guard_at < 0 or guard_at >= move.free_at):
				wrong.append("%s %s kept recovering (%d of %d)" % [entry[0], entry[1], guard_at, move.free_at])
			elif not contact and guard_at >= 0 and guard_at < move.free_at:
				wrong.append("%s %s guarded after a miss" % [entry[0], entry[1]])
	check(found == 3 and wrong.is_empty(), "three strikes end in an early guard after contact and never after a miss, found %d: %s" % [found, wrong])
