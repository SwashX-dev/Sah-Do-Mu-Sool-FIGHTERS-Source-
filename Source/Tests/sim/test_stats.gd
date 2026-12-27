extends "res://Tests/sim/sim_test.gd"
@warning_ignore_start("integer_division")
## Every stat changes gameplay, six stars stand out, rarities are monotone and keep each character's identity.

func variant(changes: Dictionary) -> Dictionary:
	var ch: Dictionary = content.character("noel").duplicate(true)
	for k: String in changes:
		if k == "height_cm":
			ch["height_cm"] = changes[k]
		else:
			ch["stats"][k] = changes[k]
	return Loadout.compile(ch, content.rarity("standard"), content.damping, content.curves, false)


func duel(a: Dictionary, b: Dictionary) -> MatchSim:
	var sim := MatchSim.new()
	var l: Array[Dictionary] = [a, b]
	sim.setup({"seed": 1, "stocks": 3, "time": 0, "players": []}, l, content.arena("rooftop"))
	while sim.S[C.H.PHASE] == C.Ph.COUNTDOWN:
		go(sim, 0)
	place(sim, 0, 0, 1)
	place(sim, 1, 60, -1)
	return sim


func run_distance(l: Dictionary, ticks: int) -> int:
	var sim := duel(l, variant({}))
	place(sim, 0, -680, 1)
	place(sim, 1, 690, -1)
	go(sim, C.IN_RIGHT, 0, ticks)
	return g(sim, 0, C.F.X) / 256 + 680


func jump_height(l: Dictionary) -> int:
	var sim := duel(l, variant({}))
	place(sim, 1, 690, -1)
	place(sim, 0, -600, 1)
	var low := 0
	for t in 60:
		go(sim, C.IN_JUMP)
		low = mini(low, g(sim, 0, C.F.Y))
	return -low / 256


## Plays one move from fighter 0 on fighter 1. Returns [damage, launch speed sub/tick, stamina left of victim, hit tick].
func strike(a: Dictionary, b: Dictionary, move: String, gap: int = 60, block: bool = false, dmg: int = 500) -> Array:
	var sim := duel(a, b)
	place(sim, 1, gap, -1, dmg)
	if block:
		go(sim, 0, C.IN_BLOCK, 8)
		place(sim, 1, gap, -1, dmg)
	sim._start_move(0, C.H.SIZE, a["move_index"][move])
	for t in 90:
		go(sim, 0, C.IN_BLOCK if block else 0)
		for e: Array in sim.events:
			if e[0] == C.Ev.HIT:
				var kx := g(sim, 1, C.F.KBX)
				var ky := g(sim, 1, C.F.KBY)
				return [g(sim, 1, C.F.DAMAGE) - dmg, absi(kx) + absi(ky), g(sim, 1, C.F.STAMINA), t]
			if e[0] == C.Ev.BLOCKED:
				return [0, 0, g(sim, 1, C.F.STAMINA), t]
	return [0, 0, 1000, -1]


func rises(values: Array, what: String, sign_: int = 1) -> void:
	var ok := true
	for k in range(1, values.size()):
		if (int(values[k]) - int(values[k - 1])) * sign_ <= 0:
			ok = false
	var step := absi(int(values[5]) - int(values[4]))
	var normal := absi(int(values[4]) - int(values[0])) / 4
	check(ok, "%s: %s" % [what, values])
	check(step * 10 >= normal * 14, "%s: the sixth star is a bigger step (%d vs %d average)" % [what, step, normal])


