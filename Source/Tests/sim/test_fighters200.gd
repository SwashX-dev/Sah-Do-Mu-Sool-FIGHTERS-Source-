extends "res://Tests/sim/sim_test.gd"
## The five Legacy 2.0 kits, played through ordinary inputs: identity, chains, counters, movement and balance limits.

const NEW: PackedStringArray = ["jovanni", "natalie", "annemarie", "younggeorge", "mastergeorge"]
const FULL_CHAIN: PackedStringArray = ["light1", "light2", "light3"]
## Catalog drawing that shows each strike. Specials list one drawing per hit group.
const CONTACT := {"light3": [2], "heavy_side": [2], "heavy_up": [2], "heavy_down": [2], "special_u": [2], "special_d": [3],
	"throw_f": [2], "throw_b": [2], "throw_u": [2], "throw_d": [2]}
const CONTACT_SPECIAL := {
	"jovanni": {"special_n": [1, 3]}, "natalie": {"special_n": [2], "special_s": [3]}, "annemarie": {"special_n": [1, 2, 3]},
	"younggeorge": {"special_n": [1, 3], "special_s": [3]}, "mastergeorge": {"special_n": [2]}}
const PROFILE := {
	"jovanni": ["Jovanni", "SWAT Instructor", "Flashstep", [5, 4, 5, 6, 3, 4, 4, 5, 4, 4, 5]],
	"natalie": ["Natalie", "High Honor SWAT Instructor", "High Honor", [5, 5, 4, 5, 3, 5, 5, 5, 4, 5, 5]],
	"annemarie": ["Anne Marie", "SWAT Instructor", "Twin Tempest", [4, 4, 4, 5, 3, 5, 5, 5, 4, 5, 5]],
	"younggeorge": ["Young George", "SWAT Instructor", "Rising Master", [4, 6, 4, 4, 4, 4, 3, 4, 4, 5, 4]],
	"mastergeorge": ["Master George", "Grandmaster", "Absolute Authority", [6, 7, 6, 6, 6, 6, 6, 6, 6, 6, 6]]}


## Pass sections to run only those: identity data frames chains mixed specials counters steps limits
func run() -> void:
	var only := OS.get_cmdline_user_args()
	for part: Array in [["identity", identity], ["data", move_data], ["frames", contact_frames], ["chains", chains], ["mixed", mixed_chains],
			["specials", special_contacts], ["counters", counters], ["steps", steps], ["recovery", recovery], ["limits", limits]]:
		if only.is_empty() or only.has(part[0]):
			(part[1] as Callable).call()


func tiers(id: String) -> PackedStringArray:
	return content.rarities_for(id)


func duel(id: String, gap: int, rarity: String = "standard", target: String = "noel", facing: int = 1) -> MatchSim:
	var sim := make([id, target], {"arena": "rooftop", "rarity": rarity, "weapons": false})
	place(sim, 0, 0, facing)
	place(sim, 1, gap * facing, -facing)
	return sim


func total(id: String) -> int:
	var sum := 0
	for stat: String in Loadout.STATS:
		sum += int(content.character(id)["stats"][stat])
	return sum


func identity() -> void:
	var ids: PackedStringArray = content.character_ids()
	check(ids.size() == 15 and ids.slice(10) == NEW, "the roster has fifteen fighters, the new five last and in order %s" % [ids])
	for id: String in NEW:
		var ch: Dictionary = content.character(id)
		check(not ch.is_empty(), "%s loads" % id)
		if ch.is_empty():
			continue
		var want: Array = PROFILE[id]
		check(ch["name"] == want[0] and ch["rank"] == want[1] and ch["ultimate"] == want[2], "%s has the exact name, rank and ultimate" % id)
		var stats: Array = []
		for stat: String in Loadout.STATS:
			stats.append(int(ch["stats"][stat]))
		check(stats == want[3], "%s has the exact stats %s" % [id, stats])
		check(ch["height_cm"] == ch["authored_cm"], "%s is authored at the real height" % id)
		var top := 0
		for box: Array in ch["hurtboxes"]["stand"]:
			top = mini(top, int(box[1]))
		check(top == -int(ch["height_cm"]), "%s has a hurtbox as tall as the body" % id)
	var h := func(id: String) -> int: return int(content.character(id)["height_cm"])
	check(absi(h.call("natalie") - h.call("kaden")) <= 2 and absi(h.call("annemarie") - h.call("isaiah")) <= 2, "Natalie matches Kaden's height and Anne Marie matches Isaiah's")
	for id: String in ["younggeorge", "mastergeorge"]:
		check(h.call(id) >= 195 and h.call(id) <= 203, "%s stands between 6'5\" and 6'8\"" % id)
	check(total("natalie") > total("jovanni") and total("annemarie") == total("jovanni"), "Natalie outranks Jovanni, Anne Marie equals him")
	check(total("jovanni") > total("jonathan") and total("kaden") == total("jovanni") + 1
		and total("kaden") < total("natalie"), "Kaden's revised profile edges Jovanni by a star and stays below Natalie")
	var sevens := PackedStringArray()
	for id: String in ids:
		for stat: String in Loadout.STATS:
			if int(content.character(id)["stats"][stat]) > 6:
				sevens.append(id + "." + stat)
	check(sevens == PackedStringArray(["mastergeorge.power"]), "the only seven-star stat is Master George's power %s" % [sevens])
	var seven: int = content.loadout("mastergeorge", "grandmaster", true)["damage_pct"]
	check(seven > int(content.loadout("younggeorge", "standard", true)["damage_pct"]), "seven stars hit harder than six in a compiled loadout (%d%%)" % seven)


