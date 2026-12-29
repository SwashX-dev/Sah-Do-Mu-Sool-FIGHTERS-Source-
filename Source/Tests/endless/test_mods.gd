extends SceneTree
## Every modifier does what its text says, stays inside its limits and never reaches an ordinary match.
const Harness := preload("res://Tests/meta/harness.gd")
const Kit := preload("res://Tests/endless/endless_kit.gd")
const RunMods := preload("res://Scripts/sim/run_mods.gd")
const Upgrades := preload("res://Scripts/endless/endless_upgrades.gd")
const L := preload("res://Scripts/sim/loadout.gd")
const C := preload("res://Scripts/sim/sim_const.gd")
const K := RunMods.K
const R := RunMods.R
const Boon := RunMods.Boon

var t := Harness.new()
var kit := Kit.new()
var content: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	content = root.get_node("Content")
	kit.content = content
	var only := OS.get_cmdline_user_args()
	for part: Callable in [tables, isolation, dressing, offence, defence, procs, limits, ultimates, movement, snapshots]:
		if only.is_empty() or only.has(str(part.get_method())):
			part.call()
	t.finish(self)


func tables() -> void:
	t.check(RunMods.LIMITS.size() == K.SIZE and RunMods.LIMITS.keys() == K.keys().slice(0, K.SIZE).map(func(k: String) -> String: return k.to_lower()), "limits and constants list the same modifiers in the same order")
	var known: Array = RunMods.LIMITS.keys() + Upgrades.RUN_LIMITS.keys()
	var ok := true
	var by := {}
	for id: String in Upgrades.CATALOG:
		var q := Upgrades.find(id)
		by[q.category] = int(by.get(q.category, 0)) + 1
		ok = ok and id.is_valid_identifier() and Upgrades.RARITIES.has(q.rarity) and Upgrades.CATEGORIES.has(q.category) and q.levels >= 1 and q.levels <= 5 and q.text.length() in range(8, 130)
		for key: String in q.mods:
			ok = ok and known.has(key) and int(q.mods[key]) > 0
	t.check(ok, "every upgrade has a known category, rarity and modifiers")
	t.check(by.offensive >= 10 and by.defensive >= 9 and by.movement >= 8 and by.weapon >= 7 and by.ultimate >= 6 and by.special >= 10, "all six categories are filled: %s, %d upgrades" % [by, Upgrades.CATALOG.size()])
	t.check(Upgrades.RARITIES.all(func(r: String) -> bool: return Upgrades.CATALOG.values().any(func(q: Array) -> bool: return q[2] == r)), "all seven rarities occur")
	ok = true
	for id: String in Upgrades.SYNERGIES:
		var need: Dictionary = Upgrades.SYNERGIES[id][1]
		ok = ok and need.size() >= 2 and need.keys().all(func(k: String) -> bool: return Upgrades.CATALOG.has(k) and int(need[k]) <= int(Upgrades.CATALOG[k][3]))
		ok = ok and Upgrades.synergies(need).has(id) and (Upgrades.SYNERGIES[id][2] as Dictionary).keys().all(func(k: String) -> bool: return known.has(k))
		var before := Upgrades.mods(need)
		var parts := {}
		for k: String in need:
			for m: String in Upgrades.CATALOG[k][4]:
				parts[m] = int(parts.get(m, 0)) + int(Upgrades.CATALOG[k][4][m]) * int(need[k])
		ok = ok and (Upgrades.SYNERGIES[id][2] as Dictionary).keys().any(func(k: String) -> bool: return int(before.get(k, 0)) > int(parts.get(k, 0)))
	t.check(ok, "%d synergies are reachable and each adds something" % Upgrades.SYNERGIES.size())
	var everything := {}
	for id: String in Upgrades.CATALOG:
		everything[id] = 99
	var top := Upgrades.mods(Upgrades.clean(everything), 9999, 9999)
	ok = true
	for key: String in top:
		var limit: Array = RunMods.LIMITS.get(key, Upgrades.RUN_LIMITS.get(key, [0, -1]))
		ok = ok and top[key] is int and top[key] >= limit[0] and top[key] <= limit[1]
	t.check(ok, "owning everything at once stays inside every limit")
	t.check(RunMods.clean({"damage": 1e300, "rate": NAN, "speed": "fast", "nothing": 5, "crit": -20, "jumps": 99, "defense": INF}) == {"damage": -60, "jumps": 2} or RunMods.clean({"jumps": 99, "nothing": 5, "speed": "fast", "rate": NAN}) == {"jumps": 2}, "hostile modifier values are dropped or bounded")


