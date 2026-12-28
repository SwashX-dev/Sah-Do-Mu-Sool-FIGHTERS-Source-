extends "res://Tests/sim/sim_test.gd"
## Rivals & Legacy. Real casts and blast crossings, with small probes for
## rounding, owner attribution and interactions that take many matches to see.
@warning_ignore_start("integer_division")

const U := C.IN_ULTIMATE
const HIT := [0, 0, 0, 0, 0, 0, 100, 35, 300, 0, 12, 0]
const Proto = preload("res://Networking/protocol.gd")


func run() -> void:
	holy_spin()
	mark_owners()
	rosary()
	censor_wave()
	heavenfall()
	touchdown()
	results()
	airborne_release()
	rollback()


func cast(sim: MatchSim, slot: int = 0, dirs: int = 0) -> void:
	var inputs := PackedInt32Array()
	inputs.resize(sim.n)
	inputs[slot] = U | dirs
	put(sim, slot, C.F.ULT_METER, C.ULT_MAX)
	sim.step(inputs)


func probe(sim: MatchSim, a: int, v: int, mode: int = 1) -> int:
	var before := g(sim, a, C.F.DMG_DEALT)
	sim._damage(a, v, PackedInt64Array(HIT), 1000, mode)
	return g(sim, a, C.F.DMG_DEALT) - before


func holy_spin() -> void:
	var sim := make(["kyle", "noel"])
	place(sim, 0, 0, 1)
	place(sim, 1, 100, -1, 1800)
	cast(sim)
	go(sim, 0, 0, 12)
	check(has_event(sim, C.Ev.MARK, 1) and sim.mark_remaining(1) == 2, "Holy Spin applies a fresh two-fall mark at age 12")
	var landing := sim.save_state()
	var boosted := probe(sim, 0, 1)
	var twice := probe(sim, 0, 1)
	var throw_dmg := probe(sim, 0, 1, 0)
	var arrow_dmg := probe(sim, 0, 1, MatchSim.ARROW_HIT)
	var plain := make(["kyle", "noel"])
	var base := probe(plain, 0, 1)
	check(base > 0 and boosted == base * 3 / 2 and twice == boosted and throw_dmg == boosted and arrow_dmg == boosted,
		"each ordinary strike, throw and arrow receives the same 50%% bonus (%d -> %d tenths)" % [base, boosted])
	check(sim.mark_remaining(1) == 2 and has_event(sim, C.Ev.MARK_USED, 1), "a boosted hit reports tutorial evidence without spending a fall")
	sim.load_state(landing)
	for t in 120:
		go(sim, 0)
		if has_event(sim, C.Ev.KO, 1):
			break
	check(g(sim, 1, C.F.STOCKS) == 2 and sim.mark_remaining(1) == 1 and has_event(sim, C.Ev.MARK_FADE, 1),
		"the kick's own knockout spends exactly the first fall")
	go(sim, 0, 0, MatchSim.KO_TICKS)
	check(has_event(sim, C.Ev.RESPAWN, 1) and sim.mark_remaining(1) == 1 and g(sim, 1, C.F.MARK) == 1,
		"the Bible is visible on the first respawn")
	go(sim, 0, 0, MatchSim.RESPAWN_TICKS + MatchSim.RESPAWN_INVULN)
	check(probe(sim, 0, 1) == boosted, "the second stock retains the damage benefit")
	put(sim, 1, C.F.X, 1500 * C.SUB)
	go(sim, 0)
	check(g(sim, 1, C.F.STOCKS) == 1 and sim.mark_remaining(1) == 0 and g(sim, 1, C.F.MARK) == 0 and has_event(sim, C.Ev.MARK_FADE, 1),
		"the second blast crossing removes the mark")
	go(sim, 0, 0, MatchSim.KO_TICKS + MatchSim.RESPAWN_TICKS + MatchSim.RESPAWN_INVULN)
	check(probe(sim, 0, 1) == base, "third stock takes ordinary damage again")

	# Replay the old and new boxes through the same loadout, launch and DI pipeline.
	var speeds := []
	for damage: int in [0, 500, 1000]:
		var values := []
		for box: Array in [[12, 19, -115, -179, 320, 150, 265, 32, 1060, 1380, 15, 0], MatchSim.ULT_BOXES.kyle]:
			var test := make(["kyle", "noel"])
			put(test, 1, C.F.DAMAGE, damage)
			test._damage(0, 1, PackedInt64Array(box), 1000, MatchSim.ULT_HIT)
			values.append(absi(g(test, 1, C.F.KBX)))
		speeds.append(values)
		check(values[1] * 10 >= values[0] * 13 and values[1] * 10 <= values[0] * 14, "Holy Spin launch at %d%% improves by 30-40%%" % (damage / 10))
	print("Holy Spin horizontal launch, SUB/tick [2.0, 2.1] at 0/50/100%: ", speeds)