func move_data() -> void:
	var catalog: Dictionary = content.read_json("res://Animations/catalog.json")
	var seen := {}
	for id: String in content.character_ids():
		if not id in NEW:
			seen[id] = content.character(id)["moves"]
	for id: String in NEW:
		var ch: Dictionary = content.character(id)
		var bad := PackedStringArray()
		var names := {}
		check(ch["moves"].size() == Loadout.MOVE_IDS.size(), "%s has every move and no spare" % id)
		for move_id: String in Loadout.MOVE_IDS:
			var m: Dictionary = ch["moves"][move_id]
			names[m["name"]] = true
			if not catalog.has(m["anim"]):
				bad.append(move_id + " animation")
				continue
			for key: Array in m["keys"]:
				if int(key[1]) < 0 or int(key[1]) >= int(catalog[m["anim"]]["frames"]):
					bad.append(move_id + " frame")
			for other: String in seen:
				if content.canonical(m) == content.canonical(seen[other][move_id]) or m["name"] == seen[other][move_id]["name"]:
					bad.append("%s same as %s" % [move_id, other])
		seen[id] = ch["moves"]
		for preferred: String in ch["ai"]["prefer"]:
			if not ch["moves"].has(preferred):
				bad.append("ai " + preferred)
		check(bad.is_empty() and names.size() == Loadout.MOVE_IDS.size(), "%s has 23 techniques of its own on valid frames %s" % [id, bad])
		for rarity: String in tiers(id):
			var l: Dictionary = content.loadout(id, rarity, false)
			var late := PackedStringArray()
			for move_id: String in Loadout.MOVE_IDS:
				var m: Dictionary = l["moves"][l["move_index"][move_id]]
				var limit: int = int(m["extra"].get("branch", {}).get("total", m["total"]))
				if int(m["iasa"]) > int(m["total"]):
					late.append(move_id + " iasa")
				for key: Array in m["keys"]:
					if int(key[0]) >= limit:
						late.append(move_id + " key")
				for hit: Dictionary in m["hits"]:
					if int(hit["from"]) > int(hit["to"]) or int(hit["to"]) >= limit:
						late.append(move_id + " hit")
			check(late.is_empty(), "%s %s keeps every move inside its timeline %s" % [id, rarity, late])


## Every active tick of every attack, specials and throws included, shows the drawing that lands it.
func contact_frames() -> void:
	for id: String in NEW:
		for rarity: String in [tiers(id)[0], tiers(id)[-1]]:
			var l: Dictionary = content.loadout(id, rarity, false)
			var bad := PackedStringArray()
			for move_id: String in Loadout.MOVE_IDS:
				var m: Dictionary = l["moves"][l["move_index"][move_id]]
				var want: Array = CONTACT_SPECIAL[id].get(move_id, CONTACT.get(move_id, [1]))
				for hit: Dictionary in m["hits"]:
					for t in range(hit["from"], int(hit["to"]) + 1):
						var shown := 0
						for key: Array in m["keys"]:
							if t >= key[0]:
								shown = key[1]
						if shown != want[mini(hit["group"], want.size() - 1)]:
							bad.append("%s tick %d shows %d" % [move_id, t, shown])
			check(bad.is_empty(), "%s %s shows the strike on every active tick %s" % [id, rarity, bad])


func chain_hits(sim: MatchSim) -> PackedStringArray:
	var hits := PackedStringArray()
	for t in 150:
		go(sim, C.IN_LIGHT if t % 4 == 0 and hits.size() < 3 else 0)
		if has_event(sim, C.Ev.HIT, 1):
			hits.append(sim.move_def(0).get("id", ""))
			if hits.size() == 3:
				break
	return hits


