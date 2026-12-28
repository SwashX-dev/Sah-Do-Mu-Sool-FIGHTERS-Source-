extends "res://Tests/sim/sim_test.gd"
@warning_ignore_start("integer_division")
## Expansion contracts. Run with --headless --script res://Tests/sim/test_expansion.gd.
## Ages include the activation tick (age zero) and continue through hitlag.

const NORMAL := [100, 100, 100]
const BOOST := [130, 120, 130]
const DEBUFF := [60, 75, 75]
const SLOW := [15, 100, 100]


func run() -> void:
	for id: String in ["gavin", "logan", "kyle", "kaden", "isaiah", "noel"]:
		if not content.character_ids().has(id):
			check(false, "missing fighter " + id)
			return
	meter_and_inputs()
	timeline("gavin", 1200, {0: 1, 18: 0}, [], BOOST, DEBUFF)
	timeline("logan", 1800, {0: 1, 36: 0}, [], NORMAL, SLOW)
	timeline("kyle", 44, {0: 1, 12: 2, 20: 3}, [12])
	timeline("kaden", 80, {0: 1, 34: 2, 44: 3, 56: 4}, [56])
	timeline("isaiah", 60, {0: 1, 24: 2, 31: 3}, [24])
	timeline("noel", 47, {0: 1, 18: 2, 25: 3}, [18])
	field_gameplay()
	overlaps()
	holy_spin()
	heavenfall()
	absolute_impact()
	defence_and_interrupts()
	pickups()
	armed_moves()
	rollback()


func duel(id: String, opt: Dictionary = {}, target: String = "noel") -> MatchSim:
	var sim := make([id, target], opt)
	place(sim, 0, 0, 1)
	place(sim, 1, 90, -1)
	put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
	return sim


func rates(sim: MatchSim, i: int) -> Array:
	return [sim.movement_pct(i), sim.attack_pct(i), sim.damage_pct(i)]


func count_events(sim: MatchSim, kind: int, fighter: int, owner: int = -1) -> int:
	var count := 0
	for e: Array in sim.events:
		if e[0] == kind and e[1] == fighter and (owner < 0 or e[4] == owner):
			count += 1
	return count


func timeline(id: String, duration: int, stages: Dictionary, impacts: Array,
		caster: Array = NORMAL, opponent: Array = NORMAL) -> void:
	var sim := duel(id, {"time": 60})
	put(sim, 0, C.F.WEAPON, 1)
	var clock := sim.S[C.H.TIME_LEFT]
	var stage := 0
	var bad_tick := -1
	var activations: Array = []
	var contacts: Array = []
	var hits: Array = []
	for age in duration + 1:
		go(sim, C.IN_ULTIMATE)
		if age == 0:
			check(g(sim, 0, C.F.ULT_METER) == 0, "%s spends a full meter" % id)
		stage = stages.get(age, stage) if age < duration else 0
		var good := g(sim, 0, C.F.ULT_AGE) == (age if age < duration else 0) \
			and g(sim, 0, C.F.ULT_T) == duration - age and g(sim, 0, C.F.ULT_STAGE) == stage \
			and (stage == 0 or g(sim, 0, C.F.MOVE) == -1) and g(sim, 0, C.F.WEAPON) == 1 \
			and rates(sim, 0) == (caster if age < duration else NORMAL) \
			and rates(sim, 1) == (opponent if age < duration else NORMAL) \
			and sim.S[C.H.TIME_LEFT] == clock - age - 1
		if not good and bad_tick == -1:
			bad_tick = age
		for e: Array in sim.events:
			if e[0] == C.Ev.ULTIMATE and e[1] == 0: activations.append(age)
			if e[0] == C.Ev.ULT_IMPACT and e[1] == 0: contacts.append(age)
			if e[0] == C.Ev.HIT and e[1] == 1 and e[4] == 0 and e[5] > 0: hits.append(age)
	check(bad_tick == -1, "%s stages, rates, clock, weapon and expiry over %d ticks (first error %d)" % [id, duration, bad_tick])
	check(activations == [0] and contacts == impacts and hits == impacts,
		"%s activation %s, impact %s, damaging contact %s" % [id, activations, contacts, hits])