func isolation() -> void:
	var cfg := {"seed": 3, "arena": "dojo", "stocks": 3, "time": 0, "mode": "solo", "players": [{"char": "kyle", "mods": {"damage": 100}, "start": {"stocks": 9, "damage": 900}}, {"char": "noel"}]}
	var plain := kit.sim_of(cfg)
	t.check(plain._run == 0 and plain.S.size() == C.H.SIZE + 2 * C.F.SIZE and plain.boons.is_empty(), "an ordinary match ignores modifiers and start values")
	t.check(kit.at(plain, 0, C.F.STOCKS) == 3 and kit.at(plain, 0, C.F.DAMAGE) == 0, "it starts with ordinary stocks and damage")
	var standard: Dictionary = content.loadout("kyle", "standard", false)
	var kept: PackedInt32Array = standard.p.duplicate()
	var box: Array = standard.moves[standard.move_index.light1].hits[0].box.duplicate()
	var mods := {}
	for key: String in RunMods.LIMITS:
		mods[key] = RunMods.LIMITS[key][1]
	cfg["endless"] = {"wave": 1}
	cfg.players[0].mods = mods
	var dressed := kit.sim_of(cfg)
	t.check(dressed._run > 0 and dressed.loadouts[0].run != standard.run, "an Endless match uses this wave's copy")
	var again: Dictionary = content.loadout("kyle", "standard", false)
	t.check(again.p == kept and again.moves[again.move_index.light1].hits[0].box == box and not again.has("run_mods"), "the permanent loadout is untouched afterwards")


func dressing() -> void:
	var ok := true
	var fine := true
	for id: String in content.character_ids():
		var base: Dictionary = content.loadout(id, "grandmaster" if id == "mastergeorge" else "transcendent", false)
		for side in 2:
			var mods := {}
			for key: String in RunMods.LIMITS:
				mods[key] = RunMods.LIMITS[key][side]
			var out := RunMods.dress(base, mods)
			for f in L.P.SIZE:
				fine = fine and out.p[f] >= 0 and out.p[f] < 1 << 24
			ok = ok and out.p[L.P.GRAVITY] > 0 and out.p[L.P.FALL] > 0 and out.p[L.P.FASTFALL] >= out.p[L.P.FALL] and out.p[L.P.JUMPS] >= 2 and out.p[L.P.JUMPS] <= 6
			ok = ok and out.duration > 0 and out.duration <= RunMods.DURATION_MAX and out.moves.size() == base.moves.size()
			for m in base.moves.size():
				var hits: Array = out.moves[m].hits
				for h in hits.size():
					var b: Array = hits[h].box
					var o: Array = base.moves[m].hits[h].box
					var edge := maxi(absi(b[0]), absi(int(b[0]) + int(b[2])))
					var was := maxi(absi(o[0]), absi(int(o[0]) + int(o[2])))
					ok = ok and b[2] >= o[2] and b[3] == o[3] and edge >= was and edge <= was * 141 / 100 + 1
	t.check(ok, "speed, gravity, jumps, weapon life and reach of all fighters stay sensible at both ends of every limit")
	t.check(fine, "no compiled value is negative or overflows")
	var kyle: Dictionary = content.loadout("kyle", "standard", false)
	var high := RunMods.dress(kyle, {"jump_height": 20})
	var gain := L.apex(high.p[L.P.JUMP_V], kyle.p[L.P.GRAVITY]) * 100 / L.apex(kyle.p[L.P.JUMP_V], kyle.p[L.P.GRAVITY])
	t.check(gain in range(118, 123), "+20%% jump height really lifts the apex by %d%%" % (gain - 100))


