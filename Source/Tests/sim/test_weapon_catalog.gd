extends "res://Tests/sim/sim_test.gd"
@warning_ignore_start("integer_division")
## The 2.0 catalog: defaults, specialties, both bows, the seventh star and the
## fields the renderer reads. Contact and combos are in test_weapon_moves.gd.

const DEFAULTS := {"kyle": "extended_bamboo", "kaden": "dual_swords", "noel": "training_staff", "gavin": "bamboo_staff",
	"isaiah": "bamboo_staff", "logan": "bamboo_staff", "nolan": "bamboo_staff", "mason": "bamboo_staff", "owen": "bamboo_staff",
	"jonathan": "batons", "jovanni": "steel_sword", "natalie": "spear", "annemarie": "fans", "younggeorge": "training_cane", "mastergeorge": "cane"}
const CATALOG := ["bamboo_staff", "extended_bamboo", "training_staff", "dual_swords", "wood_staff", "batons", "reinforced", "practice_sword",
	"steel_sword", "spear", "fans", "training_cane", "cane", "short_bow", "longbow"]
const NEW_KINDS := ["steel_sword", "spear", "fans", "training_cane", "cane", "short_bow", "longbow"]


func run() -> void:
	catalog()
	specialties()
	durability_order()
	unarmed_specialist()
	seventh_star()
	custom_builds()
	fans_and_hooks()
	bow_data()
	bow_play()


func arm(id: String, weapon: String, rarity: String = "standard") -> Dictionary:
	return content.loadout(id, rarity, false, {"weapon": weapon})


func weapon_move(l: Dictionary, id: String) -> Dictionary:
	return l.moves[l.move_index["weapon_" + id]]


func catalog() -> void:
	check(content.character_ids().size() == 15, "fifteen fighters are present")
	var ids: Array = content.weapons.weapons.map(func(w: Dictionary) -> String: return w.id)
	check(ids == CATALOG, "the catalog holds exactly the fifteen weapons %s" % [ids])
	for w: Dictionary in content.weapons.weapons:
		check(w.shop, "%s can be bought" % w.id)
		check((w.kind == w.id) == (w.id in NEW_KINDS + ["dual_swords", "batons"]), "%s keeps its kind (%s)" % [w.id, w.kind])
	var names := {}
	for id: String in content.character_ids():
		var l: Dictionary = content.loadout(id, "standard", false)
		check(l.weapon.id == DEFAULTS[id] and not l.gear.has("weapon"), "%s starts with %s" % [id, l.weapon.id])
		for w: Dictionary in content.weapons.weapons:
			var carried := arm(id, w.id)
			if carried.weapon.id != w.id or carried.weapon.kind != w.kind or carried.gear.get("weapon", "") != w.id:
				check(false, "%s carries %s" % [id, w.id])
			var off: Dictionary = content.loadout(id, "standard", false, {"weapon": w.id}, false)
			if off.weapon.id != DEFAULTS[id] or off.gear.has("weapon") or off.moves != l.moves:
				check(false, "%s returns to the signature weapon without bonuses (%s)" % [id, w.id])
	# Every kit is its own: no two weapons share their set of attack names.
	for w: String in CATALOG:
		var titles := []
		for attack: String in Loadout.WeaponMoves.ATTACKS:
			titles.append(weapon_move(arm("natalie", w), attack).name)
		names[w] = "|".join(titles)
		check(titles.size() == 14 and not titles.has(""), "%s has fourteen named attacks" % w)
	var unique := {}
	for text: String in names.values():
		unique[text] = true
	check(unique.size() == CATALOG.size(), "every weapon has a kit of its own")


