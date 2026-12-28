extends "res://Tests/sim/sim_test.gd"
@warning_ignore_start("integer_division")
## 2.0: the five new ultimates, chosen ultimates on other bodies, six pickup classes and both bows.
## Everything is driven through step() with player inputs. Pass a section name to run only that one.

const Arts = MatchSim.Arts
const Arrows = MatchSim.Arrows
const A = Arrows.A
const Brain = preload("res://Scripts/ai/ai_brain.gd")
const NEW := ["jovanni", "natalie", "annemarie", "younggeorge", "mastergeorge"]
const SECTIONS := ["timelines", "flashstep", "high_honor", "twin_tempest", "rising_master", "absolute_authority",
	"chosen_ultimates", "pickups", "bows", "bow_defence", "game_set", "cpu_duels", "rollback"]


func run() -> void:
	var only := OS.get_cmdline_user_args()
	for section: String in SECTIONS:
		if only.is_empty() or only.has(section):
			print("-- ", section)
			var began := Time.get_ticks_msec()
			call(section)
			print("   %s took %d ms" % [section, Time.get_ticks_msec() - began])


# ---------------------------------------------------------------- helpers

func fight(chars: Array, options: Dictionary = {}) -> MatchSim:
	var cfg := {"stocks": 3, "time": 0, "mode": "local", "arena": "summit", "seed": 23}
	cfg.merge(options, true)
	var players: Array = []
	for i in chars.size():
		var player := {"char": chars[i], "rarity": "standard", "team": options.get("teams", [0, 0, 0, 0, 0, 0])[i]}
		player["gear"] = {"weapon": options.weapons_of[i]} if options.has("weapons_of") and options.weapons_of[i] != "" else {}
		if options.has("customs") and options.customs[i] is Dictionary:
			player["custom"] = options.customs[i]
		players.append(player)
	cfg["players"] = players
	var sim := MatchSim.new()
	sim.setup(cfg, content.loadouts_for(cfg), content.arena(cfg.arena))
	for t in MatchSim.COUNTDOWN_TICKS:
		tick(sim)
	return sim


func tick(sim: MatchSim, held: Dictionary = {}, count: int = 1) -> void:
	var row := PackedInt32Array()
	row.resize(sim.n)
	for i: int in held:
		row[i] = held[i]
	for t in count:
		sim.step(row)


## Presses the ultimate. The caster is at age 0 afterwards.
func cast(sim: MatchSim, i: int = 0, extra: Dictionary = {}) -> void:
	put(sim, i, C.F.ULT_METER, C.ULT_MAX)
	var held := extra.duplicate()
	held[i] = int(held.get(i, 0)) | C.IN_ULTIMATE
	tick(sim, held)


func duel(caster: String, foe: String = "noel", gap: int = 90, damage: int = 0) -> MatchSim:
	var sim := fight([caster, foe])
	place(sim, 0, -40, 1)
	place(sim, 1, -40 + gap, -1, damage)
	return sim


## Runs `count` ticks and keeps every event of the types asked for, with the caster's age.
func record(sim: MatchSim, count: int, types: Array, held: Dictionary = {}, caster: int = 0) -> Array:
	var out: Array = []
	for t in count:
		tick(sim, held)
		for e: Array in sim.events:
			if e[0] in types:
				out.append([g(sim, caster, C.F.ULT_AGE)] + e)
	return out


func of_type(found: Array, type: int) -> Array:
	return found.filter(func(e: Array) -> bool: return e[1] == type)


# ---------------------------------------------------------------- shared contract

func timelines() -> void:
	for id: String in NEW:
		check(MatchSim.ULT_DURATION[id] == Arts.DURATION[id], "%s is registered with its duration" % id)
		var sim := duel(id, "noel", 1000)
		place(sim, 1, 600, -1)
		var weapon_life := 0
		sim._equip(0, 1)
		cast(sim)
		weapon_life = g(sim, 0, C.F.DURABILITY)
		check(g(sim, 0, C.F.ULT_AGE) == 0 and g(sim, 0, C.F.ULT_STAGE) == 1 and has_event(sim, C.Ev.ULTIMATE, 0)
			and g(sim, 0, C.F.ULT_METER) == 0 and g(sim, 0, C.F.ULT_USES) == 1, "%s activates at age 0, stage 1" % id)
		var right := true
		var supported := true
		for age in range(1, int(Arts.DURATION[id])):
			tick(sim, {1: C.IN_BLOCK if age % 90 < 60 else 0})
			if g(sim, 0, C.F.ULT_AGE) != age or g(sim, 0, C.F.ULT_STAGE) != Arts.stage_at(id, age):
				right = false
			if g(sim, 0, C.F.ULT_STAGE) > 0 and g(sim, 0, C.F.GROUNDED) == 1 and not sim._surface(g(sim, 0, C.F.X), g(sim, 0, C.F.Y)):
				supported = false
			if age == 10 and g(sim, 0, C.F.DURABILITY) != weapon_life:
				right = false
		check(right, "%s: every age has its documented stage and pauses durability" % id)
		check(supported, "%s: grounded always means standing on something" % id)
		tick(sim)
		check(g(sim, 0, C.F.ULT_T) == 0 and g(sim, 0, C.F.ULT_AGE) == 0 and g(sim, 0, C.F.ULT_STAGE) == 0, "%s ends clean after %d ticks" % [id, Arts.DURATION[id]])
		var x := g(sim, 0, C.F.X)
		tick(sim, {0: C.IN_LEFT}, 40)
		check(g(sim, 0, C.F.X) < x and g(sim, 0, C.F.GROUNDED) == 1, "%s can move again" % id)

		# Protected intro (Natalie: her counter), punishable recovery.
		var open := duel(id, "noel", 70)
		cast(open)
		while g(open, 0, C.F.ULT_STAGE) != 5:
			tick(open)
			place(open, 1, 500, -1)
			put(open, 1, C.F.STATE, C.St.IDLE)
			for f: int in [C.F.HITSTUN, C.F.HITLAG, C.F.FLAGS, C.F.VX, C.F.VY]:
				put(open, 1, f, 0)
		place(open, 1, g(open, 0, C.F.X) / C.SUB + 60, -1)
		var hurt := g(open, 0, C.F.DAMAGE)
		tick(open, {1: C.IN_LIGHT})
		tick(open, {}, 14)
		check(g(open, 0, C.F.DAMAGE) > hurt and g(open, 0, C.F.ULT_T) == 0, "%s: a jab in the recovery connects and ends the cast" % id)

		# A knockout ends everything.
		var gone := duel(id)
		cast(gone)
		tick(gone, {}, 60)
		gone._ko(0, C.H.SIZE, 0)
		check(g(gone, 0, C.F.ULT_T) == 0 and g(gone, 0, C.F.ULT_AUX) == 0 and g(gone, 0, C.F.ULT_TARGET) == -1, "%s: a knockout clears the cast" % id)


# ---------------------------------------------------------------- Jovanni

