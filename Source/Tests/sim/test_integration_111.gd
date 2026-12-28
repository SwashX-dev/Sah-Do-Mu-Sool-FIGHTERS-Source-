extends "res://Tests/sim/sim_test.gd"
@warning_ignore_start("integer_division")
## Independent input-driven expansion regressions. No production helpers are used
## to activate, equip, deal damage, or resolve matches. Fixture writes only arrange
## spacing, ready meters, short expiry boundaries, and deliberately adverse states.

const ROSTER := ["gavin", "logan", "kyle", "kaden", "isaiah", "noel", "nolan", "mason", "owen", "jonathan",
	"jovanni", "natalie", "annemarie", "younggeorge", "mastergeorge"]
const Brain = preload("res://Scripts/ai/ai_brain.gd")
const LocalSession = preload("res://Scripts/match/local_session.gd")


func battle(ids: Array, rules: Dictionary = {}, teams: Array = [], gear: Array = []) -> MatchSim:
	var cfg := {"seed": 111, "arena": "dojo", "stocks": 3, "time": 0, "mode": "local"}
	cfg.merge(rules, true)
	var players: Array = []
	for i in ids.size():
		players.append({"name": "QA %d" % i, "char": ids[i], "rarity": rules.get("rarity", "standard"),
			"team": teams[i] if i < teams.size() else 0, "gear": gear[i] if i < gear.size() else {}})
	cfg["players"] = players
	var sim := MatchSim.new()
	sim.setup(cfg, content.loadouts_for(cfg), content.arena(cfg.arena))
	if rules.get("skip", true):
		for t in 180:
			sim.step(PackedInt32Array())
	return sim


func step_slot(sim: MatchSim, slot: int, bits: int = 0, ticks: int = 1) -> void:
	var ins := PackedInt32Array()
	ins.resize(sim.n)
	ins[slot] = bits
	for t in ticks:
		sim.step(ins)


func ready(sim: MatchSim, slot: int) -> void:
	put(sim, slot, C.F.ULT_METER, C.ULT_MAX)
	step_slot(sim, slot, C.IN_ULTIMATE)


func pickup(sim: MatchSim, slot: int) -> void:
	var site := g(sim, slot, C.F.PICKUP_SLOT)
	put(sim, slot, C.F.IN_PREV, 0)
	place(sim, slot, sim.S[C.H.PICKUP_X + site] / C.SUB, 1)
	put(sim, slot, C.F.Y, sim.S[C.H.PICKUP_Y + site])
	sim.S[C.H.PICKUP_T + site] = 1
	step_slot(sim, slot, C.IN_WEAPON)


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or args.has("rules"): rules_and_durability()
	if args.is_empty() or args.has("ultimates"):
		nolan()
		mason()
		owen()
		owen_platform()
		jonathan()
	if args.is_empty() or args.has("teams"): friendly_interactions()
	if args.is_empty() or args.has("stack"): six_stack()
	if args.is_empty() or args.has("ai"): cpu_sessions()


