extends "res://Tests/sim/sim_test.gd"
@warning_ignore_start("integer_division")
## 1.1.1 rules, all four ultimates, durability and six-slot rollback contracts.

const SIX := ["nolan", "mason", "owen", "jonathan", "kaden", "kyle"]


func match_with(chars: Array, options: Dictionary = {}) -> MatchSim:
	var config := {"stocks": 3, "time": 0, "mode": "local", "weapons": true, "ultimates": true, "arena": "dojo", "seed": 17}
	config.merge(options, true)
	var players: Array = []
	var teams: Array = options.get("teams", [])
	var gears: Array = options.get("gears", [])
	for i in chars.size():
		players.append({"char": chars[i], "rarity": "standard", "team": teams[i] if i < teams.size() else 0,
			"gear": gears[i] if i < gears.size() else {}})
	config["players"] = players
	var sim := MatchSim.new()
	sim.setup(config, content.loadouts_for(config), content.arena(config.arena))
	if options.get("skip", true):
		for t in MatchSim.COUNTDOWN_TICKS:
			tick(sim)
	return sim


func tick(sim: MatchSim, inputs: Array = [], count: int = 1) -> void:
	var commands := PackedInt32Array()
	commands.resize(sim.n)
	for i in mini(inputs.size(), sim.n):
		commands[i] = int(inputs[i])
	for t in count:
		sim.step(commands)


func activate(sim: MatchSim, i: int, direction: int = 0) -> void:
	put(sim, i, C.F.ULT_METER, C.ULT_MAX)
	var inputs: Array = []
	inputs.resize(sim.n)
	inputs.fill(0)
	inputs[i] = C.IN_ULTIMATE | direction
	tick(sim, inputs)


func damage(sim: MatchSim, a: int, v: int, amount: int = 100) -> bool:
	return sim._damage(a, v, PackedInt64Array([0, 0, 0, 0, 0, 0, amount, 35, 320, 200, 20, 0]), 1000, 1)


func run() -> void:
	teams_and_rules()
	durability()
	statistics()
	nolan()
	mason()
	owen()
	jonathan()
	effect_conflicts()
	rollback_six()


