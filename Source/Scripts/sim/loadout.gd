extends RefCounted
## Compiles character.json + rarity + balanced flag into the integer dictionary MatchSim reads. Integer maths only.
##
## Result: {
##   id, name, rarity, balanced, height_cm, height_px, scale_pct,
##   p: PackedInt32Array indexed by P (every entry is also available by its lower-case name, e.g. loadout.run),
##   moves: Array[Dictionary]   compiled MOVE dictionaries, plus "id" and "index". Ticks are final, hit boxes are world px,
##   move_index: {id: index}, combo: [move ids], weapon_combo: [armed move ids],
##   hurt: {stand|crouch|air|down: [[x,y,w,h] px]}, ai: {}, stars: {stat: 1..6, or 7 for Master George's power},
##   weapon: {id, kind, duration, proficient, ..}, specialty: {id, name, weapons, unarmed, proficient} }
## Speeds are sub-units per tick, accelerations sub-units per tick squared, times are ticks, *_pct are percent.
@warning_ignore_start("integer_division")

const WeaponMoves = preload("res://Scripts/sim/weapon_moves.gd")
const SUB := 256

enum P {
	WALK, RUN, SPRINT, ACCEL, FRICTION, AIR_SPEED, AIR_ACCEL, AIR_FRICTION, GRAVITY, FALL, FASTFALL,
	JUMP_V, SHORT_V, DJUMP_V, JUMPS, JUMPSQUAT, LAND_LAG, MASS, DAMAGE_PCT, TAKEN_PCT, GUARD_PCT, LAUNCH_PCT,
	RATE_PCT, REACH_PCT, SPECIAL_PCT, COST_PCT, STAMINA_MAX, SPRINT_DRAIN, BLOCK_DRAIN, BLOCK_HIT_PCT, REGEN,
	ROLL_COST, SPOTDODGE_COST, AIRDODGE_COST, ROLL_TICKS, ROLL_V, SPOTDODGE_TICKS, AIRDODGE_TICKS, AIRDODGE_V,
	LEDGE_REACH, LEDGE_INVULN, GUARDBREAK_TICKS, HEIGHT, HALF_W, LANDING_ROLL, JUMP_HEIGHT, COOLDOWN_PCT, SIZE
}
const MOVE_IDS: PackedStringArray = [
	"light1", "light2", "light3", "light_side", "light_up", "light_down", "heavy_side", "heavy_up", "heavy_down",
	"air_n", "air_f", "air_b", "air_u", "air_d", "special_n", "special_s", "special_u", "special_d",
	"grab", "throw_f", "throw_b", "throw_u", "throw_d"]
const STATS: PackedStringArray = [
	"speed", "power", "jump", "agility", "weight", "defense", "attack_speed", "recovery", "knockback", "stamina", "reach"]
const GEAR_KEYS := ["outfit", "weapon", "skin", "animation", "style", "attribute", "effect", "victory", "banner",
	"intro", "defeat", "trail", "knockout", "frame", "title", "hair", "accessory", "icon", "badge", "nameplate"]
const BONUS_STATS := ["power", "defense", "attack_speed", "speed", "move_speed", "agility", "stamina", "recovery", "guard", "knockback", "counter", "kick"]


static func ri(v: Variant) -> int:
	return v if v is int else roundi(float(v))


## Six stars is the limit for everyone. Master George's power is the only seventh star.
static func star_cap(char_id: String, stat: String, custom: bool = false) -> int:
	return 7 if char_id == "mastergeorge" and stat == "power" and not custom else 6


## Rarity effect on one stat in permille. 1000 = unchanged.
static func rarity_permille(stat: String, rarity: Dictionary, damping: Dictionary, balanced: bool) -> int:
	if balanced or rarity.is_empty():
		return 1000
	var mult := roundi(float(rarity.get("multiplier", 1.0)) * 1000.0)
	return 1000 + (mult - 1000) * ri(damping.get(stat, 0)) / 100


## Takeoff speed (sub-units per tick) whose apex is at least `height` px under gravity `g`.
static func jump_velocity(height: int, g: int) -> int:
	var target := height * SUB
	var lo := 0
	var hi := 20000
	while lo < hi:
		var mid := (lo + hi) / 2
		if apex(mid, g) >= target:
			hi = mid
		else:
			lo = mid + 1
	return lo