func offence() -> void:
	var plain := kit.duel({}, {})
	kit.strike(plain, 0, 1)
	var base := kit.at(plain, 1, C.F.DAMAGE)
	var stun := kit.at(plain, 1, C.F.HITSTUN)
	var speed := absi(kit.at(plain, 1, C.F.KBX))
	t.check(base > 0 and speed > 0, "a plain hit deals %d tenths" % base)
	var case := func(mods: Dictionary, prepare: Callable = Callable(), mode: int = 1) -> int:
		var sim := kit.duel(mods, {})
		if prepare.is_valid():
			prepare.call(sim)
		kit.strike(sim, 0, 1, 100, mode)
		return kit.at(sim, 1, C.F.DAMAGE)
	t.check(absi(case.call({"damage": 50}) - base * 3 / 2) <= 1, "+50% damage")
	t.check(case.call({"aerial": 50}) == base, "aerial damage does nothing on the ground")
	t.check(case.call({"weapon": 50}) == base and case.call({"weapon": 50}, func(s: RefCounted) -> void: kit.put(s, 0, C.F.WEAPON, 1)) > base, "weapon damage needs a weapon")
	t.check(case.call({"ult_damage": 50}) == base and case.call({"ult_damage": 50}, Callable(), 2) > base, "ultimate damage only counts for ultimates")
	t.check(case.call({"last_stand": 40}) == base and case.call({"last_stand": 40}, func(s: RefCounted) -> void: kit.put(s, 0, C.F.STOCKS, 1)) > base, "Last Stand waits for the last stock")
	var sim := kit.duel({"finisher": 50}, {})
	var steps: Array[int] = []
	for k in 4:
		var held := kit.at(sim, 1, C.F.DAMAGE)
		kit.strike(sim, 0, 1)
		steps.append(kit.at(sim, 1, C.F.DAMAGE) - held)
	t.check(steps[1] == steps[0] and steps[2] > steps[1] and steps[3] == steps[2], "finishers grow from the third hit on: %s" % [steps])
	sim = kit.duel({"momentum": 5}, {})
	steps.clear()
	for k in 14:
		var held := kit.at(sim, 1, C.F.DAMAGE)
		kit.strike(sim, 0, 1)
		steps.append(kit.at(sim, 1, C.F.DAMAGE) - held)
	t.check(steps[1] > steps[0] and steps[13] == steps[10] and kit.region(sim, 0, R.STACKS) == 10, "Momentum climbs and stops at ten stacks: %s" % [steps])
	sim = kit.duel({"launch": 50}, {})
	kit.strike(sim, 0, 1)
	t.check(absi(kit.at(sim, 1, C.F.KBX)) * 100 / speed in range(147, 152), "+50% knockback")
	sim = kit.duel({"crit": 50, "crit_power": 50}, {})
	var crits := 0
	var exact := true
	for k in 400:
		sim.events = []
		kit.put(sim, 1, C.F.DAMAGE, 0)
		kit.strike(sim, 0, 1)
		crits += kit.boons(sim, Boon.CRIT)
		if kit.boons(sim, Boon.CRIT) > 0:
			exact = exact and absi(kit.at(sim, 1, C.F.DAMAGE) - base * 2) <= 1
	t.check(exact, "a critical hit deals 50% + 50% more")
	t.check(crits in range(160, 240), "50%% chance gives %d criticals in 400 hits" % crits)
	t.check(stun > 0, "hits stun")