func meter_and_inputs() -> void:
	var sim := make(["noel", "kyle"])
	check(g(sim, 0, C.F.ULT_METER) == 0 and g(sim, 1, C.F.ULT_METER) == 0, "normal matches start empty")
	place(sim, 0, 0, 1)
	place(sim, 1, 60, -1)
	var neutral := sim.save_state()
	for initial: int in [0, C.ULT_MAX - 1]:
		sim.load_state(neutral)
		for i in 2:
			put(sim, i, C.F.ULT_METER, initial)
		go(sim, C.IN_ULTIMATE)
		check(not has_event(sim, C.Ev.ULTIMATE), "meter %d cannot activate" % initial)
		go(sim, C.IN_LIGHT)
		go(sim, 0, 0, 15)
		var a := g(sim, 0, C.F.ULT_METER)
		var v := g(sim, 1, C.F.ULT_METER)
		check(g(sim, 1, C.F.DAMAGE) > 0 and a > initial and v > initial \
			and (maxi(a, v) < C.ULT_MAX if initial == 0 else mini(a, v) == C.ULT_MAX and maxi(a, v) == C.ULT_MAX),
			"dealing and receiving damage charges both meters up to the cap (%d, %d)" % [a, v])
	go(sim, C.IN_ULTIMATE, C.IN_ULTIMATE)
	check(not has_event(sim, C.Ev.ULTIMATE), "cannot activate during a strike or hitstun")
	sim = make(["noel", "kyle"], {"mode": "training", "skip": false})
	go(sim, C.IN_ULTIMATE, 0, 181)
	check(g(sim, 0, C.F.ULT_METER) == C.ULT_MAX and g(sim, 1, C.F.ULT_METER) == C.ULT_MAX \
		and g(sim, 0, C.F.ULT_T) == 0, "training starts full, held countdown input does not activate")
	go(sim, 0)
	go(sim, C.IN_ULTIMATE, 0, 48)
	check(g(sim, 0, C.F.ULT_T) == 0 and g(sim, 0, C.F.ULT_METER) == 0, "training spends the meter until the optional refill")
	# The training view applies this option after recovery.
	put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
	go(sim, C.IN_ULTIMATE)
	check(g(sim, 0, C.F.ULT_T) == 0, "holding the button across a training refill does not repeat the ultimate")
	go(sim, 0)
	go(sim, C.IN_ULTIMATE)
	check(has_event(sim, C.Ev.ULTIMATE, 0), "a fresh training press activates again")
	sim = duel("noel")
	air(sim, 0, 0, -70)
	go(sim, C.IN_ULTIMATE, 0, 35)
	check(g(sim, 0, C.F.ULT_METER) == C.ULT_MAX and g(sim, 0, C.F.ULT_T) == 0, "airborne press does not queue an ultimate on landing")


func field_gameplay() -> void:
	for id: String in ["logan", "gavin"]:
		var sim := duel(id)
		place(sim, 0, -100, 1)
		go(sim, C.IN_ULTIMATE)
		go(sim, 0, 0, 35 if id == "logan" else 17)
		go(sim, C.IN_LEFT, C.IN_RIGHT, 20)
		var expected_self: int = sim.loadouts[0].run * (100 if id == "logan" else 130) / 100
		var expected_other: int = sim.loadouts[1].run * (15 if id == "logan" else 60) / 100
		check(g(sim, 0, C.F.VX) == -expected_self and g(sim, 1, C.F.VX) == expected_other,
			"%s actual run speeds match the modifiers after the intro" % id)
	# Compare the same heavy with and without the field, in both directions.
	for attacker in 2:
		var normal := duel("gavin")
		var altered := duel("gavin")
		go(altered, C.IN_ULTIMATE)
		go(altered, 0, 0, 18)
		var ticks: Array = []
		var damage: Array = []
		for sim: MatchSim in [normal, altered]:
			place(sim, 1, 60, -1)
			for t in 70:
				var button := C.IN_HEAVY if t == 0 else 0
				go(sim, button if attacker == 0 else 0, button if attacker == 1 else 0)
				if has_event(sim, C.Ev.HIT, 1 - attacker):
					ticks.append(t)
					damage.append(g(sim, 1 - attacker, C.F.DAMAGE))
					break
		var sign_ := 1 if attacker == 0 else -1
		check(ticks.size() == 2 and (ticks[0] - ticks[1]) * sign_ > 0 and (damage[1] - damage[0]) * sign_ > 0,
			"Gavin changes slot %d heavy contact ticks %s and damage %s" % [attacker, ticks, damage])


