extends "res://Tests/sim/sim_test.gd"
## Run the new unarmed techniques through ordinary inputs, including their cancels.

const EXPANSION: PackedStringArray = ["nolan", "mason", "owen", "jonathan"]


func run() -> void:
	for id: String in ["gavin", "isaiah", "logan"]:
		for rarity: String in content.rarity_ids():
			combo(id, rarity)
	close_pressure()
	planted_kick()
	cartwheel()
	rebound()
	expansion_contract()
	expansion_combos()
	mixed_rarity_combos()
	short_targets()
	expansion_counters()
	double_contacts()
	evasive_choices()
	expansion_recovery()
	axe_contacts()


func duel(id: String, gap: int, rarity: String = "standard", target: String = "noel", facing: int = 1) -> MatchSim:
	var sim := make([id, target], {"arena": "rooftop", "rarity": rarity, "weapons": false})
	place(sim, 0, 0, facing)
	place(sim, 1, gap * facing, -facing)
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


func expansion_contract() -> void:
	var catalog: Dictionary = content.read_json("res://Animations/catalog.json")
	var expected_heights := {"nolan": 152, "mason": 150, "owen": 175, "jonathan": 195}
	var expected_stats := {
		"nolan": [5, 4, 4, 5, 3, 4, 5, 4, 4, 5, 3],
		"mason": [4, 4, 4, 5, 3, 5, 4, 5, 4, 5, 3],
		"owen": [4, 5, 3, 3, 5, 4, 3, 3, 5, 4, 3],
		"jonathan": [4, 4, 5, 4, 3, 3, 4, 4, 4, 4, 6]}
	var previous_moves := {}
	for id: String in content.character_ids():
		if not id in EXPANSION:
			previous_moves[id] = content.character(id)["moves"]
	for id: String in EXPANSION:
		var ch: Dictionary = content.character(id)
		check(not ch.is_empty(), "%s is discoverable by the catalog" % id)
		if ch.is_empty():
			continue
		check(int(ch["height_cm"]) == expected_heights[id] and ch["height_cm"] == ch["authored_cm"], "%s uses its real body height" % id)
		var stats_ok := true
		for k: int in Loadout.STATS.size():
			stats_ok = stats_ok and int(ch["stats"][Loadout.STATS[k]]) == expected_stats[id][k]
		check(stats_ok, "%s has the requested stat profile" % id)
		check(ch["rank"] == ("Black Belt" if id == "nolan" else "SWAT Instructor"), "%s has the appropriate independent instructor rank" % id)
		var data_ok := (ch["moves"] as Dictionary).size() == 23
		var distinct := true
		for move_id: String in Loadout.MOVE_IDS:
			var m: Dictionary = ch["moves"][move_id]
			data_ok = data_ok and catalog.has(m["anim"])
			for key: Array in m["keys"]:
				data_ok = data_ok and int(key[1]) >= 0 and int(key[1]) < int(catalog[m["anim"]]["frames"])
			for h: Dictionary in m["hits"]:
				data_ok = data_ok and int(h["box"][2]) > 0 and int(h["box"][3]) > 0
			for prior: String in previous_moves:
				distinct = distinct and content.canonical(m) != content.canonical(previous_moves[prior][move_id])
		previous_moves[id] = ch["moves"]
		for preferred: String in ch["ai"]["prefer"]:
			data_ok = data_ok and (ch["moves"] as Dictionary).has(preferred)
		check(data_ok and distinct, "%s has 23 distinct moves, valid AI choices, boxes and existing catalog frames" % id)
		for rarity: String in content.rarity_ids():
			var l: Dictionary = content.loadout(id, rarity, false)
			var compiled_ok := not l.is_empty()
			for move_id: String in Loadout.MOVE_IDS:
				var m: Dictionary = l["moves"][l["move_index"][move_id]]
				var limit: int = int(m["extra"].get("branch", {}).get("total", m["total"]))
				compiled_ok = compiled_ok and int(m["iasa"]) <= int(m["total"])
				for key: Array in m["keys"]:
					compiled_ok = compiled_ok and int(key[0]) < limit
				for h: Dictionary in m["hits"]:
					compiled_ok = compiled_ok and int(h["from"]) <= int(h["to"]) and int(h["to"]) < limit
			check(compiled_ok, "%s %s compiles all moves inside their timelines" % [id, rarity])
	var nolan: Dictionary = content.character("nolan")
	var top := 0
	for box: Array in nolan["hurtboxes"]["stand"]:
		top = mini(top, int(box[1]))
	check(top == -152 and int(nolan.get("visual_height_cm", 0)) == 157, "Nolan's Afro adds visual height without extending his hurtbox")
	var jonathan: Dictionary = content.loadout("jonathan", "standard", true)
	for move_id: String in ["light1", "light2", "light3", "light_side", "light_down", "air_f", "grab"]:
		var longest := front_reach(jonathan, move_id)
		var best := true
		for id: String in content.character_ids():
			if id != "jonathan":
				best = best and longest > front_reach(content.loadout(id, "standard", true), move_id)
		check(best, "Jonathan has the greatest natural %s reach" % move_id)