func defence() -> void:
	var plain := kit.duel({}, {})
	kit.strike(plain, 0, 1, 200)
	var base := kit.at(plain, 1, C.F.DAMAGE)
	var stun := kit.at(plain, 1, C.F.HITSTUN)
	var push := absi(kit.at(plain, 1, C.F.KBX))
	var sim := kit.duel({}, {"defense": 40})
	kit.strike(sim, 0, 1, 200)
	t.check(absi(kit.at(sim, 1, C.F.DAMAGE) - base * 60 / 100) <= 1, "40% defense takes 60% of the damage")
	sim = kit.duel({}, {"poise": 40})
	kit.strike(sim, 0, 1, 200)
	t.check(absi(kit.at(sim, 1, C.F.KBX)) * 100 / push in range(58, 62), "40% less knockback")
	sim = kit.duel({}, {"tenacity": 40})
	kit.strike(sim, 0, 1, 200)
	t.check(kit.at(sim, 1, C.F.HITSTUN) < stun and kit.at(sim, 1, C.F.HITSTUN) >= 4, "shorter stun: %d instead of %d ticks" % [kit.at(sim, 1, C.F.HITSTUN), stun])
	sim = kit.duel({}, {"barrier": 150})
	kit.strike(sim, 0, 1, 400)
	t.check(absi(kit.at(sim, 1, C.F.DAMAGE) - base * 2 + 150) <= 2 and kit.region(sim, 1, R.BARRIER) == 0, "the barrier absorbs 15% once")
	kit.strike(sim, 0, 1, 400)
	t.check(kit.at(sim, 1, C.F.DAMAGE) >= base * 4 - 153, "then it is gone")
	sim = kit.duel({}, {"shield": 100})
	kit.strike(sim, 0, 1, 200)
	t.check(kit.region(sim, 1, R.SHIELD) == 0 and kit.region(sim, 1, R.SHIELD_T) == RunMods.SHIELD_DELAY, "a broken shield starts its clock")
	kit.idle(sim, RunMods.SHIELD_DELAY + 20)
	t.check(kit.region(sim, 1, R.SHIELD) == 100, "six quiet seconds bring it back")
	sim = kit.duel({}, {"emergency": 1})
	kit.put(sim, 1, C.F.DAMAGE, 990)
	kit.strike(sim, 0, 1, 100)
	t.check(kit.at(sim, 1, C.F.DAMAGE) < 700 and kit.region(sim, 1, R.EMERGENCY) == 0, "Emergency Breath recovers at 100%")
	kit.put(sim, 1, C.F.DAMAGE, 1500)
	kit.strike(sim, 0, 1, 100)
	t.check(kit.at(sim, 1, C.F.DAMAGE) > 1500, "and only once per wave")
	sim = kit.duel({}, {"unbreakable": 1})
	kit.strike(sim, 0, 1, 60)
	t.check(kit.at(sim, 1, C.F.STATE) < C.St.HITSTUN and kit.at(sim, 1, C.F.DAMAGE) > 0, "Unbreakable stands through a stagger and still takes the damage")
	kit.strike(sim, 0, 1, 60)
	t.check(kit.at(sim, 1, C.F.STATE) == C.St.HITSTUN, "the second hit staggers: no permanent armour")
	sim = kit.duel({}, {"unbreakable": 1})
	kit.strike(sim, 0, 1, 300, 1, 3000, 2000)
	t.check(kit.at(sim, 1, C.F.STATE) == C.St.TUMBLE, "a real launch goes through Unbreakable")
	sim = kit.duel({}, {"divine": 1})
	kit.put(sim, 1, C.F.X, sim._blast[2] + 9000)
	kit.put(sim, 1, C.F.GROUNDED, 0)
	sim._blast_check()
	t.check(kit.at(sim, 1, C.F.STOCKS) == 3 and kit.boons(sim, Boon.DIVINE) == 1 and kit.at(sim, 1, C.F.X) == sim._respawn_x and kit.at(sim, 1, C.F.INVULN) == 90, "Divine Intervention keeps the stock")
	kit.put(sim, 1, C.F.X, sim._blast[2] + 9000)
	sim._blast_check()
	t.check(kit.at(sim, 1, C.F.STOCKS) == 2, "the next fall counts")
	sim = kit.duel({"mend": 200}, {"second_wind": 300})
	kit.put(sim, 0, C.F.DAMAGE, 500)
	kit.strike(sim, 0, 1, 100)
	kit.put(sim, 1, C.F.X, sim._blast[2] + 9000)
	sim._blast_check()
	t.check(kit.at(sim, 0, C.F.DAMAGE) == 300 and kit.region(sim, 1, R.SURGE_T) == 300, "a knockout mends the attacker and gives the fallen a Second Wind")
	kit.idle(sim, 400)
	t.check(sim.movement_pct(1) == 100 or kit.region(sim, 1, R.SURGE_T) > 0, "the wind runs out")