func mark_owners() -> void:
	var sim := make(["kyle", "noel", "kyle", "kyle", "kyle", "kyle"])
	for i in sim.n:
		place(sim, i, [-100, 0, 400, 500, -500, 100][i], 1 if i == 0 else -1)
	put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
	put(sim, 5, C.F.ULT_METER, C.ULT_MAX)
	sim.step(PackedInt32Array([U, 0, 0, 0, 0, U]))
	go(sim, 0, 0, 12)
	check(sim.mark_remaining(1, 0) == 2 and sim.mark_remaining(1, 5) == 2 and sim.mark_remaining(1, 2) == 0,
		"simultaneous first and last slots have independent marks on one target")
	var base := probe(sim, 2, 1)
	check(probe(sim, 0, 1) == base * 3 / 2 and probe(sim, 5, 1) == base * 3 / 2,
		"neither owner stacks an extra bonus or lends it to an unmarked Kyle")
	sim._ko(1, C.H.SIZE + C.F.SIZE, 1)
	go(sim, 0, 0, MatchSim.KO_TICKS + MatchSim.RESPAWN_TICKS + MatchSim.RESPAWN_INVULN)
	place(sim, 0, 0, 1)
	place(sim, 1, 90, -1)
	place(sim, 5, -350, 1)
	cast(sim)
	go(sim, 0, 0, 12)
	check(sim.mark_remaining(1, 0) == 2 and sim.mark_remaining(1, 5) == 1 and probe(sim, 0, 1) == base * 3 / 2, "refresh only resets its own duration")
	sim._ko(1, C.H.SIZE + C.F.SIZE, 1)
	check(sim.mark_remaining(1, 0) == 1 and sim.mark_remaining(1, 5) == 0 and sim.mark_remaining(1) == 1,
		"old owner expires while refreshed owner persists")
	sim._end_match(0, 1)
	check(g(sim, 1, C.F.MARKS) == 0 and g(sim, 1, C.F.MARK) == 0, "the bell clears both ownership and display")


func rosary() -> void:
	var sim := make(["mason", "noel"])
	place(sim, 0, 560, -1, 1500)
	place(sim, 1, 450, 1)
	cast(sim)
	var lethal := PackedInt64Array([0, 0, 0, 0, 0, 0, 200, 16, 8000, 0, 45, 0])
	sim._damage(1, 0, lethal, 1000, 1)
	for t in 90:
		go(sim, 0)
		if has_event(sim, C.Ev.BLESSING, 0):
			break
	check(has_event(sim, C.Ev.BLESSING, 0) and g(sim, 0, C.F.STOCKS) == 3 and g(sim, 0, C.F.ULT_AUX) == 0,
		"one lethal launch spends the blessing at the side boundary")
	check(g(sim, 0, C.F.STATE) == C.St.AIR and g(sim, 0, C.F.VX) < 0 and g(sim, 0, C.F.INVULN) == 0 and sim.resistance_pct(0) == 55,
		"Mason can steer the recovery, still vulnerable with his armor")
	sim._damage(1, 0, lethal, 1000, 1)
	go(sim, 0, 0, 30)
	check(g(sim, 0, C.F.STOCKS) == 2 and g(sim, 0, C.F.ULT_T) == 0, "a second lethal launch takes the stock and ends Rosary")
	sim = make(["mason", "noel"])
	cast(sim)
	go(sim, 0, 0, 1079)
	check(g(sim, 0, C.F.DAMAGE) == 0 and sim.movement_pct(0) == 115 and g(sim, 0, C.F.ULT_AUX) == 1, "heal clamps to zero and the unused blessing lasts 18 seconds")
	go(sim, 0)
	check(sim.movement_pct(0) == 100 and sim.resistance_pct(0) == 100 and g(sim, 0, C.F.ULT_AUX) == 0, "all personal Rosary effects expire together")