func flashstep() -> void:
	var sim := duel("jovanni", "noel", 300, 400)
	cast(sim)
	var hits := record(sim, 131, [C.Ev.ULT_IMPACT, C.Ev.KO])
	var order: Array = []
	for e: Array in of_type(hits, C.Ev.ULT_IMPACT):
		order.append(e[6])
	check(order == [0, 1, 2, 3, 4, 5], "five dash strikes and the finish connect in order %s" % [order])
	check(g(sim, 0, C.F.DMG_DEALT) >= 280 and g(sim, 0, C.F.DMG_DEALT) <= 420, "the whole sequence deals %.1f%%" % (g(sim, 0, C.F.DMG_DEALT) / 10.0))
	check(not of_type(hits, C.Ev.ULT_IMPACT).is_empty() and g(sim, 1, C.F.STATE) in [C.St.TUMBLE, C.St.DOWN, C.St.KO, C.St.AIR, C.St.GETUP], "the finish launches")

	# He crosses sides, faces his target and no single tick covers more than one stride.
	sim = duel("jovanni", "noel", 200)
	cast(sim)
	var sides: Array = []
	var longest := 0
	var x := g(sim, 0, C.F.X)
	for age in range(1, 78):
		tick(sim)
		longest = maxi(longest, absi(g(sim, 0, C.F.X) - x))
		x = g(sim, 0, C.F.X)
		if age >= 18 and (age - 18) % 12 == 7:
			sides.append(signi(g(sim, 1, C.F.X) - x))
			if signi(g(sim, 1, C.F.X) - x) != g(sim, 0, C.F.FACING):
				sides.append("wrong facing")
	check(sides == [-1, 1, -1, 1, -1], "he passes through his target every time %s" % [sides])
	check(longest <= Arts.FLASH_STRIDE * C.SUB, "fastest step %d px" % (longest / C.SUB))

	# Counterplay: guard, distance, the gap before the finish.
	sim = duel("jovanni", "noel", 300)
	cast(sim, 0, {1: C.IN_BLOCK})
	hits = record(sim, 40, [C.Ev.BLOCKED, C.Ev.HIT], {1: C.IN_BLOCK})
	check(of_type(hits, C.Ev.BLOCKED).size() >= 1 and of_type(hits, C.Ev.HIT).is_empty(), "the dashes can be blocked")
	sim = duel("jovanni", "noel", 90)
	cast(sim)
	for age in range(1, 81):
		tick(sim, {1: C.IN_BLOCK})
	place(sim, 1, g(sim, 0, C.F.X) / C.SUB + 60, -1)
	for f: int in [C.F.HITSTUN, C.F.HITLAG, C.F.FLAGS]:
		put(sim, 1, f, 0)
	put(sim, 1, C.F.STATE, C.St.IDLE)
	tick(sim, {1: C.IN_LIGHT})
	tick(sim, {}, 8)
	check(g(sim, 0, C.F.ULT_T) == 0 and g(sim, 0, C.F.DMG_TAKEN) > 0, "a quick answer in the gather interrupts the finish")

	# Several opponents: everybody gets a visit before anybody gets a second one.
	sim = fight(["jovanni", "noel", "mason", "owen"])
	for i in 4:
		place(sim, i, [-300, -120, 90, 320][i], 1 if i == 0 else -1)
	cast(sim)
	var visited: Array = []
	for age in range(1, 78):
		tick(sim)
		if age >= 18 and (age - 18) % 12 == 0:
			visited.append(g(sim, 0, C.F.ULT_TARGET))
	var first: Array = visited.slice(0, 3)
	first.sort()
	check(first == [1, 2, 3], "three opponents are visited in turn %s" % [visited])

	# Airborne and offstage targets never take him off the stage.
	for spot: Array in [[0, -330], [900, 60], [-1000, -200]]:
		sim = duel("jovanni", "noel", 100)
		cast(sim)
		var safe := true
		for age in range(1, 132):
			air(sim, 1, spot[0], spot[1])
			tick(sim)
			var px := g(sim, 0, C.F.X) / C.SUB
			safe = safe and px >= -660 and px <= 660 and g(sim, 0, C.F.Y) <= 0
		tick(sim, {}, 30)
		check(safe and g(sim, 0, C.F.GROUNDED) == 1 and g(sim, 0, C.F.FALLS) == 0, "target at %s: he stays over the stage and lands" % [spot])


# ---------------------------------------------------------------- Natalie

func high_honor() -> void:
	var sim := duel("natalie", "noel", 330)
	tick(sim, {0: C.IN_BLOCK}, 5)
	check(g(sim, 0, C.F.STATE) == C.St.BLOCK, "Natalie is guarding before High Honor")
	cast(sim, 0, {0: C.IN_BLOCK})
	check(has_event(sim, C.Ev.ULTIMATE, 0), "High Honor can start directly from a held guard")
	sim._damage(1, 0, PackedInt64Array([0, 0, 0, 0, 0, 0, 100, 40, 300, 200, 12, 0]), 1000, 1)
	check(has_event(sim, C.Ev.COUNTER, 0) and g(sim, 1, C.F.DAMAGE) > 0, "counter reaches an attacker at 330 px")

	sim = duel("natalie", "noel", 120, 300)
	cast(sim)
	var hits := record(sim, 131, [C.Ev.ULT_IMPACT])
	var order := hits.map(func(e: Array) -> int: return e[6])
	check(order == [0, 1, 2, 3], "three sweeps and the radial finish connect %s" % [order])
	check(g(sim, 0, C.F.DMG_DEALT) >= 300 and g(sim, 0, C.F.DMG_DEALT) <= 450, "together %.1f%%" % (g(sim, 0, C.F.DMG_DEALT) / 10.0))

	# The first attack is answered, the second one lands at half strength without breaking the stance.
	sim = duel("natalie", "noel", 70)
	cast(sim)
	var answered := record(sim, 26, [C.Ev.COUNTER, C.Ev.ULT_IMPACT, C.Ev.HIT], {1: C.IN_LIGHT})
	check(of_type(answered, C.Ev.COUNTER).size() == 1 and g(sim, 0, C.F.DAMAGE) == 0 and g(sim, 1, C.F.DAMAGE) > 0
		and g(sim, 0, C.F.ULT_AUX) == 1, "the first jab is turned around")
	var plain := duel("natalie", "noel", 70)
	plain._damage(1, 0, PackedInt64Array([0, 0, 0, 0, 0, 0, 100, 40, 300, 200, 12, 0]), 1000, 1)
	var normal := g(plain, 0, C.F.DAMAGE)
	sim._damage(1, 0, PackedInt64Array([0, 0, 0, 0, 0, 0, 100, 40, 300, 200, 12, 0]), 1000, 1)
	check(absi(g(sim, 0, C.F.DAMAGE) * 2 - normal) <= 2 and g(sim, 0, C.F.ULT_STAGE) > 0 and g(sim, 0, C.F.STATE) == C.St.IDLE,
		"the second one does half (%d of %d) and she keeps her stance" % [g(sim, 0, C.F.DAMAGE), normal])
	sim._damage(1, 0, PackedInt64Array([0, 0, 0, 0, 0, 0, 200, 40, 4000, 0, 12, 0]), 1000, 1)
	check(g(sim, 0, C.F.ULT_T) == 0 and g(sim, 0, C.F.STATE) == C.St.TUMBLE, "a heavy enough blow still breaks it")

	# Grabs and ultimates are attacks as well.
	sim = duel("natalie", "noel", 60)
	cast(sim)
	tick(sim, {1: C.IN_GRAB})
	tick(sim, {}, 24)
	check(g(sim, 0, C.F.ULT_AUX) == 1 and g(sim, 0, C.F.ULT_T) > 0 and g(sim, 0, C.F.GRAB_OTHER) == -1, "a grab is answered")
	sim = duel("natalie", "isaiah", 90)
	put(sim, 1, C.F.ULT_METER, C.ULT_MAX)
	cast(sim, 0, {1: C.IN_ULTIMATE | C.IN_LEFT})
	tick(sim, {}, 45)
	check(g(sim, 0, C.F.STOCKS) == 3 and not g(sim, 0, C.F.FLAGS) & C.FL_ABSOLUTE and g(sim, 0, C.F.ULT_AUX) == 1, "even Absolute Impact is turned aside once")
	sim = duel("natalie", "owen", 200)
	put(sim, 1, C.F.ULT_METER, C.ULT_MAX)
	cast(sim, 0, {1: C.IN_ULTIMATE | C.IN_LEFT})
	tick(sim, {}, 66)
	check(g(sim, 0, C.F.STOCKS) == 3 and g(sim, 1, C.F.ULT_TARGET) == -1 and g(sim, 0, C.F.ULT_AUX) == 1, "Touchdown runs past her once")
	sim = fight(["natalie", "natalie"])
	place(sim, 0, -60, 1)
	place(sim, 1, 60, -1)
	put(sim, 1, C.F.ULT_METER, C.ULT_MAX)
	cast(sim, 0, {1: C.IN_ULTIMATE})
	tick(sim, {}, 131)
	check(g(sim, 0, C.F.ULT_AUX) + g(sim, 1, C.F.ULT_AUX) >= 1, "two counters facing each other resolve")

	# Lingering defence ends with the timer.
	sim = duel("natalie", "noel", 1000)
	place(sim, 1, 600, -1)
	cast(sim)
	tick(sim, {}, 200)
	check(g(sim, 0, C.F.ULT_STAGE) == 0 and sim.resistance_pct(0) == 80 and sim.resistance_pct(0, true) == 80, "she stays guarded after the finish")
	tick(sim, {}, 280)
	check(sim.resistance_pct(0) == 100 and g(sim, 0, C.F.ULT_T) == 0, "until 480 ticks are over")