func rules_and_durability() -> void:
	var ended := battle(["owen", "kaden"])
	ended.S[C.H.PHASE] = C.Ph.GAME_SET
	put(ended, 0, C.F.LAST_HIT_BY, 1)
	put(ended, 0, C.F.LAST_HIT_T, 60)
	put(ended, 0, C.F.Y, 9000 * C.SUB)
	step_slot(ended, 0)
	check(g(ended, 0, C.F.FALLS) == 0 and g(ended, 1, C.F.KOS) == 0 and g(ended, 0, C.F.STOCKS) == 3, "A fall after game set cannot change the score or cost a campaign star")
	for id: String in ROSTER:
		var sim := battle([id, "noel"], {"weapons": false, "ultimates": false, "mode": "training"})
		place(sim, 0, 0, 1)
		place(sim, 1, 60, -1)
		var disabled := true
		for t in 400:
			go(sim, (C.IN_LIGHT | C.IN_WEAPON | C.IN_ULTIMATE) if t % 40 == 0 else 0)
			for site: int in C.PICKUP_SLOTS:
				disabled = disabled and sim.S[C.H.PICKUP_T + site] == -1
			disabled = disabled and g(sim, 0, C.F.WEAPON) == 0 and g(sim, 0, C.F.ULT_T) == 0 \
				and g(sim, 0, C.F.ULT_METER) == 0 and g(sim, 1, C.F.ULT_METER) == 0 \
				and not has_event(sim, C.Ev.PICKUP) and not has_event(sim, C.Ev.ULTIMATE)
		check(disabled and g(sim, 1, C.F.DMG_TAKEN) > 0, "%s disabled weapon/ultimate rules survive real combat and training" % id)
		put(sim, 0, C.F.WEAPON, 1)
		step_slot(sim, 0)
		check(g(sim, 0, C.F.WEAPON) == 0 and sim.nearest_pickup(0).is_empty() and sim.dropped_weapons().is_empty(), "%s disabled weapons reject stale equipped state" % id)

		sim = battle([id, "noel"])
		place(sim, 1, 550, -1)
		pickup(sim, 0)
		var duration := int(sim.loadouts[0].duration)
		check(duration == int(sim.loadouts[0].weapon.duration) and duration >= 40 * 60 and duration <= 70 * 60, "%s has a sane weapon life" % id)
		check(g(sim, 0, C.F.WEAPON) == 1 and g(sim, 0, C.F.DURABILITY_MAX) == duration \
			and g(sim, 0, C.F.DURABILITY) == duration - 1 and g(sim, 0, C.F.PICKUPS) == 1, "%s pickup starts configured durability (%d)" % [id, duration])
		go(sim, 0, 0, 12)
		var remaining := g(sim, 0, C.F.DURABILITY)
		go(sim, C.IN_WEAPON)
		var drops := sim.dropped_weapons()
		check(g(sim, 0, C.F.WEAPON) == 0 and drops.size() == 1 and int(drops[0].durability) == remaining, "%s discard preserves worn item" % id)
		go(sim, 0, 0, 90)
		check(sim.dropped_weapons() == drops, "%s ground item does not age or refill" % id)
		go(sim, C.IN_WEAPON)
		check(g(sim, 0, C.F.WEAPON) == 1 and g(sim, 0, C.F.DURABILITY) == remaining - 1 \
			and g(sim, 0, C.F.DURABILITY_MAX) == duration and sim.dropped_weapons().is_empty() \
			and g(sim, 0, C.F.PICKUPS) == 2, "%s recollection keeps original remaining/max durability" % id)
		go(sim, 0)
		put(sim, 0, C.F.DURABILITY, 3)
		go(sim, C.IN_LIGHT)
		check(sim.move_def(0).get("id", "").begins_with("weapon_"), "%s uses armed move before expiry" % id)
		go(sim, 0)
		check(g(sim, 0, C.F.WEAPON) == 1 and g(sim, 0, C.F.DURABILITY) == 1, "%s does not break early" % id)
		go(sim, 0)
		check(g(sim, 0, C.F.WEAPON) == 0 and g(sim, 0, C.F.MOVE) == -1 and has_event(sim, C.Ev.WEAPON_BREAK, 0), "%s breaks exactly at zero and cancels armed attack" % id)
		go(sim, C.IN_LIGHT)
		check(sim.move_def(0).get("id") == "light1" and not has_event(sim, C.Ev.WEAPON_BREAK), "%s next fresh strike is unarmed and break is emitted once" % id)

	var frozen := battle(["kyle", "noel"], {"skip": false})
	put(frozen, 0, C.F.WEAPON, 1)
	put(frozen, 0, C.F.DURABILITY, 100)
	put(frozen, 0, C.F.DURABILITY_MAX, 2700)
	go(frozen, 0, 0, 180)
	check(g(frozen, 0, C.F.DURABILITY) == 100, "countdown preserves equipped durability")
	put(frozen, 0, C.F.HITLAG, 20)
	go(frozen, 0, 0, 10)
	check(g(frozen, 0, C.F.DURABILITY) == 90, "ordinary hitlag is active gameplay durability time")
	for state: int in [C.St.KO, C.St.RESPAWN]:
		var sim := battle(["noel", "kyle"])
		put(sim, 0, C.F.WEAPON, 1)
		put(sim, 0, C.F.DURABILITY, 30)
		put(sim, 0, C.F.DURABILITY_MAX, 3300)
		put(sim, 0, C.F.STATE, state)
		put(sim, 0, C.F.STATE_T, 0)
		put(sim, 0, C.F.STATE_D, 150)
		go(sim, 0, 0, 5)
		check(g(sim, 0, C.F.DURABILITY) == 30, "noninteractive state %d pauses durability" % state)