func teams_and_rules() -> void:
	var sim := match_with(SIX)
	var positions := {}
	for i in sim.n:
		positions[Vector2i(g(sim, i, C.F.X), g(sim, i, C.F.Y))] = true
		check(sim._surface(g(sim, i, C.F.X), g(sim, i, C.F.Y)), "slot %d has supported spawn" % i)
	check(sim.n == 6 and positions.size() == 6, "six unique deterministic spawns")
	check(sim.are_opponents(0, 5) and not sim.are_allies(0, 5) and not sim.can_damage(0, 0), "FFA team zero never allies or self-hits")
	tick(sim)
	check(sim.S[C.H.PHASE] == C.Ph.FIGHT, "six FFA zeros do not end at the opening bell")
	check(damage(sim, 0, 5), "slot five takes an ordinary hit")

	sim = match_with(SIX, {"teams": [1, 2, 1, 2, 1, 2]})
	check(sim.are_allies(0, 4) and not sim.can_target(0, 4) and not damage(sim, 0, 4), "positive-team allies excluded from target and damage")
	for i in [0, 2, 4]:
		put(sim, i, C.F.STOCKS, 0)
		put(sim, i, C.F.STATE, C.St.KO)
	tick(sim)
	check(sim.S[C.H.WINNER_TEAM] == 2 and sim.S[C.H.WINNER] == 1, "interleaved team survivors resolve a team winner")
	check(sim.is_winner(1) and sim.is_winner(3) and sim.is_winner(5) and not sim.is_winner(0), "entire winning side is recognized")
	tick(sim, [], 2)
	check(g(sim, 1, C.F.STATE) == C.St.VICTORY and g(sim, 5, C.F.STATE) == C.St.VICTORY, "winning allies celebrate")

	sim = match_with(SIX, {"teams": [1, 1, 2, 2, 3, 3], "friendly_fire": true})
	check(sim.can_damage(0, 1) and not sim.can_target(0, 1) and damage(sim, 0, 1), "friendly fire allows hits but never auto-targets allies")
	sim._ko(1, C.H.SIZE + C.F.SIZE, 1)
	check(g(sim, 0, C.F.KOS) == 0 and g(sim, 1, C.F.FALLS) == 1, "friendly knockout loses a stock without awarding an enemy KO")
	sim._ko(1, C.H.SIZE + C.F.SIZE, 1)
	check(g(sim, 1, C.F.FALLS) == 1 and g(sim, 1, C.F.STOCKS) == 2, "duplicate KO cannot lose another stock")

	sim = match_with(SIX, {"teams": [1, 2, 1, 2, 3, 3], "time": 1})
	for i in [0, 2]: put(sim, i, C.F.STOCKS, 2)
	for i in [1, 3]: put(sim, i, C.F.STOCKS, 1)
	for i in [4, 5]: put(sim, i, C.F.STOCKS, 1)
	put(sim, 0, C.F.DAMAGE, 9990)
	tick(sim, [], 60)
	check(sim.S[C.H.WINNER_TEAM] == 1, "timed teams rank summed stocks before any damage")

	sim = match_with(SIX, {"teams": [1, 2, 1, 2, 3, 3], "time": 1})
	put(sim, 0, C.F.STOCKS, 0)
	put(sim, 0, C.F.STATE, C.St.KO)
	put(sim, 2, C.F.STOCKS, 2)
	for i in [1, 3, 4, 5]: put(sim, i, C.F.STOCKS, 1)
	put(sim, 4, C.F.DAMAGE, 100)
	tick(sim, [], 60)
	check(sim.S[C.H.R0] == 1 and sim.S[C.H.PHASE] == C.Ph.FIGHT, "exact tied sides enter sudden death")
	check(g(sim, 0, C.F.STOCKS) == 0 and g(sim, 2, C.F.STOCKS) == 1 and g(sim, 2, C.F.DAMAGE) == 3000,
		"sudden death retains surviving teammates without resurrecting eliminated ones")
	check(g(sim, 1, C.F.STOCKS) == 1 and g(sim, 3, C.F.STOCKS) == 1 and g(sim, 4, C.F.STOCKS) == 0,
		"only tied sides qualify, each survivor receives one stock")

	sim = match_with(["nolan", "noel"], {"ultimates": false, "weapons": false, "mode": "training"})
	check(g(sim, 0, C.F.ULT_METER) == 0, "disabled training ultimates start empty")
	activate(sim, 0)
	check(g(sim, 0, C.F.ULT_T) == 0 and g(sim, 0, C.F.ULT_USES) == 0, "disabled ultimate input does not activate")
	put(sim, 0, C.F.ULT_METER, 0)
	damage(sim, 0, 1)
	check(g(sim, 0, C.F.ULT_METER) == 0 and g(sim, 1, C.F.ULT_METER) == 0, "disabled ultimates cannot charge")
	sim._equip(0, 1)
	check(g(sim, 0, C.F.WEAPON) == 0 and sim.dropped_weapons().is_empty(), "disabled weapons cannot be equipped")
	for slot: int in C.PICKUP_SLOTS:
		check(sim.S[C.H.PICKUP_T + slot] == -1, "disabled weapon site %d stays absent" % slot)

	# A previously used victim-4/group-0 bit must not suppress victim-0/group-1.
	sim = match_with(SIX)
	for i in sim.n: place(sim, i, 40 + 15 * i, -1)
	place(sim, 1, 0, 1)
	var mi: int = sim.loadouts[1].move_index.light1
	var h := PackedInt64Array([0, 20, 0, -180 * C.SUB, 300 * C.SUB, 180 * C.SUB, 10, 10, 100, 100, 10, 1])
	sim._hits[1][mi] = [h]
	put(sim, 1, C.F.MOVE, mi)
	put(sim, 1, C.F.MOVE_T, 5)
	put(sim, 1, C.F.STATE, C.St.ATTACK)
	put(sim, 1, C.F.HIT_MASK, 1 << 4)
	var hits: Array[PackedInt64Array] = []
	sim._find_hits(1, hits)
	var victims: Array = []
	for hit: PackedInt64Array in hits: victims.append(hit[1])
	check(victims.has(0) and victims.has(4) and victims.has(5), "six-wide hit groups cannot alias slot four or five")