func censor_wave() -> void:
	var sim := make(["nolan", "noel", "noel"])
	place(sim, 0, 0, 1)
	place(sim, 1, 540, -1)
	place(sim, 2, -551, 1)
	cast(sim)
	go(sim, 0, 0, 29)
	check(sim.attack_pct(0) == 100 and sim.movement_pct(0) == 100, "no speed advantage before the censored pulse")
	go(sim, 0)
	check(g(sim, 1, C.F.SLOW_T) == 600 and g(sim, 1, C.F.HITSTUN) > 40 and g(sim, 1, C.F.KBX) > 0 and g(sim, 2, C.F.DAMAGE) == 0,
		"pulse catches 540 px, staggers outward, misses at 551 px")
	check(sim.attack_pct(0) == 115 and sim.movement_pct(0) == 120 and sim.attack_pct(1) == 75, "Nolan gains both advantages on the pulse tick")


func heavenfall() -> void:
	var sim := make(["kaden", "noel", "noel", "noel"])
	place(sim, 0, 0, 1)
	place(sim, 1, 240, -1)
	place(sim, 2, -310, 1)
	place(sim, 3, -600, 1)
	cast(sim, 0, C.IN_RIGHT)
	check(g(sim, 0, C.F.ULT_X) == 240 * C.SUB and g(sim, 0, C.F.ULT_TARGET) == 1, "the chosen impact point is visible at activation")
	go(sim, 0, 0, 43)
	var apex := g(sim, 0, C.F.Y)
	var initial := g(sim, 0, C.F.ULT_X)
	go(sim, C.IN_RIGHT, 0, 7)
	var locked := g(sim, 0, C.F.ULT_X)
	check(g(sim, 0, C.F.Y) > apex and locked - initial == 56 * C.SUB, "steering can shift the dive by eight pixels per tick")
	place(sim, 1, 560, -1)
	go(sim, C.IN_LEFT, 0, 6)
	check(has_event(sim, C.Ev.ULT_IMPACT, 0) and g(sim, 0, C.F.X) == locked and g(sim, 0, C.F.HITS) == 0,
		"a last moment escape avoids the core but the missed dive still emits its landing")
	go(sim, 0, 0, 4)
	check(g(sim, 1, C.F.DAMAGE) > 0 and g(sim, 1, C.F.KBX) > 0 and g(sim, 2, C.F.DAMAGE) == 0,
		"the inner wave reaches the near opponent first")
	go(sim, 0, 0, 8)
	check(g(sim, 2, C.F.DAMAGE) > 0 and g(sim, 2, C.F.KBX) < 0 and g(sim, 3, C.F.DAMAGE) == 0 and g(sim, 0, C.F.HITS) == 2,
		"the outer ring hits a second opponent outward, spares targets beyond 680 px and never repeats contact")

	sim = make(["kaden", "mason", "noel"])
	place(sim, 0, 0, 1)
	place(sim, 1, 210, -1, 1200)
	place(sim, 2, -290, 1)
	cast(sim)
	go(sim, 0, 0, MatchSim.HEAVENFALL_LAND)
	var hit := g(sim, 1, C.F.DMG_TAKEN)
	check(hit > 300 and g(sim, 1, C.F.KBY) < 0 and g(sim, 2, C.F.DAMAGE) == 0, "the central strike lands immediately and launches a heavy target")
	go(sim, 0, 0, 145)
	check(g(sim, 1, C.F.FALLS) == 1 and g(sim, 1, C.F.DMG_TAKEN) == hit and g(sim, 0, C.F.HITS) == 2,
		"one central KO at 120%, one splash hit, no duplicate impact")
	var safe := true
	for arena: String in content.arena_ids():
		sim = make(["kaden", "noel"], {"arena": arena})
		cast(sim)
		for t in MatchSim.HEAVENFALL_LAND:
			go(sim, C.IN_LEFT)
			if g(sim, 0, C.F.Y) <= int(sim.arena.blast[1]) * C.SUB or g(sim, 0, C.F.FALLS):
				safe = false
		if not sim._surface(g(sim, 0, C.F.X), g(sim, 0, C.F.Y)):
			safe = false
	check(safe, "every arena keeps the ascent inside the blast line and the steered landing supported")