func overlaps() -> void:
	var sim := make(["logan", "noel", "gavin", "logan"])
	for i in 4:
		put(sim, i, C.F.ULT_METER, C.ULT_MAX)
	put(sim, 0, C.F.TEAM, 1)
	put(sim, 3, C.F.TEAM, 1)
	sim.step(PackedInt32Array([C.IN_ULTIMATE, 0, C.IN_ULTIMATE, C.IN_ULTIMATE]))
	check(rates(sim, 0) == DEBUFF and rates(sim, 3) == DEBUFF and rates(sim, 1) == [15, 75, 75] and rates(sim, 2) == BOOST,
		"strongest enemy slow wins, allies are exempt and active Gavin is immune")
	go(sim, 0, 0, 1200)
	check(rates(sim, 2) == SLOW and rates(sim, 1) == SLOW and rates(sim, 0) == NORMAL, "only Logan remains after 20 seconds")
	go(sim, 0, 0, 600)
	check(rates(sim, 1) == NORMAL and rates(sim, 2) == NORMAL, "all overlapping modifiers expire")
	sim = make(["gavin", "logan", "noel"])
	for i in 2:
		put(sim, i, C.F.ULT_METER, C.ULT_MAX)
	go(sim, C.IN_ULTIMATE, C.IN_ULTIMATE)
	go(sim, 0, 0, 40)
	air(sim, 1, 1500, -100)
	go(sim, 0)
	check(g(sim, 1, C.F.STOCKS) == 2 and rates(sim, 2) == [15, 75, 75] and g(sim, 1, C.F.ULT_T) == 1759,
		"a non-final stock does not reset the field or its timer")
	go(sim, 0, 0, 60)
	put(sim, 1, C.F.STOCKS, 1)
	air(sim, 1, 1500, -100)
	go(sim, 0)
	check(rates(sim, 2) == DEBUFF and g(sim, 1, C.F.ULT_T) == 0, "eliminating Logan restores Gavin's weaker slow")
	put(sim, 2, C.F.STOCKS, 1)
	air(sim, 2, 1500, -100)
	go(sim, 0)
	check(sim.S[C.H.PHASE] == C.Ph.GAME_SET and rates(sim, 0) == NORMAL and rates(sim, 2) == NORMAL \
		and g(sim, 0, C.F.ULT_T) == 0 and sim.S[C.H.PICKUP_T] == -1, "game set clears active effects and disables spawns")
	sim.setup(sim.cfg, sim.loadouts, sim.arena)
	check(g(sim, 0, C.F.ULT_METER) == 0 and sim.S[C.H.PICKUP_INDEX] == 0 and rates(sim, 2) == NORMAL, "rematch resets combat state")


## Keep the defender, damage and spacing identical across each branch.
func jab(sim: MatchSim, attacker: int, block: bool = false) -> Array:
	var input := PackedInt32Array([C.IN_BLOCK if block else 0, 0, 0, 0])
	input[attacker] = C.IN_LIGHT
	var before := g(sim, 0, C.F.DAMAGE)
	var used := 0
	var blocked := 0
	for t in 25:
		sim.step(input)
		input[attacker] = 0
		used += count_events(sim, C.Ev.MARK_USED, 0, attacker)
		blocked += count_events(sim, C.Ev.BLOCKED, 0, attacker)
	return [g(sim, 0, C.F.DAMAGE) - before, used, blocked]