func nolan() -> void:
	var sim := battle(["nolan", "noel", "mason", "kyle", "gavin"], {}, [1, 0, 0, 1, 0])
	for i in sim.n:
		place(sim, i, [0, 180, 551, -160, -550][i], -1 if i else 1)
	ready(sim, 0)
	go(sim, 0, 0, 29)
	check(g(sim, 1, C.F.DAMAGE) == 0 and g(sim, 1, C.F.SLOW_T) == 0, "Nolan pulse does not happen before age 30")
	go(sim, 0)
	check(g(sim, 1, C.F.SLOW_T) == 600 and g(sim, 4, C.F.SLOW_T) == 600 \
		and g(sim, 2, C.F.SLOW_T) == 0 and g(sim, 3, C.F.SLOW_T) == 0 \
		and has_event(sim, C.Ev.ULT_IMPACT, 0), "Nolan exact 550px pulse affects only nearby opponents")
	check(sim.movement_pct(0) == 120 and sim.attack_pct(0) == 115 and sim.attack_pct(1) == 75, "Nolan speed/attack-rate modifiers apply on contact")
	put(sim, 1, C.F.HITLAG, 40)
	go(sim, 0, 0, 12)
	check(g(sim, 0, C.F.ULT_STAGE) == 0 and g(sim, 1, C.F.SLOW_T) == 588, "Nolan exits pose at age 42 and slow clock advances in hitlag")
	go(sim, 0, 0, 587)
	check(sim.attack_pct(1) == 75 and g(sim, 1, C.F.SLOW_T) == 1 and g(sim, 0, C.F.ULT_T) == 1, "Nolan buffs last through the final tick")
	go(sim, 0)
	check(g(sim, 0, C.F.ULT_T) == 0 and sim.movement_pct(0) == 100 and sim.attack_pct(0) == 100 and sim.attack_pct(1) == 100, "Nolan buff/debuff expire at age 630")


func mason() -> void:
	for caster: int in [0, 5]:
		var sim := battle(["mason", "noel", "kyle", "gavin", "noel", "mason"], {}, [1, 1, 1, 0, 2, 1])
		for i in sim.n:
			place(sim, i, [0, -180, 441, 240, -260, 0][i], -1 if i else 1)
		put(sim, caster, C.F.DAMAGE, 400)
		ready(sim, caster)
		check(g(sim, caster, C.F.DAMAGE) == 50 and g(sim, caster, C.F.ULT_T) == 1080 \
			and sim.resistance_pct(caster) == 55 and sim.resistance_pct(caster, true) == 60 \
			and sim.movement_pct(caster) == 115, "Mason slot %d heals 35%% and gains partial protection for 1080 ticks" % caster)
		check(g(sim, 1, C.F.GUARD_T) == 480 and g(sim, 2, C.F.GUARD_T) == 0 and g(sim, 3, C.F.GUARD_T) == 0 \
			and g(sim, 4, C.F.GUARD_T) == 0, "Mason slot %d only buffs nearby positive-team allies, without slot-order tick loss" % caster)
		go(sim, 0, 0, 30)
		check(g(sim, caster, C.F.ULT_STAGE) == 0 and g(sim, 1, C.F.GUARD_T) == 450, "Mason prayer ends at age 30")
		go(sim, 0, 0, 450)
		check(g(sim, 1, C.F.GUARD_T) == 0 and sim.resistance_pct(1) == 100 and sim.resistance_pct(caster) == 55, "ally guard expires before Mason's personal protection")
		go(sim, 0, 0, 600)
		check(g(sim, caster, C.F.ULT_T) == 0 and sim.resistance_pct(caster) == 100, "Mason protection expires at age 1080")
	var impacts: Array = []
	for protected_: bool in [false, true]:
		var sim := battle(["mason", "noel"])
		place(sim, 0, 0, 1)
		place(sim, 1, 60, -1)
		if protected_: ready(sim, 0)
		var hit := false
		for t in 25:
			go(sim, 0, C.IN_LIGHT if t == 0 else 0)
			if has_event(sim, C.Ev.HIT, 0):
				hit = true
				break
		impacts.append(g(sim, 0, C.F.DAMAGE))
		if protected_:
			check(hit and g(sim, 0, C.F.ULT_STAGE) == 0 and g(sim, 0, C.F.ULT_T) > 0 \
				and g(sim, 0, C.F.DMG_AVOIDED) > 0, "Mason remains hittable during prayer; interruption keeps protection and records avoided damage")
	check(impacts.size() == 2 and impacts[0] > 0 and impacts[1] == impacts[0] * 55 / 100, "Mason actual jab damage is reduced, not nullified: %s" % [impacts])