func touchdown() -> void:
	var sim := make(["owen", "mason"])
	place(sim, 0, 0, 1)
	place(sim, 1, 110, -1)
	for i in 2:
		put(sim, i, C.F.ULT_METER, C.ULT_MAX)
	go(sim, U, U)
	go(sim, 0, 0, 112)
	check(g(sim, 1, C.F.FALLS) == 1 and g(sim, 0, C.F.KOS) == 1 and g(sim, 0, C.F.ULT_MASK) == 2 and has_event(sim, C.Ev.ULT_IMPACT, 0),
		"Touchdown guarantees one KO through a fresh blessing and still drops the football")
	sim = make(["owen", "noel"])
	place(sim, 0, 0, 1)
	place(sim, 1, -40, 1)
	cast(sim)
	go(sim, 0, 0, MatchSim.TOUCHDOWN_LAST + 1)
	check(g(sim, 0, C.F.ULT_TARGET) == -1 and g(sim, 0, C.F.ULT_STAGE) == 4 and g(sim, 1, C.F.GRAB_OTHER) == -1,
		"a missed charge does not pull a fighter in from behind")
	go(sim, 0, 0, 58)
	check(has_event(sim, C.Ev.ULT_IMPACT, 0) and g(sim, 1, C.F.KBX) < 0 and g(sim, 0, C.F.ULT_T) == 50,
		"football on a miss launches away from midfield and leaves 12 extra recovery ticks")
	go(sim, 0, 0, 50)
	check(g(sim, 0, C.F.ULT_T) == 0 and g(sim, 0, C.F.ULT_STAGE) == 0, "miss recovery ends exactly at age 162")


func results() -> void:
	var sim := make(["kyle", "noel"])
	go(sim, 0, C.IN_DODGE)
	go(sim, 0, 0, 45)
	check(sim.stats(1).dodges == 0, "an uncontested dodge earns no credit")
	place(sim, 0, 0, 1)
	place(sim, 1, 100, -1)
	cast(sim)
	go(sim, 0, 0, 8)
	go(sim, 0, C.IN_DODGE)
	go(sim, 0, 0, 3)
	check(has_event(sim, C.Ev.EVADE, 1) and sim.stats(1).dodges == 1, "a strike overlapping dodge invulnerability reports an actual evasion")
	go(sim, 0, 0, 7)
	check(sim.stats(1).dodges == 1, "a multi-frame contact counts once per dodge")

	sim = make(["kaden", "noel"])
	go(sim, C.IN_JUMP)
	go(sim, 0, 0, 100)
	check(sim.stats(0).recoveries == 0, "landing a normal jump does not count as a recovery")
	air(sim, 0, 680, -70)
	go(sim, C.IN_LEFT, 0, 50)
	check(sim.stats(0).recoveries == 1, "a safe return from outside the stage counts once")
	air(sim, 0, 800, 500)
	go(sim, 0, 0, 140)
	check(sim.stats(0).recoveries == 1 and g(sim, 0, C.F.FALLS) == 1, "failed recovery and respawn earn no extra credit")

	sim = make(["kaden", "noel"])
	air(sim, 0, 200, -2)
	place(sim, 1, 400, -1)
	probe(sim, 0, 1)
	sim._damage(0, 1, PackedInt64Array([0, 0, 0, 0, 0, 0, 250, 15, 5200, 0, 45, 0]), 1000, 1)
	go(sim, 0, 0, 70)
	check(g(sim, 0, C.F.GROUNDED) == 1 and sim.stats(0).aerial_kos == 1 and sim.stats(0).longest_combo == 2,
		"aerial credit uses the launch hit, even after landing, with the longest real chain preserved")
	sim = make(["kaden", "noel"])
	probe(sim, 0, 1)
	air(sim, 0, 0, -200)
	sim._ko(1, C.H.SIZE + C.F.SIZE, 0)
	check(sim.stats(0).aerial_kos == 0, "a later jump cannot turn a grounded hit into an aerial KO")

	sim = make(["noel", "noel"])
	air(sim, 0, 0, -5)
	place(sim, 1, 65, -1, 1200)
	for i in 2:
		var move: int = sim.loadouts[i].move_index["air_f" if i == 0 else "heavy_side"]
		sim._start_move(i, C.H.SIZE + i * C.F.SIZE, move)
		put(sim, i, C.F.MOVE_T, sim._mh[i][move][MatchSim.M.FIRST])
	sim._resolve_hits()
	check(g(sim, 0, C.F.HITS) == 1 and g(sim, 1, C.F.HITS) == 1 and g(sim, 1, C.F.GROUNDED) == 0
		and g(sim, 1, C.F.AERIAL_HIT) == 1 and g(sim, 0, C.F.AERIAL_HIT) == 0,
		"a simultaneous trade preserves each attacker's grounded state at contact")


