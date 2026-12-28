extends "res://Tests/sim/sim_test.gd"
## Exercise the compiled attacks through real directional inputs. Pickup lifetime
## and ownership are separate from this suite, so equip directly on setup.

const FIGHTERS := ["noel", "kyle", "kaden", "gavin", "isaiah", "logan"]
const NEW_FIGHTERS := ["nolan", "mason", "owen", "jonathan"]
const INSTRUCTORS := ["jovanni", "natalie", "annemarie", "younggeorge", "mastergeorge"]
const SHOP_WEAPONS := ["wood_staff", "batons", "reinforced", "practice_sword", "bamboo_staff", "extended_bamboo", "training_staff",
	"dual_swords", "steel_sword", "spear", "fans", "training_cane", "cane", "short_bow", "longbow"]
const BLADES := ["sword", "dual_swords", "steel_sword"]
## Signature life in ticks, specialty included. Kyle has the shortest, Kaden the longest.
const DURATIONS := {"kyle": 2700, "kaden": 3780, "gavin": 3465, "isaiah": 3300, "logan": 3465, "noel": 3465, "nolan": 3465, "mason": 3465,
	"owen": 3465, "jonathan": 3150, "jovanni": 3402, "natalie": 3339, "annemarie": 3150, "younggeorge": 3528, "mastergeorge": 3465}
const INPUTS := {
	"light_side": C.IN_LIGHT | C.IN_RIGHT, "light_up": C.IN_LIGHT | C.IN_UP, "light_down": C.IN_LIGHT | C.IN_DOWN,
	"heavy_side": C.IN_HEAVY, "heavy_up": C.IN_HEAVY | C.IN_UP, "heavy_down": C.IN_HEAVY | C.IN_DOWN,
	"air_n": C.IN_LIGHT, "air_f": C.IN_LIGHT | C.IN_RIGHT, "air_b": C.IN_LIGHT | C.IN_LEFT,
	"air_u": C.IN_LIGHT | C.IN_UP, "air_d": C.IN_LIGHT | C.IN_DOWN}


## Everything runs by default. "--part 1/4" runs one slice of the fighter and
## weapon matrix, "--part 0/4" the checks outside it, so slices can run apart.
## "--weapons spear,fans" limits the matrix to some weapons.
func run() -> void:
	var part := -1
	var parts := 1
	var args := OS.get_cmdline_user_args()
	if args.has("--part"):
		var spec := args[args.find("--part") + 1].split("/")
		part = int(spec[0])
		parts = int(spec[1])
	var columns: Array = SHOP_WEAPONS
	if args.has("--weapons"):
		columns = Array(args[args.find("--weapons") + 1].split(","))
		check(columns.all(func(w: String) -> bool: return SHOP_WEAPONS.has(w)), "known weapons %s" % [columns])
	if part <= 0:
		signatures()
	if part != 0:
		var pair := 0
		for id: String in FIGHTERS + NEW_FIGHTERS + INSTRUCTORS:
			for weapon: String in columns:
				pair += 1
				if part > 0 and pair % parts != part % parts:
					continue
				compiled(id, {"weapon": weapon})
				combos(id, {"weapon": weapon})
				directional_attacks(id, {"weapon": weapon})


func signatures() -> void:
	var length := {}
	for id: String in FIGHTERS + NEW_FIGHTERS + INSTRUCTORS:
		compiled(id)
		length[id] = combos(id)
		directional_attacks(id)
	for id: String in length:
		if id != "kyle":
			check(length.kyle < length[id], "Kyle's staff combo finishes faster than %s's (%d vs %d)" % [id, length.kyle, length[id]])
	reach_and_power()
	close_crosscut()
	styles()
	short_target_contacts()
	duration_and_buff()
	skipping_thrust()


# Against a distant target there is no hitstop to mask early landing.
func skipping_thrust() -> void:
	for rarity: String in content.rarity_ids():
		var sim := make(["logan", "noel"], {"arena": "courtyard", "rarity": rarity})
		sim.S[C.H.PHASE] = C.Ph.FIGHT
		place(sim, 0, -150, 1)
		place(sim, 1, 530, -1)
		put(sim, 0, C.F.WEAPON, 1)
		go(sim, INPUTS.light_side)
		var move := sim.move_def(0)
		var hit: Dictionary = move.hits[0]
		var frames := 0
		for tick in int(hit.to) + 1:
			if not sim.debug_boxes(0).hit.is_empty():
				frames += 1
			go(sim, 0)
		check(move.id == "weapon_light_side" and frames == int(hit.to) - int(hit.from) + 1,
			"Logan %s keeps all active frames of Skipping Thrust before landing (%d)" % [rarity, frames])