func holy_spin() -> void:
	# Two Kyles distinguish the mark owner from another fighter with the same id.
	var sim := make(["kaden", "kyle", "kyle", "noel"])
	place(sim, 0, 60, -1)
	place(sim, 1, 0, 1)
	place(sim, 2, -90, 1)
	place(sim, 3, 150, -1)
	put(sim, 1, C.F.TEAM, 1)
	put(sim, 3, C.F.TEAM, 1)
	put(sim, 1, C.F.ULT_METER, C.ULT_MAX)
	var neutral := sim.save_state()
	go(sim, 0, C.IN_ULTIMATE)
	go(sim, 0, 0, 12)
	var mark := g(sim, 0, C.F.MARK)
	check(mark == 2 and g(sim, 2, C.F.MARK) == 2 and g(sim, 3, C.F.MARK) == 0 \
		and count_events(sim, C.Ev.MARK, 0, 1) == 1 and count_events(sim, C.Ev.MARK, 2, 1) == 1 \
		and not has_event(sim, C.Ev.MARK_USED), "Holy Spin marks front and rear opponents for slot 1, excluding allies")
	go(sim, 0, 0, 8)
	check(g(sim, 1, C.F.HITS) == 2 and g(sim, 0, C.F.MARK) == mark, "the spin hits each victim once without spending its mark")
	check(sim.mark_remaining(0, 1) == 2 and sim.mark_remaining(2, 1) == 2, "a fresh mark lasts for two knockouts")
	air(sim, 0, 1500, -100)
	go(sim, 0)
	check(g(sim, 0, C.F.STOCKS) == 2 and g(sim, 0, C.F.MARK) == 2 and sim.mark_remaining(0, 1) == 1 and sim.mark_remaining(2, 1) == 2,
		"losing a stock uses up one knockout of only that victim's mark")
	sim.load_state(neutral)
	place(sim, 2, -450, 1)
	place(sim, 3, 450, -1)
	var clean := sim.save_state()
	var base := jab(sim, 1)
	sim.load_state(clean)
	put(sim, 0, C.F.MARK, mark)
	put(sim, 0, C.F.MARKS, 2 << 2 * (mark - 1))
	var marked := sim.save_state()
	check(jab(sim, 1, true) == [0, 0, 1] and g(sim, 0, C.F.MARK) == mark, "blocking preserves the bonus")
	sim.load_state(marked)
	place(sim, 1, -450, 1)
	place(sim, 2, 0, 1)
	check(jab(sim, 2) == base and g(sim, 0, C.F.MARK) == mark, "another Kyle deals normal damage and cannot consume the mark")
	sim.load_state(marked)
	var bonus := jab(sim, 1)
	check(base[0] > 0 and bonus[0] * 2 == base[0] * 3 and bonus[1] == 1 and g(sim, 0, C.F.MARK) == mark,
		"owner gains exactly 50%% and the mark stays (%d to %d tenths)" % [base[0], bonus[0]])
	go(sim, 0, 0, 45)
	place(sim, 0, 60, -1)
	place(sim, 1, 0, 1)
	check(jab(sim, 1) == bonus and sim.mark_remaining(0, 1) == 2, "the second hit gains the same 50%")
	sim.load_state(marked)
	go(sim, 0, C.IN_GRAB)
	go(sim, 0, 0, 14)
	check(g(sim, 0, C.F.STATE) == C.St.GRABBED and g(sim, 0, C.F.MARK) == mark, "grab alone preserves the mark")
	go(sim, 0, C.IN_RIGHT)
	var used := 0
	for t in 30:
		go(sim, 0)
		used += count_events(sim, C.Ev.MARK_USED, 0, 1)
	check(used == 1 and g(sim, 0, C.F.DAMAGE) > 0 and g(sim, 0, C.F.MARK) == mark, "a damaging throw is boosted once and keeps the mark")


func heavenfall() -> void:
	var sim := make(["kaden", "noel", "noel", "noel"])
	place(sim, 0, -300, 1)
	place(sim, 1, -225, -1)
	place(sim, 2, -620, 1)
	place(sim, 3, 630, -1)
	put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
	go(sim, C.IN_ULTIMATE)
	go(sim, 0, 0, 11)
	var crouch := g(sim, 0, C.F.Y)
	go(sim, 0)
	var rise := g(sim, 0, C.F.Y)
	go(sim, 0, 0, 22)
	var apex := g(sim, 0, C.F.Y)
	go(sim, 0, 0, 9)
	check(crouch == 0 and rise < 0 and apex < rise and g(sim, 0, C.F.Y) == apex, "Heavenfall rises at 12 and holds its apex from 34 through 43")
	go(sim, 0)
	check(g(sim, 0, C.F.Y) > apex and g(sim, 0, C.F.Y) < 0, "the dive begins at 44")
	go(sim, 0, 0, 12)
	var foot := g(sim, 0, C.F.X)
	var center := absi(g(sim, 1, C.F.KBX)) + absi(g(sim, 1, C.F.KBY))
	check(center > 0 and g(sim, 2, C.F.DAMAGE) == 0, "the landing hits only the centre")
	var edge := 0
	var outward := false
	for t in 12:
		go(sim, 0)
		if has_event(sim, C.Ev.HIT, 2):
			edge = absi(g(sim, 2, C.F.KBX)) + absi(g(sim, 2, C.F.KBY))
			outward = g(sim, 2, C.F.KBX) < 0
	check(g(sim, 1, C.F.DAMAGE) > g(sim, 2, C.F.DAMAGE) and edge > 0 and center > edge and outward \
		and g(sim, 3, C.F.DAMAGE) == 0 and g(sim, 3, C.F.X) - foot > 680 * C.SUB, "radial damage and outward launch fall off within 680 px")
	for arena: String in content.arena_ids():
		sim = duel("kaden", {"arena": arena})
		var high := -1
		var platforms: Array = sim.arena.platforms
		for p in platforms.size():
			if high < 0 or platforms[p][1] < platforms[high][1]:
				high = p
		var surface: Array = platforms[high] if high >= 0 else sim.arena.solids[0]
		place(sim, 0, int(surface[0]) + int(surface[2]) / 2, 1)
		var y := int(surface[1]) * C.SUB
		put(sim, 0, C.F.Y, y)
		put(sim, 0, C.F.PLATFORM, high)
		put(sim, 1, C.F.INVULN, 100)
		go(sim, C.IN_ULTIMATE)
		go(sim, 0, 0, 34)
		var safe := g(sim, 0, C.F.Y) < y and g(sim, 0, C.F.Y) - int(sim.loadouts[0].height) > int(sim.arena.blast[1]) * C.SUB
		go(sim, 0, 0, 22)
		check(safe and g(sim, 0, C.F.STOCKS) == 3 and g(sim, 0, C.F.X) == g(sim, 0, C.F.ULT_X) and g(sim, 0, C.F.Y) == g(sim, 0, C.F.ULT_Y) \
			and sim._surface(g(sim, 0, C.F.X), g(sim, 0, C.F.Y)) and g(sim, 0, C.F.GROUNDED) == 1 \
			and has_event(sim, C.Ev.ULT_IMPACT, 0) and not has_event(sim, C.Ev.HIT),
			"%s Heavenfall stays below the blast line and lands on its marked surface even on a miss" % arena)


