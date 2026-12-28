extends "res://Tests/sim/sim_test.gd"
## Short input-level checks separate from the opt-in round robin.
## Pass "measure" to print the same exchanges on an earlier build without 2.1 assertions.


func run() -> void:
	var measure := OS.get_cmdline_user_args().has("measure")
	for id: String in ["mason", "nolan", "kaden", "jonathan", "jovanni", "noel"]:
		var sim := setup_pair(id, 480)
		var l: Dictionary = sim.loadouts[0]
		var ticks := 0
		while g(sim, 0, C.F.VX) < l.run and ticks < 20:
			go(sim, C.IN_RIGHT)
			ticks += 1
		var turn := 0
		while g(sim, 0, C.F.VX) >= 0 and turn < 20:
			go(sim, C.IN_LEFT)
			turn += 1
		var side := first_hit(id, 90, C.IN_RIGHT | C.IN_LIGHT)
		var palm := first_hit(id, 75, C.IN_SPECIAL)
		print("%s run %d / reverse %d ticks / side hit %d / neutral special %d / air acceleration %d / landing lag %d" % [
			id, ticks, turn, side, palm, l.air_accel, l.land_lag])
		if measure:
			continue
		if id == "nolan":
			check(ticks <= 7 and turn <= 4 and side <= 5 and l.air_accel >= 125 and l.land_lag <= 3,
				"Nolan can turn and punish without losing air control")
		if id == "mason":
			check(ticks <= 6 and turn <= 4 and side <= 5 and palm <= 6 and l.guard_pct <= 84 and l.ledge_invuln >= 38,
				"Mason can answer with a fast stop kick or palm, guard efficiently and recover")
		if id in ["mason", "nolan"]:
			check(l.stars.values().max() == 5, id + " keeps the five-star ceiling")
		if id == "noel":
			check(side <= 8 and palm <= 12, "Noel has a usable front kick and palm push")
	for id: String in ["mason", "annemarie", "natalie"]:
		var sim := setup_pair(id, 60)
		go(sim, C.IN_DOWN | C.IN_SPECIAL, C.IN_LIGHT)
		go(sim, 0, 0, 70)
		print("%s counter damage %d tenths" % [id, g(sim, 1, C.F.DAMAGE)])
		if not measure:
			check(g(sim, 0, C.F.DAMAGE) == 0 and g(sim, 1, C.F.DAMAGE) >= 80, id + " turns a real jab into a counter")
	for id: String in ["annemarie", "natalie"]:
		var at := first_hit(id, 100, C.IN_LIGHT, true)
		print("%s armed opener %d ticks" % [id, at])
		if not measure:
			check(at >= 0 and at <= (3 if id == "annemarie" else 5), id + " weapon comes out on time")
	if measure:
		return
	rival_checks()
	double_palm()
	fan_step()
	guard_cancel("natalie", C.IN_LIGHT | C.IN_RIGHT, 130, true)
	guard_cancel("mason", C.IN_LIGHT | C.IN_RIGHT, 90, false)
	guard_cancel("mason", C.IN_SPECIAL, 80, false)


func setup_pair(id: String, gap: int, armed: bool = false) -> MatchSim:
	var sim := make([id, "noel"], {"arena": "rooftop", "weapons": armed, "ultimates": false})
	place(sim, 0, 0, 1)
	place(sim, 1, gap, -1)
	if armed:
		sim._equip(0, 1)
		go(sim, 0, 0, C.DRAW_TICKS)
	return sim


func first_hit(id: String, gap: int, bits: int, armed: bool = false) -> int:
	var sim := setup_pair(id, gap, armed)
	for t in 60:
		go(sim, bits if t == 0 else 0)
		if has_event(sim, C.Ev.HIT, 1):
			return t
	return 60


func rival_checks() -> void:
	var k: Dictionary = content.loadout("kaden", "standard", true)
	var v: Dictionary = content.loadout("jovanni", "standard", true)
	var j: Dictionary = content.loadout("jonathan", "standard", true)
	check(k.jump_height > maxi(j.jump_height, v.jump_height) and k.air_accel > j.air_accel and k.landing_roll == 1,
		"Kaden has the high jump, aerial steering and landing roll")
	check(v.accel > maxi(j.accel, k.accel) and v.roll_ticks < mini(j.roll_ticks, k.roll_ticks),
		"Jovanni starts and rolls fastest")
	check(j.reach_pct > maxi(k.reach_pct, v.reach_pct)
		and first_hit("jonathan", 155, C.IN_LIGHT) < 10 and first_hit("jovanni", 155, C.IN_LIGHT) == 60
		and first_hit("kaden", 155, C.IN_LIGHT) == 60, "Jonathan alone can jab from 155 px")


func fan_step() -> void:
	var sim := setup_pair("annemarie", 156, true)
	go(sim, C.IN_LIGHT | C.IN_RIGHT)
	go(sim, 0, 0, 55)
	check(g(sim, 0, C.F.MAX_COMBO) == 2, "both fans connect from the edge of the first cut")


func double_palm() -> void:
	var missed := PackedStringArray()
	for target: String in content.character_ids():
		var sim := make(["nolan", target], {"arena": "rooftop", "weapons": false, "ultimates": false})
		place(sim, 0, 0, 1)
		place(sim, 1, 90, -1)
		go(sim, C.IN_SPECIAL)
		go(sim, 0, 0, 55)
		if g(sim, 0, C.F.MAX_COMBO) != 2:
			missed.append(target)
	check(missed.is_empty(), "Nolan links both palms from 90 px against every body %s" % [missed])


func guard_cancel(id: String, input: int, close: int, armed: bool) -> void:
	for gap: int in [close, 400]:
		var sim := setup_pair(id, gap, armed)
		go(sim, input)
		var m := sim.move_def(0)
		var last_attack_tick := 0
		for t in 60:
			# The move clock resets on the first idle frame after normal recovery.
			last_attack_tick = maxi(last_attack_tick, g(sim, 0, C.F.MOVE_T))
			go(sim, C.IN_BLOCK)
			if g(sim, 0, C.F.STATE) == C.St.BLOCK:
				break
		var connected := g(sim, 0, C.F.HITS) > 0
		var early: bool = last_attack_tick + 1 < m.iasa
		check(g(sim, 0, C.F.STATE) == C.St.BLOCK and connected == (gap == close) and early == connected,
			"%s can guard early only after contact at %d px (tick %d, normal recovery %d)" % [
			m.name, gap, last_attack_tick + 1, m.iasa])