# ---------------------------------------------------------------- Anne Marie

func twin_tempest() -> void:
	var sim := duel("annemarie", "noel", 600)
	place(sim, 0, -240, 1)
	place(sim, 1, 470, -1)
	cast(sim)
	tick(sim, {}, 40)
	check(g(sim, 1, C.F.X) < 470 * C.SUB and g(sim, 1, C.F.WIND_T) > 0, "the outer current pulls from 550 px")
	tick(sim, {}, 74)
	check(has_event(sim, C.Ev.HIT, 1) and g(sim, 1, C.F.WIND_T) == 30, "the outer current feeds a stationary target to the burst")

	sim = duel("annemarie", "noel", 420, 300)
	cast(sim)
	var foot := g(sim, 0, C.F.ULT_X)
	var before := absi(g(sim, 1, C.F.X) - foot)
	var hits := record(sim, 113, [C.Ev.ULT_IMPACT, C.Ev.HIT])
	check(absi(g(sim, 1, C.F.X) - foot) < before / 3, "a standing opponent is drawn in from %d to %d px" % [before / C.SUB, absi(g(sim, 1, C.F.X) - foot) / C.SUB])
	check(of_type(hits, C.Ev.HIT).size() >= 2, "light impacts on the way: %d" % of_type(hits, C.Ev.HIT).size())
	check(of_type(hits, C.Ev.ULT_IMPACT).map(func(e: Array) -> int: return e[0]) == Arts.TEMPEST_PULSES, "pulses at their documented ages")
	var side := signi(g(sim, 1, C.F.X) - foot)
	tick(sim)
	check(has_event(sim, C.Ev.HIT, 1) and g(sim, 1, C.F.WIND_T) == 30 and g(sim, 1, C.F.STATE) == C.St.TUMBLE, "the burst launches")
	tick(sim, {}, 25)
	check(side == 0 or signi(g(sim, 1, C.F.X) - foot) == side, "outward")

	# The stronger inner pulses can catch a runner. Further out there is still an escape.
	sim = duel("annemarie", "noel", 330)
	cast(sim)
	tick(sim, {}, 34)
	tick(sim, {1: C.IN_RIGHT}, 24)
	check(g(sim, 1, C.F.DMG_TAKEN) > 0, "running from inside the inner current can no longer slip through the pulse")
	var left := {}
	for way: int in [C.IN_RIGHT, C.IN_RIGHT | C.IN_WALK]:
		sim = duel("annemarie", "noel", 450)
		cast(sim)
		tick(sim, {}, 34)
		var x := g(sim, 1, C.F.X)
		tick(sim, {1: way}, 24)
		left[way] = (g(sim, 1, C.F.X) - x) / C.SUB
	check(left[C.IN_RIGHT] > 60 and left[C.IN_RIGHT | C.IN_WALK] < 30, "running gains %d px in 24 ticks, walking %d" % [left[C.IN_RIGHT], left[C.IN_RIGHT | C.IN_WALK]])

	# Air control is disrupted, not removed.
	var drift := {}
	for wind in [0, 60]:
		sim = duel("annemarie", "noel", 300)
		air(sim, 1, 0, -500)
		put(sim, 1, C.F.WIND_T, wind)
		tick(sim, {1: C.IN_RIGHT}, 12)
		drift[wind] = g(sim, 1, C.F.X)
		tick(sim, {1: C.IN_DOWN})
		drift["fast%d" % wind] = g(sim, 1, C.F.FASTFALL)
		tick(sim)
		tick(sim, {1: C.IN_JUMP})
		drift["jump%d" % wind] = g(sim, 1, C.F.VY)
	check(drift[60] > 0 and drift[60] < drift[0] * 7 / 10, "wind cuts the drift: %d to %d" % [drift[0], drift[60]])
	check(drift.fast0 == 1 and drift.fast60 == 0 and drift.jump60 < 0, "no fast fall in the wind, the double jump still works")

	# The edge holds a standing fighter, and the caster can be stopped by a strong hit only.
	sim = duel("annemarie", "noel", 100)
	place(sim, 0, 560, 1)
	place(sim, 1, 655, -1)
	cast(sim)
	tick(sim, {}, 113)
	check(g(sim, 1, C.F.FALLS) == 0, "nobody is pulled over an edge")
	sim = duel("annemarie", "noel", 600)
	cast(sim)
	tick(sim, {}, 40)
	sim._damage(1, 0, PackedInt64Array([0, 0, 0, 0, 0, 0, 40, 40, 200, 0, 12, 0]), 1000, 1)
	check(g(sim, 0, C.F.ULT_STAGE) == 2 and g(sim, 0, C.F.DAMAGE) > 0, "a light hit does not stop the winds")
	sim._damage(1, 0, PackedInt64Array([0, 0, 0, 0, 0, 0, 200, 40, 4000, 0, 12, 0]), 1000, 1)
	check(g(sim, 0, C.F.ULT_T) == 0, "a launching hit does")


