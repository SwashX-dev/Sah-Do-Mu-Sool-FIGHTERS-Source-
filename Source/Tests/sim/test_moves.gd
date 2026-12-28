extends "res://Tests/sim/sim_test.gd"
@warning_ignore_start("integer_division")
## Movement, defence and the techniques that define each character.

## Presses light repeatedly. Returns the move ids that hit and the tick of each hit.
func combo(c: String) -> Array:
	var sim := make([c, "noel"])
	place(sim, 0, 0, 1)
	place(sim, 1, 60, -1)
	var ids: Array = []
	var ticks: Array = []
	for t in 90:
		go(sim, C.IN_LIGHT if t % 4 == 0 and ids.size() < 3 else 0)
		if has_event(sim, C.Ev.HIT, 1):
			ids.append(sim.move_def(0).get("id", ""))
			ticks.append(t)
	return [ids, ticks, g(sim, 0, C.F.MAX_COMBO)]


func use(sim: MatchSim, i: int, move: String) -> void:
	sim._start_move(i, C.H.SIZE + i * C.F.SIZE, sim.loadouts[i]["move_index"][move])


func run() -> void:
	combos_and_identity()
	movement()
	kaden()
	kyle()
	defence()
	ledges()
	contact_frames()


func combos_and_identity() -> void:
	var length := {}
	for c: String in content.character_ids():
		var r := combo(c)
		check(r[0] == ["light1", "light2", "light3"] and r[2] == 3, "%s: three presses give light1, light2, light3 at ticks %s" % [c, r[1]])
		length[c] = r[1][2] - r[1][0] if r[1].size() == 3 else 999
	for c: String in length:
		if c != "kyle":
			check(length["kyle"] < length[c], "Kyle's combo (%d ticks) is shorter than %s's (%d)" % [length["kyle"], c, length[c]])
	var reach := {}
	for c: String in ["kyle", "kaden"]:
		reach[c] = 0
		for gap in range(40, 180, 2):
			var sim := make([c, "noel"])
			place(sim, 0, 0, 1)
			place(sim, 1, gap, -1)
			use(sim, 0, "light1")
			for t in 20:
				go(sim, 0)
				if has_event(sim, C.Ev.HIT, 1):
					reach[c] = gap
	check(reach["kaden"] >= reach["kyle"] + 25, "Kaden's first strike connects from %d px, Kyle's from %d px" % [reach["kaden"], reach["kyle"]])