func absolute_impact() -> void:
	for dir: int in [-1, 1]:
		var sim := duel("isaiah")
		place(sim, 1, dir * 90, -dir)
		go(sim, C.IN_ULTIMATE | (C.IN_LEFT if dir < 0 else C.IN_RIGHT))
		go(sim, 0, 0, 24)
		check(g(sim, 1, C.F.HITLAG) > 0 and has_event(sim, C.Ev.HIT, 1) and g(sim, 1, C.F.STOCKS) == 3,
			"Isaiah freezes on contact before stock loss, direction %d" % dir)
		var kos: Array = []
		var in_flight := false
		for t in 180:
			go(sim, 0, (C.IN_DODGE | C.IN_JUMP | C.IN_UP | (C.IN_RIGHT if dir < 0 else C.IN_LEFT)) if t < 40 else 0)
			if dir * g(sim, 1, C.F.X) > 300 * C.SUB and g(sim, 1, C.F.STOCKS) == 3:
				in_flight = true
			for e: Array in sim.events:
				if e[0] == C.Ev.KO:
					kos.append(e)
		var side := 0 if dir < 0 else 1
		var boundary := int(sim.arena.blast[side * 2]) * C.SUB
		check(in_flight and kos.size() == 1 and kos[0][1] == 1 and kos[0][4] == side and kos[0][5] == 0 \
			and dir * (kos[0][2] - boundary) > 0 and g(sim, 0, C.F.KOS) == 1 and g(sim, 1, C.F.FALLS) == 1 \
			and g(sim, 1, C.F.STOCKS) == 2, "side %d flight crosses the blast line for one credited KO, even with recovery input" % side)
	var sim := duel("isaiah", {"time": 1})
	sim.S[C.H.TIME_LEFT] = 25
	go(sim, C.IN_ULTIMATE)
	go(sim, 0, 0, 24)
	check(sim.S[C.H.TIME_LEFT] == 0 and sim.S[C.H.PHASE] == C.Ph.FIGHT and g(sim, 1, C.F.HITLAG) > 0, "a confirmed kick settles after the bell")
	go(sim, 0, C.IN_LIGHT, 75)
	check(sim.S[C.H.WINNER] == 0 and g(sim, 0, C.F.KOS) == 1 and g(sim, 1, C.F.STOCKS) == 2, "the buzzer does not suppress or duplicate KO credit")
	sim = make(["isaiah", "kyle", "kaden"])
	place(sim, 0, 0, 1)
	place(sim, 1, 175, -1)
	place(sim, 2, 75, -1)
	put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
	go(sim, C.IN_ULTIMATE)
	go(sim, 0, 0, 24)
	go(sim, 0, C.IN_LIGHT)
	go(sim, 0, 0, 90)
	check(g(sim, 2, C.F.STOCKS) == 2 and g(sim, 1, C.F.DAMAGE) == 0 and g(sim, 1, C.F.KOS) == 0 \
		and g(sim, 0, C.F.KOS) == 1, "only the closest opponent flies and a third-party attack cannot steal the KO")
	sim = make(["isaiah", "noel", "kaden"], {"stocks": 1})
	place(sim, 0, 0, 1)
	place(sim, 1, -60, 1)
	place(sim, 2, 90, -1)
	put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
	go(sim, C.IN_ULTIMATE)
	go(sim, 0, 0, 31)
	go(sim, 0, C.IN_LIGHT)
	go(sim, 0, 0, 10)
	check(g(sim, 0, C.F.DAMAGE) > 0 and g(sim, 0, C.F.ULT_T) == 0 and g(sim, 2, C.F.STOCKS) == 1,
		"a third fighter can interrupt Isaiah's recovery while the kick victim is airborne")
	go(sim, 0, 0, 80)
	check(g(sim, 2, C.F.STOCKS) == 0 and g(sim, 2, C.F.FALLS) == 1 and g(sim, 0, C.F.KOS) == 1,
		"interrupting Isaiah after contact preserves exactly one credited elimination")