# ---------------------------------------------------------------- Young George

func rising_master() -> void:
	var sim := duel("younggeorge", "noel", 80, 300)
	cast(sim)
	var hits := record(sim, 103, [C.Ev.ULT_IMPACT])
	var order := hits.map(func(e: Array) -> int: return e[6])
	check(order == [0, 1, 2, 3, 4, 5, 6, 7], "hands, kicks and cane connect as one sequence %s" % [order])
	check(g(sim, 0, C.F.ULT_AUX) == 8 and g(sim, 0, C.F.MAX_COMBO) == 8, "and count as an eight hit combo (%d)" % g(sim, 0, C.F.MAX_COMBO))
	check(g(sim, 0, C.F.DMG_DEALT) >= 400 and g(sim, 0, C.F.DMG_DEALT) <= 620, "together %.1f%%" % (g(sim, 0, C.F.DMG_DEALT) / 10.0))
	check(g(sim, 1, C.F.STATE) == C.St.TUMBLE, "the cane launches")
	sim = duel("younggeorge", "noel", 560)
	cast(sim)
	hits = record(sim, 149, [C.Ev.ULT_IMPACT])
	check(hits.is_empty(), "an opponent who keeps away is not hit")
	place(sim, 0, 640, 1)
	place(sim, 1, 0, -1)
	tick(sim, {}, 3)
	cast(sim)
	tick(sim, {}, 103)
	check(g(sim, 0, C.F.GROUNDED) == 1 and g(sim, 0, C.F.X) <= 660 * C.SUB, "he does not walk off the edge")


# ---------------------------------------------------------------- Master George

func absolute_authority() -> void:
	var sim := duel("mastergeorge", "noel", 600, 0)
	cast(sim)
	var hits := record(sim, 99, [C.Ev.ULT_IMPACT, C.Ev.HIT])
	var waves := of_type(hits, C.Ev.ULT_IMPACT)
	check(waves.size() == 2 and waves[0][0] == 60 and waves[0][5] == -1 and waves[1][5] == 1, "released at 60, then it reaches the opponent %s" % [waves])
	var reached: int = waves[1][0] if waves.size() > 1 else 0
	check(reached == 60 + 600 / 64, "travels 64 px per tick (hit at age %d)" % reached)
	check(g(sim, 1, C.F.DMG_TAKEN) >= 250, "%.1f%% at 600 px" % (g(sim, 1, C.F.DMG_TAKEN) / 10.0))
	tick(sim, {}, 100)
	check(g(sim, 1, C.F.FALLS) == 1 and g(sim, 0, C.F.KOS) == 1, "the launch takes a stock from an unhurt opponent near the edge")

	# Not an automatic win: guard, jump, dodge.
	sim = duel("mastergeorge", "noel", 300)
	cast(sim)
	tick(sim, {}, 50)
	hits = record(sim, 30, [C.Ev.HIT, C.Ev.BLOCKED], {1: C.IN_BLOCK})
	check(of_type(hits, C.Ev.BLOCKED).size() == 1 and of_type(hits, C.Ev.HIT).is_empty(), "blocked")
	sim = duel("mastergeorge", "noel", 300)
	cast(sim)
	tick(sim, {}, 45)
	hits = record(sim, 54, [C.Ev.HIT], {1: C.IN_JUMP})
	check(hits.is_empty() and g(sim, 1, C.F.DAMAGE) == 0, "jumped over")
	sim = duel("mastergeorge", "noel", 300)
	cast(sim)
	tick(sim, {}, 58)
	hits = record(sim, 41, [C.Ev.HIT], {1: C.IN_DODGE})
	check(hits.is_empty(), "dodged")

	# Every floor, both directions, each opponent once, allies never.
	sim = fight(["mastergeorge", "noel", "mason", "owen", "kyle", "logan"], {"arena": "dojo", "teams": [1, 2, 2, 2, 1, 2], "friendly_fire": true})
	var spots := [[0, 0], [-330, -170], [330, -170], [600, 0], [200, 0], [-600, 0]]
	for i in 6:
		place(sim, i, spots[i][0], 1)
		put(sim, i, C.F.Y, int(spots[i][1]) * C.SUB)
		put(sim, i, C.F.PLATFORM, sim._platform_at(g(sim, i, C.F.X), g(sim, i, C.F.Y)))
	cast(sim)
	hits = record(sim, 99, [C.Ev.HIT])
	var victims := hits.map(func(e: Array) -> int: return e[2])
	victims.sort()
	check(victims == [1, 2, 3, 5], "platforms and both sides, once each, no ally %s" % [victims])


# ---------------------------------------------------------------- any ultimate on any body

func chosen_ultimates() -> void:
	var seen := {}
	for id: String in MatchSim.ULT_DURATION:
		var cfg := {"stocks": 3, "mode": "local", "arena": "summit", "seed": 5, "players": [{"char": "noel"}, {"char": "gavin"}]}
		var loads: Array[Dictionary] = []
		for l: Dictionary in content.loadouts_for(cfg):
			loads.append(l.duplicate())
		loads[0]["ultimate_id"] = id
		var sim := MatchSim.new()
		sim.setup(cfg, loads, content.arena("summit"))
		tick(sim, {}, MatchSim.COUNTDOWN_TICKS)
		place(sim, 0, -45, 1)
		place(sim, 1, 45, -1)
		cast(sim)
		var effect := g(sim, 0, C.F.ULT_T) == int(MatchSim.ULT_DURATION[id])
		var full := effect
		for t in 130:
			tick(sim)
			effect = effect and g(sim, 0, C.F.STATE) != C.St.KO
		var touched := g(sim, 1, C.F.DAMAGE) > 0 or g(sim, 1, C.F.FALLS) > 0 or sim.movement_pct(1) != 100 or sim.resistance_pct(0) != 100
		seen[id] = full and effect and touched
	check(seen.size() == 15 and not seen.values().has(false), "Noel's body performs all fifteen ultimates %s" % [seen])

	# The body's own ultimate is gone, and the rules follow the choice.
	var cfg := {"stocks": 3, "mode": "local", "arena": "summit", "seed": 5, "players": [{"char": "gavin"}, {"char": "kyle"}]}
	var loads: Array[Dictionary] = []
	for l: Dictionary in content.loadouts_for(cfg):
		loads.append(l.duplicate())
	loads[0]["ultimate_id"] = "natalie"
	var sim := MatchSim.new()
	sim.setup(cfg, loads, content.arena("summit"))
	tick(sim, {}, MatchSim.COUNTDOWN_TICKS)
	cast(sim)
	tick(sim, {}, 20)
	check(sim.ultimate_id(0) == "natalie" and sim.ultimate_id(1) == "kyle" and sim.attack_pct(0) == 100 and sim.movement_pct(1) == 100
		and sim.resistance_pct(0) == 50, "no trace of the body's own field")

	# The real custom fighter route through Content.
	if root.get_node_or_null("Content") == null:
		content.name = "Content"
		root.add_child(content)
	var Custom: Script = load("res://Scripts/story/custom_fighter.gd")
	var data: Dictionary = Custom.validated({"base": "mason", "moveset": "kaden", "ultimate": "jovanni", "name": "Test",
		"stats": Custom.preset("Balanced Fighter"), "gear": {}})
	if data.is_empty():
		check(false, "custom_fighter.gd accepts a plain custom build")
		return
	sim = fight(["mason", "noel"], {"customs": [data, null]})
	place(sim, 0, -100, 1)
	place(sim, 1, 60, -1)
	cast(sim)
	var hits := record(sim, 131, [C.Ev.ULT_IMPACT])
	check(sim.loadouts[0].id == "mason" and sim.ultimate_id(0) == "jovanni" and hits.size() == 6, "a custom Mason lands Flashstep (%d contacts)" % hits.size())