func movement() -> void:
	var sim := make(["kyle", "noel"])
	place(sim, 0, -500, 1)
	place(sim, 1, 600, -1)
	var t := 0
	while g(sim, 0, C.F.VX) < sim.loadouts[0]["run"] and t < 30:
		go(sim, C.IN_RIGHT)
		t += 1
	check(t < 8, "Kyle reaches full run in %d ticks" % t)
	go(sim, C.IN_RIGHT | C.IN_SPRINT, 0, 20)
	check(g(sim, 0, C.F.STATE) == C.St.SPRINT and g(sim, 0, C.F.VX) > sim.loadouts[0]["run"] and g(sim, 0, C.F.STAMINA) < 1000, "sprint is faster than running and costs stamina (%d left)" % g(sim, 0, C.F.STAMINA))
	sim = make(["kyle", "noel"])
	place(sim, 0, -500, 1)
	go(sim, C.IN_RIGHT | C.IN_WALK, 0, 20)
	check(g(sim, 0, C.F.STATE) == C.St.WALK and g(sim, 0, C.F.VX) < sim.loadouts[0]["run"] * 6 / 10, "walk is slower")
	go(sim, C.IN_DOWN, 0, 10)
	check(g(sim, 0, C.F.STATE) == C.St.CROUCH, "crouch")

	# Double jump, fast fall, landing
	sim = make(["noel", "kyle"])
	go(sim, C.IN_JUMP, 0, 12)
	go(sim, 0)
	go(sim, C.IN_JUMP)
	check(has_event(sim, C.Ev.DJUMP, 0) and g(sim, 0, C.F.JUMPS_LEFT) == 0, "double jump")
	go(sim, 0)
	go(sim, C.IN_JUMP)
	check(not has_event(sim, C.Ev.DJUMP, 0), "no third jump")
	while g(sim, 0, C.F.VY) < 0:
		go(sim, 0)
	go(sim, C.IN_DOWN)
	check(g(sim, 0, C.F.FASTFALL) == 1 and g(sim, 0, C.F.VY) == sim.loadouts[0]["fastfall"], "fast fall")
	go(sim, 0, 0, 40)
	check(g(sim, 0, C.F.STATE) == C.St.IDLE and g(sim, 0, C.F.JUMPS_LEFT) == 2, "lands and gets both jumps back")

	# Platforms
	sim = make(["noel", "kyle"])
	place(sim, 0, -330, 1)
	go(sim, C.IN_JUMP, 0, 26)
	go(sim, 0, 0, 30)
	check(g(sim, 0, C.F.PLATFORM) == 0 and g(sim, 0, C.F.Y) == -170 * 256, "jumps up through a platform and lands on it")
	go(sim, C.IN_DOWN | C.IN_JUMP, 0, 1)
	go(sim, 0, 0, 40)
	check(g(sim, 0, C.F.Y) == 0, "down + jump drops through")

	# One airborne dodge per airtime, ground dodges are invulnerable
	sim = make(["kyle", "noel"])
	go(sim, C.IN_JUMP, 0, 14)
	go(sim, C.IN_DODGE | C.IN_UP | C.IN_RIGHT)
	check(g(sim, 0, C.F.STATE) == C.St.AIRDODGE and g(sim, 0, C.F.VX) > 0 and g(sim, 0, C.F.VY) < 0, "directional air dodge")
	go(sim, 0, 0, 5)
	check(g(sim, 0, C.F.INVULN) > 0, "air dodge is invulnerable")
	while g(sim, 0, C.F.STATE) == C.St.AIRDODGE:
		go(sim, 0)
	go(sim, C.IN_DODGE)
	check(g(sim, 0, C.F.STATE) != C.St.AIRDODGE, "only one air dodge per airtime")
	for q: Array in [[C.IN_DODGE, C.St.SPOTDODGE, "spot dodge"], [C.IN_DODGE | C.IN_LEFT, C.St.ROLL, "ground roll"]]:
		sim = make(["noel", "kaden"])
		place(sim, 0, 0, 1)
		place(sim, 1, 60, -1)
		go(sim, q[0])
		check(g(sim, 0, C.F.STATE) == q[1], "%s starts" % q[2])
		use(sim, 1, "light1")
		go(sim, 0, 0, 12)
		check(g(sim, 0, C.F.DAMAGE) == 0, "%s avoids a strike" % q[2])

	# Buffer
	sim = make(["kyle", "noel"])
	place(sim, 0, 0, 1)
	use(sim, 0, "heavy_side")
	var total: int = sim.move_def(0)["iasa"]
	go(sim, 0, 0, total - 7)
	go(sim, C.IN_JUMP)
	go(sim, 0, 0, 7)
	check(g(sim, 0, C.F.STATE) in [C.St.JUMPSQUAT, C.St.AIR], "a jump pressed 7 ticks early comes out")