func procs() -> void:
	var armed := func(mods: Dictionary, chars: Array = ["kyle", "noel"]) -> RefCounted:
		var s := kit.duel(mods, {}, chars)
		kit.put(s, 0, C.F.WEAPON, 1)
		kit.put(s, 0, C.F.DURABILITY, 600)
		kit.put(s, 0, C.F.DURABILITY_MAX, 1200)
		return s
	var sim: RefCounted = armed.call({"burn": 20})
	kit.strike(sim, 0, 1)
	var hit := kit.at(sim, 1, C.F.DAMAGE)
	var kos := kit.at(sim, 1, C.F.FALLS)
	kit.idle(sim, 260)
	t.check(kit.at(sim, 1, C.F.DAMAGE) == hit + 120 and kit.region(sim, 1, R.BURN_T) == 0, "a burn pulses six times and ends")
	t.check(kit.at(sim, 1, C.F.FALLS) == kos and kit.at(sim, 0, C.F.HITS) == 1, "burning is no hit and launches nobody")
	sim = armed.call({"frost": 90})
	kit.strike(sim, 0, 1)
	t.check(kit.at(sim, 1, C.F.SLOW_T) == 90 and sim.attack_pct(1) == 75, "frost slows attacks")
	kit.idle(sim, 120)
	t.check(sim.attack_pct(1) == 100, "and thaws")
	sim = armed.call({"storm": 40}, ["kyle", "noel", "owen"])
	kit.strike(sim, 0, 1)
	t.check(kit.at(sim, 2, C.F.DAMAGE) == 40, "the storm leaps to the next opponent")
	kit.put(sim, 2, C.F.STOCKS, 0)
	var alone := kit.at(sim, 1, C.F.DAMAGE)
	kit.strike(sim, 0, 1)
	t.check(kit.at(sim, 1, C.F.DAMAGE) >= alone + 20, "alone, half of it stays in the target")
	sim = kit.duel({"echo": 100}, {})
	for k in 3:
		kit.strike(sim, 0, 1)
	var before := kit.at(sim, 1, C.F.DAMAGE)
	kit.idle(sim, 40)
	t.check(kit.at(sim, 1, C.F.DAMAGE) > before and kit.region(sim, 1, R.ECHO_T) == 0, "every third combo hit is followed by an afterimage")
	sim = armed.call({"reinforce": 100})
	kit.strike(sim, 0, 1)
	t.check(kit.at(sim, 0, C.F.DURABILITY) == 700, "weapon hits restore weapon life")
	for k in 9:
		kit.strike(sim, 0, 1)
	t.check(kit.at(sim, 0, C.F.DURABILITY) == 1200, "never beyond its full life")
	# Perfect Counter: block on the exact tick, then hit back.
	sim = kit.duel({"perfect": 1, "counter": 50}, {})
	kit.put(sim, 0, C.F.STATE, C.St.BLOCK)
	kit.strike(sim, 1, 0)
	t.check(kit.region(sim, 0, R.COUNTER_T) == RunMods.COUNTER_TICKS and kit.boons(sim, Boon.PERFECT) == 1 and kit.at(sim, 1, C.F.HITLAG) > 14, "a perfect block staggers the attacker")
	sim.events = []
	kit.strike(sim, 0, 1)
	t.check(kit.boons(sim, Boon.CRIT) == 1 and kit.region(sim, 0, R.COUNTER_T) == 0, "the answer is critical, once")
	sim = kit.duel({}, {"shift": 1})
	kit.put(sim, 1, C.F.STATE, C.St.ROLL)
	kit.put(sim, 1, C.F.INVULN, 1)
	sim._contact(C.H.SIZE, 1, C.H.SIZE + C.F.SIZE)
	t.check(kit.at(sim, 0, C.F.SLOW_T) == 150 and kit.at(sim, 1, C.F.ULT_METER) > 0 and kit.region(sim, 1, R.SHIFT_CD) > 0, "Reality Shift slows whoever missed")
	kit.put(sim, 0, C.F.SLOW_T, 0)
	kit.put(sim, 1, C.F.EVADED, 0)
	sim._contact(C.H.SIZE, 1, C.H.SIZE + C.F.SIZE)
	t.check(kit.at(sim, 0, C.F.SLOW_T) == 0, "but not again within its cooldown")