func chains() -> void:
	for id: String in NEW:
		for rarity: String in tiers(id):
			var bad := PackedStringArray()
			for target: String in content.character_ids():
				var sim := duel(id, 75, rarity, target)
				var ready := sim.save_state()
				for facing: int in [-1, 1]:
					for gap: int in [60, 75, 90]:
						sim.load_state(ready)
						place(sim, 0, 0, facing)
						place(sim, 1, gap * facing, -facing)
						var hits := chain_hits(sim)
						if hits != FULL_CHAIN or g(sim, 0, C.F.MAX_COMBO) != 3:
							bad.append("%s %d/%d %s" % [target, facing, gap, hits])
			check(bad.is_empty(), "%s %s chains against every body, both ways, from 60, 75 and 90 px %s" % [id, rarity, bad])


## Weakest against strongest, and the reverse.
func mixed_chains() -> void:
	var ends: PackedStringArray = content.rarity_ids()
	for id: String in NEW:
		var bad := PackedStringArray()
		for pair: Array in [[ends[0], ends[-1]], [ends[-1], ends[0]]]:
			for target: String in content.character_ids():
				var cfg := {"seed": 7, "arena": "rooftop", "stocks": 3, "time": 0, "weapons": false,
					"players": [{"char": id, "rarity": pair[0]}, {"char": target, "rarity": pair[1]}]}
				var sim := MatchSim.new()
				sim.setup(cfg, content.loadouts_for(cfg), content.arena("rooftop"))
				while sim.S[C.H.PHASE] == C.Ph.COUNTDOWN:
					go(sim, 0)
				place(sim, 0, 0, 1)
				place(sim, 1, 75, -1)
				var hits := chain_hits(sim)
				if hits != FULL_CHAIN or g(sim, 0, C.F.MAX_COMBO) != 3:
					bad.append("%s/%s %s %s" % [pair[0], pair[1], target, hits])
		check(bad.is_empty(), "%s chains across the widest rarity gap %s" % [id, bad])


func special_contacts() -> void:
	for row: Array in [["jovanni", 2], ["annemarie", 3], ["younggeorge", 2], ["natalie", 1], ["mastergeorge", 1]]:
		var bad := PackedStringArray()
		for target: String in content.character_ids():
			var sim := duel(row[0], 60, "standard", target)
			go(sim, C.IN_SPECIAL)
			go(sim, 0, 0, 100)
			if g(sim, 0, C.F.HITS) != row[1] or g(sim, 0, C.F.MAX_COMBO) != row[1]:
				bad.append("%s %d/%d" % [target, g(sim, 0, C.F.HITS), g(sim, 0, C.F.MAX_COMBO)])
		check(bad.is_empty(), "%s neutral special links %d contact(s) on every body %s" % [row[0], row[1], bad])
	for id: String in ["natalie", "younggeorge"]:
		var sim := duel(id, 120)
		go(sim, C.IN_RIGHT | C.IN_SPECIAL)
		go(sim, 0, 0, 60)
		check(g(sim, 1, C.F.DAMAGE) > 0, "%s side special closes 120 px and connects" % id)
	for id: String in content.character_ids():
		var sim := duel(id, 85)
		go(sim, C.IN_HEAVY)
		go(sim, 0, 0, 45)
		if id in NEW:
			check(g(sim, 1, C.F.DAMAGE) > 0, "%s side heavy lands at 85 px" % id)


func counters() -> void:
	for id: String in NEW:
		for facing: int in [-1, 1]:
			var sim := duel(id, 60, "standard", "noel", facing)
			go(sim, C.IN_DOWN | C.IN_SPECIAL, C.IN_LIGHT)
			var countered := has_event(sim, C.Ev.COUNTER, 0)
			for t in 90:
				go(sim, 0)
				countered = countered or has_event(sim, C.Ev.COUNTER, 0)
			check(countered and g(sim, 0, C.F.DAMAGE) == 0 and g(sim, 1, C.F.DAMAGE) > 0, "%s turns a jab aside and answers, facing %d" % [id, facing])
			sim = duel(id, 60, "standard", "noel", facing)
			go(sim, C.IN_DOWN | C.IN_SPECIAL)
			go(sim, 0, 0, 100)
			check(g(sim, 1, C.F.DAMAGE) == 0, "%s counter never strikes first, facing %d" % [id, facing])
		var sim := duel(id, 60)
		go(sim, C.IN_DOWN | C.IN_SPECIAL)
		var window: Array = sim.move_def(0)["counter"]
		go(sim, 0, 0, int(window[1]) + 1)
		var punished := false
		for t in 30:
			go(sim, 0, C.IN_LIGHT if t == 0 else 0)
			punished = punished or has_event(sim, C.Ev.HIT, 0)
		check(punished, "%s can be hit after a counter that caught nothing" % id)