func durability() -> void:
	var sim := match_with(["kyle", "kaden"], {"skip": false})
	sim._equip(0, 1)
	sim._equip(1, 1)
	check(g(sim, 0, C.F.DURABILITY) == 2700 and g(sim, 1, C.F.DURABILITY) == 3780, "signature durability: Kyle 45 seconds, Kaden 60 plus his 5% specialty")
	tick(sim, [], 180)
	check(g(sim, 0, C.F.DURABILITY) == 2700, "countdown never drains durability")
	tick(sim, [], 60)
	check(g(sim, 0, C.F.DURABILITY) == 2640, "one second of equipped gameplay drains exactly 60 ticks")
	activate(sim, 0)
	var before := g(sim, 0, C.F.DURABILITY)
	tick(sim, [], 30)
	check(g(sim, 0, C.F.DURABILITY) == before, "noninteractive ultimate pauses weapon timer")
	tick(sim, [], 20)
	put(sim, 0, C.F.DURABILITY, 1)
	tick(sim)
	check(g(sim, 0, C.F.WEAPON) == 0 and has_event(sim, C.Ev.WEAPON_BREAK, 0), "expiry emits one break and immediately returns unarmed")
	tick(sim)
	check(not has_event(sim, C.Ev.WEAPON_BREAK), "break event is not repeated")

	sim = match_with(["noel", "noel"])
	place(sim, 0, 0, 1)
	place(sim, 1, 500, -1)
	sim._equip(0, 1)
	put(sim, 0, C.F.DURABILITY, 123)
	tick(sim, [C.IN_WEAPON])
	check(sim.dropped_weapons().size() == 1 and int(sim.dropped_weapons()[0].durability) == 123, "discard stores remaining item durability")
	tick(sim, [], 10)
	tick(sim, [C.IN_WEAPON])
	check(g(sim, 0, C.F.DURABILITY) == 122 and g(sim, 0, C.F.DURABILITY_MAX) == int(sim.loadouts[0].duration),
		"recollecting the same dropped weapon does not refill durability")
	check(sim.dropped_weapons().is_empty() and g(sim, 0, C.F.PICKUPS) == 2, "collected drop is removed and pickups counted once")

	sim = match_with(["noel", "kaden", "kyle", "mason"], {"gears": [{}, {}, {"weapon": "batons"}, {"weapon": "practice_sword"}]})
	var kinds: Array = []
	for slot: int in C.PICKUP_SLOTS:
		if sim.pickup_kind(slot) == "":
			check(sim.S[C.H.PICKUP_T + slot] == -1, "unused weapon site %d stays absent" % slot)
			continue
		kinds.append(sim.pickup_kind(slot))
		check(sim.S[C.H.PICKUP_T + slot] > 0 and sim._surface(sim.S[C.H.PICKUP_X + slot], sim.S[C.H.PICKUP_Y + slot]), "weapon class site %d is supported and scheduled" % slot)
	check(kinds == ["staff", "dual_swords", "batons", "sword"], "four effective weapon kinds have distinct pickup sites")
	for i in sim.n:
		var slot := g(sim, i, C.F.PICKUP_SLOT)
		sim.S[C.H.PICKUP_T + slot] = 0
		put(sim, i, C.F.X, sim.S[C.H.PICKUP_X + slot])
		put(sim, i, C.F.Y, sim.S[C.H.PICKUP_Y + slot])
	tick(sim, [C.IN_WEAPON, C.IN_WEAPON, C.IN_WEAPON, C.IN_WEAPON])
	check(g(sim, 0, C.F.WEAPON) == 1 and g(sim, 1, C.F.WEAPON) == 1 and g(sim, 2, C.F.DURABILITY_MAX) == 3000 and g(sim, 3, C.F.DURABILITY_MAX) == 3120,
		"all four pickup kinds can be collected in one tick with configured durations")