func kaden() -> void:
	# One full jump: only the two six-star jumpers get on the high platform of Dojo and Temple.
	for a: Array in [["dojo", 0, -345], ["temple", -325, -350]]:
		for c: String in content.character_ids():
			for r: String in ["cursed", "standard", "mythical"]:
				var probe := make([c, "noel"], {"arena": a[0], "rarity": r})
				place(probe, 0, a[1], 1)
				var reached := false
				for t in 90:
					go(probe, C.IN_JUMP)
					if g(probe, 0, C.F.GROUNDED) == 1 and g(probe, 0, C.F.Y) == a[2] * 256:
						reached = true
				if (c in ["kaden", "mastergeorge"]) != reached:
					check(false, "%s %s single jump to the high platform of %s: %s" % [r, c, a[0], reached])
		check(true, "%s: checked who reaches the high platform with one jump" % a[0])
		var sim2 := make(["noel", "kyle"], {"arena": a[0]})
		place(sim2, 0, a[1], 1)
		var up := false
		for t in 120:
			go(sim2, C.IN_JUMP if t < 18 or t > 20 else 0)
			if g(sim2, 0, C.F.GROUNDED) == 1 and g(sim2, 0, C.F.Y) == a[2] * 256:
				up = true
		check(up, "%s: Noel still gets there with a double jump" % a[0])

	# light3 leaves the ground and hits in the air
	var sim := make(["kaden", "noel"])
	place(sim, 0, 0, 1)
	place(sim, 1, 80, -1)
	use(sim, 0, "light3")
	var air_hit := false
	var landed := false
	for t in 70:
		go(sim, 0)
		if has_event(sim, C.Ev.HIT, 1) and g(sim, 0, C.F.GROUNDED) == 0 and g(sim, 0, C.F.Y) < 0:
			air_hit = true
		if air_hit and has_event(sim, C.Ev.GROUND_IMPACT, 0):
			landed = true
	check(air_hit and landed, "Kaden's third hit connects airborne and lands with an impact")

	# Dive roll against the normal roll
	sim = make(["kaden", "noel"], {"arena": "rooftop"})
	place(sim, 1, 690, -1)
	place(sim, 0, -400, 1)
	go(sim, C.IN_RIGHT | C.IN_DODGE)
	while g(sim, 0, C.F.STATE) == C.St.ROLL:
		go(sim, 0)
	var roll := g(sim, 0, C.F.X) / 256 + 400
	place(sim, 0, -400, 1)
	go(sim, 0, 0, 60)
	place(sim, 0, -400, 1)
	go(sim, C.IN_RIGHT | C.IN_SPECIAL)
	var inv := 0
	while g(sim, 0, C.F.STATE) == C.St.ATTACK:
		go(sim, 0)
		inv += 1 if g(sim, 0, C.F.INVULN) > 0 else 0
	var dive := g(sim, 0, C.F.X) / 256 + 400
	check(dive > roll * 3 / 2 and inv >= 10, "dive roll covers %d px (normal roll %d) with %d invulnerable ticks" % [dive, roll, inv])
	check(g(sim, 0, C.F.VX) > sim.loadouts[0]["run"], "dive roll exits with momentum (%d vs run %d)" % [g(sim, 0, C.F.VX), sim.loadouts[0]["run"]])
	for q: Array in [[C.IN_LIGHT, "light1"], [C.IN_HEAVY, "heavy_side"], [C.IN_UP | C.IN_SPECIAL, "special_u"]]:
		go(sim, 0, 0, 90)
		place(sim, 0, -400, 1)
		go(sim, C.IN_RIGHT | C.IN_SPECIAL)
		go(sim, 0, 0, 16)
		go(sim, q[0])
		go(sim, 0, 0, 4)
		check(sim.move_def(0).get("id", "") == q[1], "dive roll cancels into %s" % q[1])
	go(sim, 0, 0, 90)
	place(sim, 0, -400, 1)
	go(sim, C.IN_RIGHT | C.IN_SPECIAL)
	go(sim, 0, 0, 18)
	go(sim, C.IN_JUMP | C.IN_RIGHT, 0, 8)
	check(g(sim, 0, C.F.STATE) == C.St.AIR and g(sim, 0, C.F.VX) >= sim.loadouts[0]["air_speed"], "dive roll flows into a jump")
	sim = make(["kaden", "noel"], {"arena": "temple"})
	place(sim, 0, 500, 1)
	go(sim, C.IN_RIGHT | C.IN_SPECIAL)
	go(sim, 0, 0, 12)
	check(g(sim, 0, C.F.GROUNDED) == 0 and g(sim, 0, C.F.VX) > 0, "dive roll carries off a ledge")

	# Diving kick
	sim = make(["kaden", "noel"], {"arena": "rooftop"})
	place(sim, 1, 690, -1)
	air(sim, 0, -400, -300)
	put(sim, 0, C.F.FACING, 1)
	go(sim, C.IN_DOWN | C.IN_SPECIAL)
	var impact := 0
	var start := g(sim, 0, C.F.X)
	for t in 60:
		go(sim, 0)
		for e: Array in sim.events:
			if e[0] == C.Ev.GROUND_IMPACT:
				impact = e[4]
	check(impact >= 800 and g(sim, 0, C.F.X) - start > 150 * 256, "diving kick travels %d px down and forward and lands with impact %d" % [(g(sim, 0, C.F.X) - start) / 256, impact])
	sim = make(["kaden", "noel"], {"arena": "rooftop"})
	air(sim, 0, -500, -160)
	put(sim, 0, C.F.FACING, 1)
	place(sim, 1, -380, -1)
	go(sim, C.IN_DOWN | C.IN_SPECIAL)
	var hit := false
	var bounced := false
	for t in 60:
		go(sim, 0)
		hit = hit or has_event(sim, C.Ev.HIT, 1)
		if hit and g(sim, 0, C.F.VY) < 0:
			bounced = true
	check(hit and bounced, "diving kick bounces off its target")

	# Momentum roll out of a landing
	sim = make(["kaden", "noel"])
	air(sim, 0, -200, -60)
	go(sim, C.IN_BLOCK | C.IN_RIGHT, 0, 14)
	check(g(sim, 0, C.F.STATE) == C.St.ROLL and g(sim, 0, C.F.FLAGS) & C.FL_LAND_ROLL != 0, "Kaden rolls out of a landing")
	sim = make(["kyle", "noel"])
	air(sim, 0, -200, -60)
	go(sim, C.IN_BLOCK | C.IN_RIGHT, 0, 14)
	check(g(sim, 0, C.F.STATE) != C.St.ROLL, "other fighters do not")