func front_reach(l: Dictionary, move_id: String) -> int:
	var far := 0
	for h: Dictionary in l["moves"][l["move_index"][move_id]]["hits"]:
		far = maxi(far, int(h["box"][0]) + int(h["box"][2]))
	return far


func expansion_combos() -> void:
	for id: String in EXPANSION:
		for rarity: String in content.rarity_ids():
			var failures := PackedStringArray()
			for target: String in content.character_ids():
				var sim := duel(id, 75, rarity, target)
				var ready := sim.save_state()
				for facing: int in [-1, 1]:
					for gap: int in [60, 75, 90]:
						# All fight state lives in S; reuse the compiled pair for each placement.
						sim.load_state(ready)
						place(sim, 0, 0, facing)
						place(sim, 1, gap * facing, -facing)
						var hits := chain_hits(sim)
						if hits != PackedStringArray(["light1", "light2", "light3"]) or g(sim, 0, C.F.MAX_COMBO) != 3:
							failures.append("%s face=%d gap=%d hits=%s combo=%d" % [target, facing, gap, hits, g(sim, 0, C.F.MAX_COMBO)])
			check(failures.is_empty(), "%s %s chains against every height/weight, both facings, 60/75/90 px %s" % [id, rarity, failures])


func chain_hits(sim: MatchSim) -> PackedStringArray:
	var hits := PackedStringArray()
	for t in 150:
		go(sim, C.IN_LIGHT if t % 4 == 0 and hits.size() < 3 else 0)
		if has_event(sim, C.Ev.HIT, 1):
			hits.append(sim.move_def(0).get("id", ""))
			if hits.size() == 3:
				break
	return hits


func mixed_rarity_combos() -> void:
	var tiers: PackedStringArray = content.rarity_ids()
	for id: String in EXPANSION:
		var failures := PackedStringArray()
		for pair: Array in [[tiers[0], tiers[-1]], [tiers[-1], tiers[0]]]:
			for target: String in content.character_ids():
				var cfg := {"seed": 7, "arena": "rooftop", "stocks": 3, "time": 0, "weapons": false,
					"players": [{"char": id, "rarity": pair[0]}, {"char": target, "rarity": pair[1]}]}
				var sim := MatchSim.new()
				sim.setup(cfg, content.loadouts_for(cfg), content.arena("rooftop"))
				while sim.S[C.H.PHASE] == C.Ph.COUNTDOWN:
					go(sim, 0)
				var ready := sim.save_state()
				for facing: int in [-1, 1]:
					sim.load_state(ready)
					place(sim, 0, 0, facing)
					place(sim, 1, 75 * facing, -facing)
					var hits := chain_hits(sim)
					if hits != PackedStringArray(["light1", "light2", "light3"]) or g(sim, 0, C.F.MAX_COMBO) != 3:
						failures.append("%s/%s vs %s facing %d: %s combo=%d" % [pair[0], pair[1], target, facing, hits, g(sim, 0, C.F.MAX_COMBO)])
		check(failures.is_empty(), "%s chains across the weakest/strongest rarity mismatch against every body %s" % [id, failures])