func specialties() -> void:
	var listed: Dictionary = content.weapons.specialties.fighters
	check(listed.size() == 15, "every fighter has a specialty")
	for id: String in content.character_ids():
		var wide := 0
		for w: String in CATALOG:
			var l := arm(id, w)
			var plain: Dictionary = content.weapons.duplicate(true)
			plain.specialties = {}
			var tier: Dictionary = content.rarity(content.rarities_for(id)[0] if id == "mastergeorge" else "standard")
			var base := Loadout.compile(content.character(id), tier, content.damping, content.curves, false, {"weapon": w}, true, plain, content.shop)
			wide += int(l.weapon.proficient)
			if not l.weapon.proficient:
				if l.duration != base.duration or weapon_move(l, "heavy_side").total != weapon_move(base, "heavy_side").total:
					check(false, "%s gets nothing from %s" % [id, w])
				continue
			var ratio: int = l.duration * 1000 / base.duration
			check(ratio == (1000 if id == "kyle" else 1050), "%s %s durability bonus is exact (%d)" % [id, w, ratio])
			var ours: Dictionary = weapon_move(l, "heavy_side")
			var theirs: Dictionary = weapon_move(base, "heavy_side")
			var quick := 0
			var usual := 0
			for attack: String in Loadout.WeaponMoves.ATTACKS:
				quick += int(weapon_move(l, attack).total)
				usual += int(weapon_move(base, attack).total)
			check(quick < usual and quick * 100 >= usual * 95, "%s handles %s slightly faster (%d vs %d ticks for the kit)" % [id, w, quick, usual])
			check(ours.extra.get("flourish", false) and not theirs.extra.get("flourish", false), "%s shows the %s flourish" % [id, w])
			for attack: String in Loadout.WeaponMoves.ATTACKS:
				var a: Dictionary = weapon_move(l, attack)
				var b: Dictionary = weapon_move(base, attack)
				for h in a.hits.size():
					if a.hits[h].dmg != b.hits[h].dmg or a.hits[h].base_kb != b.hits[h].base_kb or a.hits[h].box != b.hits[h].box:
						check(false, "%s %s %s keeps its damage, launch and reach" % [id, w, attack])
		var want: Array = listed[id].weapons
		check(wide == (15 if id == "mastergeorge" else want.size()), "%s specialises in %s (%d)" % [id, listed[id].name, wide])
		check(id == "isaiah" or content.loadout(id, "standard", false).weapon.proficient, "%s is proficient with the signature weapon" % id)
	var greedy: Dictionary = content.weapons.duplicate(true)
	greedy.specialties.rate_pct = 400
	greedy.specialties.duration_pct = 900
	var limited := Loadout.specialty_for("natalie", "spear", greedy)
	check(limited.rate_pct == 106 and limited.duration_pct == 110, "specialty numbers stay within their limits")


func durability_order() -> void:
	var shortest: int = content.loadout("kyle", "standard", false).duration
	var longest: int = content.loadout("kaden", "standard", false).duration
	var bad := []
	for id: String in content.character_ids():
		for w: String in [""] + CATALOG:
			var l := arm(id, w)
			var kyle: bool = id == "kyle" and l.weapon.id == "extended_bamboo"
			var kaden: bool = id == "kaden" and l.weapon.id == "dual_swords"
			if (l.duration <= shortest and not kyle) or (l.duration >= longest and not kaden):
				bad.append("%s %s %d" % [id, l.weapon.id, l.duration])
	check(bad.is_empty() and shortest == 2700 and longest == 3780, "Kyle's staff breaks first and Kaden's swords last, whoever carries what %s" % [bad])


func unarmed_specialist() -> void:
	var l: Dictionary = content.loadout("isaiah", "standard", false)
	var plain: Dictionary = content.weapons.duplicate(true)
	plain.specialties = {}
	var base := Loadout.compile(content.character("isaiah"), content.rarity("standard"), content.damping, content.curves, false, {}, true, plain)
	check(l.specialty.unarmed and not l.weapon.proficient, "Isaiah specialises in bare hands")
	check(l.moves[l.move_index.heavy_side].total < base.moves[base.move_index.heavy_side].total, "Isaiah strikes a little faster unarmed")
	var bad := []
	for i in l.moves.size():
		var id: String = l.moves[i].id
		for h in l.moves[i].hits.size():
			for key: String in ["dmg", "base_kb", "growth", "box"]:
				if l.moves[i].hits[h][key] != base.moves[i].hits[h][key]:
					bad.append(id)
		if not Loadout.WeaponMoves.ATTACKS.has(id) and l.moves[i] != base.moves[i]:
			bad.append(id)
	check(bad.is_empty() and l.p == base.p, "his launch, damage, specials, grabs and staff are unchanged %s" % [bad])
	for id: String in content.character_ids():
		if id not in ["isaiah", "mastergeorge"]:
			check(content.loadout(id, "standard", false).launch_pct < l.launch_pct, "Isaiah still launches harder than %s" % id)