func statistics() -> void:
	var sim := match_with(["noel", "noel", "noel"])
	damage(sim, 0, 1)
	damage(sim, 0, 1)
	damage(sim, 0, 1)
	check(g(sim, 0, C.F.COMBOS) == 1 and g(sim, 0, C.F.MAX_COMBO) == 3, "successful combo counted once when second true hit connects")
	check(g(sim, 0, C.F.DMG_DEALT) == g(sim, 1, C.F.DMG_TAKEN) and g(sim, 0, C.F.HITS) == 3, "damage dealt and taken agree with hit count")
	damage(sim, 0, 2)
	damage(sim, 0, 1)
	check(g(sim, 0, C.F.COMBOS) == 1 and g(sim, 0, C.F.COMBO_HITS) == 1, "switching victims cannot create a cross-player combo")
	put(sim, 1, C.F.STATE, C.St.BLOCK)
	put(sim, 1, C.F.STATE_T, 10)
	put(sim, 1, C.F.GROUNDED, 1)
	var received := g(sim, 1, C.F.DMG_TAKEN)
	var avoided := g(sim, 1, C.F.DMG_AVOIDED)
	check(not damage(sim, 0, 1) and g(sim, 1, C.F.DMG_TAKEN) == received and g(sim, 1, C.F.DMG_AVOIDED) > avoided, "blocked confirmed damage increments avoidance without damage received")


func nolan() -> void:
	var sim := match_with(["nolan", "noel", "mason"], {"teams": [1, 0, 1]})
	place(sim, 0, 0, 1)
	place(sim, 1, 160, -1)
	place(sim, 2, -160, 1)
	activate(sim, 0)
	tick(sim, [], 29)
	check(g(sim, 1, C.F.SLOW_T) == 0, "Nolan debuff waits for pulse")
	tick(sim)
	check(has_event(sim, C.Ev.ULT_IMPACT, 0) and g(sim, 1, C.F.SLOW_T) == 600 and sim.attack_pct(1) == 75, "Nolan pulse applies exact ten-second attack slow")
	check(g(sim, 2, C.F.SLOW_T) == 0 and g(sim, 2, C.F.DAMAGE) == 0 and sim.movement_pct(0) == 120 and sim.attack_pct(0) == 115, "Nolan spares allies and gains movement and attack speed")
	put(sim, 1, C.F.VX, 0)
	put(sim, 1, C.F.VY, 0)
	put(sim, 1, C.F.HITLAG, 0)
	put(sim, 1, C.F.FLAGS, 0)
	put(sim, 1, C.F.HITSTUN, 0)
	place(sim, 1, 400, -1)
	put(sim, 1, C.F.STATE, C.St.IDLE)
	tick(sim, [], 599)
	check(g(sim, 1, C.F.SLOW_T) == 1 and g(sim, 0, C.F.ULT_T) == 1, "Nolan timers remain active through last tick")
	tick(sim)
	check(sim.attack_pct(1) == 100 and sim.attack_pct(0) == 100 and sim.movement_pct(0) == 100 and g(sim, 0, C.F.ULT_USES) == 1, "Nolan effect expires exactly and activation counts once")


func mason() -> void:
	var sim := match_with(["mason", "noel", "kyle"], {"teams": [1, 2, 1]})
	place(sim, 0, 0, 1, 800)
	place(sim, 1, 600, -1)
	place(sim, 2, -100, 1)
	activate(sim, 0)
	check(g(sim, 0, C.F.DAMAGE) == 450 and g(sim, 0, C.F.ULT_T) == 1080, "Rosary immediately heals 35 points and lasts 18 seconds")
	check(sim.resistance_pct(0) == 55 and sim.resistance_pct(0, true) == 60 and sim.movement_pct(0) == 115, "Rosary damage, launch and movement percentages")
	check(g(sim, 2, C.F.GUARD_T) == 480 and g(sim, 1, C.F.GUARD_T) == 0 and sim.resistance_pct(2) == 85, "nearby allied shield has reduced strength and excludes enemies")
	check(sim._can_hit(C.H.SIZE + C.F.SIZE, 0, C.H.SIZE), "Rosary prayer does not grant invincibility")
	var prev := g(sim, 0, C.F.DAMAGE)
	damage(sim, 1, 0)
	check(g(sim, 0, C.F.DAMAGE) > prev and g(sim, 0, C.F.ULT_T) == 1080 and g(sim, 0, C.F.ULT_STAGE) == 0, "hitting Mason interrupts prayer but preserves timed resistance")
	var reduced := g(sim, 0, C.F.DAMAGE) - prev
	put(sim, 0, C.F.ULT_T, 0)
	prev = g(sim, 0, C.F.DAMAGE)
	damage(sim, 1, 0)
	check(reduced == (g(sim, 0, C.F.DAMAGE) - prev) * 55 / 100, "actual incoming damage is reduced by 45 percent")