func defence_and_interrupts() -> void:
	for id: String in ["isaiah", "noel", "kyle", "kaden"]:
		var sim := duel(id)
		go(sim, C.IN_ULTIMATE, C.IN_BLOCK)
		go(sim, 0, C.IN_BLOCK, 90)
		check(g(sim, 1, C.F.DAMAGE) == 0 and g(sim, 1, C.F.MARK) == 0 and g(sim, 0, C.F.KOS) == 0,
			"%s blocked ultimate deals no damage, mark or KO" % id)
	for defense: String in ["rear", "far", "dodge", "invulnerable"]:
		var sim := duel("isaiah")
		if defense == "rear": place(sim, 1, -90, 1)
		if defense == "far": place(sim, 1, 320, -1)
		if defense == "invulnerable": put(sim, 1, C.F.INVULN, 45)
		go(sim, C.IN_ULTIMATE)
		go(sim, 0, 0, 18)
		go(sim, 0, C.IN_DODGE if defense == "dodge" else 0)
		go(sim, 0, 0, 80)
		check(g(sim, 1, C.F.DAMAGE) == 0 and g(sim, 1, C.F.STOCKS) == 3 and g(sim, 0, C.F.KOS) == 0,
			"Isaiah needs a direct hit (%s)" % defense)
	var sim := duel("noel")
	place(sim, 1, -60, 1)
	go(sim, C.IN_ULTIMATE, C.IN_LIGHT)
	go(sim, 0, 0, 25)
	check(g(sim, 0, C.F.DAMAGE) == 0 and g(sim, 1, C.F.DAMAGE) == 0 and g(sim, 0, C.F.ULT_STAGE) == 3,
		"Noel's charge resists attacks and the shockwave misses targets behind him")
	go(sim, 0, C.IN_LIGHT)
	go(sim, 0, 0, 10)
	check(g(sim, 0, C.F.DAMAGE) > 0 and g(sim, 0, C.F.ULT_T) == 0 and g(sim, 0, C.F.ULT_STAGE) == 0,
		"a hit during recovery interrupts Noel cleanly")