# ---------------------------------------------------------------- pickups

func pickups() -> void:
	var shop_weapons := ["steel_sword", "spear", "fans", "training_cane", "cane", "short_bow", "longbow", "batons", "dual_swords", "practice_sword", "bamboo_staff"]
	var kinds := {}
	for weapon: String in shop_weapons:
		var sim := fight(["noel", "kyle"], {"weapons_of": [weapon, ""]})
		var kind := str(sim.loadouts[0].weapon.kind)
		kinds[kind] = true
		var slot := g(sim, 0, C.F.PICKUP_SLOT)
		sim.S[C.H.PICKUP_T + slot] = 1
		tick(sim)
		place(sim, 0, sim.S[C.H.PICKUP_X + slot] / C.SUB + 60, 1)
		place(sim, 1, -600, 1)
		var item := sim.nearest_pickup(0)
		tick(sim, {0: C.IN_WEAPON})
		var took := g(sim, 0, C.F.WEAPON) == 1 and has_event(sim, C.Ev.PICKUP, 0)
		var life := g(sim, 0, C.F.DURABILITY_MAX) == int(sim.loadouts[0].duration)
		tick(sim, {}, 20)
		tick(sim, {0: C.IN_WEAPON})
		var drops := sim.dropped_weapons()
		check(sim.pickup_kind(slot) == kind and not item.is_empty() and int(item.id) == slot / C.OTHER_SITE and took and life
			and drops.size() == 1 and drops[0].kind == kind and int(sim.nearest_pickup(0).id) == C.PICKUP_SLOTS.size(),
			"%s is spawned, taken and dropped as %s" % [weapon, kind])
		tick(sim)
		tick(sim, {0: C.IN_WEAPON})
		check(g(sim, 0, C.F.WEAPON) == 1 and g(sim, 0, C.F.DURABILITY) < g(sim, 0, C.F.DURABILITY_MAX), "%s can be picked up again and is not renewed" % weapon)
	check(kinds.size() == C.WEAPON_KINDS.size(), "all %d kinds covered" % kinds.size())

	# Six fighters, six classes, six separate places on every arena.
	var crowded: Array = []
	for arena: String in content.arena_ids():
		var sim := fight(["noel", "kyle", "mason", "owen", "kaden", "logan"], {"arena": arena,
			"weapons_of": ["spear", "fans", "cane", "short_bow", "longbow", "steel_sword"]})
		var spots := {}
		for slot: int in C.PICKUP_SLOTS:
			spots[Vector2i(sim.S[C.H.PICKUP_X + slot], sim.S[C.H.PICKUP_Y + slot])] = true
			if sim.S[C.H.PICKUP_T + slot] <= 0 or not sim._surface(sim.S[C.H.PICKUP_X + slot], sim.S[C.H.PICKUP_Y + slot]) or sim.pickup_kind(slot) == "":
				spots["bad"] = true
		if spots.size() != 6 or spots.has("bad"):
			crowded.append(arena)
	check(crowded.is_empty(), "six classes have six supported sites on every arena %s" % [crowded])


# ---------------------------------------------------------------- bows

func archer(weapon: String, gap: int, foe: String = "noel") -> MatchSim:
	var sim := fight(["mason", foe], {"weapons_of": [weapon, ""]})
	place(sim, 0, -600, 1)
	place(sim, 1, -600 + gap, -1)
	sim._equip(0, 1)
	tick(sim, {}, C.DRAW_TICKS + 1)
	return sim


## The quick forward shot. A neutral light with a bow strikes with its limbs.
func quick(sim: MatchSim) -> int:
	return C.IN_LIGHT | (C.IN_RIGHT if g(sim, 0, C.F.FACING) > 0 else C.IN_LEFT)


## Runs until an arrow flies. False when none appears within two seconds.
func loose(sim: MatchSim) -> bool:
	tick(sim, {0: quick(sim)})
	for t in 120:
		if not sim.projectiles().is_empty():
			return true
		tick(sim)
	return false


## One forward shot. Returns {release, hit, dealt, speed, ended, reason, moved}.
func shoot(sim: MatchSim, held: int = 0, button: int = 0) -> Dictionary:
	var out := {"release": -1, "hit": -1, "ended": -1, "reason": -1, "at": 0, "origin": Vector2i.ZERO, "speed": 0, "vy": 0, "moved": 0, "poses": []}
	var x := g(sim, 0, C.F.X)
	tick(sim, {0: button if button else quick(sim)})
	for t in range(1, 200):
		var base := C.H.SIZE
		var pose := Arrows.pose(sim.S, base, sim.loadouts[0])
		if not pose.is_empty() and out.release < 0:
			out.poses.append(pose)
		tick(sim, {0: held})
		for e: Array in sim.events:
			if e[0] == C.Ev.PROJECTILE and out.release < 0:
				out.release = t
				out.moved = (g(sim, 0, C.F.X) - x) / C.SUB
				out.origin = Vector2i(e[2] - g(sim, 0, C.F.X), e[3] - g(sim, 0, C.F.Y)) / C.SUB
				var flying := sim.projectiles()
				out.count = flying.size()
				if not flying.is_empty():
					out.speed = flying[0].vx
					out.vy = flying[0].vy
			elif e[0] == C.Ev.PROJECTILE_END and out.ended < 0:
				out.ended = t
				out.reason = e[5]
				out.at = e[2] / C.SUB
			elif e[0] == C.Ev.HIT and e[1] == 1 and out.hit < 0:
				out.hit = t
		if out.ended >= 0:
			break
	out["dealt"] = g(sim, 1, C.F.DAMAGE)
	return out