func owen() -> void:
	for caster in 2:
		var victim := 1 - caster
		var sim := battle(["owen", "noel"] if caster == 0 else ["noel", "owen"], {"time": 1})
		place(sim, caster, 0, 1)
		place(sim, victim, 100, -1)
		put(sim, caster, C.F.WEAPON, 1)
		put(sim, caster, C.F.DURABILITY, 100)
		put(sim, caster, C.F.DURABILITY_MAX, 3300)
		ready(sim, caster)
		var throws: Array = []
		var footballs: Array = []
		var kos := 0
		var visible := false
		for age in range(1, 181):
			# Mash only once caught. Before contact a dodge avoids the tackle, checked below.
			step_slot(sim, victim, (C.IN_JUMP | C.IN_DODGE | C.IN_LEFT | C.IN_UP | C.IN_LIGHT) if age > 24 else 0)
			if age == 59:
				check(sim.S[C.H.TIME_LEFT] == 0 and sim.S[C.H.PHASE] == C.Ph.FIGHT, "Owen slot %d committed sequence survives the timer bell" % caster)
			if age == 65:
				check(g(sim, victim, C.F.STATE) == C.St.THROWN and g(sim, victim, C.F.STOCKS) == 3, "Owen slot %d carries opponent until scripted throw" % caster)
			visible = visible or bool(g(sim, victim, C.F.FLAGS) & C.FL_ABSOLUTE and g(sim, victim, C.F.STOCKS) == 3)
			for e: Array in sim.events:
				if e[0] == C.Ev.THROW: throws.append(age)
				if e[0] == C.Ev.ULT_IMPACT and e[4] == -1: footballs.append(age)
				if e[0] == C.Ev.KO and e[1] == victim: kos += 1
		check(throws == [66] and footballs == [112] and visible and kos == 1 and g(sim, caster, C.F.KOS) == 1 \
			and g(sim, victim, C.F.STOCKS) == 2 and g(sim, caster, C.F.STOCKS) == 3, "Owen slot %d throw %s, football %s, visible launch, exactly one credited KO (%d)" % [caster, throws, footballs, kos])
		check(sim.S[C.H.WINNER] == caster and g(sim, caster, C.F.DURABILITY) == 100, "Owen timer resolves correct winner and cinematic preserves durability")
	var missed := battle(["owen", "noel"])
	place(missed, 0, 0, 1)
	place(missed, 1, 100, -1)
	ready(missed, 0)
	var caught := false
	var fell := false
	for age in range(1, 181):
		step_slot(missed, 1, C.IN_JUMP | C.IN_DODGE | C.IN_LEFT | C.IN_UP if age >= 12 and age < 24 else 0)
		caught = caught or has_event(missed, C.Ev.THROW)
		fell = fell or has_event(missed, C.Ev.ULT_IMPACT)
	check(not caught and fell and g(missed, 0, C.F.STOCKS) == 3, "an air dodge avoids the tackle and the football still falls")
	# Explicitly respawn the tackle victim before impact: natural spawn invulnerability
	# must not be the reason the victim avoids the second hit.
	var sim := battle(["owen", "noel", "mason"])
	place(sim, 0, 0, 1)
	place(sim, 1, 100, -1)
	place(sim, 2, -550, 1)
	ready(sim, 0)
	go(sim, 0, 0, 111)
	place(sim, 1, 0, -1)
	put(sim, 1, C.F.STATE, C.St.IDLE)
	put(sim, 1, C.F.INVULN, 0)
	put(sim, 1, C.F.FLAGS, 0)
	put(sim, 1, C.F.HITLAG, 0)
	go(sim, 0)
	check(g(sim, 1, C.F.DAMAGE) == 0 and not has_event(sim, C.Ev.HIT, 1) and has_event(sim, C.Ev.HIT, 2) \
		and not g(sim, 2, C.F.FLAGS) & C.FL_ABSOLUTE, "football excludes an unprotected early-respawned tackle victim but gives other opponents ordinary launch")
	sim = battle(["owen", "noel"])
	place(sim, 0, 0, 1)
	place(sim, 1, -550, 1)
	ready(sim, 0)
	go(sim, 0, 0, 112)
	check(g(sim, 0, C.F.ULT_TARGET) == -1 and has_event(sim, C.Ev.ULT_IMPACT, 0) and g(sim, 1, C.F.DAMAGE) > 0, "football still lands after a tackle miss")


