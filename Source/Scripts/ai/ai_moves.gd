extends RefCounted
## What a computer player knows about a character's moves, worked out from the compiled loadout.
## All distances are world px and all times are ticks. Nothing here changes during a match.
@warning_ignore_start("integer_division")

const L = preload("res://Scripts/sim/loadout.gd")
const C = preload("res://Scripts/sim/sim_const.gd")
const SUB := C.SUB

enum Kind { GROUND, AIR, SPECIAL, GRAB, THROW }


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
	var dirs := 0 ## 1 forward, 2 back, 4 up, 8 down
	var button := 0


## Only the attacks the controls can actually select with this equipment.
class Kit extends RefCounted:
	var ground: Array[Move] = []
	var air: Array[Move] = []
	var light_reach := 0 ## typical reach of the quick ground attacks
	var long_reach := 0 ## furthest reach of any ground attack
	var opener := -1 ## first move of the standard combo
	var chain_dmg := 0 ## damage of the rest of the combo
	var combo: Array[Move] = []


## Everything about one character. Move indices always match the simulation.
class Book extends RefCounted:
	var id := ""
	var moves: Array[Move] = []
	var by_id: Dictionary = {}
	var unarmed := Kit.new()
	var armed := Kit.new()
	var run := 0
	var sprint := 0
	var air_speed := 0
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
	var p: PackedInt32Array = l["p"]
	book.run = p[L.P.RUN]
	book.sprint = p[L.P.SPRINT]
	book.air_speed = p[L.P.AIR_SPEED]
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
	_fill_kit(book, book.unarmed, l["combo"])
	_fill_kit(book, book.armed, l["weapon_combo"])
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
		if move.windows.is_empty() and not move.counter:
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
	if m.has("charge"):
		out.chargeable = true
		out.charge_max = int(m["charge"]["max"])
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
	for damage: int in groups.values():
		out.dmg += damage
	out.dmg = out.dmg * p[L.P.DAMAGE_PCT] / 100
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
		else:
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