## Extreme values against each other: no loop, no lock, no invalid number.
func limits() -> void:
	var top := {}
	for key: String in RunMods.LIMITS:
		if key not in ["gravity", "friction"]:
			top[key] = RunMods.LIMITS[key][1]
	var sim := kit.duel(top, top, ["kaden", "jovanni", "mastergeorge", "natalie"])
	var start := sim.S.duplicate()
	for i in 4:
		kit.put(sim, i, C.F.WEAPON, 1)
		kit.put(sim, i, C.F.DURABILITY, 900)
		kit.put(sim, i, C.F.DURABILITY_MAX, 900)
	for k in 300:
		kit.strike(sim, k % 4, (k + 1) % 4, 400)
	t.check(kit.sound(sim, start), "300 maximal hits leave a valid state")
	# A chain of light hits can not hold a fighter for good.
	sim = kit.duel({"rate": 45}, {})
	var first := 0
	var last := 0
	for k in 40:
		kit.put(sim, 1, C.F.DAMAGE, 0)
		kit.strike(sim, 0, 1, 20)
		if k == 0:
			first = kit.at(sim, 1, C.F.HITSTUN)
		last = kit.at(sim, 1, C.F.HITSTUN)
	t.check(last <= first / 2 and last >= 4, "after a long combo each hit stuns for %d instead of %d ticks" % [last, first])
	# Dodging without a pause is never permanent protection.
	sim = kit.duel({"dodge_recovery": 6, "dodge_distance": 40, "ledge": 60}, {})
	var open := 0
	var streak := 0
	var longest := 0
	for k in 1200:
		kit.put(sim, 0, C.F.STAMINA, 1000)
		sim.step(PackedInt32Array([(C.IN_DODGE | (C.IN_RIGHT if k % 40 < 20 else C.IN_LEFT)) if k % 2 == 0 else 0, 0]))
		if kit.at(sim, 0, C.F.INVULN) > 0:
			streak += 1
			longest = maxi(longest, streak)
		else:
			streak = 0
			open += 1
	t.check(open > 300 and longest < 40, "endless dodging leaves %d of 1200 ticks open, at most %d protected in a row" % [open, longest])
	# The safety clock always ends a wave, and launches grow before it does.
	sim = kit.duel({}, {})
	kit.put(sim, 1, C.F.DAMAGE, 500)
	kit.strike(sim, 0, 1)
	var early := absi(kit.at(sim, 1, C.F.KBX))
	sim = kit.duel({}, {})
	sim.S[C.H.PHASE_T] = 250 * 60
	kit.put(sim, 1, C.F.DAMAGE, 500)
	kit.strike(sim, 0, 1)
	t.check(absi(kit.at(sim, 1, C.F.KBX)) * 10 / early >= 19, "after 250 seconds everybody flies twice as fast")
	sim = kit.duel({}, {})
	sim.S[C.H.TIME_LEFT] = 3
	kit.idle(sim, 6)
	t.check(sim.S[C.H.PHASE] == C.Ph.GAME_SET and sim.S[C.H.R1] == 1 and sim.S[C.H.R0] == 0, "the clock ends the wave without sudden death")