func first_hit(attacker: Dictionary) -> int:
	var sim := MatchSim.new()
	var pair: Array[Dictionary] = [attacker, content.loadout("noel", "standard", false)]
	sim.setup({"seed": 1, "stocks": 3, "time": 0, "players": [], "weapons": false}, pair, content.arena("rooftop"))
	sim.S[C.H.PHASE] = C.Ph.FIGHT
	place(sim, 0, 0, 1)
	place(sim, 1, 70, -1)
	sim._start_move(0, C.H.SIZE, attacker.move_index.heavy_side)
	go(sim, 0, 0, 60)
	return g(sim, 1, C.F.DAMAGE)


func seventh_star() -> void:
	var master: Dictionary = content.loadout("mastergeorge", "standard", false)
	var level: Dictionary = content.loadout("mastergeorge", "standard", true)
	check(master.stars.power == 7 and level.damage_pct == 130, "Master George's power is a real seventh star (%d stars, %d%% before rarity)" % [master.stars.power, level.damage_pct])
	for stat: String in Loadout.STATS:
		check(stat == "power" or master.stars[stat] == 6, "Master George has six stars in %s" % stat)
	var six: Dictionary = content.character("mastergeorge").duplicate(true)
	six.stats.power = 6
	var lesser := Loadout.compile(six, content.rarity("grandmaster"), content.damping, content.curves, false, {}, true, content.weapons, content.shop)
	check(first_hit(master) > first_hit(lesser), "the seventh star deals more damage in play (%d vs %d)" % [first_hit(master), first_hit(lesser)])
	for tier: String in content.rarity_ids():
		if content.loadout("mastergeorge", tier, false).p != master.p or content.loadout("mastergeorge", tier, false).rarity != "grandmaster":
			check(false, "%s never applies to Master George" % tier)
	check(level.damage_pct > 112 and master.damage_pct >= level.damage_pct, "his seventh star survives balanced rules")
	for id: String in content.character_ids():
		var ch: Dictionary = content.character(id).duplicate(true)
		for stat: String in Loadout.STATS:
			ch.stats[stat] = 7
		var forced := Loadout.compile(ch, content.rarity("standard"), content.damping, content.curves, false, {}, true, content.weapons, content.shop)
		var sevens := 0
		for stat: String in Loadout.STATS:
			sevens += int(forced.stars[stat] == 7)
		check(sevens == int(id == "mastergeorge"), "%s can hold %d seven-star stats" % [id, sevens])


