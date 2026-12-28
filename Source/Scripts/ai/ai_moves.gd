extends RefCounted
## What a computer player knows about a character's moves, worked out from the compiled loadout.
## All distances are world px and all times are ticks. Nothing here changes during a match.
@warning_ignore_start("integer_division")

const L = preload("res://Scripts/sim/loadout.gd")
const C = preload("res://Scripts/sim/sim_const.gd")
const Sim = preload("res://Scripts/sim/match_sim.gd")
const SUB := C.SUB

enum Kind { GROUND, AIR, SPECIAL, GRAB, THROW }

## Temperament of the 2.0 fighters. A fighter without an entry plays from the hints in character.json alone.
## evade: percent chance to change sides or slip away after a committed attack.
## weave: percent chance to step in and out while waiting for an opening.
## calm: percent chance to walk or stand where another fighter would run. Also brakes before a platform landing.
## stand_off: keep room for a thrust. slide: use the evasive step to close the distance.
## tip: percent of the quick reach kept while closing in. counter: extra percent for a counter move.
## patience: extra percent for guarding and stepping back. press: extra eagerness to close in.
## spacing: score points for a strike with the end of the reach. sweep: for one that covers both sides.
## finish: for a strike that takes the stock. crack: close in to grab or batter a raised guard.
const STYLES := {
	"jovanni": {"evade": 62, "slide": 55, "weave": 70, "press": 8, "counter": 40, "spacing": 6},
	"natalie": {"tip": 86, "calm": 45, "counter": 30, "patience": 16, "spacing": 16, "stand_off": true, "press": -18},
	"annemarie": {"evade": 18, "slide": 18, "calm": 25, "counter": 34, "patience": 20, "sweep": 18},
	"younggeorge": {"press": 18, "counter": 36, "crack": 24, "finish": 10},
	"mastergeorge": {"calm": 80, "slide": 14, "tip": 74, "counter": 45, "patience": 24, "spacing": 8, "finish": 22, "press": 6},
}
## How close to carry a weapon before striking, in percent of its quick reach. Older weapons keep 60.
const CARRY := {"spear": 84, "steel_sword": 68, "fans": 54, "training_cane": 64, "cane": 66}


## One move.
class Move extends RefCounted:
	var index := 0
	var armed_index := 0 ## including cancels from a shared special into a weapon move
	var id := ""
	var kind := Kind.GROUND
	var first := 9999 ## first tick that can hit
	var last := -1
	var free_at := 0 ## tick when the user can act again
	var dmg := 0
	var kb := 0
	var growth := 0
	var angle := 0
	var slot := -1 ## special slot, or -1
	var stamina := 0
	var recovery := false
	var helpless := false
	var counter := false
	var counter_at := 0 ## first tick that answers a strike
	var chargeable := false
	var charge_max := 0
	var sets_x := false
	var sets_y := false
	var travel := 0 ## forward px over the whole move
	var rise := 0 ## highest point above the start
	## [tick, x, y, w, h, damage, base knockback, growth, hit group bit, travel].
	## X is forward and includes travel. A group can hit a given victim once.
	var windows: Array[PackedInt32Array] = []
	var reach := 0 ## furthest forward px that can hit
	var back := 0 ## furthest px behind
	var top := 0
	var bottom := 0
	var cancel_from := 9999
	var cancel_into: PackedInt32Array = []
	var hit_cancel_from := 9999
	var hit_cancel_into: PackedInt32Array = []
	var hit_jump := false
	var hit_guard := false ## contact lets the user raise a guard early
	var dirs := 0 ## 1 forward, 2 back, 4 up, 8 down
	var button := 0
	var inv0 := -1 ## ticks in which the user cannot be hit
	var inv1 := -1
	var step := false ## an evasive special that never hits
	# Bow shots. An upward shot can also strike with the bow, so it has windows as well.
	var shot := false
	var shot_at := 0 ## release tick
	var shot_dmg := 0
	var shot_kb := 0
	var shot_growth := 0
	var shot_angle := 0
	var shot_x := 0 ## arrow centre at release, px from the feet
	var shot_y := 0
	var shot_w := 0
	var shot_h := 0
	var shot_vx := 0 ## sub-units per tick
	var shot_vy := 0
	var shot_g := 0 ## sub-units per tick squared
	var shot_range := 0
	var shot_life := 0
	var falloff_from := 0
	var falloff_pct := 100
	var tilt := 0 ## degrees the archer can raise or lower the shot
	var charge_at := -1
	var aim_from := -1 ## ticks in which the archer can walk
	var aim_to := -1