func jonathan() -> void:
	var sim := battle(["jonathan", "noel", "mason", "kyle"], {}, [1, 0, 1, 0])
	place(sim, 0, 0, 1)
	place(sim, 1, -100, 1)
	place(sim, 2, 60, -1)
	place(sim, 3, 360, -1)
	put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
	go(sim, C.IN_ULTIMATE | C.IN_RIGHT)
	check(g(sim, 0, C.F.ULT_TARGET) == 3, "Judgment directional selection skips nearer ally and opposite-side opponent")
	go(sim, C.IN_RIGHT, 0, 43)
	var tracked := g(sim, 0, C.F.ULT_X)
	place(sim, 3, -500, 1)
	go(sim, C.IN_LEFT, 0, 12)
	check(g(sim, 0, C.F.ULT_STAGE) == 3 and g(sim, 0, C.F.ULT_X) == tracked - 72 * C.SUB, "Judgment final adjustment ages 44..55 moves 6px/tick without following escaped target")
	var locked := g(sim, 0, C.F.ULT_X)
	go(sim, C.IN_RIGHT, 0, 17)
	check(g(sim, 0, C.F.ULT_X) == locked and g(sim, 0, C.F.X) == locked and g(sim, 0, C.F.ULT_STAGE) == 5 \
		and has_event(sim, C.Ev.ULT_IMPACT, 0) and g(sim, 3, C.F.DAMAGE) == 0, "Judgment locks at 56, impacts at 72, and allows escape after tracking")
	go(sim, 0, 0, 28)
	check(g(sim, 0, C.F.ULT_T) == 0 and g(sim, 0, C.F.GROUNDED) == 1, "Judgment recovers at age 100 on supporting geometry")
	sim = battle(["jonathan", "mason"])
	place(sim, 0, 0, 1)
	place(sim, 1, 150, -1)
	ready(sim, 0)
	go(sim, 0, 0, 55)
	air(sim, 1, g(sim, 0, C.F.ULT_X) / C.SUB, g(sim, 0, C.F.Y) / C.SUB + 60)
	go(sim, 0)
	check(has_event(sim, C.Ev.HIT, 1) and g(sim, 1, C.F.KBY) > 0, "Judgment dive applies downward launch to airborne short fighter")
	var dealt := g(sim, 1, C.F.DMG_TAKEN)
	var again := false
	for age in range(57, 73):
		place(sim, 1, g(sim, 0, C.F.ULT_X) / C.SUB, -1, g(sim, 1, C.F.DAMAGE))
		put(sim, 1, C.F.HITLAG, 0)
		put(sim, 1, C.F.INVULN, 0)
		go(sim, 0)
		again = again or has_event(sim, C.Ev.HIT, 1)
	check(not again and g(sim, 1, C.F.DMG_TAKEN) == dealt, "Judgment dive and landing cannot hit the same victim twice")


func friendly_interactions() -> void:
	for ff: bool in [false, true]:
		for team: int in [0, 1]:
			var sim := battle(["noel", "noel", "kyle"], {"friendly_fire": ff}, [team, team, 2])
			place(sim, 0, 0, 1)
			place(sim, 1, 60, -1)
			place(sim, 2, 550, -1)
			var initial := sim.save_state()
			go(sim, C.IN_LIGHT)
			go(sim, 0, 0, 15)
			check((g(sim, 1, C.F.DAMAGE) > 0) == (team == 0 or ff), "jab team=%d friendly_fire=%s follows actual rule" % [team, ff])
			sim.load_state(initial)
			go(sim, C.IN_GRAB)
			go(sim, 0, 0, 14)
			check((g(sim, 1, C.F.STATE) == C.St.GRABBED) == (team == 0 or ff), "grab team=%d friendly_fire=%s follows actual rule" % [team, ff])
			check(not sim.are_allies(0, 0) and not sim.can_damage(0, 0) and not sim.can_target(0, 0), "self is never a target")
			check(sim.can_target(0, 1) == (team == 0), "assisted targeting excludes allies even with friendly fire")
	# Public local session preserves the complete six-slot vector and event queue.
	var sim := battle(["nolan", "mason", "owen", "jonathan", "kyle", "noel"])
	var session := LocalSession.new()
	session.start(sim, sim.cfg)
	var before := g(sim, 5, C.F.X)
	for t in 12: session.advance(PackedInt32Array([0, 0, 0, 0, 0, C.IN_RIGHT]))
	check(g(sim, 5, C.F.X) > before, "LocalSession delivers sixth fighter input")
	check(session.poll_events() is Array and session.poll_events().is_empty(), "LocalSession drains events once")
	session.finish()
	check(session.advance(PackedInt32Array()) == 0, "finished local session stops advancing")


