extends "res://Tests/sim/sim_test.gd"
@warning_ignore_start("integer_division")
## Prints measured numbers for balancing. Not a pass/fail test. Args: frames | move | combo | ko | perf (none = all but frames)

const CH: PackedStringArray = ["kyle", "kaden", "noel"]


func run() -> void:
	var a := OS.get_cmdline_user_args()
	if a.has("frames"): frames()
	if a.is_empty() or a.has("move"): movement()
	if a.is_empty() or a.has("combo"): combos()
	if a.is_empty() or a.has("ko"): kos()
	if a.is_empty() or a.has("perf"): perf()
	for k in 3:
		if a.has("ai%d" % k): ai_matches(k)


func frames() -> void:
	for c in CH:
		var l: Dictionary = content.loadout(c, "standard", false)
		for m: Dictionary in l["moves"]:
			var hs := ""
			for h: Dictionary in m["hits"]:
				hs += " %d-%d(d%.1f far%d)" % [h["from"], h["to"], h["dmg"] * l["damage_pct"] / 1000.0, int(h["box"][0]) + int(h["box"][2])]
			print("%s %-11s total %d iasa %d%s cancel %s keys %s" % [c, m["id"], m["total"], m["iasa"], hs, m.get("cancel", {}).get("from", "-"), m["keys"]])


func movement() -> void:
	for c in CH:
		var sim := make([c, "noel"], {"arena": "rooftop"})
		place(sim, 1, 690, -1)
		place(sim, 0, -650, 1)
		var top: int = content.loadout(c, "standard", false)["run"]
		var t := 0
		while g(sim, 0, C.F.VX) < top and t < 60:
			go(sim, C.IN_RIGHT)
			t += 1
		print("%s run %.1f px/t (%d px/s) reached in %d ticks" % [c, top / 256.0, top * 60 / 256, t])
		for mode: Array in [["full", C.IN_JUMP, 60, 0], ["short", C.IN_JUMP, 2, 0], ["double", C.IN_JUMP, 60, 1], ["up special", C.IN_SPECIAL | C.IN_UP, 2, 0]]:
			sim = make([c, "noel"], {"arena": "forest"})
			place(sim, 0, 200, 1)
			place(sim, 1, 640, 1)
			go(sim, 0, 0, 5)
			var low := 0
			var air_t := 0
			var used := false
			for k in 140:
				var inp: int = mode[1] if k < mode[2] else 0
				if mode[3] == 1 and not used and g(sim, 0, C.F.VY) >= 0 and k > 10:
					inp = 0
					used = true
				go(sim, inp)
				low = mini(low, g(sim, 0, C.F.Y))
				if g(sim, 0, C.F.GROUNDED) == 0:
					air_t += 1
			print("   %s: %d px, airborne %d ticks" % [mode[0], -low / 256, air_t])


## The victim mashes jump and runs away, so only true combos count.
func combos() -> void:
	for c in CH:
		for v in CH:
			for dmg: int in [0, 300, 600, 1000]:
				var ok: PackedStringArray = []
				var line := ""
				for gap: int in range(46, 150, 8):
					var sim := make([c, v])
					place(sim, 0, 0, 1)
					place(sim, 1, gap, -1, dmg)
					var hits_log: PackedStringArray = []
					for t in 80:
						go(sim, C.IN_LIGHT if t % 4 == 0 and hits_log.size() < 3 else 0, 0 if hits_log.is_empty() else (C.IN_RIGHT | (C.IN_JUMP if t % 3 == 0 else 0)))
						for e: Array in sim.events:
							if e[0] == C.Ev.HIT and e[1] == 1:
								hits_log.append("%s@%d" % [sim.move_def(0).get("id", "?"), t])
					if g(sim, 0, C.F.MAX_COMBO) == 3:
						ok.append(str(gap))
						if line == "":
							line = "%s dealt %.1f%%" % [" ".join(hits_log), g(sim, 0, C.F.DMG_DEALT) / 10.0]
				print("%s vs %s at %d%%: true 3-hit from gaps [%s] %s" % [c, v, dmg / 10, " ".join(ok), line])


## Inputs of a victim that drifts back, double jumps and uses its recovery special.
func survive(sim: MatchSim, i: int) -> int:
	var x := g(sim, i, C.F.X)
	var y := g(sim, i, C.F.Y)
	var st := g(sim, i, C.F.STATE)
	var home := C.IN_LEFT if x > 0 else C.IN_RIGHT
	if g(sim, i, C.F.HITLAG) > 0 or g(sim, i, C.F.HITSTUN) > 0:
		return home | C.IN_UP if y > -200 * 256 else home
	if g(sim, i, C.F.GROUNDED) == 1:
		return 0
	if st == C.St.LEDGE:
		return C.IN_UP
	if absi(x) < 600 * 256:
		return home if absi(x) > 300 * 256 else 0
	if g(sim, i, C.F.VY) > 0 and y > -120 * 256 and sim.S[C.H.TICK] % 2 == 0:
		if g(sim, i, C.F.JUMPS_LEFT) > 0:
			return home | C.IN_JUMP
		if g(sim, i, C.F.RECOVERY_USED) == 0 and y > 60 * 256:
			return home | C.IN_UP | C.IN_SPECIAL
	return home