func bows() -> void:
	var data := {}
	for bow: String in C.BOW_KINDS:
		var sim := archer(bow, 260)
		var shot := shoot(sim)
		data[bow] = shot
		check(shot.release > 5 and shot.hit > shot.release and shot.reason == C.End.HIT and shot.dealt > 0,
			"%s: drawn, released at %d, hits at %d for %.1f%%" % [bow, shot.release, shot.hit, shot.dealt / 10.0])
		check(sim.projectiles().is_empty() and g(sim, 0, C.F.HITS) == 1 and g(sim, 0, C.F.DMG_DEALT) == shot.dealt, "%s: one arrow, one hit, credited" % bow)
		check(shot.poses.size() >= shot.release - 2 and shot.poses.size() > 0 and shot.poses[0].nocked and shot.poses[-1].draw == 1000 and shot.poses[-1].kind == bow,
			"%s: full draw before the arrow leaves (%d drawn frames)" % [bow, shot.poses.size()])
		var walk := archer(bow, 1100)
		data[bow + "_walk"] = shoot(walk, C.IN_RIGHT).moved
		var back := archer(bow, 1100)
		place(back, 0, 0, 1)
		place(back, 1, 600, -1)
		tick(back, {0: quick(back)})
		tick(back, {0: C.IN_LEFT}, 9)
		check(g(back, 0, C.F.FACING) == 1 and g(back, 0, C.F.X) < 0, "%s: walking back keeps the aim" % bow)
		# Range, measured where nothing is in the way.
		var free := archer(bow, 1200, "noel")
		# Leave the target out of collision for the full flight, independent of fall speed.
		put(free, 1, C.F.INVULN, 200)
		var x := g(free, 0, C.F.X) / C.SUB
		var flown := shoot(free)
		data[bow + "_range"] = int(flown.at) - x
		check(flown.reason in [C.End.FADED, C.End.TERRAIN], "%s: a miss ends by itself after %d px" % [bow, data[bow + "_range"]])
		# Tilting.
		var up := shoot(archer(bow, 1200), C.IN_UP, C.IN_HEAVY)
		var level := shoot(archer(bow, 1200), 0, C.IN_HEAVY)
		check(up.vy < level.vy, "%s: holding up raises the shot (%d, level %d)" % [bow, up.vy, level.vy])
	var short: Dictionary = data.short_bow
	var long: Dictionary = data.longbow
	check(short.release < long.release, "short bow draws faster: %d against %d ticks" % [short.release, long.release])
	check(short.dealt < long.dealt, "longbow hits harder: %.1f against %.1f%%" % [long.dealt / 10.0, short.dealt / 10.0])
	check(data.short_bow_walk > data.longbow_walk, "short bow moves more while aiming: %d against %d px" % [data.short_bow_walk, data.longbow_walk])
	check(data.longbow_range > data.short_bow_range, "longbow flies further: %d against %d px" % [data.longbow_range, data.short_bow_range])

	# Charging the heavy shot. The string is held while the button is.
	var tilted := archer("short_bow", 1200)
	shoot(tilted, C.IN_UP, C.IN_HEAVY)
	tick(tilted, {}, 60)
	check(g(tilted, 0, C.F.AIM) == 0 and Arrows.pose(tilted.S, C.H.SIZE, tilted.loadouts[0]).is_empty(), "the tilt is gone once the shot is over")
	var results: Array = []
	for hold in [1, 90]:
		var sim := archer("longbow", 420)
		var charge := -1
		for t in 200:
			tick(sim, {0: C.IN_HEAVY if t < hold else 0})
			for e: Array in sim.events:
				if e[0] == C.Ev.PROJECTILE:
					charge = e[6]
		results.append([charge, g(sim, 1, C.F.DMG_TAKEN)])
	check(results[0][0] < 200 and results[1][0] == 1000 and results[1][1] > results[0][1] and results[0][1] > 0, "a full draw hits harder %s" % [results])

	# Both facings are mirror images.
	var ends: Array = []
	for f: int in [1, -1]:
		var sim := archer("longbow", 100)
		place(sim, 0, -300 * f, f)
		place(sim, 1, 0, -f)
		var shot := shoot(sim)
		ends.append([shot.release, shot.hit, shot.dealt, int(shot.speed) * f, shot.origin.x * f])
	check(ends[0] == ends[1], "left and right shots are equal %s" % [ends])

	# At most three arrows per archer.
	var many := archer("short_bow", 1200)
	air(many, 1, 600, -900)
	var most := 0
	for t in 400:
		tick(many, {0: quick(many) if t % 2 == 0 else 0})
		most = maxi(most, many.projectiles().size())
	check(most >= 1 and most <= Arrows.SLOTS, "never more than three in the air (%d)" % most)

	# Without a bow in the match the snapshot has no arrow region.
	var plain := fight(["noel", "kyle"])
	check(plain.S.size() == C.H.SIZE + 2 * C.F.SIZE and plain.projectiles().is_empty() and Arrows.valid(plain.S, 2), "no bow, no arrow region")