## Charging off a raised platform falls to the floor instead of jumping there in one tick.
func owen_platform() -> void:
	var tested := 0
	var worst := 0
	var slide := 0
	var stuck := 0
	for arena: String in content.arena_ids():
		var probe := battle(["owen", "noel"], {"arena": arena})
		for k in range(0, probe._plats.size(), 3):
			for facing in [-1, 1]:
				var sim := battle(["owen", "noel"], {"arena": arena, "stocks": 5})
				put(sim, 0, C.F.X, (sim._plats[k] + sim._plats[k + 2]) / 2)
				put(sim, 0, C.F.Y, sim._plats[k + 1])
				put(sim, 0, C.F.PLATFORM, k / 3)
				put(sim, 0, C.F.FACING, facing)
				put(sim, 0, C.F.ULT_METER, C.ULT_MAX)
				put(sim, 1, C.F.INVULN, 9999)
				step_slot(sim, 0, C.IN_ULTIMATE)
				for age in range(1, 150):
					var y := g(sim, 0, C.F.Y)
					var x := g(sim, 0, C.F.X)
					step_slot(sim, 0)
					slide = maxi(slide, absi(g(sim, 0, C.F.X) - x))
					worst = maxi(worst, absi(g(sim, 0, C.F.Y) - y))
				tested += 1
				if g(sim, 0, C.F.GROUNDED) != 1 or not sim._surface(g(sim, 0, C.F.X), g(sim, 0, C.F.Y)) or g(sim, 0, C.F.STOCKS) != 5:
					stuck += 1
	check(tested > 0 and stuck == 0 and worst <= MatchSim.TOUCHDOWN_FALL and slide <= 32 * C.SUB,
		"Owen's charge off %d platform sides lands safely without snapping (stuck %d, worst %d px down, %d px across)" % [tested, stuck, worst / C.SUB, slide / C.SUB])


func six_stack() -> void:
	for ids: Array in [["nolan", "mason", "owen", "jonathan", "kaden", "kyle"], ["gavin", "logan", "isaiah", "noel", "owen", "jonathan"]]:
		var rules := {"stocks": 20, "time": 90, "friendly_fire": true}
		var gear := [{"weapon": "batons", "skin": "gold"}, {"weapon": "wood_staff"}, {"weapon": "practice_sword"}, {"weapon": "reinforced"}, {}, {}]
		var a := battle(ids, rules, [1, 2, 1, 2, 1, 2], gear)
		var b := battle(ids, rules, [1, 2, 1, 2, 1, 2], gear)
		for sim: MatchSim in [a, b]:
			for i in 6:
				place(sim, i, (i - 3) * 55, 1 if i % 2 == 0 else -1)
				put(sim, i, C.F.ULT_METER, C.ULT_MAX)
				put(sim, i, C.F.WEAPON, 1)
		var rng := RandomNumberGenerator.new()
		rng.seed = 111
		var same := true
		var clean := true
		var activations := 0
		var ins := PackedInt32Array([C.IN_ULTIMATE, C.IN_ULTIMATE, C.IN_ULTIMATE, C.IN_ULTIMATE, C.IN_ULTIMATE, C.IN_ULTIMATE])
		for t in 3600:
			if t > 0 and t % 8 == 0:
				for i in 6: ins[i] = rng.randi() & C.IN_MASK
			var saved := b.save_state()
			if t % 31 == 0:
				b.step(PackedInt32Array([C.IN_LEFT, C.IN_RIGHT, C.IN_HEAVY, C.IN_GRAB, C.IN_DODGE, C.IN_WEAPON]))
				b.load_state(saved)
			a.step(ins)
			b.step(ins)
			same = same and a.S == b.S and a.events == b.events
			for e: Array in a.events:
				clean = clean and e.size() == 7 and e[1] >= -1 and e[1] < 6
				if e[0] == C.Ev.ULTIMATE: activations += 1
			for i in 6:
				clean = clean and g(a, i, C.F.STOCKS) >= 0 and g(a, i, C.F.STAMINA) >= 0 \
					and g(a, i, C.F.STAMINA) <= int(a.loadouts[i].stamina_max) and g(a, i, C.F.DURABILITY) >= 0 \
					and g(a, i, C.F.DURABILITY) <= g(a, i, C.F.DURABILITY_MAX) \
					and absi(g(a, i, C.F.X)) < 4000 * C.SUB and absi(g(a, i, C.F.Y)) < 4000 * C.SUB
		check(activations >= 6 and same and clean, "six stacked ultimates, four weapon classes, gear, friendly fire and rollback remain stable: %s (%d activations)" % [ids, activations])