func owen() -> void:
	for facing in [-1, 1]:
		var sim := match_with(["owen", "noel", "kyle"], {"stocks": 3})
		place(sim, 0, 0, facing)
		place(sim, 1, facing * 120, -facing)
		place(sim, 2, -facing * 550, facing)
		activate(sim, 0)
		var football := 0
		var kos := 0
		for age in range(1, 151):
			tick(sim)
			for event: Array in sim.events:
				if event[0] == C.Ev.KO and event[1] == 1: kos += 1
				if event[0] == C.Ev.ULT_IMPACT and event[1] == 0 and event[4] == -1: football += 1
			if age == 23:
				check(g(sim, 0, C.F.ULT_TARGET) == -1 and g(sim, 0, C.F.X) == 0, "Owen warns before charging")
			if age == 24:
				check(g(sim, 0, C.F.ULT_TARGET) == 1 and g(sim, 1, C.F.STATE) == C.St.THROWN, "Owen captures one opponent, facing %d" % facing)
			if age == 66:
				check(g(sim, 1, C.F.FLAGS) & C.FL_ABSOLUTE != 0 and g(sim, 1, C.F.STOCKS) == 3, "Owen throws visibly before awarding knockout")
			if age == 111:
				# Defeat the normal respawn protection deliberately: the activation
				# exclusion itself must prevent a second stock loss from the football.
				put(sim, 1, C.F.STATE, C.St.IDLE)
				put(sim, 1, C.F.INVULN, 0)
				put(sim, 1, C.F.DAMAGE, 0)
				put(sim, 1, C.F.VX, 0)
				put(sim, 1, C.F.VY, 0)
				put(sim, 1, C.F.FLAGS, 0)
				put(sim, 1, C.F.HITLAG, 0)
				place(sim, 1, 0, 1)
			if age == 112:
				check(g(sim, 1, C.F.DAMAGE) == 0 and g(sim, 2, C.F.DAMAGE) > 0, "football excludes the tackle victim even after forced early respawn")
		check(kos == 1 and g(sim, 0, C.F.KOS) >= 1 and g(sim, 1, C.F.STOCKS) == 2 and football == 1,
			"Touchdown guarantees exactly one tackle KO and one football impact")
		check(g(sim, 0, C.F.STOCKS) == 3 and g(sim, 0, C.F.FALLS) == 0, "Owen cannot self-eliminate during scripted charge")

	var miss := match_with(["owen", "noel"])
	place(miss, 0, 0, 1)
	place(miss, 1, -500, 1)
	activate(miss, 0)
	tick(miss, [], 112)
	check(g(miss, 0, C.F.ULT_TARGET) == -1 and has_event(miss, C.Ev.ULT_IMPACT, 0) and g(miss, 1, C.F.DAMAGE) > 0,
		"missed tackle still produces football impact")
	check(g(miss, 1, C.F.FLAGS) & C.FL_ABSOLUTE == 0, "football launch is ordinary knockback, never an automatic KO")

	var buzzer := match_with(["owen", "noel"], {"time": 1, "stocks": 1})
	place(buzzer, 0, 0, 1)
	place(buzzer, 1, 120, -1)
	activate(buzzer, 0)
	tick(buzzer, [], 60)
	check(buzzer.S[C.H.PHASE] == C.Ph.FIGHT and buzzer.S[C.H.TIME_LEFT] == 0, "bell waits for committed Touchdown sequence")
	tick(buzzer, [], 100)
	check(buzzer.S[C.H.WINNER] == 0 and g(buzzer, 0, C.F.KOS) == 1, "post-bell Touchdown settles one credited elimination")