func short_targets() -> void:
	for target: String in ["mason", "nolan", "kyle"]:
		for facing: int in [-1, 1]:
			var sim := duel("jonathan", 75, "standard", target, facing)
			go(sim, 0, C.IN_DOWN)
			go(sim, C.IN_LIGHT, C.IN_DOWN)
			go(sim, 0, C.IN_DOWN, 28)
			check(g(sim, 1, C.F.DAMAGE) > 0, "Jonathan's downward backfist hits crouching %s facing %d" % [target, facing])


func expansion_counters() -> void:
	for id: String in ["nolan", "mason", "owen"]:
		for facing: int in [-1, 1]:
			var sim := duel(id, 60, "standard", "noel", facing)
			go(sim, C.IN_DOWN | C.IN_SPECIAL, C.IN_LIGHT)
			var countered := has_event(sim, C.Ev.COUNTER, 0)
			for t in 90:
				go(sim, 0)
				countered = countered or has_event(sim, C.Ev.COUNTER, 0)
			check(countered and g(sim, 0, C.F.DAMAGE) == 0 and g(sim, 1, C.F.DAMAGE) > 0, "%s counters then retaliates facing %d" % [id, facing])
			sim = duel(id, 60, "standard", "noel", facing)
			go(sim, C.IN_DOWN | C.IN_SPECIAL)
			go(sim, 0, 0, 100)
			check(g(sim, 1, C.F.DAMAGE) == 0, "%s counter never deals untriggered damage facing %d" % [id, facing])


func double_contacts() -> void:
	for id: String in ["nolan", "owen"]:
		for target: String in content.character_ids():
			var sim := duel(id, 60, "standard", target)
			go(sim, C.IN_SPECIAL)
			go(sim, 0, 0, 100)
			check(g(sim, 0, C.F.MAX_COMBO) == 2, "%s neutral special links its two contacts on %s" % [id, target])


func evasive_choices() -> void:
	for id: String in ["nolan", "mason"]:
		var sim := duel(id, 500)
		go(sim, C.IN_RIGHT | C.IN_SPECIAL)
		var window := int(sim.move_def(0)["cancel"]["from"])
		go(sim, 0, 0, window - 1)
		check(g(sim, 0, C.F.X) > 0 if id == "nolan" else g(sim, 0, C.F.X) < 0, "%s has its intended evasive direction" % id)
		go(sim, C.IN_LIGHT)
		check(sim.move_def(0).get("id") == "light1", "%s can choose a jab after its evasive step" % id)
		check(g(sim, 1, C.F.DAMAGE) == 0, "%s movement special has no damaging contact" % id)


func expansion_recovery() -> void:
	for id: String in EXPANSION:
		var sim := duel(id, 500)
		air(sim, 0, -450, -120) # clear of the platforms, so nobody lands early
		go(sim, C.IN_UP | C.IN_SPECIAL)
		var highest := g(sim, 0, C.F.Y)
		var helpless := false
		for t in 100:
			go(sim, 0)
			highest = mini(highest, g(sim, 0, C.F.Y))
			helpless = helpless or g(sim, 0, C.F.STATE) == C.St.HELPLESS
		check(highest < -250 * C.SUB and helpless, "%s recovery rises meaningfully and commits to helpless fall" % id)


func axe_contacts() -> void:
	# A sweeping arc and the ground impact share a hit group: one victim, one hit.
	for target: String in content.character_ids():
		var sim := duel("jonathan", 85, "standard", target)
		go(sim, C.IN_DOWN | C.IN_SPECIAL)
		var hits := 0
		for t in 110:
			go(sim, 0)
			if has_event(sim, C.Ev.HIT, 1):
				hits += 1
		check(hits == 1, "Jonathan's descending axe hits %s once across descent and impact" % target)