static func apex(v: int, g: int) -> int:
	var n := v / g
	return n * v - g * n * (n + 1) / 2


static func _catalog(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var value: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return value if value is Dictionary else {}


## Shared by the shop and the creator's save transaction. For a custom
## weapon the owner is the technique donor, independent of the visual rig.
static func included_item(row: Dictionary, char_id: String, weapons: Dictionary) -> bool:
	if char_id.is_empty() or row.has("exclusive"):
		return false
	if row.category == "weapon":
		return row.id == weapons.get(char_id, weapons.get("default", ""))
	var rule := str(row.get("default_for", ""))
	return rule == char_id or (rule == "except_kyle" and char_id != "kyle")


## Network/save gear supplies identifiers only, never numeric modifiers.
static func normalize_gear(char_id: String, gear: Dictionary, shop: Dictionary = {}) -> Dictionary:
	var out := {}
	for key: String in GEAR_KEYS:
		var value: Variant = gear.get(key, "")
		if not value is String or value.is_empty() or value.length() > 64 or not value.is_valid_identifier():
			continue
		if key == "outfit" and value == "quarter_zip" and char_id != "kyle":
			continue
		var eligible := true
		for item: Dictionary in shop.get("items", []):
			if item.get("category", "") == key and item.get("id", "") == value:
				var allowed: Array = item.get("eligible", [])
				eligible = allowed.is_empty() or allowed.has(char_id)
				break
		if eligible:
			out[key] = value
	return out


## `style_id` is the moveset donor of a custom fighter. It decides the default weapon and the specialty.
static func weapon_for(char_id: String, gear: Dictionary = {}, bonuses: bool = true, catalog: Dictionary = {}, style_id: String = "",
		custom: bool = false) -> Dictionary:
	if catalog.is_empty():
		catalog = _catalog("res://Data/weapons.json")
	var style := char_id if style_id.is_empty() else style_id
	var signature := default_weapon(style, catalog)
	var id := signature
	if bonuses:
		for candidate: Dictionary in catalog.get("weapons", []):
			if candidate.get("id", "") == gear.get("weapon", "") and candidate.get("shop", false):
				id = candidate.id
				break
	var result := {"id": id, "kind": "dual_swords" if style == "kaden" else "staff", "kit": "signature",
		"duration_seconds": 45 if style == "kyle" else (60 if style == "kaden" else 55),
		"damage_pct": 108 if style == "kyle" else 100, "launch_pct": 110 if style == "kyle" else 100,
		"rate_pct": 100, "reach_pct": 100}
	for candidate: Dictionary in catalog.get("weapons", []):
		if candidate.get("id", "") == id:
			result.merge(candidate.duplicate(true), true)
			break
	# Signature tuning belongs to its owner. Everyone else gets the weapon's general balance.
	var guest: Dictionary = result.get("guest", {})
	result.erase("guest")
	if id != signature:
		result.merge(guest, true)
	var specialty := specialty_for(style, id, catalog, custom)
	result["proficient"] = specialty.proficient
	result["handling_pct"] = specialty.rate_pct if specialty.proficient else 100
	result["duration"] = clampi(ri(result.duration_seconds), 1, 600) * 60 * (int(specialty.duration_pct) if specialty.proficient else 100) / 100
	return result


static func default_weapon(char_id: String, catalog: Dictionary) -> String:
	var defaults: Dictionary = catalog.get("defaults", {})
	# Legacy calls still get their fighter's signature even if metadata is absent.
	var fallback := "extended_bamboo" if char_id == "kyle" else ("dual_swords" if char_id == "kaden" else ("training_staff" if char_id == "noel" else "bamboo_staff"))
	return defaults.get(char_id, defaults.get("default", fallback))


## A fighter's preferred weapon class. The limits keep a data edit from turning a small edge into a second rarity.
## Mastery of every class belongs to Master George himself. A custom fighter with his moveset has no specialty.
static func specialty_for(char_id: String, weapon_id: String = "", catalog: Dictionary = {}, custom: bool = false) -> Dictionary:
	if catalog.is_empty():
		catalog = _catalog("res://Data/weapons.json")
	var rules: Dictionary = catalog.get("specialties", {})
	var own: Dictionary = (rules.get("fighters", {}) as Dictionary).get(char_id, {})
	if custom and (own.get("weapons", []) as Array).has("*"):
		own = {}
	var preferred: Array = own.get("weapons", [])
	return {"id": own.get("id", ""), "name": own.get("name", ""), "weapons": preferred.duplicate(),
		"unarmed": bool(own.get("unarmed", false)),
		"proficient": weapon_id != "" and (preferred.has("*") or preferred.has(weapon_id)),
		"duration_pct": clampi(ri(own.get("duration_pct", rules.get("duration_pct", 100))), 100, 110),
		"rate_pct": clampi(ri(own.get("rate_pct", rules.get("rate_pct", 100))), 100, 106)}


static func _gear_bonuses(gear: Dictionary, shop: Dictionary) -> Dictionary:
	var result := {}
	for category: String in ["outfit", "style", "attribute"]:
		var selected: String = gear.get(category, "")
		if selected == "":
			continue
		for item: Dictionary in shop.get("items", []):
			if item.get("category", "") != category or item.get("id", "") != selected:
				continue
			var effects: Dictionary = item.get("stats", {str(item.get("stat", "")): item.get("percent", 0)})
			for stat: String in effects:
				if stat in BONUS_STATS:
					var key := "speed" if stat == "move_speed" else stat
					result[key] = clampi(int(result.get(key, 0)) + clampi(ri(effects[stat]), -10, 10), -20, 20)
			break
	return result


static func _pct(value: int, percent: int) -> int:
	return (value * percent + 50) / 100


static func _apply_bonuses(p: PackedInt32Array, effects: Dictionary) -> void:
	var fields := {
		"power": [P.DAMAGE_PCT], "attack_speed": [P.RATE_PCT],
		"speed": [P.WALK, P.RUN, P.SPRINT, P.AIR_SPEED],
		"agility": [P.ACCEL, P.FRICTION, P.AIR_ACCEL, P.AIR_FRICTION],
		"stamina": [P.STAMINA_MAX], "recovery": [P.SPECIAL_PCT, P.AIRDODGE_V], "knockback": [P.LAUNCH_PCT]}
	for stat: String in fields:
		for field: int in fields[stat]:
			p[field] = _pct(p[field], 100 + int(effects.get(stat, 0)))
	p[P.TAKEN_PCT] = _pct(p[P.TAKEN_PCT], 100 - int(effects.get("defense", 0)))
	p[P.BLOCK_HIT_PCT] = _pct(p[P.BLOCK_HIT_PCT], 100 - int(effects.get("guard", 0)))


static func compile(ch: Dictionary, rarity: Dictionary, damping: Dictionary, curves: Dictionary, balanced: bool,
		gear: Dictionary = {}, bonuses: bool = true, weapon_catalog: Dictionary = {}, shop_catalog: Dictionary = {}) -> Dictionary:
	if shop_catalog.is_empty() and not gear.is_empty():
		shop_catalog = _catalog("res://Data/shop.json")
	var selection := normalize_gear(ch.id, gear, shop_catalog)
	var equipped := selection.duplicate(true)
	if weapon_catalog.is_empty():
		weapon_catalog = _catalog("res://Data/weapons.json")
	var custom := bool(ch.get("custom", false))
	var style: String = ch.get("moveset_id", ch.id)
	var weapon := weapon_for(ch.id, selection, bonuses, weapon_catalog, style, custom)
	var specialty := specialty_for(style, weapon.id, weapon_catalog, custom)
	# A signature weapon can also be a shop item, so compare what is really carried.
	if not bonuses or weapon.id != selection.get("weapon", ""):
		equipped.erase("weapon")
	var effects := _gear_bonuses(selection, shop_catalog) if bonuses else {}
	var stars := {}
	var r := {}
	for s: String in STATS:
		stars[s] = clampi(ri((ch["stats"] as Dictionary).get(s, 3)), 1, star_cap(ch.id, s, custom))
		r[s] = rarity_permille(s, rarity, damping, balanced)
	r["cooldown"] = rarity_permille("cooldown", rarity, damping, balanced)
	var mv: Dictionary = ch.get("movement", {})
	var base: Dictionary = curves["base"]
	var c := func(stat: String, key: String) -> int:
		var steps: Array = curves[stat][key]
		return ri(steps[mini(int(stars[stat]), steps.size()) - 1])
	var ov := func(key: String) -> int: return ri(mv.get(key, 100))
	var up := func(v: int, stat: String) -> int: return v * int(r[stat]) / 1000
	var down := func(v: int, stat: String) -> int: return (v * 1000 + int(r[stat]) / 2) / int(r[stat])

	var p := PackedInt32Array()
	p.resize(P.SIZE)
	var run: int = up.call(c.call("speed", "run") * int(ov.call("run_pct")) * SUB / 6000, "speed")
	p[P.RUN] = run
	p[P.WALK] = run * ri(curves["speed"]["walk_pct"]) / 100
	p[P.SPRINT] = run * ri(curves["speed"]["sprint_pct"]) / 100
	p[P.AIR_SPEED] = run * ri(curves["speed"]["air_pct"]) * int(ov.call("air_speed_pct")) / 10000
	p[P.ACCEL] = up.call(c.call("agility", "accel"), "agility")
	p[P.FRICTION] = up.call(c.call("agility", "friction"), "agility")
	p[P.AIR_ACCEL] = up.call(c.call("agility", "air_accel") * int(ov.call("air_accel_pct")) / 100, "agility")
	p[P.AIR_FRICTION] = ri(base["air_friction"])
	var g: int = ri(base["gravity"]) * int(c.call("weight", "gravity_pct")) * int(ov.call("gravity_pct")) / 10000
	p[P.GRAVITY] = g
	p[P.FALL] = ri(base["fall"]) * SUB / 60 * int(ov.call("fall_pct")) / 100
	p[P.FASTFALL] = ri(base["fastfall"]) * SUB / 60 * int(ov.call("fall_pct")) / 100
	var jh: int = up.call(c.call("jump", "height"), "jump")
	p[P.JUMP_HEIGHT] = jh
	p[P.JUMP_V] = jump_velocity(jh, g)
	p[P.SHORT_V] = jump_velocity(jh * ri(curves["jump"]["short_pct"]) / 100, g)
	p[P.DJUMP_V] = jump_velocity(jh * int(c.call("recovery", "double_jump_pct")) / 100, g)
	p[P.JUMPS] = ri(mv.get("jumps", base["jumps"]))
	p[P.JUMPSQUAT] = c.call("agility", "jumpsquat")
	p[P.LAND_LAG] = c.call("agility", "land_lag")
	p[P.MASS] = up.call(c.call("weight", "mass") * 10, "weight")
	p[P.DAMAGE_PCT] = up.call(c.call("power", "damage_pct"), "power")
	p[P.TAKEN_PCT] = down.call(c.call("defense", "taken_pct"), "defense")
	p[P.GUARD_PCT] = down.call(c.call("defense", "guard_pct"), "defense")
	p[P.LAUNCH_PCT] = up.call(c.call("knockback", "launch_pct"), "knockback")
	p[P.RATE_PCT] = up.call(c.call("attack_speed", "rate_pct"), "attack_speed")
	p[P.REACH_PCT] = up.call(c.call("reach", "pct"), "reach")
	p[P.SPECIAL_PCT] = up.call(c.call("recovery", "special_pct"), "recovery")
	var cost: int = down.call(c.call("stamina", "cost_pct"), "stamina")
	p[P.COST_PCT] = cost
	p[P.STAMINA_MAX] = 1000
	p[P.SPRINT_DRAIN] = ri(base["sprint_drain"]) * cost / 100
	p[P.BLOCK_DRAIN] = ri(base["block_drain"]) * cost / 100
	p[P.BLOCK_HIT_PCT] = ri(base["block_hit_pct"]) * cost * p[P.GUARD_PCT] / 10000
	p[P.REGEN] = up.call(ri(base["regen"]) * int(c.call("stamina", "regen_pct")) / 100, "stamina")
	p[P.ROLL_COST] = ri(base["roll_cost"]) * cost / 100
	p[P.SPOTDODGE_COST] = ri(base["spotdodge_cost"]) * cost / 100
	p[P.AIRDODGE_COST] = ri(base["airdodge_cost"]) * cost / 100
	p[P.ROLL_TICKS] = c.call("agility", "roll_ticks")
	p[P.ROLL_V] = ri(base["roll_distance"]) * SUB * int(ov.call("roll_pct")) / 100 / (p[P.ROLL_TICKS] - 6)
	p[P.SPOTDODGE_TICKS] = c.call("agility", "spotdodge_ticks")
	p[P.AIRDODGE_TICKS] = ri(base["airdodge_ticks"])
	p[P.AIRDODGE_V] = up.call(c.call("recovery", "airdodge") * SUB / 60, "recovery")
	p[P.LEDGE_REACH] = int(c.call("recovery", "ledge_reach")) * SUB
	p[P.LEDGE_INVULN] = up.call(c.call("recovery", "ledge_invuln"), "recovery")
	p[P.GUARDBREAK_TICKS] = ri(base["guardbreak_ticks"])
	p[P.COOLDOWN_PCT] = down.call(100, "cooldown")
	var height := ri(ch["height_cm"])
	var scale := height * 100 / ri(ch.get("authored_cm", height))
	# A custom fighter's strikes were authored on the donor's body. Hurtboxes stay with their own.
	var donor_cm := ri(ch.get("moveset_authored_cm", ch.get("authored_cm", height)))
	var strike_scale := height * 100 / donor_cm
	p[P.HEIGHT] = height * SUB
	p[P.HALF_W] = ri(mv.get("half_width", 22)) * SUB * scale / 100
	p[P.LANDING_ROLL] = 1 if mv.get("landing_roll", false) else 0
	_apply_bonuses(p, effects)

	var out := {
		"id": ch["id"], "name": ch["name"], "rarity": rarity.get("id", "standard"), "balanced": balanced,
		"height_cm": height, "height_px": height, "scale_pct": scale, "p": p, "stars": stars,
		"combo": ch["combo"].duplicate(), "ai": ch.get("ai", {}).duplicate(true), "moves": [], "move_index": {}, "hurt": {},
		"gear": equipped, "selected_gear": selection, "bonuses": bonuses, "bonus_stats": effects,
		"weapon": weapon, "duration": weapon.duration, "specialty": specialty}
	for k: String in P.keys():
		if k != "SIZE":
			out[k.to_lower()] = p[P[k]]
	for pose: String in ch["hurtboxes"]:
		var boxes: Array = []
		for b: Array in ch["hurtboxes"][pose]:
			boxes.append([ri(b[0]) * scale / 100, ri(b[1]) * scale / 100, ri(b[2]) * scale / 100, ri(b[3]) * scale / 100])
		out["hurt"][pose] = boxes
	var ids: Array = Array(MOVE_IDS)
	var extra_ids: Array = (ch["moves"] as Dictionary).keys()
	extra_ids.sort()
	for id: String in extra_ids:
		if not ids.has(id):
			ids.append(id)
	# An unarmed specialist handles bare-handed strikes faster. Specials, grabs and launch stay as authored.
	var bare_p := p.duplicate()
	if specialty.unarmed:
		bare_p[P.RATE_PCT] = _pct(p[P.RATE_PCT], int(specialty.rate_pct))
	for id: String in ids:
		out["move_index"][id] = (out["moves"] as Array).size()
		var move := _move(id, ch["moves"][id], bare_p if WeaponMoves.ATTACKS.has(id) else p, strike_scale)
		for hit: Dictionary in move.hits:
			var percent := 100
			if hit.kind == "foot" or hit.kind == "kick":
				percent += int(effects.get("kick", 0))
			if move.has("counter"):
				percent += int(effects.get("counter", 0))
			hit.dmg = _pct(hit.dmg, percent)
		out["moves"].append(move)
	# Append in a fixed order. Existing move indices and references (including throws)
	# stay stable, and the same compiler applies rarity, size and contact timing.
	var weapons := WeaponMoves.for_fighter(style, ch["moves"], weapon, ri(ch.get("authored_cm", height)), donor_cm, ch.id)
	var weapon_p := p.duplicate()
	weapon_p[P.RATE_PCT] = maxi(1, _pct(_pct(p[P.RATE_PCT], ri(weapon.get("rate_pct", 100))), ri(weapon.handling_pct)))
	weapon_p[P.REACH_PCT] = maxi(1, _pct(p[P.REACH_PCT], ri(weapon.get("reach_pct", 100))))
	out["weapon_combo"] = WeaponMoves.COMBO.duplicate()
	for id: String in WeaponMoves.ATTACKS:
		var armed_id := "weapon_" + id
		out["move_index"][armed_id] = (out["moves"] as Array).size()
		var move := _move(armed_id, weapons[id], weapon_p, scale)
		if weapon.proficient and id in ["light3", "heavy_side"]:
			move.extra["flourish"] = true
		var struck: Array = move.hits.duplicate()
		if move.extra.has("projectile"):
			struck.append(move.extra.projectile.hit)
		for hit: Dictionary in struck:
			hit.dmg = _pct(hit.dmg, ri(weapon.get("damage_pct", 100)))
			hit.base_kb = _pct(hit.base_kb, ri(weapon.get("launch_pct", 100)))
			hit.growth = _pct(hit.growth, ri(weapon.get("launch_pct", 100)))
		out["moves"].append(move)
	return out


static func _move(id: String, m: Dictionary, p: PackedInt32Array, scale: int) -> Dictionary:
	# Contact windows keep their authored length. Only the ticks around them scale with attack speed.
	var hits: Array = m.get("hits", [])
	var contact: Dictionary = {}
	for h: Dictionary in hits:
		for t in range(ri(h["from"]), ri(h["to"]) + 1):
			contact[t] = true
	for k: String in ["invuln", "counter"]:
		if m.has(k):
			for t in range(ri(m[k][0]), ri(m[k][1]) + 1):
				contact[t] = true
	var ex: Dictionary = (m.get("extra", {}) as Dictionary).duplicate(true)
	if ex.has("projectile"):
		contact[ri(ex["projectile"]["at"])] = true
	var last := ri(m["total"])
	if ex.has("branch"):
		last = maxi(last, ri(ex["branch"]["total"]))
	var rate := p[P.RATE_PCT]
	if ex.get("fixed_speed", false):
		rate = 100
	var tm := PackedInt32Array()
	tm.resize(last + 2)
	var held := 0
	for t in range(last + 2):
		tm[t] = held + ((t - held) * 100 + rate / 2) / rate
		if contact.has(t):
			held += 1
	var at := func(t: Variant) -> int: return tm[clampi(ri(t), 0, last + 1)]

	var o := {
		"id": id, "name": m.get("name", id), "anim": m.get("anim", id), "total": at.call(m["total"]),
		"iasa": at.call(m.get("iasa", m["total"])), "keys": [], "hits": [], "motion": [],
		"land_cancel": bool(m.get("land_cancel", false)), "landing_lag": (ri(m.get("landing_lag", 0)) * 100 + rate / 2) / rate,
		"cooldown": ri(m.get("cooldown", 0)) * p[P.COOLDOWN_PCT] / 100, "stamina": ri(m.get("stamina", 0)) * p[P.COST_PCT] / 100,
		"trail": m.get("trail", "none"), "extra": ex}
	for k: Array in m.get("keys", [[0, 0]]):
		o["keys"].append([at.call(k[0]), ri(k[1])])
	for h: Dictionary in hits:
		var b: Array = h["box"]
		var x := ri(b[0]) * scale / 100
		var w := ri(b[2]) * scale / 100
		var pct := p[P.REACH_PCT]
		if x >= 0:
			w = (x + w) * pct / 100 - x
		elif x + w <= 0:
			var nx := x * pct / 100
			w += x - nx
			x = nx
		else:
			var l := x * pct / 100
			w = (x + w) * pct / 100 - l
			x = l
		var from: int = at.call(h["from"])
		o["hits"].append({
			"from": from, "to": maxi(from, int(at.call(ri(h["to"]) + 1)) - 1), "box": [x, ri(b[1]) * scale / 100, w, ri(b[3]) * scale / 100],
			"dmg": ri(h["dmg"]), "angle": ri(h["angle"]), "base_kb": ri(h["base_kb"]), "growth": ri(h["growth"]),
			"hitstun": ri(h.get("hitstun", 8)), "group": ri(h.get("group", 0)), "kind": h.get("kind", "hand")})
	var sp := p[P.SPECIAL_PCT] if ex.get("recovery", false) else 100
	for q: Dictionary in m.get("motion", []):
		o["motion"].append({
			"at": at.call(q["at"]), "vx": ri(q.get("vx", 0)) * sp / 100, "vy": ri(q.get("vy", 0)) * sp / 100,
			"set": bool(q.get("set", true)), "keep_x": not q.has("vx"), "keep_y": not q.has("vy")})
	if m.has("cancel"):
		o["cancel"] = {"from": at.call(m["cancel"]["from"]), "into": m["cancel"].get("into", []),
			"hit_from": at.call(m["cancel"].get("hit_from", m["cancel"]["from"])), "hit_into": m["cancel"].get("hit_into", [])}
	if m.has("charge"):
		o["charge"] = {"at": maxi(1, int(at.call(m["charge"].get("at", m["keys"][1][0]))) - 1), "max": ri(m["charge"]["max"]),
			"dmg": ri(m["charge"]["dmg"]), "kb": ri(m["charge"]["kb"])}
	for k: String in ["invuln", "counter"]:
		if m.has(k):
			o[k] = [at.call(m[k][0]), at.call(m[k][1])]
	for k: String in ["hold_air"]:
		if ex.has(k):
			ex[k] = at.call(ex[k])
	for k: String in ["float", "glide"]:
		if ex.has(k):
			ex[k][0] = at.call(ex[k][0])
			ex[k][1] = at.call(ex[k][1])
	for key: Array in ex.get("fan_keys", []):
		key[0] = at.call(key[0])
	for k: String in ex.get("bow", {}):
		ex["bow"][k] = at.call(ex["bow"][k])
	if ex.has("aim"):
		ex["aim"]["from"] = at.call(ex["aim"]["from"])
		ex["aim"]["to"] = at.call(ex["aim"]["to"])
	if ex.has("projectile"):
		ex["projectile"] = _projectile(ex["projectile"], at.call(ex["projectile"]["at"]), p, scale)
	if ex.has("branch"):
		for k: String in ["at", "total", "iasa"]:
			if (ex["branch"] as Dictionary).has(k):
				ex["branch"][k] = at.call(ex["branch"][k])
	return o


## An arrow leaves the string once and then belongs to the simulation. The spawn box follows
## the body's scale; reach stretches its range and never its speed, so the draw stays readable.
static func _projectile(q: Dictionary, at: int, p: PackedInt32Array, scale: int) -> Dictionary:
	var x := ri(q["x"]) * scale / 100
	var y := ri(q["y"]) * scale / 100
	var w := ri(q["w"])
	var h := ri(q["h"])
	var vx := ri(q["vx"])
	var vy := ri(q["vy"])
	var distance := ri(q["range"]) * p[P.REACH_PCT] / 100
	var speed := maxi(1, maxi(absi(vx), absi(vy)) + mini(absi(vx), absi(vy)) * 3 / 8)
	return {"kind": "arrow", "at": at, "x": x, "y": y, "w": w, "h": h, "angle": ri(q["angle"]), "vx": vx, "vy": vy,
		"gravity": ri(q["gravity"]), "range": distance, "life": (distance * 60 + speed - 1) / speed,
		"falloff_from": distance * ri(q["falloff_at"]) / 100, "falloff_pct": ri(q["falloff_pct"]),
		"hit": {"from": at, "to": at, "box": [x - w / 2, y - h / 2, w, h], "dmg": ri(q["dmg"]), "angle": ri(q["hit_angle"]),
			"base_kb": ri(q["base_kb"]), "growth": ri(q["growth"]), "hitstun": ri(q["hitstun"]), "group": 0, "kind": "arrow"}}