## Only the attacks the controls can actually select with this equipment.
class Kit extends RefCounted:
	var ground: Array[Move] = []
	var air: Array[Move] = []
	var light_reach := 0 ## typical reach of the quick ground attacks
	var long_reach := 0 ## furthest reach of any ground attack
	var opener := -1 ## first move of the standard combo
	var chain_dmg := 0 ## damage of the rest of the combo
	var combo: Array[Move] = []
	var kind := "" ## weapon kind, empty for bare hands
	var carry := 60 ## percent of light_reach at which to strike
	var shots: Array[Move] = [] ## bow shots that can be fired from the ground
	var shot_reach := 0 ## furthest px any shot flies
	var shot_spot := 0 ## px at which the bow does full damage and stays safe, 0 without one


## Everything about one character. Move indices always match the simulation.
class Book extends RefCounted:
	var id := ""
	var taught := "" ## whose techniques these are. A custom fighter learns them from somebody else
	var ult_id := "" ## whose ultimate this fighter casts. A custom fighter can borrow one
	var style := {}
	var step: Move = null ## the evasive special, if there is one
	var parry: Move = null ## the counter stance, if there is one
	var crouch := 0 ## px, height while ducking
	var rise := PackedInt32Array() ## px above the floor, by ticks after a held jump was pressed
	var moves: Array[Move] = []
	var by_id: Dictionary = {}
	var unarmed := Kit.new()
	var armed := Kit.new()
	var run := 0
	var sprint := 0
	var air_speed := 0
	var air_accel := 0
	var gravity := 0
	var fall := 0
	var jump_height := 0
	var djump_height := 0
	var height := 0
	var half_w := 0
	var ledge_reach := 0
	var landing_roll := false
	var rec_rise := 0
	var rec_travel := 0
	var airdodge := 0
	var prefer: Dictionary = {}
	var aggression := 50
	var air_love := 40
	var style_range := 0


static func read(l: Dictionary) -> Book:
	var book := Book.new()
	book.id = l["id"]
	book.ult_id = str(l.get("ultimate_id", l["id"]))
	# Technique follows the moves, so a custom fighter plays like the one who taught them.
	var custom: Variant = l.get("custom")
	var taught: Variant = custom.get("moveset", l["id"]) if custom is Dictionary else l["id"]
	book.taught = str(l.get("moveset_id", taught))
	book.style = STYLES.get(book.taught, {})
	var p: PackedInt32Array = l["p"]
	book.run = p[L.P.RUN]
	book.sprint = p[L.P.SPRINT]
	book.air_speed = p[L.P.AIR_SPEED]
	book.air_accel = p[L.P.AIR_ACCEL]
	book.gravity = p[L.P.GRAVITY]
	book.fall = p[L.P.FALL]
	book.jump_height = p[L.P.JUMP_HEIGHT]
	book.djump_height = L.apex(p[L.P.DJUMP_V], p[L.P.GRAVITY]) / SUB
	book.height = p[L.P.HEIGHT] / SUB
	book.half_w = p[L.P.HALF_W] / SUB
	book.ledge_reach = p[L.P.LEDGE_REACH] / SUB
	book.landing_roll = p[L.P.LANDING_ROLL] == 1
	book.airdodge = p[L.P.AIRDODGE_V] * 14 / SUB
	for m: Dictionary in l["moves"]:
		var move := _move(m, p, l["move_index"])
		move.index = book.moves.size()
		move.armed_index = l["move_index"].get("weapon_" + move.id, move.index)
		book.moves.append(move)
		book.by_id[move.id] = move
		if move.step:
			book.step = move
		if move.counter:
			book.parry = move
	for box: Array in l["hurt"]["crouch"]:
		book.crouch = maxi(book.crouch, -int(box[1]))
	var up_v := p[L.P.JUMP_V]
	var up_y := 0
	for t: int in 45:
		if t > p[L.P.JUMPSQUAT]:
			up_y = maxi(0, up_y + up_v)
			up_v -= p[L.P.GRAVITY]
		book.rise.append(up_y / SUB)
	_fill_kit(book, book.unarmed, l["combo"])
	_fill_kit(book, book.armed, l["weapon_combo"])
	var weapon: Dictionary = l.get("weapon", {})
	book.armed.kind = str(weapon.get("kind", "staff"))
	book.armed.carry = maxi(int(CARRY.get(book.armed.kind, 60)), int(book.style.get("tip", 0)))
	book.unarmed.carry = maxi(60, int(book.style.get("tip", 0)))
	var up: Move = book.by_id.get("special_u")
	if up != null:
		book.rec_rise = up.rise
		book.rec_travel = maxi(up.travel, 60)
	var hints: Dictionary = l.get("ai", {})
	book.style_range = roundi(float(hints.get("range", book.unarmed.light_reach)))
	book.aggression = clampi(roundi(float(hints.get("aggression", 50))), 0, 100)
	book.air_love = clampi(roundi(float(hints.get("air", 40))), 0, 100)
	for id: Variant in hints.get("prefer", []):
		if book.by_id.has(str(id)):
			var preferred: Move = book.by_id[str(id)]
			book.prefer[preferred.index] = true
			book.prefer[preferred.armed_index] = true
	return book