func run() -> void:
	var plain := variant({})
	var v := {}
	for s: String in Loadout.STATS:
		v[s] = []
		for star in range(1, 7):
			v[s].append(variant({s: star}))
	rises(v["speed"].map(func(l: Dictionary) -> int: return run_distance(l, 60)), "speed: px run in 60 ticks")
	rises(v["power"].map(func(l: Dictionary) -> int: return strike(l, plain, "heavy_side")[0]), "power: heavy damage")
	rises(v["jump"].map(jump_height), "jump: height px")
	rises(v["weight"].map(func(l: Dictionary) -> int: return strike(plain, l, "heavy_side")[1]), "weight: launch speed taken", -1)
	rises(v["defense"].map(func(l: Dictionary) -> int: return strike(plain, l, "heavy_side")[0]), "defense: damage taken", -1)
	rises(v["knockback"].map(func(l: Dictionary) -> int: return strike(l, plain, "heavy_side")[1]), "knockback: launch speed dealt")
	rises(v["attack_speed"].map(func(l: Dictionary) -> int: return l["moves"][l["move_index"]["heavy_side"]]["total"]), "attack speed: heavy length", -1)
	rises(v["stamina"].map(func(l: Dictionary) -> int: return strike(plain, l, "heavy_side", 60, true)[2]), "stamina: left after a blocked heavy")
	rises(v["agility"].map(func(l: Dictionary) -> int: return l["accel"]), "agility: acceleration")
	rises(v["reach"].map(func(l: Dictionary) -> int: return int(l["moves"][6]["hits"][0]["box"][0]) + int(l["moves"][6]["hits"][0]["box"][2])), "reach: heavy tip px")
	var rec: Array = v["recovery"].map(func(l: Dictionary) -> int: return -int(l["moves"][l["move_index"]["special_u"]]["motion"][1]["vy"]))
	rises(rec, "recovery: rising speed")
	check(run_distance(v["agility"][5], 12) > run_distance(v["agility"][0], 12), "agility: faster start in play")
	var tall := variant({"height_cm": 200})
	var short := variant({"height_cm": 150})
	check(tall["hurt"]["stand"][0][1] < short["hurt"]["stand"][0][1] and tall["height"] > short["height"], "height: hurtboxes follow body height (%s, %s)" % [tall["hurt"]["stand"][0], short["hurt"]["stand"][0]])
	check(strike(plain, tall, "light_up", 60)[3] >= 0 and strike(tall, plain, "heavy_side", 122)[3] >= 0 and strike(short, plain, "heavy_side", 122)[3] < 0, "height: taller bodies hit from further away")

	# Identity
	var ids: PackedStringArray = content.character_ids()
	var kyle: Dictionary = content.loadout("kyle", "standard", false)
	var kaden: Dictionary = content.loadout("kaden", "standard", false)
	var isaiah: Dictionary = content.loadout("isaiah", "standard", false)
	check(isaiah.stars.knockback == 6, "Isaiah has six-star knockback")
	for id in ids:
		var l: Dictionary = content.loadout(id, "standard", false)
		if id != "isaiah":
			check(l.launch_pct < isaiah.launch_pct, "Isaiah has higher base knockback than %s" % id)
		if id != "kyle":
			check(l["rate_pct"] < kyle["rate_pct"], "Kyle attacks faster than %s (%d vs %d)" % [id, kyle["rate_pct"], l["rate_pct"]])
		if id != "kaden":
			check(l["jump_height"] < kaden["jump_height"], "Kaden jumps higher than %s (%d vs %d)" % [id, kaden["jump_height"], l["jump_height"]])
	check(kaden["moves"][0]["hits"][0]["box"][2] > kyle["moves"][0]["hits"][0]["box"][2] + 20, "Kaden's first strike reaches further than Kyle's")

	# Rarity
	var up: PackedStringArray = ["walk", "run", "sprint", "accel", "friction", "air_speed", "air_accel", "jump_height", "jump_v", "djump_v", "mass", "damage_pct", "launch_pct", "rate_pct", "reach_pct", "special_pct", "regen", "airdodge_v", "ledge_invuln"]
	var down: PackedStringArray = ["taken_pct", "guard_pct", "cost_pct", "block_drain", "block_hit_pct", "sprint_drain", "roll_cost", "cooldown_pct"]
	var fixed: PackedStringArray = ["height", "half_w", "gravity", "fall", "jumps", "jumpsquat", "roll_ticks", "land_lag"]
	for id in ids:
		var bad := PackedStringArray()
		var prev := {}
		for r: String in content.rarity_ids():
			var l: Dictionary = content.loadout(id, r, false)
			if not prev.is_empty():
				for k in up:
					if l[k] < prev[k]: bad.append("%s %s" % [r, k])
				for k in down:
					if l[k] > prev[k]: bad.append("%s %s" % [r, k])
				for k in fixed:
					if l[k] != prev[k]: bad.append("%s %s" % [r, k])
				if l["hurt"] != prev["hurt"]: bad.append("%s hurt" % r)
				for m in (l["moves"] as Array).size():
					if l["moves"][m]["cooldown"] > prev["moves"][m]["cooldown"] or l["moves"][m]["stamina"] > prev["moves"][m]["stamina"] or l["moves"][m]["total"] > prev["moves"][m]["total"]:
						bad.append("%s move %d" % [r, m])
			prev = l
		check(bad.is_empty(), "%s: every rarity step is neutral or better %s" % [id, bad])
		var lo: Dictionary = content.loadout(id, "cursed", false)
		var mid: Dictionary = content.loadout(id, "standard", false)
		var hi: Dictionary = content.loadout(id, "mythical", false)
		check(lo["damage_pct"] < mid["damage_pct"] and mid["damage_pct"] < hi["damage_pct"] and lo["run"] < mid["run"] and mid["run"] < hi["run"],
			"%s: cursed / standard / mythical damage %d/%d/%d run %d/%d/%d jump %d/%d/%d rate %d/%d/%d mass %d/%d/%d" % [id, lo["damage_pct"], mid["damage_pct"], hi["damage_pct"], lo["run"], mid["run"], hi["run"], lo["jump_height"], mid["jump_height"], hi["jump_height"], lo["rate_pct"], mid["rate_pct"], hi["rate_pct"], lo["mass"], mid["mass"], hi["mass"]])
		var usable := true
		for m: Dictionary in lo["moves"]:
			if m["stamina"] > 400 or m["cooldown"] > 150 or m["total"] < 6:
				usable = false
			for h: Dictionary in m["hits"]:
				if h["to"] < h["from"] or h["from"] < 2:
					usable = false
		for m: Dictionary in hi["moves"]:
			for h: Dictionary in m["hits"]:
				if h["to"] < h["from"] or h["from"] < 2:
					usable = false
		check(usable, "%s: all moves stay usable from cursed to mythical" % id)
		check(content.loadout(id, "mythical", true)["p"] == content.loadout(id, "standard", false)["p"] and content.loadout(id, "cursed", true)["moves"] == mid["moves"], "%s: balanced ignores rarity" % id)
	for r: String in content.rarity_ids():
		var kr: Dictionary = content.loadout("kyle", r, false)
		var ar: Dictionary = content.loadout("kaden", r, false)
		var ok := true
		for id in ids:
			var l: Dictionary = content.loadout(id, r, false)
			if id != "kyle" and (l["run"] >= kr["run"] or l["rate_pct"] >= kr["rate_pct"]): ok = false
			if id != "kaden" and l["jump_height"] >= ar["jump_height"]: ok = false
		check(ok, "%s: nobody out-speeds Kyle or out-jumps Kaden" % r)
	check(content.loadout("noel", "mythical", false)["jump_height"] < content.loadout("kaden", "cursed", false)["jump_height"] and content.loadout("kyle", "mythical", false)["jump_height"] < content.loadout("kaden", "cursed", false)["jump_height"], "even a cursed Kaden out-jumps mythical rivals")
	check(content.loadout("kaden", "mythical", false)["rate_pct"] < content.loadout("kyle", "cursed", false)["rate_pct"], "even a cursed Kyle attacks faster than a mythical Kaden")
	var total := 0.0
	for r: String in content.rarity_ids():
		total += content.rarity(r)["chance"]
	check(absf(total - 100.0) < 0.001, "drop chances add up to %.1f" % total)

	# Content
	var again: Node = ContentScript.new()
	check(content.content_hash().length() == 16 and content.content_hash() == again.content_hash(), "content hash is stable (%s)" % content.content_hash())
	again.free()
	var broken: Dictionary = content.character("noel").duplicate(true)
	broken["stats"]["speed"] = 9
	broken["moves"].erase("air_d")
	broken["moves"]["light1"]["hits"][0].erase("angle")
	var errs: PackedStringArray = content.validate_character(broken)
	check(errs.size() == 3, "validation names each problem: %s" % [errs])
	packed()