func custom_builds() -> void:
	var body: Dictionary = content.character("mastergeorge").duplicate(true)
	body["custom"] = true
	body["moveset_id"] = "kaden"
	body.moves = content.character("kaden").moves
	body.combo = content.character("kaden").combo
	var l := Loadout.compile(body, content.rarity("standard"), content.damping, content.curves, true, {}, true, content.weapons, content.shop)
	check(l.id == "mastergeorge" and l.stars.power == 6, "a custom fighter in his body stops at six stars")
	check(l.weapon.id == "dual_swords" and l.weapon.proficient and l.specialty.id == "dual_swords", "the moveset brings its weapon and specialty")
	var spear := Loadout.compile(body, content.rarity("standard"), content.damping, content.curves, true, {"weapon": "spear"}, true, content.weapons, content.shop)
	check(spear.weapon.id == "spear" and not spear.weapon.proficient and weapon_move(spear, "light3").name == "Passing Lunge", "Kaden's moveset can carry Natalie's spear")
	var kicker := Loadout.compile(borrowed("jovanni", "noel"), content.rarity("standard"), content.damping, content.curves, true, {"weapon": "bamboo_staff"}, true, content.weapons, content.shop)
	var puncher := Loadout.compile(borrowed("noel", "jovanni"), content.rarity("standard"), content.damping, content.curves, true, {"weapon": "bamboo_staff"}, true, content.weapons, content.shop)
	check(weapon_move(kicker, "light2").anim == "grab" and weapon_move(kicker, "light_up").anim == "throw_u"
		and weapon_move(puncher, "light2").anim == "light2" and weapon_move(puncher, "light_up").anim == "light_up", "armed poses follow the body that is drawn")
	for donor: String in content.character_ids():
		var build := borrowed("mason", donor)
		for w: String in [""] + CATALOG:
			var l2 := Loadout.compile(build, content.rarity("standard"), content.damping, content.curves, true, {"weapon": w}, true, content.weapons, content.shop)
			if donor == "mastergeorge" and (l2.weapon.proficient or l2.weapon.handling_pct != 100 or l2.specialty.name != "" or l2.duration != int(l2.weapon.duration_seconds) * 60):
				check(false, "Master George's moveset grants no mastery of %s to a custom fighter" % w)
			if l2.hurt != content.loadout("mason", "standard", false).hurt:
				check(false, "hurtboxes follow the body, not %s" % donor)
		var plain := Loadout.compile(build, content.rarity("standard"), content.damping, content.curves, true, {"weapon": "spear"}, true, content.weapons, content.shop)
		var native := arm("mason", "spear")
		var same := true
		for attack: String in Loadout.WeaponMoves.ATTACKS:
			same = same and weapon_move(plain, attack).hits.map(func(h: Dictionary) -> Array: return h.box) == weapon_move(native, attack).hits.map(func(h: Dictionary) -> Array: return h.box)
		check(same, "a spear reaches the same on Mason's body with %s's moveset" % donor)
		var cm: int = content.character(donor).get("authored_cm", content.character(donor).height_cm)
		var punch: Dictionary = plain.moves[0].hits[0]
		var source: Array = content.character(donor).moves.light1.hits[0].box
		check(absi(int(punch.box[1]) - int(source[1]) * 150 / cm) <= 2, "%s's jab is scaled from its own height to Mason's" % donor)


func borrowed(base: String, donor: String) -> Dictionary:
	var body: Dictionary = content.character(base).duplicate(true)
	var kit: Dictionary = content.character(donor)
	body["custom"] = true
	body["moveset_id"] = donor
	body["moveset_authored_cm"] = int(kit.get("authored_cm", kit.height_cm))
	body.moves = kit.moves
	body.combo = kit.combo
	return body


func fans_and_hooks() -> void:
	for rarity: String in content.rarity_ids():
		var l: Dictionary = content.loadout("annemarie", rarity, false)
		var bad := []
		for attack: String in Loadout.WeaponMoves.ATTACKS:
			var m := weapon_move(l, attack)
			var keys: Array = m.extra.fan_keys
			var opened := false
			for k in keys.size():
				opened = opened or keys[k][1] == 100 or keys[k][2] == 100
				if k > 0 and keys[k][0] < keys[k - 1][0]:
					bad.append(attack)
			if not opened or keys[0] != [0, 0, 0] or keys[-1][1] != 0 or keys[-1][2] != 0 or keys[-1][0] >= m.total:
				bad.append(attack)
			for h: Dictionary in m.hits:
				var wide := false
				for k: Array in keys:
					wide = wide or (k[0] <= h.from and maxi(k[1], k[2]) == 100)
				if not wide:
					bad.append("%s closed at contact" % attack)
		check(bad.is_empty(), "%s: Anne Marie's fans open for every contact and close again %s" % [rarity, bad])
	var l: Dictionary = content.loadout("annemarie", "standard", false)
	var lead: Array = weapon_move(l, "light1").extra.fan_keys[2]
	var rear: Array = weapon_move(l, "light2").extra.fan_keys[2]
	check(lead[1] == 100 and lead[2] == 0 and rear[1] == 0 and rear[2] == 100, "the first two strikes alternate hands")
	for w: String in ["training_cane", "cane"]:
		check(weapon_move(arm("younggeorge", w), "light_down").extra.get("hook", false), "%s catches low with the crook" % w)
	check(not weapon_move(arm("younggeorge", "spear"), "light_down").extra.has("hook"), "a spear has no crook")