func jonathan() -> void:
	var sim := match_with(["jonathan", "noel", "mason", "kyle"], {"teams": [1, 2, 2, 1]})
	place(sim, 0, 0, 1)
	place(sim, 1, -100, 1)
	place(sim, 2, 330, -1)
	place(sim, 3, 40, 1)
	activate(sim, 0, C.IN_RIGHT)
	check(g(sim, 0, C.F.ULT_TARGET) == 2, "Judgment directional assistance prefers an opponent on requested side, ignoring closer ally")
	tick(sim, [], 43)
	var tracked := g(sim, 0, C.F.ULT_X)
	tick(sim, [C.IN_LEFT], 12)
	check(g(sim, 0, C.F.ULT_X) < tracked and g(sim, 0, C.F.ULT_STAGE) == 3, "final manual adjustment moves indicator before lock")
	tick(sim)
	var locked := g(sim, 0, C.F.ULT_X)
	put(sim, 2, C.F.X, -450 * C.SUB)
	tick(sim, [C.IN_RIGHT], 10)
	check(g(sim, 0, C.F.ULT_X) == locked and g(sim, 0, C.F.ULT_STAGE) == 4, "locked trajectory cannot track or steer during dive")
	tick(sim, [], 6)
	check(g(sim, 0, C.F.ULT_AGE) == 72 and g(sim, 0, C.F.GROUNDED) == 1 and has_event(sim, C.Ev.ULT_IMPACT, 0), "Judgment lands and emits impact at age 72")
	check(g(sim, 2, C.F.DAMAGE) == 0, "opponent can evade after trajectory lock")

	sim = match_with(["jonathan", "noel"])
	place(sim, 0, 0, 1)
	place(sim, 1, 250, -1)
	activate(sim, 0)
	tick(sim, [], 56)
	air(sim, 1, g(sim, 0, C.F.ULT_X) / C.SUB, -400)
	put(sim, 1, C.F.VX, 0)
	put(sim, 1, C.F.VY, 0)
	var downward := false
	var contacts := 0
	for t in 17:
		tick(sim)
		for event: Array in sim.events:
			if event[0] == C.Ev.HIT and event[1] == 1:
				contacts += 1
				downward = g(sim, 1, C.F.KBY) > 0
	check(downward and contacts == 1, "Judgment spikes airborne opponents and cannot double-hit on landing")


func effect_conflicts() -> void:
	var sim := match_with(["gavin", "nolan"])
	put(sim, 0, C.F.SLOW_T, 400)
	check(sim.attack_pct(0) == 75, "Nolan's slow applies to an ordinary Gavin")
	put(sim, 0, C.F.ULT_T, 100)
	check(sim.attack_pct(0) == 120 and sim.movement_pct(0) == 130, "active Reality Manipulation is immune to Nolan's slow")
	put(sim, 0, C.F.ULT_T, 0)
	check(sim.attack_pct(0) == 75, "the remaining slow returns when Reality Manipulation ends")
	for ff_team: Array in [[1, 1, 2], [1, 2, 2]]:
		sim = match_with(["noel", "noel", "kyle"], {"friendly_fire": true, "teams": ff_team})
		var hit := damage(sim, 0, 1)
		var ally: bool = ff_team[1] == 1
		check(hit and g(sim, 1, C.F.DAMAGE) > 0 and (g(sim, 0, C.F.ULT_METER) == 0) == ally and (g(sim, 1, C.F.ULT_METER) == 0) == ally,
			"friendly fire hurts without charging ultimates, enemy hits charge both (ally=%s)" % ally)


func rollback_six() -> void:
	var opts := {"stocks": 30, "time": 0, "gears": [{}, {}, {"weapon": "batons"}, {"weapon": "practice_sword"}, {}, {}]}
	var a := match_with(SIX, opts)
	var b := match_with(SIX, opts)
	for sim: MatchSim in [a, b]:
		for i in 6:
			put(sim, i, C.F.ULT_METER, C.ULT_MAX)
			sim._equip(i, 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 111
	var inputs: Array[PackedInt32Array] = []
	for t in 720:
		var commands := PackedInt32Array()
		for i in 6:
			commands.append(C.IN_ULTIMATE if t == 0 else int(rng.randi()) & C.IN_MASK)
		inputs.append(commands)
	var identical := true
	for block in 90:
		var snapshot := b.save_state()
		for q in 8: b.step(PackedInt32Array([0, 0, 0, 0, 0, 0]))
		b.load_state(snapshot)
		for q in 8:
			var t := block * 8 + q
			a.step(inputs[t])
			b.step(inputs[t])
			if a.S != b.S or a.events != b.events or a.checksum() != b.checksum():
				identical = false
	check(identical, "six simultaneous ultimates, four weapon classes and rollback reproduce every state, checksum and event")