func bow_defence() -> void:
	var sim := archer("longbow", 420)
	var blocked := false
	tick(sim, {0: quick(sim), 1: C.IN_BLOCK})
	for t in 90:
		tick(sim, {1: C.IN_BLOCK})
		blocked = blocked or has_event(sim, C.Ev.BLOCKED, 1)
	check(blocked and g(sim, 1, C.F.DAMAGE) == 0 and g(sim, 0, C.F.HITLAG) == 0, "an arrow can be blocked")

	# A jab started as the arrow comes in. Timed right it knocks the arrow away, too early or late it does not,
	# and it never does both.
	for tilt: int in [0, C.IN_DOWN]:
		var saved_by := 0
		var mixed := false
		for distance in range(90, 330, 15):
			sim = archer("longbow", 420)
			tick(sim, {0: quick(sim)})
			var reason := -1
			var jabbed := false
			for t in 90:
				var near := false
				for q: Dictionary in sim.projectiles():
					near = near or absi(int(q.x) - g(sim, 1, C.F.X)) < distance * C.SUB
				tick(sim, {0: tilt if t == 0 else 0, 1: C.IN_LIGHT if near and not jabbed else 0})
				jabbed = jabbed or near
				for e: Array in sim.events:
					if e[0] == C.Ev.PROJECTILE_END:
						reason = e[5]
						mixed = mixed or e[6] != 1
				if reason >= 0:
					break
			saved_by += int(reason == C.End.DEFLECTED)
			mixed = mixed or not jabbed or reason not in [C.End.DEFLECTED, C.End.HIT] or (reason == C.End.DEFLECTED) != (g(sim, 1, C.F.DAMAGE) == 0)
		if tilt == 0:
			check(saved_by >= 1 and saved_by < 16 and not mixed, "a jab knocks an arrow away in %d of 16 timings" % saved_by)
		else:
			check(saved_by == 0 and not mixed, "one tick of downward aim passes under the jab in all 16 timings")

	# Natalie answers it, Anne Marie's wind takes it.
	for id: String in ["natalie", "annemarie"]:
		sim = archer("longbow", 620, id)
		tick(sim, {0: quick(sim)})
		cast(sim, 1)
		var reasons: Array = []
		var hits := 0
		for t in 110:
			tick(sim, {0: quick(sim) if t in [50, 51] else 0})
			for e: Array in sim.events:
				if e[0] == C.Ev.PROJECTILE_END:
					reasons.append(e[5])
				if e[0] == C.Ev.HIT and e[1] == 1:
					hits += 1
		if id == "natalie":
			check(not reasons.is_empty() and reasons[0] == C.End.BLOCKED and g(sim, 1, C.F.ULT_AUX) == 1 and g(sim, 0, C.F.DAMAGE) == 0, "natalie turns the first arrow aside without reaching the archer %s" % [reasons])
		else:
			check(reasons.has(C.End.DEFLECTED) and hits == 0, "twin tempest blows arrows away %s" % [reasons])

	# Allies, dodges and invulnerable fighters are passed.
	sim = fight(["mason", "noel", "kyle"], {"weapons_of": ["longbow", "", ""], "teams": [1, 1, 2]})
	place(sim, 0, -600, 1)
	place(sim, 1, -400, -1)
	place(sim, 2, -200, -1)
	sim._equip(0, 1)
	tick(sim, {}, 16)
	tick(sim, {0: quick(sim)})
	tick(sim, {}, 90)
	check(g(sim, 1, C.F.DAMAGE) == 0 and g(sim, 2, C.F.DAMAGE) > 0, "it flies past an ally into the opponent")

	# Discarding the bow or losing a stock does not take back a shot, the end of the match does.
	sim = archer("longbow", 1200)
	check(loose(sim), "a shot is in the air")
	sim._ko(0, C.H.SIZE, 0)
	tick(sim)
	check(sim.projectiles().size() == 1, "an arrow outlives its archer's stock")
	sim._end_match(1, 0)
	check(sim.projectiles().is_empty() and Arrows.valid(sim.S, 2), "and is gone when the match is decided")

	# Validation of foreign snapshots.
	sim = archer("longbow", 1200)
	loose(sim)
	var o := Arrows.offset(2)
	var good := Arrows.valid(sim.S, 2)
	var refused := true
	for bad: Array in [[A.LIVE, 2], [A.KIND, 5], [A.X, 1 << 40], [A.VX, 1 << 30], [A.AGE, -1], [A.LIFE, 0], [A.DMG, 1 << 20], [A.W, 0], [A.RANGE, -4]]:
		var s := sim.save_state()
		s[o + int(bad[0])] = bad[1]
		refused = refused and not Arrows.valid(s, 2)
	var stale := sim.save_state()
	stale[o + A.SIZE + A.X] = 9 # a dead slot must be empty
	check(good and refused and not Arrows.valid(stale, 2) and not Arrows.valid(sim.S.slice(0, -1), 2), "damaged arrow data is refused")


# ---------------------------------------------------------------- final score

func game_set() -> void:
	# Attacks already winding up can finish their animations after the bell.
	# They cannot release a new arrow or add a hit to the final score.
	var sim := archer("longbow", 420)
	tick(sim, {0: quick(sim)})
	tick(sim, {}, 5)
	sim._end_match(1, 1)
	var late := record(sim, 60, [C.Ev.PROJECTILE, C.Ev.HIT])
	check(late.is_empty() and sim.projectiles().is_empty() and g(sim, 1, C.F.DAMAGE) == 0, "no arrow leaves the bow after game set")
	sim = duel("noel", "mason", 60)
	tick(sim, {0: C.IN_LIGHT, 1: C.IN_HEAVY})
	sim._end_match(1, 1)
	late = record(sim, 20, [C.Ev.HIT])
	check(late.is_empty() and g(sim, 0, C.F.HITS) == 0 and g(sim, 1, C.F.DAMAGE) == 0, "no jab scores after game set")

	sim = duel("noel", "mason", 60)
	tick(sim, {0: C.IN_GRAB})
	tick(sim, {0: C.IN_RIGHT}, 16)
	var throwing := g(sim, 0, C.F.STATE) == C.St.THROW and g(sim, 1, C.F.STATE) == C.St.THROWN
	sim._end_match(1, 1)
	late = record(sim, 40, [C.Ev.THROW, C.Ev.HIT])
	check(throwing and late.is_empty() and g(sim, 1, C.F.GRAB_OTHER) == -1 and g(sim, 1, C.F.DAMAGE) == 0, "game set releases a pending throw without damage")

	sim = duel("noel", "mason", 60)
	put(sim, 1, C.F.LAST_HIT_BY, 0)
	put(sim, 1, C.F.LAST_HIT_T, 60)
	air(sim, 1, 0, 2000)
	sim._end_match(0, 1)
	tick(sim)
	check(has_event(sim, C.Ev.KO, 1) and g(sim, 1, C.F.STOCKS) == 3 and g(sim, 1, C.F.FALLS) == 0 and g(sim, 0, C.F.KOS) == 0,
		"a fall during victory leaves stocks, falls and KOs unchanged")


# ---------------------------------------------------------------- real matches