func bow_data() -> void:
	for id: String in content.character_ids():
		var short := arm(id, "short_bow")
		var long := arm(id, "longbow")
		for attack: String in ["light_side", "heavy_side", "heavy_down", "air_f", "air_d"]:
			var a: Dictionary = weapon_move(short, attack)
			var b: Dictionary = weapon_move(long, attack)
			var pa: Dictionary = a.extra.projectile
			var pb: Dictionary = b.extra.projectile
			if not (pa.at < pb.at and pa.hit.dmg < pb.hit.dmg and pa.range < pb.range and a.total < b.total and a.extra.aim.move_pct > b.extra.aim.move_pct):
				check(false, "%s %s separates the two bows" % [id, attack])
		var a: Dictionary = weapon_move(short, "heavy_side")
		var b: Dictionary = weapon_move(long, "heavy_side")
		check(b.extra.projectile.range > a.extra.projectile.range * 2, "%s: the short bow draws faster and frees the feet, the longbow reaches further and hits harder (%d/%d ticks, %d/%d px)" % [
			id, a.extra.projectile.at, b.extra.projectile.at, a.extra.projectile.range, b.extra.projectile.range])
	for rarity: String in content.rarity_ids():
		for w: String in ["short_bow", "longbow"]:
			var l := arm("natalie", w, rarity)
			var base := arm("natalie", w)
			check(weapon_move(l, "heavy_side").extra.projectile.vx == weapon_move(base, "heavy_side").extra.projectile.vx, "%s %s never changes arrow speed" % [rarity, w])


func range_of(weapon: String, gap: int, attack: String) -> Array:
	var cfg := {"arena": "rooftop", "seed": 7, "stocks": 3, "time": 0, "players": [
		{"char": "natalie", "gear": {"weapon": weapon}}, {"char": "noel"}]}
	var sim := MatchSim.new()
	sim.setup(cfg, content.loadouts_for(cfg), content.arena("rooftop"))
	sim.S[C.H.PHASE] = C.Ph.FIGHT
	place(sim, 0, -gap / 2, 1)
	place(sim, 1, gap - gap / 2, -1)
	put(sim, 0, C.F.WEAPON, 1)
	sim._start_move(0, C.H.SIZE, sim.loadouts[0].move_index["weapon_" + attack])
	for t in 140:
		go(sim, 0)
		if g(sim, 1, C.F.DAMAGE) > 0:
			return [t, g(sim, 1, C.F.DAMAGE)]
	return [-1, 0]


func bow_play() -> void:
	var near_short := range_of("short_bow", 300, "heavy_side")
	var near_long := range_of("longbow", 300, "heavy_side")
	check(near_short[0] > 0 and near_long[0] > near_short[0], "both arrows land at 300 px, the short bow first %s %s" % [near_short, near_long])
	check(near_long[1] > near_short[1], "the longbow arrow does more damage in play")
	check(range_of("short_bow", 900, "heavy_side")[0] < 0, "a short bow arrow fades before 900 px")
	check(range_of("longbow", 900, "heavy_side")[0] > 0, "a longbow arrow crosses 900 px")
	var walked := {}
	for w: String in ["short_bow", "longbow"]:
		var cfg := {"arena": "rooftop", "seed": 7, "stocks": 3, "time": 0, "players": [{"char": "natalie", "gear": {"weapon": w}}, {"char": "noel"}]}
		var sim := MatchSim.new()
		sim.setup(cfg, content.loadouts_for(cfg), content.arena("rooftop"))
		sim.S[C.H.PHASE] = C.Ph.FIGHT
		place(sim, 0, -300, 1)
		place(sim, 1, 600, -1)
		put(sim, 0, C.F.WEAPON, 1)
		go(sim, C.IN_HEAVY)
		go(sim, C.IN_HEAVY | C.IN_RIGHT, 0, 40)
		walked[w] = g(sim, 0, C.F.X) / C.SUB + 300
		check(sim.move_def(0).get("id", "") == "weapon_heavy_side" and g(sim, 0, C.F.CHARGE) > 0, "%s holds its draw while the button is held" % w)
		var arrows := 0
		for t in 60:
			go(sim, 0)
			arrows += int(has_event(sim, C.Ev.PROJECTILE, 0))
		check(arrows == 1, "%s looses exactly one arrow after a held draw (%d)" % [w, arrows])
	check(walked.short_bow > walked.longbow * 2 and walked.longbow >= 0, "the short bow archer keeps moving while aiming %s" % [walked])