func kyle() -> void:
	var sim := make(["kyle", "kaden"])
	place(sim, 0, 0, 1)
	place(sim, 1, 80, -1)
	use(sim, 1, "heavy_side")
	go(sim, 0, 0, 12)
	go(sim, C.IN_DOWN | C.IN_SPECIAL)
	var countered := false
	for t in 80:
		go(sim, 0)
		countered = countered or has_event(sim, C.Ev.COUNTER, 0)
	check(countered and g(sim, 0, C.F.DAMAGE) == 0 and g(sim, 1, C.F.DAMAGE) > 0, "slip counter turns a heavy around")
	sim = make(["kyle", "noel"])
	place(sim, 0, 0, 1)
	place(sim, 1, 62, -1)
	go(sim, C.IN_SPECIAL)
	go(sim, 0, 0, 70)
	check(g(sim, 0, C.F.MAX_COMBO) == 6, "rapid hand strikes land all 6 hits (%d)" % g(sim, 0, C.F.MAX_COMBO))
	sim = make(["kyle", "noel"], {"arena": "rooftop"})
	place(sim, 0, 0, 1)
	place(sim, 1, 210, -1)
	go(sim, C.IN_SPECIAL | C.IN_RIGHT)
	go(sim, 0, 0, 42)
	check(g(sim, 1, C.F.DAMAGE) > 0, "advancing backfist closes 210 px")
	go(sim, C.IN_SPECIAL | C.IN_RIGHT)
	check(sim.move_def(0).get("id", "") != "special_s", "special cooldown blocks an instant repeat")