func duel(id: String, gap: int, rarity: String = "standard", gear: Dictionary = {}, opponent: String = "noel") -> MatchSim:
	var cfg := {"arena": "rooftop", "seed": 7, "stocks": 3, "time": 0, "players": [
		{"char": id, "rarity": rarity, "gear": gear}, {"char": opponent, "rarity": rarity}]}
	var sim := MatchSim.new()
	sim.setup(cfg, content.loadouts_for(cfg), content.arena("rooftop"))
	sim.S[C.H.PHASE] = C.Ph.FIGHT
	place(sim, 0, -350, 1)
	place(sim, 1, -350 + gap, -1)
	put(sim, 0, C.F.WEAPON, 1)
	return sim


func compiled(id: String, gear: Dictionary = {}) -> void:
	var bad := PackedStringArray()
	var catalog: Dictionary = content.read_json("res://Animations/catalog.json")
	for rarity: String in content.rarities_for(id):
		var l: Dictionary = content.loadout(id, rarity, false, gear)
		var idx: Dictionary = l.move_index
		for n in Loadout.MOVE_IDS.size():
			var base := Loadout.MOVE_IDS[n]
			var key := "weapon_" + base
			if idx[base] != n or idx.has(key) != (INPUTS.has(base) or l.combo.has(base)):
				bad.append("%s %s index" % [rarity, base])
				continue
			if not idx.has(key):
				continue
			var m: Dictionary = l.moves[idx[key]]
			var shot: Dictionary = m.extra.get("projectile", {})
			if m.id != key or (m.hits.is_empty() and shot.is_empty()) or m.hits == l.moves[n].hits or m.extra.get("weapon_action", "") == "":
				bad.append("%s %s missing attack" % [rarity, base])
			if m.trail != ("sword" if l.weapon.kind in BLADES else "staff") or m.extra.weapon_kind != l.weapon.kind:
				bad.append("%s trail" % key)
			for k: Array in m.keys:
				if k[0] >= m.total or k[1] < 0 or k[1] >= catalog[m.anim].frames:
					bad.append("%s %s frame" % [rarity, base])
			for h: Dictionary in m.hits:
				if h.from < 2 or h.to < h.from or h.to >= m.iasa or h.box[2] <= 0 or h.box[3] <= 0:
					bad.append("%s %s window" % [rarity, base])
				for t in range(h.from, h.to + 1):
					var frame := -1
					for k: Array in m.keys:
						if k[0] <= t:
							frame = k[1]
					if frame != 1:
						bad.append("%s %s contact %d" % [rarity, base, t])
			if not shot.is_empty():
				var drawn: Dictionary = m.extra.bow
				if drawn.draw >= drawn.full or drawn.full >= drawn.release or drawn.release != shot.at or shot.at >= m.iasa or shot.life < 1:
					bad.append("%s %s bow timing" % [rarity, base])
				for k: Array in m.keys:
					if m.hits.is_empty() and k[1] == 1 and k[0] != shot.at:
						bad.append("%s %s release pose" % [rarity, base])
			if base.begins_with("heavy_"):
				if m.charge.at >= (shot.at if m.hits.is_empty() else m.hits[0].from):
					bad.append("%s late charge" % key)
				for impulse: Dictionary in m.motion:
					if impulse.at <= m.charge.at:
						bad.append("%s moves during charge" % key)
			if m.has("cancel"):
				for target: String in m.cancel.into + m.cancel.hit_into:
					if target == "block":
						if l.weapon.kind != "spear" or key != "weapon_light_side" or target in m.cancel.into:
							bad.append("%s has an unexpected guard cancel" % key)
						continue
					if target != "jump" and (not idx.has(target) or idx.has("weapon_" + target)):
						bad.append("%s -> %s" % [key, target])
	check(bad.is_empty(), "%s %s: weapon indices, poses, hits, charges and cancels at all rarities %s" % [id, gear.get("weapon", "signature"), bad])