## Trigger each ultimate against a CPU who runs, jumps, guards and hits back.
func cpu_duels() -> void:
	for id: String in NEW:
		var sim := fight([id, "noel"], {"stocks": 60, "arena": "dojo", "weapon_interval": 10})
		var brains: Array = []
		for i in 2:
			var brain := Brain.new()
			brain.setup(i, "hard", 700 + i)
			brains.append(brain)
		var casts := 0
		var landed := 0
		var knockouts := 0
		var stopped := 0
		var dealt := 0
		var from := 0
		var active := false
		for t in 6000:
			var row := PackedInt32Array([brains[0].think(sim), brains[1].think(sim)])
			var free := g(sim, 0, C.F.STATE) <= C.St.CROUCH and g(sim, 0, C.F.GROUNDED) == 1 and g(sim, 0, C.F.ULT_T) == 0
			var near := absi(g(sim, 0, C.F.X) - g(sim, 1, C.F.X)) < 260 * C.SUB and absi(g(sim, 0, C.F.Y) - g(sim, 1, C.F.Y)) < 60 * C.SUB
			put(sim, 0, C.F.ULT_METER, 0)
			# A CPU can spend just one tick in neutral between attacks. Use that opening.
			if free and near and g(sim, 0, C.F.HITLAG) == 0 and sim.can_target(0, 1):
				put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
				put(sim, 0, C.F.IN_PREV, g(sim, 0, C.F.IN_PREV) & ~C.IN_ULTIMATE)
				row[0] = C.IN_ULTIMATE | (C.IN_RIGHT if g(sim, 1, C.F.X) >= g(sim, 0, C.F.X) else C.IN_LEFT)
				from = g(sim, 0, C.F.DMG_DEALT)
			sim.step(row)
			if has_event(sim, C.Ev.ULTIMATE, 0):
				casts += 1
				active = true
			if active and (g(sim, 0, C.F.ULT_STAGE) == 0 or g(sim, 0, C.F.ULT_STAGE) == 5):
				active = false
				stopped += int(g(sim, 0, C.F.ULT_T) == 0)
				landed += int(g(sim, 0, C.F.DMG_DEALT) > from)
				dealt += g(sim, 0, C.F.DMG_DEALT) - from
			if has_event(sim, C.Ev.KO, 1) and g(sim, 0, C.F.ULT_T) > 0:
				knockouts += 1
		check(casts >= 8 and landed > 0 and sim.S[C.H.PHASE] == C.Ph.FIGHT,
			"%s against a moving CPU: %d casts, %d connected, %d stopped early, %.1f%% on average, %d knockouts" % [
			id, casts, landed, stopped, dealt / 10.0 / maxi(1, casts), knockouts])

	# Both bows in the hands of a CPU for a whole match.
	for bow: String in C.BOW_KINDS:
		var sim := fight(["mason", "gavin"], {"stocks": 2, "time": 90, "weapons_of": [bow, ""], "arena": "dojo", "weapon_interval": 5})
		var brains: Array = []
		for i in 2:
			var brain := Brain.new()
			brain.setup(i, "hard", 810 + i)
			brains.append(brain)
		var count := {C.Ev.PROJECTILE: 0, C.Ev.PROJECTILE_END: 0, "hit": 0}
		var ticks := 0
		while sim.S[C.H.PHASE] == C.Ph.FIGHT and ticks < 7500:
			if ticks == 60 and g(sim, 0, C.F.WEAPON) == 0 and g(sim, 0, C.F.STATE) <= C.St.AIR:
				sim._equip(0, 1)
			sim.step(PackedInt32Array([brains[0].think(sim), brains[1].think(sim)]))
			ticks += 1
			for e: Array in sim.events:
				if count.has(e[0]):
					count[e[0]] += 1
				if e[0] == C.Ev.PROJECTILE_END and e[5] == C.End.HIT:
					count.hit += 1
		check(sim.S[C.H.PHASE] == C.Ph.GAME_SET and count[C.Ev.PROJECTILE] - count[C.Ev.PROJECTILE_END] <= Arrows.SLOTS,
			"a CPU match with the %s ends normally: %d arrows, %d hits, %d ticks" % [bow, count[C.Ev.PROJECTILE], count.hit, ticks])


# ---------------------------------------------------------------- determinism

func rollback() -> void:
	var setups := [
		[["jovanni", "natalie", "annemarie", "younggeorge", "mastergeorge", "kaden"], ["short_bow", "", "", "longbow", "", ""], "citadel", [0, 0, 0, 0, 0, 0]],
		[["natalie", "noel", "mastergeorge", "jovanni"], ["longbow", "short_bow", "", ""], "canyon", [1, 2, 2, 1]]]
	for setup: Array in setups:
		var chars: Array = setup[0]
		var options := {"weapons_of": setup[1], "arena": setup[2], "teams": setup[3], "stocks": 60, "weapon_interval": 5, "friendly_fire": true}
		# Exercise both bows across rollback boundaries before the 5000 random ticks.
		# Random button combinations can discard a bow before a single shot.
		var opening := 3 * 64
		var ticks := opening + 5000
		var streams: Array = []
		for salt in [41, 977]:
			var rng := RandomNumberGenerator.new()
			rng.seed = salt + chars.size()
			var rows: Array[PackedInt32Array] = []
			var row := PackedInt32Array()
			row.resize(chars.size())
			for t in ticks + 8:
				if streams.is_empty() and t < opening:
					var volley := PackedInt32Array()
					volley.resize(chars.size())
					if t % 64 == C.DRAW_TICKS + 1:
						for i in chars.size():
							if setup[1][i] in C.BOW_KINDS:
								# Aim across the canyon. Shooting outwards hits the adjacent
								# fighter before the first eight-tick snapshot on this stage.
								var left := (i != 0) if setup[2] == "canyon" else (i == 0)
								volley[i] = C.IN_LIGHT | (C.IN_LEFT if left else C.IN_RIGHT)
					rows.append(volley)
					continue
				row = row.duplicate()
				for i in chars.size():
					if rng.randi() % 6 == 0:
						row[i] = rng.randi() & C.IN_MASK
						if rng.randi() % 3:
							row[i] &= ~(C.IN_BLOCK | C.IN_WALK)
				rows.append(row)
			streams.append(rows)
		var feed := func(sim: MatchSim, t: int) -> void:
			# Same outside help for every run: full meters and a weapon in hand, or random play rarely gets there.
			if t % 400 == 0:
				for i in chars.size():
					put(sim, i, C.F.ULT_METER, C.ULT_MAX)
					if g(sim, i, C.F.STATE) <= C.St.CROUCH and g(sim, i, C.F.WEAPON) == 0:
						sim._equip(i, 1)
		var straight := fight(chars, options)
		var again := fight(chars, options)
		var used := {}
		var arrows := 0
		var bows := {}
		var flights := {}
		var clean := true
		for t in ticks:
			for sim: MatchSim in [straight, again]:
				feed.call(sim, t)
				sim.step(streams[0][t])
			for e: Array in straight.events:
				if e[0] == C.Ev.ULTIMATE:
					used[chars[e[1]]] = true
				elif e[0] == C.Ev.PROJECTILE:
					arrows += 1
					bows[e[5]] = true
			for i in chars.size():
				var stage := g(straight, i, C.F.ULT_STAGE)
				var hovering := g(straight, i, C.F.STATE) <= C.St.CROUCH and g(straight, i, C.F.GROUNDED) == 0
				if stage < 0 or stage > 5 or g(straight, i, C.F.WIND_T) not in range(0, 61) or absi(g(straight, i, C.F.AIM)) > 60 \
						or absi(g(straight, i, C.F.X)) > 3000 * C.SUB or hovering:
					clean = false
			if t % 50 == 0 and not Arrows.valid(straight.S, chars.size()):
				clean = false
			if (t + 1) % 8 == 0 and not straight.projectiles().is_empty():
				flights[t + 1] = straight.save_state()
		check(straight.S == again.S and straight.checksum() == again.checksum(), "%d fighters: same inputs, same state" % chars.size())
		check(bows.size() == C.BOW_KINDS.size(), "%d fighters: both bows fired during rollback" % chars.size())
		check(clean and used.size() >= chars.size() - 1 and arrows > 5, "all values in range, %d ultimates used %s, %d arrows" % [used.size(), used.keys(), arrows])
		var back := fight(chars, options)
		var same_flights := not flights.is_empty()
		var t := 0
		while t < ticks:
			var saved := back.save_state()
			for q in 8:
				back.step(streams[1][t + q])
			back.load_state(saved)
			for q in 8:
				if t < ticks:
					feed.call(back, t)
					back.step(streams[0][t])
					t += 1
			if flights.has(t) and back.S != flights[t]:
				same_flights = false
		check(same_flights, "%d fighters: identical states across %d rollbacks with arrows in flight" % [chars.size(), flights.size()])
		check(back.S == straight.S, "%d fighters: rolling back 8 of every 8 ticks ends in the same state" % chars.size())