func defence() -> void:
	# Block, guard break, grabs
	var sim := make(["noel", "kaden"])
	place(sim, 0, 0, 1)
	place(sim, 1, 70, -1)
	go(sim, C.IN_BLOCK, 0, 6)
	use(sim, 1, "heavy_side")
	go(sim, C.IN_BLOCK, 0, 40)
	check(g(sim, 0, C.F.DAMAGE) == 0 and g(sim, 0, C.F.STAMINA) < 800, "blocking takes no damage and drains stamina (%d left)" % g(sim, 0, C.F.STAMINA))
	var broke := false
	for t in 400:
		if t % 70 == 0:
			place(sim, 1, g(sim, 0, C.F.X) / 256 + 70, -1)
			use(sim, 1, "heavy_side")
		go(sim, C.IN_BLOCK)
		if has_event(sim, C.Ev.GUARDBREAK, 0):
			broke = true
			break
	check(broke and g(sim, 0, C.F.STATE) == C.St.GUARDBREAK, "guard breaks under pressure")
	for q: Array in [[C.IN_RIGHT, "throw_f"], [C.IN_LEFT, "throw_b"], [C.IN_UP, "throw_u"], [C.IN_DOWN, "throw_d"]]:
		for c: String in content.character_ids():
			sim = make([c, "noel"], {"arena": "rooftop"})
			place(sim, 0, 0, 1)
			place(sim, 1, 55, -1)
			go(sim, 0, C.IN_BLOCK, 5)
			go(sim, C.IN_GRAB, C.IN_BLOCK)
			go(sim, 0, C.IN_BLOCK, 14)
			var held := g(sim, 0, C.F.STATE) == C.St.GRAB_HOLD and g(sim, 1, C.F.STATE) == C.St.GRABBED
			go(sim, q[0])
			var id: String = sim.move_def(0).get("id", "")
			var thrown := false
			for t in 40:
				go(sim, 0)
				thrown = thrown or has_event(sim, C.Ev.THROW, 0)
			if not (held and id == q[1] and thrown and g(sim, 1, C.F.DAMAGE) > 40):
				check(false, "%s %s: held %s, move %s, thrown %s, damage %d" % [c, q[1], held, id, thrown, g(sim, 1, C.F.DAMAGE)])
		check(true, "grab beats block, then %s" % q[1])
	var times: Array = []
	for mash: bool in [false, true]:
		sim = make(["noel", "noel"])
		place(sim, 0, 0, 1)
		place(sim, 1, 55, -1)
		go(sim, C.IN_GRAB)
		go(sim, 0, 0, 14)
		var k := 0
		while g(sim, 1, C.F.STATE) == C.St.GRABBED and k < 200:
			go(sim, 0, (C.IN_LIGHT if k % 4 < 2 else 0) if mash else 0)
			k += 1
		times.append(k)
	check(times[1] < times[0] * 2 / 3 and times[1] > 3, "mashing escapes a grab sooner (%d vs %d ticks)" % [times[1], times[0]])

	# Hitstun, tumble, tech
	for tech: bool in [false, true]:
		sim = make(["noel", "kyle"], {"arena": "rooftop"})
		place(sim, 0, -400, 1)
		place(sim, 1, -340, -1, 400)
		use(sim, 0, "heavy_up")
		var end := -1
		var tumbled := false
		for t in 200:
			var low := g(sim, 1, C.F.Y) > -90 * 256 and g(sim, 1, C.F.VY) > 0
			go(sim, 0, C.IN_BLOCK if tech and low else 0)
			tumbled = tumbled or g(sim, 1, C.F.STATE) == C.St.TUMBLE
			if tumbled and g(sim, 1, C.F.STATE) in [C.St.DOWN, C.St.GETUP]:
				end = g(sim, 1, C.F.STATE)
				break
		check(tumbled and end == (C.St.GETUP if tech else C.St.DOWN), "tumble ends in a %s" % ("tech" if tech else "knockdown"))
	# Directional influence
	var ends: Array = []
	for di: int in [0, C.IN_UP | C.IN_LEFT, C.IN_DOWN | C.IN_RIGHT]:
		sim = make(["noel", "kyle"], {"arena": "rooftop"})
		place(sim, 0, -60, 1)
		place(sim, 1, 0, -1, 500)
		use(sim, 0, "heavy_side")
		for t in 45:
			go(sim, 0, di if g(sim, 1, C.F.HITLAG) > 0 else 0)
		ends.append([g(sim, 1, C.F.X) / 256, g(sim, 1, C.F.Y) / 256])
	check(ends[0] != ends[1] and ends[1] != ends[2] and ends[1][1] < ends[2][1], "directional influence bends the launch %s" % [ends])
	# Clank and trade
	sim = make(["noel", "noel"])
	place(sim, 0, -50, 1)
	place(sim, 1, 50, -1)
	use(sim, 0, "light1")
	use(sim, 1, "light1")
	var clank := false
	for t in 12:
		go(sim, 0)
		clank = clank or has_event(sim, C.Ev.CLANK)
	check(clank and g(sim, 0, C.F.DAMAGE) == 0 and g(sim, 1, C.F.DAMAGE) == 0, "equal strikes cancel each other")
	sim = make(["kaden", "kyle"])
	place(sim, 0, -60, 1)
	place(sim, 1, 60, -1)
	use(sim, 0, "heavy_side")
	go(sim, 0, 0, 16)
	use(sim, 1, "light1")
	go(sim, 0, 0, 8)
	check(g(sim, 1, C.F.DAMAGE) > 0 and g(sim, 0, C.F.DAMAGE) == 0, "a heavy beats a jab")
	# Charge
	var dealt: Array = []
	for hold: int in [1, 80]:
		sim = make(["noel", "kaden"])
		place(sim, 0, 0, 1)
		place(sim, 1, 70, -1)
		for t in 140:
			go(sim, C.IN_HEAVY if t < hold else 0)
		dealt.append(g(sim, 1, C.F.DAMAGE))
	check(dealt[1] > dealt[0] * 125 / 100, "a charged heavy hits harder (%d vs %d)" % [dealt[1], dealt[0]])