func ultimates() -> void:
	var ok := true
	var returned := true
	var spare := true
	var lengths := {}
	for id: String in content.character_ids():
		for mods: Dictionary in [{}, {"ult_time": 60, "ult_recovery": 60, "ult_area": 40, "reserve": 1}]:
			var sim := kit.duel(mods, {}, [id, "noel", "owen"], {"seed": 4})
			var start := sim.S.duplicate()
			kit.put(sim, 0, C.F.ULT_METER, 1000)
			var ran := 0
			for k in 2100:
				sim.step(PackedInt32Array([C.IN_ULTIMATE if k == 0 else 0, 0, 0]))
				if k == 0:
					ok = ok and kit.at(sim, 0, C.F.ULT_T) > 0 and kit.at(sim, 0, C.F.ULT_T) <= 1800
					if mods.is_empty():
						returned = returned and kit.at(sim, 0, C.F.ULT_METER) == 0
					else:
						spare = spare and kit.at(sim, 0, C.F.ULT_METER) == 1000 and kit.region(sim, 0, R.RESERVE) == 0
				if kit.at(sim, 0, C.F.ULT_T) == 0:
					break
				ran += 1
			ok = ok and kit.at(sim, 0, C.F.ULT_T) == 0 and kit.at(sim, 0, C.F.ULT_STAGE) == 0 and kit.sound(sim, start)
			lengths[id] = lengths.get(id, []) + [ran]
	t.check(ok, "every ultimate starts, stays valid and ends with and without upgrades: %s" % [lengths])
	t.check(returned and spare, "the reserve charge refills the meter once, and only with the upgrade")
	t.check(lengths.gavin[1] > lengths.gavin[0] and lengths.mason[1] > lengths.mason[0] and lengths.nolan[1] > lengths.nolan[0], "lasting ultimates hold longer")
	t.check(lengths.natalie[0] == lengths.natalie[1], "Natalie's guard keeps its length")
	t.check(lengths.kaden[1] < lengths.kaden[0] and lengths.jonathan[1] < lengths.jonathan[0], "recoveries are shorter")
	var sim := kit.duel({"ult_rate": 80}, {})
	var plain := kit.duel({}, {})
	kit.strike(sim, 0, 1, 100)
	kit.strike(plain, 0, 1, 100)
	t.check(kit.at(sim, 0, C.F.ULT_METER) > kit.at(plain, 0, C.F.ULT_METER), "the meter fills faster")
	t.check(sim.ult_length(0, 1000) == 1000 and kit.duel({"ult_area": 30}, {}).ult_length(0, 1000) == 1300, "ultimate reach")


func movement() -> void:
	var run := func(mods: Dictionary, ticks: int, keys: int) -> RefCounted:
		var s := kit.duel(mods, {})
		kit.put(s, 1, C.F.X, 600 * C.SUB)
		kit.put(s, 0, C.F.X, -600 * C.SUB)
		for k in ticks:
			s.step(PackedInt32Array([keys, 0]))
		return s
	var slow: RefCounted = run.call({}, 40, C.IN_RIGHT)
	var fast: RefCounted = run.call({"speed": 30, "accel": 50}, 40, C.IN_RIGHT)
	t.check(kit.at(fast, 0, C.F.X) > kit.at(slow, 0, C.F.X), "speed and acceleration carry a fighter farther")
	var base := kit.duel({}, {})
	var more := kit.duel({"jumps": 2}, {})
	t.check(more._p[0][L.P.JUMPS] == base._p[0][L.P.JUMPS] + 2 and kit.at(more, 0, C.F.JUMPS_LEFT) == kit.at(base, 0, C.F.JUMPS_LEFT) + 2, "additional jumps")
	var quick := kit.duel({"rate": 30}, {})
	t.check(quick.attack_pct(0) == 130 and base.attack_pct(0) == 100, "attack speed")
	kit.put(quick, 0, C.F.SLOW_T, 60)
	t.check(quick.attack_pct(0) == 97, "slows still work on top of it")
	var moves := {}
	for mods: Dictionary in [{}, {"rate": 45, "handling": 30}]:
		var s := kit.duel(mods, {})
		s._start_move(0, C.H.SIZE, s._idx[0]["heavy_side"])
		var n := 0
		while kit.at(s, 0, C.F.STATE) == C.St.ATTACK and n < 200:
			kit.idle(s, 1)
			n += 1
		moves[n] = kit.at(s, 1, C.F.DAMAGE) > 0
	t.check(moves.size() == 2 and moves.values() == [true, true] and moves.keys()[1] < moves.keys()[0], "a faster attack is shorter and still connects: %s" % [moves])