func airborne_release() -> void:
	var sim := make(["mason", "noel"], {"arena": "summit"})
	var config := sim.cfg.duplicate(true)
	config.players[0].gear = {"weapon": "short_bow"}
	sim.setup(config, content.loadouts_for(config), content.arena(config.arena))
	go(sim, 0, 0, MatchSim.COUNTDOWN_TICKS)
	sim._equip(0, 1)
	go(sim, 0, 0, C.DRAW_TICKS + 1)
	air(sim, 0, -200, -105)
	place(sim, 1, 180, -1, 5000)
	go(sim, C.IN_LIGHT | C.IN_RIGHT)
	for t in 30:
		go(sim, 0)
		if has_event(sim, C.Ev.PROJECTILE):
			break
	check(g(sim, 0, C.F.AIR_SHOTS) == 1 and not sim.projectiles().is_empty(), "an arrow records the archer's position at release")
	for t in 40:
		go(sim, 0)
		if has_event(sim, C.Ev.HIT, 1):
			break
	check(g(sim, 1, C.F.AERIAL_HIT) == 1 and g(sim, 0, C.F.GROUNDED) == 1 and g(sim, 0, C.F.AIR_SHOTS) == 0,
		"an arrow hitting after landing retains aerial credit and frees the slot")
	go(sim, 0, 0, 110)
	check(sim.stats(0).aerial_kos == 1, "a lethal aerial shot credits one knockout")


func rollback() -> void:
	var roster := ["kyle", "mason", "kyle", "kaden", "nolan", "owen"]
	var live := make(roster, {"mode": "online", "weapons": false})
	var peer := make(roster, {"mode": "online", "weapons": false})
	for i in live.n:
		place(live, i, [-100, 0, 100, -500, 420, 560][i], 1 if i < 2 else -1)
		put(live, i, C.F.ULT_METER, C.ULT_MAX)
	live.step(PackedInt32Array([U, U, U, U, U, U]))
	go(live, 0, 0, 15)
	check(live.mark_remaining(1, 0) == 2 and live.mark_remaining(1, 2) == 2 and live.resistance_pct(1) == 55, "snapshot contains both marks and Rosary together")
	var snapshot := live.save_state()
	var packet := Proto.encode_state(77, 1, snapshot[C.H.TICK], snapshot)
	var decoded := Proto.decode_state(packet, peer.S.size())
	var accepted: bool = not decoded.is_empty() and decoded.state == snapshot and Proto.state_ok(decoded.state, peer.S, peer.loadouts, peer.arena, peer.cfg)
	check(accepted, "six-fighter network state survives compression, decoding and validation with simultaneous effects")
	if not accepted:
		return
	peer.load_state(decoded.state)
	var same := true
	for t in 210:
		var inputs := PackedInt32Array([0, 0, 0, C.IN_LEFT if t < 35 else 0, 0, 0])
		live.step(inputs)
		peer.step(inputs)
		if live.S != peer.S or live.events != peer.events or live.checksum() != peer.checksum() or not Proto.state_ok(live.S, peer.S, peer.loadouts, peer.arena, peer.cfg):
			same = false
			break
	check(same and snapshot != live.S, "independently restored peers reproduce all six casts, events and checksums through respawn")