func combos(id: String, gear: Dictionary = {}) -> int:
	var length := 0
	var bad := PackedStringArray()
	for rarity: String in (["standard"] if id == "mastergeorge" else ["shattered", "cursed", "standard", "mythical", "transcendent"]):
		for edge: bool in [false, true]:
			var sim := duel(id, 75, rarity, gear)
			var l: Dictionary = sim.loadouts[0]
			if edge:
				# Mirror the match and let only the tip touch Noel's torso.
				var box: Array = l.moves[l.move_index.weapon_light1].hits[0].box
				place(sim, 0, 350, -1)
				place(sim, 1, 350 - box[0] - box[2] - 20, 1)
			var connected := []
			for tick in 100:
				go(sim, C.IN_LIGHT if tick % 4 == 0 else 0)
				if has_event(sim, C.Ev.HIT, 1):
					connected.append(sim.move_def(0).id)
					if connected.size() == 3:
						if rarity == "standard" and not edge:
							length = tick
						break
			if connected != l.weapon_combo or g(sim, 0, C.F.MAX_COMBO) != 3:
				bad.append("%s edge=%s %s" % [rarity, edge, connected])
	check(bad.is_empty(), "%s %s: three true combo hits, standard finisher tick %d %s" % [id, gear.get("weapon", "signature"), length, bad])
	return length


func directional_attacks(id: String, gear: Dictionary = {}) -> void:
	var bad := PackedStringArray()
	for key: String in INPUTS:
		var gap := -65 if key == "air_b" else 60
		var sim := duel(id, gap, "standard", gear)
		if key.begins_with("air_"):
			air(sim, 0, -350, -245)
			if key == "air_d":
				place(sim, 1, -323, -1)
			else:
				air(sim, 1, -350 + gap, -370 if key == "air_u" else -245)
		go(sim, INPUTS[key])
		if sim.move_def(0).get("id", "") != "weapon_" + key:
			bad.append("%s route" % key)
		go(sim, 0, 0, 50)
		if g(sim, 1, C.F.DAMAGE) <= 0:
			bad.append("%s miss" % key)
	check(bad.is_empty(), "%s %s: all directional and aerial inputs route and hit %s" % [id, gear.get("weapon", "signature"), bad])


func short_target_contacts() -> void:
	for id: String in NEW_FIGHTERS + INSTRUCTORS:
		var bad := []
		for weapon: String in [""] + SHOP_WEAPONS:
			for attack: String in ["light1", "light_side", "heavy_side"]:
				var sim := duel(id, 65, "standard", {"weapon": weapon}, "mason")
				sim._start_move(0, C.H.SIZE, sim.loadouts[0].move_index["weapon_" + attack])
				go(sim, 0, 0, 50)
				if g(sim, 1, C.F.DAMAGE) <= 0:
					bad.append("%s %s" % [weapon, attack])
		check(bad.is_empty(), "%s signature and shop strikes connect with the shortest fighter %s" % [id, bad])


func duration_and_buff() -> void:
	for id: String in DURATIONS:
		for rarity: String in content.rarities_for(id):
			var l: Dictionary = content.loadout(id, rarity, false)
			check(l.duration == DURATIONS[id], "%s %s signature duration is fixed (%d)" % [id, rarity, l.duration])
	for weapon: String in SHOP_WEAPONS:
		var l: Dictionary = content.loadout("noel", "standard", false, {"weapon": weapon})
		check(l.duration > DURATIONS.kyle and l.duration < DURATIONS.kaden, "%s duration stays between signature extremes" % weapon)
		var sim := duel("noel", 500, "standard", {"weapon": weapon})
		go(sim, 0)
		check(g(sim, 0, C.F.DURABILITY_MAX) == l.duration and g(sim, 0, C.F.DURABILITY) == l.duration - 1,
			"%s equips its compiled duration and spends active ticks" % weapon)
	var baseline: Dictionary = content.weapons.duplicate(true)
	for weapon: Dictionary in baseline.weapons:
		if weapon.id == "extended_bamboo":
			weapon.damage_pct = 100
			weapon.launch_pct = 100
	var old := Loadout.compile(content.character("kyle"), content.rarity("standard"), content.damping, content.curves, false, {}, true, baseline)
	var buff: Dictionary = content.loadout("kyle", "standard", false)
	var bad := []
	for index in buff.moves.size():
		var move: Dictionary = buff.moves[index]
		var before: Dictionary = old.moves[index]
		if not str(move.id).begins_with("weapon_"):
			if move != before: bad.append(move.id)
			continue
		if move.keys != before.keys or move.motion != before.motion or move.total != before.total:
			bad.append(move.id)
		for h in move.hits.size():
			var a: Dictionary = move.hits[h]
			var b: Dictionary = before.hits[h]
			if a.box != b.box or a.dmg != (b.dmg * 108 + 50) / 100 or a.base_kb != (b.base_kb * 110 + 50) / 100 or a.growth != (b.growth * 110 + 50) / 100:
				bad.append(move.id)
	check(bad.is_empty(), "Kyle gets precisely rounded +8%% damage/+10%% launch with unchanged timing, reach and unarmed kit %s" % [bad])


