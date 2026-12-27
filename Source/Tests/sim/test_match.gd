extends "res://Tests/sim/sim_test.gd"
@warning_ignore_start("integer_division")
## Match flow: countdown, KOs, stocks, respawn, timer, tie-breaks, game set, and full matches between simple bots.

func knock_out(sim: MatchSim, i: int, by: int = -1) -> void:
	air(sim, i, 1400, -100)
	if by >= 0:
		put(sim, i, C.F.LAST_HIT_BY, by)
		put(sim, i, C.F.LAST_HIT_T, 60)
	go(sim, 0)


## Approaches, attacks in range with a mix of moves, blocks now and then, recovers when off stage.
func bot(sim: MatchSim, i: int, rng: RandomNumberGenerator) -> int:
	var o := 1 - i
	var x := g(sim, i, C.F.X) / 256
	var y := g(sim, i, C.F.Y) / 256
	var dx := g(sim, o, C.F.X) / 256 - x
	var toward := C.IN_RIGHT if dx > 0 else C.IN_LEFT
	var home := C.IN_LEFT if x > 0 else C.IN_RIGHT
	var st := g(sim, i, C.F.STATE)
	var tick := sim.S[C.H.TICK]
	if st == C.St.LEDGE:
		return C.IN_UP
	if absi(x) > 640:
		if g(sim, i, C.F.VY) > 0 and tick % 3 == 0:
			if g(sim, i, C.F.JUMPS_LEFT) > 0:
				return home | C.IN_JUMP
			if y > 0:
				return home | C.IN_UP | C.IN_SPECIAL
		return home
	if g(sim, o, C.F.STATE) in [C.St.KO, C.St.RESPAWN]:
		return 0
	var reach := int(sim.loadouts[i]["ai"]["range"])
	if absi(dx) > reach + 10:
		var oy := g(sim, o, C.F.Y) / 256
		return toward | (C.IN_JUMP if oy < y - 90 and tick % 40 < 20 else 0) | (C.IN_BLOCK if rng.randi() % 60 == 0 else 0)
	if tick % 5 != 0:
		return C.IN_BLOCK if rng.randi() % 100 < 12 else 0
	var r := rng.randi() % 100
	var heavy := g(sim, o, C.F.DAMAGE) > 850
	if r < 12: return C.IN_DODGE | (toward if r < 6 else 0)
	if r < 18: return C.IN_GRAB | toward
	if r < 30: return C.IN_SPECIAL | toward
	if r < (75 if heavy else 40): return C.IN_HEAVY | (toward if r % 2 == 0 else C.IN_UP)
	if r < 82: return C.IN_LIGHT
	return C.IN_JUMP | toward


func run() -> void:
	var only := OS.get_cmdline_user_args()
	if only.is_empty() or only.has("flow"):
		flow()
	if only.is_empty() or only.has("bots"):
		bots(0, 16)
	if only.has("bots_a"):
		bots(0, 8)
	if only.has("bots_b"):
		bots(8, 16)