static func _fill_kit(book: Book, kit: Kit, combo: Array) -> void:
	var quick := 0
	var quick_count := 0
	for base: Move in book.moves:
		if base.id.begins_with("weapon_"):
			continue
		var move := book.moves[base.armed_index] if kit == book.armed else base
		if move.windows.is_empty() and not move.counter and not move.shot:
			continue
		if move.kind == Kind.AIR:
			kit.air.append(move)
		elif move.kind == Kind.SPECIAL:
			kit.ground.append(move)
			if not move.recovery:
				kit.air.append(move)
		elif move.kind == Kind.GRAB:
			kit.ground.append(move)
		elif move.kind == Kind.GROUND and combo.find(move.id) <= 0:
			kit.ground.append(move)
			kit.long_reach = maxi(kit.long_reach, move.reach)
			if move.first <= 12 and move.reach > 0:
				quick += move.reach
				quick_count += 1
	kit.light_reach = quick / quick_count if quick_count > 0 else 70
	for move: Move in kit.ground:
		if move.shot and absi(move.shot_vy) * 4 <= move.shot_vx:
			kit.shots.append(move)
			kit.shot_reach = maxi(kit.shot_reach, move.shot_range)
			# Inside the full-damage distance, with room for the opponent to step back.
			kit.shot_spot = maxi(kit.shot_spot, mini(520, move.falloff_from * 7 / 10))
	for i: int in combo.size():
		var step: Move = book.by_id[combo[i]]
		kit.combo.append(step)
		if i == 0:
			kit.opener = step.index
		else:
			kit.chain_dmg += step.dmg