func cpu_sessions() -> void:
	for ids: Array in [["nolan", "mason", "owen", "jonathan", "kaden", "gavin"], ["kyle", "logan", "isaiah", "noel", "mason", "owen"],
			["jovanni", "natalie", "annemarie", "younggeorge", "mastergeorge", "kaden"]]:
		var teams := [1, 2, 1, 2, 1, 2] if ids[0] == "kyle" else [0, 0, 0, 0, 0, 0]
		# Easy can be eliminated without connecting against Nightmare. Require attacks
		# in each game and a landed hit per slot across two independent starts.
		var hits := [0, 0, 0, 0, 0, 0]
		var brains: Array
		for leg in 2:
			var sims := [battle(ids, {"time": 60}, teams), battle(ids, {"time": 60}, teams)]
			brains = [[], []]
			for side in 2:
				for i in 6:
					var brain := Brain.new()
					brain.setup(i, ["easy", "normal", "hard", "expert", "nightmare", "hard"][i], 300 + i + leg * 6)
					brains[side].append(brain)
			var same := true
			var enemies := true
			var ticks := 0
			var attacks := [0, 0, 0, 0, 0, 0]
			while ticks < 5500 and sims[0].S[C.H.PHASE] == C.Ph.FIGHT:
				var rows: Array = []
				for side in 2:
					var row := PackedInt32Array()
					for i in 6:
						var brain: Brain = brains[side][i]
						row.append(brain.think(sims[side]))
						enemies = enemies and (brain._foe_slot < 0 or sims[side].are_opponents(i, brain._foe_slot))
					rows.append(row)
				for i in 6:
					if rows[0][i] & (C.IN_LIGHT | C.IN_HEAVY | C.IN_SPECIAL):
						attacks[i] += 1
				same = same and rows[0] == rows[1]
				sims[0].step(rows[0])
				sims[1].step(rows[1])
				same = same and sims[0].S == sims[1].S and sims[0].events == sims[1].events
				ticks += 1
				if ticks % 120 == 0: OS.delay_msec(1)
			for i in 6: hits[i] += g(sims[0], i, C.F.HITS)
			check(same and enemies and sims[0].S[C.H.PHASE] == C.Ph.GAME_SET and attacks.all(func(x: int) -> bool: return x > 0),
				"real six-CPU %s finishes deterministically, every slot participates and targets enemies: %s, attack inputs=%s, %d ticks" % ["3v3" if teams[0] else "FFA", ids, attacks, ticks])
		check(hits.all(func(x: int) -> bool: return x > 0), "every slot connects across the pair: %s, hits=%s" % [ids, hits])
		# Rebind the same brains to a new match and compare with newly constructed
		# brains given the same fresh setup seed: no prior opponent/rule/history leak.
		var fresh := battle(ids, {"weapons": false, "ultimates": false}, teams)
		var peers: Array = []
		for i in 6:
			brains[0][i].setup(i, "expert", 900 + i)
			var peer := Brain.new()
			peer.setup(i, "expert", 900 + i)
			peers.append(peer)
		var reset_ok := true
		for t in 120:
			var row := PackedInt32Array()
			for i in 6:
				var a: int = brains[0][i].think(fresh)
				var b: int = peers[i].think(fresh)
				reset_ok = reset_ok and a == b and not (a & (C.IN_WEAPON | C.IN_ULTIMATE))
				row.append(a)
			fresh.step(row)
		check(reset_ok, "CPU reset clears prior match state and honors disabled gameplay rules")