func steps() -> void:
	for id: String in ["jovanni", "annemarie", "mastergeorge"]:
		var sim := duel(id, 500)
		go(sim, C.IN_RIGHT | C.IN_SPECIAL)
		var from := int(sim.move_def(0)["cancel"]["from"])
		go(sim, 0, 0, from - 1)
		check(g(sim, 0, C.F.X) > 40 * C.SUB, "%s covers ground with the evasive step (%d px)" % [id, g(sim, 0, C.F.X) / C.SUB])
		go(sim, C.IN_LIGHT)
		check(sim.move_def(0).get("id") == "light1" and g(sim, 1, C.F.DAMAGE) == 0, "%s can jab out of a step that never hits" % id)
	var sim := duel("jovanni", 500)
	air(sim, 0, -450, -200)
	go(sim, C.IN_RIGHT | C.IN_SPECIAL)
	go(sim, 0, 0, int(sim.move_def(0)["cancel"]["from"]) - 1)
	go(sim, C.IN_LIGHT)
	check(str(sim.move_def(0).get("id")).begins_with("air_") and g(sim, 0, C.F.GROUNDED) == 0, "Jovanni can strike out of an airborne step")
	# Six-star jump: one leap reaches the high dojo platform. Five stars and below need two.
	for id: String in NEW:
		var leap := make([id, "noel"], {"arena": "dojo"})
		place(leap, 0, 0, 1)
		var reached := false
		for t in 90:
			go(leap, C.IN_JUMP)
			reached = reached or (g(leap, 0, C.F.GROUNDED) == 1 and g(leap, 0, C.F.Y) == -345 * C.SUB)
		check(reached == (id == "mastergeorge"), "%s %s the high dojo platform in one jump" % [id, "reaches" if reached else "does not reach"])


func recovery() -> void:
	for id: String in NEW:
		var sim := duel(id, 500)
		air(sim, 0, -450, -120)
		go(sim, C.IN_UP | C.IN_SPECIAL)
		var highest := g(sim, 0, C.F.Y)
		var helpless := false
		for t in 110:
			go(sim, 0)
			highest = mini(highest, g(sim, 0, C.F.Y))
			helpless = helpless or g(sim, 0, C.F.STATE) == C.St.HELPLESS
		check(highest < -250 * C.SUB and helpless, "%s recovery climbs to %d px and commits to a helpless fall" % [id, -highest / C.SUB])


## Master George wins through his stars. Creator fighters can borrow any moveset, so the authored
## moves of all five stay inside the range the original ten already use.
func limits() -> void:
	var most := {}
	for id: String in content.character_ids():
		if id in NEW:
			continue
		for key: String in ["damage", "launch", "pace"]:
			most[key] = maxf(float(most.get(key, 0.0)), measure(id)[key])
	for id: String in NEW:
		var own := measure(id)
		check(own["damage"] <= most["damage"] and own["launch"] <= most["launch"] and own["pace"] <= most["pace"] * 1.05,
			"%s has ordinary authored moves: hit %.0f of %.0f, launch %.0f of %.0f, pace %.2f of %.2f" % [
			id, own["damage"], most["damage"], own["launch"], most["launch"], own["pace"], most["pace"]])


func measure(id: String) -> Dictionary:
	var out := {"damage": 0.0, "launch": 0.0, "pace": 0.0}
	for move_id: String in Loadout.MOVE_IDS:
		var m: Dictionary = content.character(id)["moves"][move_id]
		if move_id == "grab" or move_id.begins_with("throw_") or m["hits"].is_empty():
			continue
		var groups := {}
		for hit: Dictionary in m["hits"]:
			var group := int(hit.get("group", 0))
			groups[group] = maxf(float(groups.get(group, 0.0)), hit["dmg"])
			out["launch"] = maxf(out["launch"], float(hit["base_kb"]) + float(hit["growth"]))
		var dealt := 0.0
		for group: int in groups:
			dealt += groups[group]
			out["damage"] = maxf(out["damage"], groups[group])
		if not m.has("counter"):
			out["pace"] += dealt / (float(m["total"]) if m.get("extra", {}).has("branch") else float(m["iasa"]))
	return out