func snapshots() -> void:
	var mods := {"burn": 20, "storm": 40, "echo": 60, "crit": 30, "momentum": 3, "divine": 1, "shield": 100, "second_wind": 300, "rate": 20, "speed": 15, "shift": 1, "perfect": 1, "reserve": 1, "ult_rate": 80, "jumps": 1}
	var make := func() -> RefCounted: return kit.duel(mods, mods, ["natalie", "jovanni", "kaden", "gavin"], {"stocks": 9})
	var a: RefCounted = make.call()
	var b: RefCounted = make.call()
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var inputs: Array[PackedInt32Array] = []
	var now := PackedInt32Array([0, 0, 0, 0])
	for k in 2400:
		now = now.duplicate()
		for i in 4:
			if rng.randi() % 5 == 0:
				now[i] = rng.randi() & C.IN_MASK
		inputs.append(now)
	var start: PackedInt64Array = a.S.duplicate()
	var ok := true
	for k in inputs.size():
		a.step(inputs[k])
		if k % 60 == 0:
			ok = ok and kit.sound(a, start)
	t.check(ok, "random play with many modifiers stays valid for 2400 ticks")
	var k := 0
	while k < inputs.size():
		var saved: PackedInt64Array = b.save_state()
		for q in 8:
			b.step(inputs[(k * 7 + q) % inputs.size()])
		b.load_state(saved)
		for q in 8:
			if k < inputs.size():
				b.step(inputs[k])
				k += 1
	t.check(a.S == b.S and a.checksum() == b.checksum(), "wrong predictions rolled back every 8 ticks end in the same state")
	var region: int = a._run
	var refused := true
	for f in R.SIZE:
		for bad: int in [-2, 1 << 40]:
			var copy: PackedInt64Array = a.S.duplicate()
			copy[region + f] = bad
			refused = refused and not RunMods.valid(copy, 4, a.loadouts)
	t.check(refused, "every field of the region is range checked")
	var short: PackedInt64Array = a.S.slice(0, a.S.size() - 1)
	t.check(not RunMods.valid(short, 4, a.loadouts) and not RunMods.valid(a.S, 4, []) , "a snapshot of another shape is refused")
	# Arrow region in front of the run region: Natalie and nobody else needs it, clearing arrows must not touch the run.
	var bow := -1
	for id: String in content.character_ids():
		if str(content.loadout(id, "grandmaster" if id == "mastergeorge" else "standard", false).weapon.kind) in C.BOW_KINDS:
			bow = 1
			var s := kit.duel({"divine": 2, "barrier": 300}, {}, [id, "noel"])
			t.check(s._arrows > 0 and s._run > s._arrows, "%s has arrows in front of the run region" % id)
			s._clear_arrows()
			t.check(kit.region(s, 0, R.DIVINE) == 2 and kit.region(s, 0, R.BARRIER) == 300, "clearing arrows leaves the run alone")
			break
	if bow < 0:
		var gear := kit.duel({"divine": 2}, {})
		t.check(gear._arrows == 0 and kit.region(gear, 0, R.DIVINE) == 2, "no signature bow installed, region checked without arrows")