func reach_and_power() -> void:
	var extended := []
	for id: String in FIGHTERS:
		var sim := duel(id, 220)
		go(sim, INPUTS.light_side)
		go(sim, 0, 0, 35)
		if g(sim, 1, C.F.DAMAGE) > 0:
			extended.append(id)
	check(extended == ["kyle"], "Only the extended staff reaches a side thrust at 220 px %s" % [extended])
	for percent: int in [0, 500, 1000]:
		var speeds := []
		for equipped in 2:
			var sim := duel("isaiah", 80)
			put(sim, 0, C.F.WEAPON, equipped)
			put(sim, 1, C.F.DAMAGE, percent)
			go(sim, C.IN_HEAVY)
			for tick in 40:
				go(sim, 0)
				if has_event(sim, C.Ev.HIT, 1):
					speeds.append(absi(g(sim, 1, C.F.KBX)) + absi(g(sim, 1, C.F.KBY)))
					break
		check(speeds.size() == 2 and speeds[0] > speeds[1] and speeds[1] * 10 > speeds[0] * 9,
			"Isaiah heavy launch is slightly stronger unarmed at %d tenths %s" % [percent, speeds])
	var sweep := make(["isaiah", "noel", "noel"], {"arena": "rooftop", "skip": false})
	sweep.S[C.H.PHASE] = C.Ph.FIGHT
	place(sweep, 0, 0, 1)
	place(sweep, 1, 155, -1)
	place(sweep, 2, -155, 1)
	put(sweep, 0, C.F.WEAPON, 1)
	go(sweep, INPUTS.heavy_down)
	go(sweep, 0, 0, 55)
	check(g(sweep, 0, C.F.HITS) == 2 and g(sweep, 1, C.F.DAMAGE) > 0 and g(sweep, 2, C.F.DAMAGE) > 0,
		"Isaiah's low staff sweep hits opponents on both sides exactly once")


## A long step on the off-hand cut must not carry the finisher past the target.
func close_crosscut() -> void:
	var sim := make(["kaden", "noel"], {"arena": "dojo"})
	put(sim, 0, C.F.WEAPON, 1)
	var start := sim.save_state()
	var bad := PackedStringArray()
	for gap: int in [40, 45, 50, 55, 60, 65, 75, 100, 125, 150]:
		sim.load_state(start)
		place(sim, 0, 0, 1)
		place(sim, 1, gap, -1)
		var hits := []
		for t in 75:
			go(sim, C.IN_LIGHT if t < 31 and t % 4 == 0 else 0)
			if has_event(sim, C.Ev.HIT, 1):
				hits.append(sim.move_def(0).id)
		if hits != sim.loadouts[0].weapon_combo or g(sim, 0, C.F.MAX_COMBO) != 3:
			bad.append("%d px %s" % [gap, hits])
	check(bad.is_empty(), "Kaden's crossing finish stays in range after the off-hand step %s" % [bad])


func styles() -> void:
	var sim := duel("kaden", 70)
	go(sim, INPUTS.light_side)
	go(sim, 0, 0, 35)
	check(g(sim, 0, C.F.MAX_COMBO) == 2, "Kaden's blades connect separately on a passing cut")
	sim = duel("kaden", 450)
	go(sim, C.IN_RIGHT | C.IN_SPECIAL)
	go(sim, 0, 0, 16)
	go(sim, C.IN_LIGHT)
	go(sim, 0, 0, 4)
	check(sim.move_def(0).get("id", "") == "weapon_light1", "Kaden can cancel his dive roll into a sword")
	sim = duel("gavin", 85)
	go(sim, INPUTS.light_down)
	go(sim, 0, 0, 9)
	go(sim, INPUTS.light_up)
	go(sim, 0, 0, 7)
	check(sim.move_def(0).get("id", "") == "weapon_light_up", "Gavin's low check links to his rising staff")
	sim = duel("logan", 95)
	go(sim, C.IN_HEAVY, 0, 45)
	check(g(sim, 0, C.F.GROUNDED) == 1 and g(sim, 0, C.F.CHARGE) > 0, "Logan holds his charge on the ground")
	var vaulted := false
	for tick in 30:
		go(sim, 0)
		if has_event(sim, C.Ev.HIT, 1):
			vaulted = g(sim, 0, C.F.Y) < 0
	check(vaulted, "Logan launches off his staff and hits in the air")