func pickups() -> void:
	var sim := make(["kyle", "kaden"], {"weapons": false})
	place(sim, 0, 0, 1)
	var disabled := true
	for t in 1250:
		go(sim, C.IN_WEAPON if t % 2 == 0 else 0)
		if sim.S[C.H.PICKUP_T] != -1 or g(sim, 0, C.F.WEAPON) != 0 or has_event(sim, C.Ev.WEAPON_SPAWN) or has_event(sim, C.Ev.PICKUP):
			disabled = false
	check(disabled, "disabled rooms never spawn or grant weapons")
	# Staff fighters compete for the same piece of equipment.
	sim = make(["kyle", "gavin"])
	check(sim.S[C.H.OTHER_T] == -1, "no swords in a staff-only match")
	var first := sim.S[C.H.PICKUP_T]
	check(first > 0 and first <= 5 * C.TICK_RATE and g(sim, 0, C.F.WEAPON) == 0, "first pickup scheduled within five seconds")
	go(sim, 0, 0, first - 1)
	check(sim.S[C.H.PICKUP_T] == 1 and not has_event(sim, C.Ev.WEAPON_SPAWN), "countdown runs through the last warning tick")
	go(sim, 0)
	check(sim.S[C.H.PICKUP_T] == 0 and has_event(sim, C.Ev.WEAPON_SPAWN), "one pickup becomes available on schedule")
	var available := sim.save_state()
	place(sim, 0, -113, 1)
	go(sim, C.IN_WEAPON)
	place(sim, 0, -112, 1)
	go(sim, C.IN_WEAPON)
	check(g(sim, 0, C.F.WEAPON) == 0, "a press outside 112 px cannot collect by holding the button")
	go(sim, 0)
	go(sim, C.IN_WEAPON)
	check(has_event(sim, C.Ev.PICKUP, 0) and g(sim, 0, C.F.WEAPON) == 1 and sim.S[C.H.PICKUP_T] == 20 * C.TICK_RATE,
		"a fresh press at exactly 112 px collects and starts the default 20-second interval")
	go(sim, C.IN_WEAPON)
	check(g(sim, 0, C.F.WEAPON) == 1, "holding pickup does not discard")
	go(sim, 0)
	go(sim, C.IN_WEAPON)
	check(g(sim, 0, C.F.WEAPON) == 0 and has_event(sim, C.Ev.DISCARD, 0), "fresh weapon input discards")
	go(sim, C.IN_LIGHT)
	check(sim.move_def(0).get("id") == "light1", "discard restores unarmed attacks")
	for winner in 2:
		sim.load_state(available)
		place(sim, 0, -80, 1)
		place(sim, 1, 80 if winner == 0 else 60, -1)
		go(sim, C.IN_WEAPON, C.IN_WEAPON)
		check(count_events(sim, C.Ev.PICKUP, winner) == 1 and g(sim, winner, C.F.WEAPON) == 1 \
			and g(sim, 1 - winner, C.F.WEAPON) == 0 and sim.S[C.H.PICKUP_INDEX] == 1,
			"nearest player wins simultaneous claims, lowest slot on ties (slot %d)" % winner)
	air(sim, 1, 1500, -100)
	go(sim, 0)
	check(has_event(sim, C.Ev.KO, 1) and g(sim, 1, C.F.WEAPON) == 0, "stock loss removes the equipped weapon immediately")
	go(sim, 0, 0, 60)
	check(g(sim, 1, C.F.STATE) == C.St.RESPAWN and g(sim, 1, C.F.WEAPON) == 0, "respawn stays unarmed")
	sim = make(["logan", "kyle"], {"weapon_interval": 10})
	go(sim, 0, 0, sim.S[C.H.PICKUP_T])
	air(sim, 0, 0, -80)
	go(sim, C.IN_WEAPON)
	check(g(sim, 0, C.F.WEAPON) == 1 and sim.S[C.H.PICKUP_T] == 600, "air pickup uses the room interval")
	go(sim, 0, 0, 599)
	check(sim.S[C.H.PICKUP_T] == 1, "no early respawn")
	go(sim, 0)
	check(has_event(sim, C.Ev.WEAPON_SPAWN) and sim.S[C.H.PICKUP_T] == 0, "weapon respawns exactly 600 ticks after pickup")
	for arena: String in content.arena_ids():
		sim = make(["kyle", "noel"], {"arena": arena})
		var valid := true
		# Sample the rotating sites, including split floors and platform spawns.
		for k in 10:
			var x := sim.S[C.H.PICKUP_X]
			var y := sim.S[C.H.PICKUP_Y]
			var supported := false
			for s: Array in sim.arena.solids + sim.arena.platforms:
				if x >= s[0] * C.SUB and x <= (s[0] + s[2]) * C.SUB and y == s[1] * C.SUB:
					supported = true
			sim.S[C.H.PICKUP_T] = 1
			air(sim, 0, x / C.SUB, y / C.SUB - 30)
			go(sim, C.IN_WEAPON)
			if not supported or not has_event(sim, C.Ev.PICKUP, 0):
				valid = false
			go(sim, 0)
			go(sim, C.IN_WEAPON)
			go(sim, 0)
		check(valid and sim.S[C.H.PICKUP_INDEX] == 10, "%s pickup sites have supporting geometry and are collectible" % arena)

	for pair: Array in [["kaden", "gavin"], ["kyle", "kaden"]]:
		sim = make(pair)
		go(sim, 0, 0, sim.S[C.H.PICKUP_T])
		var first_x := sim.S[C.H.PICKUP_X] / C.SUB
		var second_x := sim.S[C.H.OTHER_X] / C.SUB
		check(absi(first_x - second_x) > 2 * C.PICKUP_RADIUS and sim.S[C.H.OTHER_T] == 0, "mixed duel has separate sword and staff sites")
		place(sim, 0, second_x, -1)
		place(sim, 1, first_x, 1)
		go(sim, C.IN_WEAPON, C.IN_WEAPON)
		check(g(sim, 0, C.F.WEAPON) == 0 and g(sim, 1, C.F.WEAPON) == 0, "wrong weapon cannot be claimed")
		go(sim, 0)
		place(sim, 0, first_x, 1)
		place(sim, 1, second_x, -1)
		var before := sim.save_state()
		go(sim, C.IN_WEAPON, C.IN_WEAPON)
		var caught := sim.save_state()
		check(g(sim, 0, C.F.WEAPON) == 1 and g(sim, 1, C.F.WEAPON) == 1 and sim.S[C.H.OTHER_INDEX] == 1 and sim.S[C.H.PICKUP_INDEX] == 1, "both appropriate weapons can be drawn on the same tick")
		check(g(sim, 0, C.F.DRAW_X) == first_x * C.SUB and g(sim, 1, C.F.DRAW_X) == second_x * C.SUB and g(sim, 1, C.F.DRAW_T) == C.DRAW_TICKS, "lift begins at the original support point")
		sim.load_state(before)
		go(sim, C.IN_WEAPON, C.IN_WEAPON)
		check(sim.S == caught, "dual pickup rollback restores both clocks, hands and origins")
		go(sim, C.IN_LIGHT, 0)
		check(g(sim, 0, C.F.DRAW_T) == 0 and sim.move_def(0).get("id") == "weapon_light1", "immediate attacks interrupt drawing cleanly")
		go(sim, 0, 0, C.DRAW_TICKS)
		check(g(sim, 1, C.F.DRAW_T) == 0, "lift ends without additional inputs")


