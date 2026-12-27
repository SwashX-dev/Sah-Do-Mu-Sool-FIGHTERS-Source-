extends "res://Tests/sim/sim_test.gd"
## Run the new unarmed techniques through ordinary inputs, including their cancels.


func run() -> void:
	for id: String in ["gavin", "isaiah", "logan"]:
		for rarity: String in content.rarity_ids():
			combo(id, rarity)
	close_pressure()
	planted_kick()
	cartwheel()
	rebound()


func duel(id: String, gap: int, rarity: String = "standard") -> MatchSim:
	var sim := make([id, "noel"], {"arena": "rooftop", "rarity": rarity})
	place(sim, 0, 0, 1)
	place(sim, 1, gap, -1)
	return sim


func combo(id: String, rarity: String) -> void:
	var sim := duel(id, 75, rarity)
	var hits := PackedStringArray()
	for t in 90:
		go(sim, C.IN_LIGHT if t % 4 == 0 and hits.size() < 3 else 0)
		if has_event(sim, C.Ev.HIT, 1):
			hits.append(sim.move_def(0)["id"])
	check(hits == PackedStringArray(["light1", "light2", "light3"]) and g(sim, 0, C.F.MAX_COMBO) == 3,
		"%s %s lands a continuous three-hit chain %s" % [rarity, id, hits])


func close_pressure() -> void:
	var sim := duel("gavin", 60)
	go(sim, C.IN_SPECIAL)
	go(sim, 0, 0, 50)
	check(g(sim, 0, C.F.MAX_COMBO) == 2, "Gavin's elbow and knee both connect at close range")
	sim = duel("gavin", 60)
	go(sim, C.IN_DOWN | C.IN_SPECIAL, C.IN_LIGHT)
	var checked := false
	for t in 50:
		go(sim, 0)
		checked = checked or has_event(sim, C.Ev.COUNTER, 0)
	check(checked and g(sim, 0, C.F.DAMAGE) == 0 and g(sim, 1, C.F.DAMAGE) > 0,
		"Gavin checks the incoming jab and strikes back")
	sim = duel("gavin", 60)
	go(sim, C.IN_DOWN | C.IN_SPECIAL)
	go(sim, 0, 0, 60)
	check(g(sim, 1, C.F.DAMAGE) == 0, "the counter cannot strike without an incoming attack")


func planted_kick() -> void:
	var launches := {}
	for id: String in content.character_ids():
		var sim := duel(id, 85)
		put(sim, 1, C.F.DAMAGE, 500)
		go(sim, C.IN_HEAVY)
		for t in 45:
			go(sim, 0)
			if has_event(sim, C.Ev.HIT, 1):
				launches[id] = g(sim, 1, C.F.KBX)
				break
	check(launches.size() == content.character_ids().size(), "every unarmed side heavy lands at 85 px")
	var best := int(launches.get("isaiah", 0))
	launches.erase("isaiah")
	check(not launches.is_empty() and best > int(launches.values().max()),
		"Isaiah's back side kick has the highest horizontal launch speed")


func cartwheel() -> void:
	var sim := duel("logan", 210)
	go(sim, C.IN_RIGHT | C.IN_SPECIAL)
	var cancel_at := int(sim.move_def(0)["cancel"]["from"])
	go(sim, 0, 0, cancel_at - 1)
	go(sim, C.IN_RIGHT | C.IN_LIGHT)
	var hit := false
	for t in 15:
		go(sim, 0)
		if has_event(sim, C.Ev.HIT, 1):
			hit = sim.move_def(0)["id"] == "air_f" and g(sim, 0, C.F.GROUNDED) == 0
			break
	check(hit, "Logan can strike in the air before the cartwheel lands")
	sim = duel("logan", 270)
	go(sim, C.IN_RIGHT | C.IN_SPECIAL)
	for t in 35:
		go(sim, 0)
		if g(sim, 0, C.F.GROUNDED) == 1 and t > cancel_at:
			break
	go(sim, C.IN_DOWN | C.IN_LIGHT)
	check(sim.move_def(0).get("id") == "light_down", "Logan can sweep on landing instead")


func rebound() -> void:
	var sim := duel("logan", 85)
	go(sim, C.IN_DOWN | C.IN_SPECIAL)
	var bounced := false
	for t in 45:
		go(sim, 0)
		if has_event(sim, C.Ev.HIT, 1):
			bounced = g(sim, 0, C.F.VY) < 0 and g(sim, 0, C.F.GROUNDED) == 0
			break
	check(bounced, "Logan rebounds on a successful dive kick")