static func _move(m: Dictionary, p: PackedInt32Array, index: Dictionary) -> Move:
	var out := Move.new()
	out.id = m["id"]
	var id := out.id.trim_prefix("weapon_")
	var ex: Dictionary = m["extra"]
	out.free_at = int(m["iasa"])
	out.stamina = int(m["stamina"])
	out.recovery = bool(ex.get("recovery", false))
	out.helpless = bool(ex.get("helpless", false))
	out.counter = m.has("counter")
	if out.counter:
		out.counter_at = int(m["counter"][0])
	if m.has("charge"):
		out.chargeable = true
		out.charge_max = int(m["charge"]["max"])
		out.charge_at = int(m["charge"]["at"])
	if id.begins_with("air_"):
		out.kind = Kind.AIR
		out.button = C.IN_LIGHT
	elif id.begins_with("special_"):
		out.kind = Kind.SPECIAL
		out.slot = "nsud".find(id.substr(8, 1))
		out.button = C.IN_SPECIAL
	elif id == "grab":
		out.kind = Kind.GRAB
		out.button = C.IN_GRAB
	elif id.begins_with("throw_"):
		out.kind = Kind.THROW
	else:
		out.button = C.IN_HEAVY if id.begins_with("heavy") else C.IN_LIGHT
	out.dirs = {
		"light_side": 1, "heavy_side": 1, "special_s": 1, "air_f": 1, "grab": 1, "air_b": 2,
		"light_up": 5, "heavy_up": 5, "special_u": 5, "air_u": 4,
		"light_down": 9, "heavy_down": 9, "special_d": 9, "air_d": 8,
	}.get(id, 0)
	if m.has("cancel"):
		out.cancel_from = int(m["cancel"]["from"])
		out.hit_cancel_from = int(m["cancel"]["hit_from"])
		for into: Variant in m["cancel"]["into"]:
			if index.has(into):
				out.cancel_into.append(index[into])
			elif str(into) == "jump":
				out.hit_jump = true
		for into: Variant in m["cancel"]["hit_into"]:
			if index.has(into):
				out.hit_cancel_into.append(index[into])
			elif str(into) == "jump":
				out.hit_jump = true
			elif str(into) == "block":
				out.hit_guard = true

	# Play the motion through once to learn how far the move carries its user.
	var hits: Array = m["hits"]
	var starts := PackedInt32Array()
	var groups := {}
	for h: Dictionary in hits:
		out.first = mini(out.first, int(h["from"]))
		out.last = maxi(out.last, int(h["to"]))
		groups[h["group"]] = maxi(groups.get(h["group"], 0), h["dmg"])
		if int(h["base_kb"]) + int(h["growth"]) > out.kb + out.growth:
			out.kb = int(h["base_kb"])
			out.growth = int(h["growth"])
			out.angle = int(h["angle"])
		if not starts.has(int(h["from"])):
			starts.append(int(h["from"]))
	if m.has("invuln"):
		out.inv0 = int(m["invuln"][0])
		out.inv1 = int(m["invuln"][1])
	if ex.has("projectile"):
		_read_shot(out, ex, p)
	for damage: int in groups.values():
		out.dmg += damage
	out.dmg = out.dmg * p[L.P.DAMAGE_PCT] / 100
	out.step = out.kind == Kind.SPECIAL and hits.is_empty() and not out.counter and not out.recovery and not out.shot
	var glide: Array = ex.get("glide", [-1, -1])
	for q: Dictionary in m["motion"]:
		out.sets_x = out.sets_x or not q["keep_x"]
		out.sets_y = out.sets_y or not q["keep_y"]
	var total := mini(int(m["total"]), 90)
	var x := 0
	var y := 0
	var vx := 0
	var vy := 0
	var airborne := false
	for t: int in range(0, total + 1):
		for q: Dictionary in m["motion"]:
			if int(q["at"]) == t:
				if not q["keep_x"]:
					vx = int(q["vx"]) * SUB / 60 + (0 if q["set"] else vx)
				if not q["keep_y"]:
					vy = int(q["vy"]) * SUB / 60 + (0 if q["set"] else vy)
					airborne = airborne or vy < 0
		if airborne:
			vy = mini(vy + p[L.P.GRAVITY], p[L.P.FALL])
			y += vy
		elif not out.step or t < int(glide[0]) or t > int(glide[1]):
			var f := p[L.P.FRICTION] * 65 / 100
			vx = maxi(0, vx - f) if vx > 0 else mini(0, vx + f)
			y += maxi(0, vy)
		x += vx
		out.rise = maxi(out.rise, -y / SUB)
		if absi(x / SUB) > absi(out.travel):
			out.travel = x / SUB
		if starts.has(t):
			for h: Dictionary in hits:
				if int(h["from"]) == t:
					var b: Array = h["box"]
					var w := PackedInt32Array([t, x / SUB + int(b[0]), y / SUB + int(b[1]), int(b[2]), int(b[3]),
						int(h["dmg"]) * p[L.P.DAMAGE_PCT] / 100, int(h["base_kb"]), int(h["growth"]),
						1 << int(h["group"]), x / SUB])
					out.windows.append(w)
					out.reach = maxi(out.reach, w[1] + w[3])
					out.back = mini(out.back, w[1])
					out.top = mini(out.top, w[2])
					out.bottom = maxi(out.bottom, w[2] + w[4])
	return out


static func _read_shot(out: Move, ex: Dictionary, p: PackedInt32Array) -> void:
	var shot: Dictionary = ex["projectile"]
	var hit: Dictionary = shot["hit"]
	out.shot = true
	out.shot_at = int(shot["at"])
	out.first = mini(out.first, out.shot_at)
	out.last = maxi(out.last, out.shot_at)
	out.shot_dmg = int(hit["dmg"]) * p[L.P.DAMAGE_PCT] / 100
	out.shot_kb = int(hit["base_kb"])
	out.shot_growth = int(hit["growth"])
	out.shot_angle = int(hit["angle"])
	out.shot_x = int(shot["x"])
	out.shot_y = int(shot["y"])
	out.shot_w = int(shot["w"])
	out.shot_h = int(shot["h"])
	out.shot_vx = maxi(1, int(shot["vx"]) * SUB / 60)
	out.shot_vy = int(shot["vy"]) * SUB / 60
	out.shot_g = int(shot.get("gravity", 0)) * SUB / 3600
	out.shot_life = int(shot["life"])
	out.shot_range = int(shot["range"])
	out.falloff_from = int(shot.get("falloff_from", out.shot_range))
	out.falloff_pct = int(shot.get("falloff_pct", 100))
	if ex.has("aim"):
		out.aim_from = int(ex["aim"]["from"])
		out.aim_to = int(ex["aim"]["to"])
		out.tilt = int(ex["aim"].get("tilt", Sim.AIM_TILT if absi(out.shot_vy) * 4 <= out.shot_vx else 0))