func armed_moves() -> void:
	# Exercise the transition from pickup to combat. test_weapon_moves.gd covers
	# the full move matrix, ranges and individual weapon hitboxes at each rarity.
	for id: String in content.character_ids():
		var sim := duel(id)
		sim.S[C.H.PICKUP_T] = 1
		go(sim, C.IN_WEAPON)
		var start := sim.save_state()
		for gap: int in [45, 60]:
			sim.load_state(start)
			place(sim, 1, gap, -1)
			var chain: Array = []
			for t in 95:
				go(sim, C.IN_LIGHT if chain.size() < 3 and t % 4 == 0 else 0)
				if has_event(sim, C.Ev.SWING, 0):
					chain.append(sim.move_def(0).get("id"))
			var hits := g(sim, 0, C.F.MAX_COMBO)
			check(chain == ["weapon_light1", "weapon_light2", "weapon_light3"] and hits >= 3,
				"%s armed combo from %d px, %d consecutive hits %s" % [id, gap, hits, chain])
		sim.load_state(start)
		go(sim, C.IN_SPECIAL)
		check(sim.move_def(0).get("id") == "special_n", "%s retains the standard special after pickup" % id)
		sim.load_state(start)
		place(sim, 1, 55, -1)
		go(sim, C.IN_GRAB)
		go(sim, 0, 0, 14)
		go(sim, C.IN_RIGHT)
		check(sim.move_def(0).get("id") == "throw_f" and g(sim, 0, C.F.WEAPON) == 1, "%s keeps the standard throw while armed" % id)


## Predict the wrong controls for eight ticks, restore, then compare every corrected
## tick with a separate, uninterrupted match including the full event stream.
func rollback() -> void:
	for id: String in content.character_ids():
		var other := "logan" if id == "gavin" else "noel"
		var live := duel(id, {}, other)
		var peer := duel(id, {}, other)
		for sim: MatchSim in [live, peer]:
			sim.S[C.H.PICKUP_T] = 1
			put(sim, 1, C.F.ULT_METER, C.ULT_MAX)
		var ticks := 1824 if id in ["logan", "gavin"] else 144
		var mismatch := -1
		var observed: Array = []
		for start in range(0, ticks, 8):
			var saved := peer.save_state()
			go(peer, C.IN_HEAVY | C.IN_RIGHT, C.IN_WEAPON | C.IN_ULTIMATE, 8)
			peer.load_state(saved)
			for t in range(start, start + 8):
				var a := C.IN_WEAPON if t == 0 or t == 100 else 0
				if t == 1: a = C.IN_ULTIMATE
				if t == 60: a = C.IN_LIGHT
				var b := C.IN_ULTIMATE if t == 1 and id == "gavin" else 0
				go(live, a, b)
				go(peer, a, b)
				for e: Array in live.events:
					observed.append(e[0])
				if live.S != peer.S or live.events != peer.events or live.checksum() != peer.checksum():
					mismatch = t
					break
			if mismatch >= 0:
				break
		check(mismatch == -1 and observed.has(C.Ev.PICKUP) and observed.has(C.Ev.ULTIMATE) \
			and (id != "isaiah" or observed.has(C.Ev.KO)) and (id != "kyle" or observed.has(C.Ev.MARK)),
			"%s rollback state, checksum and events agree for %d ticks (first mismatch %d)" % [id, ticks, mismatch])