## Lowest percent (before the hit) at which a move KOs from `x0`. The victim tries to recover.
func ko_percent(c: String, v: String, move: String, charge: int = 0, x0: int = 0) -> int:
	var lo := 0
	var hi := 400
	while lo < hi:
		var mid := (lo + hi) / 2
		var sim := make([c, v], {"arena": "dojo"})
		place(sim, 0, x0 - 30, 1)
		place(sim, 1, x0 + 30, -1, mid * 10)
		var mi: int = content.loadout(c, "standard", false)["move_index"][move]
		sim._start_move(0, C.H.SIZE, mi)
		put(sim, 0, C.F.CHARGE, charge)
		var dead := false
		for t in 420:
			go(sim, 0, survive(sim, 1))
			if has_event(sim, C.Ev.KO, 1):
				dead = true
				break
			if t > 60 and g(sim, 1, C.F.GROUNDED) == 1 and g(sim, 1, C.F.HITSTUN) == 0:
				break
		if dead:
			hi = mid
		else:
			lo = mid + 1
	return lo


func kos() -> void:
	for v in CH:
		for c in CH:
			var s := "KO %s by %s:" % [v, c]
			for m: String in ["heavy_side", "heavy_up", "heavy_down", "light3", "special_n"]:
				s += " %s %d" % [m, ko_percent(c, v, m)]
			s += " charged_side %d side_near_edge %d" % [ko_percent(c, v, "heavy_side", 1000), ko_percent(c, v, "heavy_side", 0, 450)]
			print(s)


## Full matches between two computer players of the same difficulty.
func ai_matches(part: int) -> void:
	var brain: GDScript = load("res://Scripts/ai/ai_brain.gd")
	var list: Array = [["kyle", "kaden", "dojo", "hard"], ["noel", "kyle", "temple", "normal"], ["kaden", "noel", "forest", "normal"],
		["kaden", "kyle", "rooftop", "expert"], ["kyle", "kaden", "temple", "normal"], ["noel", "noel", "dojo", "easy"]]
	for k in range(part * 2, part * 2 + 2):
		var q: Array = list[k]
		var sim := make([q[0], q[1]], {"arena": q[2]})
		var brains: Array = []
		for i in 2:
			var b: RefCounted = brain.new()
			b.call("setup", i, q[3], 31 + k * 7 + i)
			brains.append(b)
		var t := 0
		var last_hit: Array = [0, 0]
		var ledge: Array = [0, 0]
		var by: Array = ["-", "-"]
		var kos_seen: PackedStringArray = []
		while sim.S[C.H.PHASE] == C.Ph.FIGHT and t < 60 * 480:
			var before: Array = [g(sim, 0, C.F.DAMAGE) / 10, g(sim, 1, C.F.DAMAGE) / 10]
			go(sim, brains[0].call("think", sim), brains[1].call("think", sim))
			t += 1
			for i in 2:
				if g(sim, i, C.F.STATE) in [C.St.HITSTUN, C.St.TUMBLE]:
					last_hit[i] = t
				elif g(sim, i, C.F.STATE) == C.St.LEDGE:
					ledge[i] += 1
			for e: Array in sim.events:
				if e[0] == C.Ev.HIT:
					by[e[1]] = "%s c%d" % [sim.move_def(e[4]).get("id", "?"), e[6]]
				if e[0] == C.Ev.KO:
					kos_seen.append("%s %d%% side %d by %d, %d ticks after hitstun, last hit %s, recovery used %d jumps %d" % [q[e[1]], before[e[1]], e[4], e[5], t - last_hit[e[1]], by[e[1]], g(sim, e[1], C.F.RECOVERY_USED), g(sim, e[1], C.F.JUMPS_LEFT)])
		print("AI %s: %d s, winner %d, stocks %d-%d, damage dealt %d-%d, hits %d-%d, best combo %d-%d" % [q, t / 60, sim.S[C.H.WINNER], g(sim, 0, C.F.STOCKS), g(sim, 1, C.F.STOCKS),
			g(sim, 0, C.F.DMG_DEALT) / 10, g(sim, 1, C.F.DMG_DEALT) / 10, g(sim, 0, C.F.HITS), g(sim, 1, C.F.HITS), g(sim, 0, C.F.MAX_COMBO), g(sim, 1, C.F.MAX_COMBO)])
		print("   ledge ticks %s\n   " % [ledge] + "\n   ".join(kos_seen))


func perf() -> void:
	for chars: Array in [["kyle", "kaden"], ["kyle", "kaden", "noel", "kyle"]]:
		var sim := make(chars, {"stocks": 99})
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		var ins: Array[PackedInt32Array] = []
		for t in 6000:
			ins.append(PackedInt32Array([rng.randi() & 8191, rng.randi() & 8191, rng.randi() & 8191, rng.randi() & 8191]) if t % 6 == 0 else ins[t - 1])
		var worst := 0
		var t0 := Time.get_ticks_usec()
		for q in ins:
			var a := Time.get_ticks_usec()
			sim.step(q)
			worst = maxi(worst, Time.get_ticks_usec() - a)
		var el := Time.get_ticks_usec() - t0
		var t1 := Time.get_ticks_usec()
		for k in 1000:
			sim.checksum()
		var ck := Time.get_ticks_usec() - t1
		t1 = Time.get_ticks_usec()
		for k in 1000:
			sim.load_state(sim.save_state())
		print("perf %d fighters: avg %.4f ms, worst %.3f ms, checksum %.4f ms, save+load %.4f ms" % [chars.size(), el / 6000000.0, worst / 1000.0, ck / 1000000.0, (Time.get_ticks_usec() - t1) / 1000000.0])