func ledges() -> void:
	for c: String in content.character_ids():
		var probe := make([c, "noel"])
		air(probe, 0, -700, 120)
		put(probe, 0, C.F.JUMPS_LEFT, 0)
		var seen := {}
		for t in 90:
			go(probe, (C.IN_UP | C.IN_SPECIAL | C.IN_RIGHT) if t == 0 else (C.IN_RIGHT if not seen.has(C.St.LEDGE) else 0))
			seen[g(probe, 0, C.F.STATE)] = true
			if seen.has(C.St.LEDGE):
				break
		check(seen.has(C.St.LEDGE) or seen.has(C.St.LAND), "%s recovers from below the stage" % c)
	for q: Array in [[C.IN_RIGHT, "climb"], [C.IN_DODGE, "roll"], [C.IN_JUMP, "jump"], [C.IN_DOWN, "drop"], [C.IN_LIGHT, "attack"]]:
		var probe := make(["kyle", "noel"])
		air(probe, 0, -670, 90)
		var guard: Array = []
		go(probe, 0, 0, 10)
		var on := g(probe, 0, C.F.STATE) == C.St.LEDGE
		guard.append(g(probe, 0, C.F.INVULN))
		go(probe, q[0])
		var st := g(probe, 0, C.F.STATE)
		var ok := false
		var xs := 0
		match q[1]:
			"climb", "roll", "attack":
				ok = st == C.St.LEDGE_CLIMB
				var attacked := false
				for t in 50:
					go(probe, 0)
					attacked = attacked or probe.move_def(0).get("id", "") == "light_side"
				xs = g(probe, 0, C.F.X) / 256
				ok = ok and g(probe, 0, C.F.GROUNDED) == 1 and attacked == (q[1] == "attack") and (xs > -500) == (q[1] == "roll")
			"jump":
				ok = st == C.St.AIR and g(probe, 0, C.F.VY) < -10 * 256
			"drop":
				ok = st == C.St.AIR and g(probe, 0, C.F.VY) > 0
		check(on and guard[0] > 0 and ok, "ledge %s" % q[1])
	var sim := make(["kyle", "noel"])
	var inv: Array = []
	for k in 3:
		air(sim, 0, -670, 90)
		put(sim, 0, C.F.LEDGE_CD, 0)
		while g(sim, 0, C.F.STATE) != C.St.LEDGE:
			go(sim, 0)
		inv.append(g(sim, 0, C.F.INVULN))
	check(inv[0] > inv[1] and inv[1] > inv[2] and inv[2] == 0, "re-grabbing the ledge loses protection %s" % [inv])


## The drawn contact frame has to be on screen on every active tick.
func contact_frames() -> void:
	var catalog: Dictionary = content.read_json("res://Animations/catalog.json")
	var contact := {"light1": [1], "light2": [1], "light3": [2], "heavy_side": [2], "heavy_up": [2], "heavy_down": [2]}
	for c: String in content.character_ids():
		var bad := PackedStringArray()
		for m: Dictionary in content.loadout(c, "standard", false)["moves"]:
			var count := int(catalog[m["anim"]]["frames"])
			for k: Array in m["keys"]:
				if k[1] >= count:
					bad.append("%s frame %d" % [m["id"], k[1]])
			var want: Array = contact.get(m["id"], [1])
			if m["id"] in ["special_n", "special_s", "special_u", "special_d"] or m["id"].begins_with("throw") or m["hits"].is_empty():
				continue
			if c == "kaden" and m["id"] == "light3":
				want = [2]
			for h: Dictionary in m["hits"]:
				for t in range(h["from"], h["to"] + 1):
					var f := 0
					for k: Array in m["keys"]:
						if t >= k[0]:
							f = k[1]
					if not want.has(f):
						bad.append("%s tick %d shows %d" % [m["id"], t, f])
		check(bad.is_empty(), "%s: contact frame is shown on active ticks %s" % [c, bad])