## Discovery has to work from inside a PCK, the way an exported game sees it. Also proves that a new directory is enough.
func packed() -> void:
	var path := "user://sim_content_test.pck"
	var tmp := "user://sim_content_test.json"
	var zed: Dictionary = content.character("noel").duplicate(true)
	zed["id"] = "zed"
	zed["name"] = "Zed"
	zed["order"] = 50
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	f.store_string(JSON.stringify(zed))
	f.close()
	var pack := PCKPacker.new()
	pack.pck_start(path)
	var expected: PackedStringArray = content.character_ids().duplicate()
	for id in expected:
		var source: String = content.character_dir(id) + "/character.json"
		pack.add_file(source, source)
	expected.append("zed")
	pack.add_file("res://Characters/Zed/character.json", tmp)
	pack.flush()
	var before: String = content.content_hash()
	check(ProjectSettings.load_resource_pack(path), "test pack loads")
	content.reload()
	check(content.character_ids() == expected and content.errors.is_empty(), "characters are found inside a pack %s" % [content.character_ids()])
	check(not (content.loadout("zed", "rare", false) as Dictionary).is_empty() and content.content_hash() != before, "a new character directory works without code and changes the content hash")
	DirAccess.remove_absolute(tmp)
	DirAccess.remove_absolute(path)