func flow() -> void:
	var sim := make(["kyle", "kaden"], {"skip": false})
	var counts: Array = []
	var ticks := 0
	while sim.S[C.H.PHASE] == C.Ph.COUNTDOWN:
		go(sim, C.IN_RIGHT)
		ticks += 1
		for e: Array in sim.events:
			counts.append(e[4])
	check(counts == [3, 2, 1, 0] and ticks == 180 and g(sim, 0, C.F.X) == -330 * 256, "countdown 3, 2, 1, fight with fighters locked")

	knock_out(sim, 1, 0)
	var ko: Array = []
	for e: Array in sim.events:
		if e[0] == C.Ev.KO:
			ko = e
	check(ko.size() == 7 and ko[4] == 1 and ko[5] == 0 and ko[6] == 2, "KO names side, credit and stocks left %s" % [ko])
	check(g(sim, 1, C.F.STOCKS) == 2 and g(sim, 0, C.F.KOS) == 1 and g(sim, 1, C.F.FALLS) == 1, "a KO costs one stock and is credited")
	var t := 0
	while g(sim, 1, C.F.STATE) != C.St.RESPAWN and t < 200:
		go(sim, 0)
		t += 1
	check(g(sim, 1, C.F.Y) == -480 * 256 and g(sim, 1, C.F.DAMAGE) == 0, "respawns above the stage after %d ticks" % t)
	go(sim, 0, 0, 25)
	go(sim, 0, C.IN_LEFT)
	check(g(sim, 1, C.F.STATE) == C.St.AIR and g(sim, 1, C.F.INVULN) > 60, "moving leaves the respawn platform with brief protection")
	knock_out(sim, 1)
	go(sim, 0, 0, 60)
	knock_out(sim, 1)
	check(sim.S[C.H.PHASE] == C.Ph.GAME_SET and sim.S[C.H.WINNER] == 0 and has_event(sim, C.Ev.GAME_SET), "last stock ends the match")
	go(sim, 0, 0, 60)
	check(g(sim, 0, C.F.STATE) == C.St.VICTORY, "winner celebrates")
	go(sim, 0, 0, 100)
	check(sim.S[C.H.PHASE] == C.Ph.DONE, "match reaches DONE")

	sim = make(["kyle", "kaden", "noel", "noel"], {"stocks": 1, "arena": "rooftop"})
	knock_out(sim, 1)
	knock_out(sim, 3)
	check(sim.S[C.H.PHASE] == C.Ph.FIGHT, "four players: match goes on with two left")
	knock_out(sim, 0)
	check(sim.S[C.H.WINNER] == 2, "four players: last one standing wins")

	sim = make(["kyle", "kaden"], {"time": 2})
	put(sim, 0, C.F.DAMAGE, 500)
	go(sim, 0, 0, 121)
	check(sim.S[C.H.WINNER] == 1 and sim.S[C.H.R1] == 1, "time up with equal stocks: lower percent wins")
	sim = make(["kyle", "kaden"], {"time": 2})
	put(sim, 1, C.F.STOCKS, 2)
	put(sim, 0, C.F.DAMAGE, 900)
	go(sim, 0, 0, 121)
	check(sim.S[C.H.WINNER] == 0, "time up: more stocks win")
	sim = make(["kyle", "kaden"], {"time": 2})
	go(sim, 0, 0, 120)
	check(sim.S[C.H.R0] == 1 and g(sim, 0, C.F.DAMAGE) == 3000 and g(sim, 0, C.F.STOCKS) == 1, "exact tie starts sudden death")
	go(sim, 0, 0, 1801)
	check(sim.S[C.H.PHASE] == C.Ph.GAME_SET and sim.S[C.H.WINNER] == -1, "sudden death with no KO is a draw")
	sim = make(["kyle", "kaden"], {"mode": "training"})
	for k in 5:
		knock_out(sim, 1)
		go(sim, 0, 0, 60)
	check(g(sim, 1, C.F.STOCKS) == 3 and sim.S[C.H.PHASE] == C.Ph.FIGHT, "training never runs out of stocks")


func bots(first: int, last: int) -> void:
	var pairs: Array = [["kyle", "kaden", "dojo"], ["kaden", "kyle", "rooftop"], ["noel", "kyle", "temple"], ["kaden", "noel", "forest"], ["noel", "noel", "dojo"], ["kyle", "kyle", "temple"], ["kaden", "kaden", "rooftop"], ["kyle", "noel", "forest"]]
	var seconds: Array = []
	var wins := {}
	var done := 0
	for k in range(first, last):
		var q: Array = pairs[k % pairs.size()]
		var sim := make([q[0], q[1]], {"arena": q[2]})
		var rng := RandomNumberGenerator.new()
		rng.seed = 40 + k
		var t := 0
		while sim.S[C.H.PHASE] == C.Ph.FIGHT and t < 60 * 600:
			go(sim, bot(sim, 0, rng), bot(sim, 1, rng))
			t += 1
		if sim.S[C.H.PHASE] == C.Ph.GAME_SET:
			done += 1
			var w: String = q[sim.S[C.H.WINNER]]
			wins[w] = wins.get(w, 0) + 1
		seconds.append(t / 60)
		print("  %s vs %s on %s: %d s, winner %d, stocks %d-%d, best combo %d/%d" % [q[0], q[1], q[2], t / 60, sim.S[C.H.WINNER], g(sim, 0, C.F.STOCKS), g(sim, 1, C.F.STOCKS), g(sim, 0, C.F.MAX_COMBO), g(sim, 1, C.F.MAX_COMBO)])
	check(done == seconds.size(), "all %d bot matches finish" % done)
	seconds.sort()
	print("  match length seconds %s, median %d, wins %s" % [seconds, seconds[seconds.size() / 2], wins])
