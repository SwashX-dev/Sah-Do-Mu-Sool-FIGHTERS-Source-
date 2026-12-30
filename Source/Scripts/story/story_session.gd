extends RefCounted
@warning_ignore_start("integer_division")
## Local match session that also referees a story mission. It reads the simulation, counts what the hero
## really did and ends the match through the simulation, so the normal finish still plays.
##
## A mission is either a plain match (steps empty: the match decides) or a list of steps done in order.
## One step: {"do": one of DOES, "count": n, "text": String}.

signal step_done(index: int)
signal phase_started(index: int)
signal target_changed(at: Vector2)

const C := preload("res://Scripts/sim/sim_const.gd")
const Sim := preload("res://Scripts/sim/match_sim.gd")

const DOES: Array[String] = ["hit", "damage", "combo", "light", "heavy", "special", "air", "armed", "throw", "launch",
	"block", "dodge", "counter", "recover", "marker", "ultimate", "survive", "bell", "landing", "knockout",
	"duck", "punch", "kick"]
const LAUNCH_FORCE := 350 ## event knockback at which a hit sends the victim tumbling
const COUNTER_TICKS := 75 ## time to answer after a block or a dodge
const THREAT_X := 340
const THREAT_Y := 280
const OFFSTAGE_TICKS := 8
const MARKER_REACH := 74
const BELL_REACH := 125
const FEED_TICKS := 96 ## a gentle teacher throws one light strike this often
const FEED_REACH := 84
const DEMONSTRATIONS := {"light": C.IN_LIGHT, "heavy": C.IN_HEAVY, "special": C.IN_SPECIAL, "light_down": C.IN_DOWN | C.IN_LIGHT}

var sim: Sim
var kind := "duel"
var steps: Array = []
var allies: Array[int] = []
var enemies: Array[int] = []
var heroes := 1 ## human seats from slot 0, including a remote partner
var restriction := ""
var reedbank := {} ## seat -> story-only competitor id
var refill := false ## opponents of an objective never run out of stocks
var full_stocks := 3
var hero_stocks := 0 ## carried between gauntlet rounds, 0 = as configured
var hero_damage := 0
var enemy_stocks := 0
var start_damage := 0 ## percent on every fighter, for one-touch matches
var limit := 0 ## the hero fails at this much damage taken, percent. 0 = no limit
var to_the_bell := false ## score attack: play the whole clock, then compare with the goal
var protect := false
var passive := false ## a teaching partner who never starts an attack, except to feed a defense drill
var jump_limit := -1
var jumps := 0
var first_ultimate := false
var exam := false
var showing := false
var bell_ticks := 0
var in_ring := false
var secret_falls := 0 ## knocking the opponent out this often wins outright
var phases: Array = []

var outcome := 0 ## 1 won, -1 lost, 0 left to the match itself
var reason := "" ## why it was lost: stocks, ally, time or limit
var secret := false
var step := 0
var phase := 0
var fight_ticks := 0
var counts := {}

var _events: Array = []
var _wait_release := true
var _base := {}
var _step_tick := 0
var _swings := PackedInt32Array()
## These are player-specific. A partner cannot finish someone else's dodge,
## land their jump or inherit a counter window from a previous stock.
var _tracks: Array[Dictionary] = []
var _opening: int:
	get: return int(_tracks[0].opening) if not _tracks.is_empty() else 0
var _off_ticks: int:
	get: return int(_tracks[0].off) if not _tracks.is_empty() else 0
var _left := 0
var _right := 0
var _spots: Array[Vector2] = []
var _lesson_move := ""
var _exam_strike := false


func start(p_sim: RefCounted, _cfg: Dictionary) -> void:
	sim = p_sim as Sim
	for id in DOES:
		counts[id] = 0
	counts.merge({"signatures": 0, "ult_hits": 0, "pickups": 0}, true)
	_swings.resize(C.MAX_FIGHTERS)
	for i in heroes:
		_tracks.append({"last_strike": -60, "opening": 0, "reply": -1, "pending": {}, "credited": -1, "off": 0, "jumped": false, "landed": false, "ducked": false})
	if hero_stocks > 0:
		put(0, C.F.STOCKS, hero_stocks)
		put(0, C.F.DAMAGE, hero_damage)
	for i in enemies:
		if enemy_stocks > 0 or refill:
			put(i, C.F.STOCKS, enemy_stocks if enemy_stocks > 0 else full_stocks)
		if first_ultimate:
			put(i, C.F.ULT_METER, C.ULT_MAX)
	if kind == "guard":
		if heroes == 2:
			put(1, C.F.STOCKS, 1)
		for i in allies:
			put(i, C.F.STOCKS, 1)
	if kind == "exchange" or restriction == "heavy":
		for i in heroes:
			sim.call(&"_equip", i, 1)
	if sim.cfg.get("weapons", false):
		for i: int in reedbank:
			if reedbank[i] in ["tae", "sol"]:
				sim.call(&"_equip", i, 1)
	if start_damage > 0:
		for i in heroes + allies.size() + enemies.size():
			put(i, C.F.DAMAGE, start_damage * 10)
	var first := true
	for solid: Array in sim.arena.get("solids", []):
		# [x, y, width, height] in world pixels
		var a := int(solid[0]) * C.SUB
		var z := (int(solid[0]) + int(solid[2])) * C.SUB
		_left = a if first else mini(_left, a)
		_right = z if first else maxi(_right, z)
		first = false
	for s: Dictionary in steps:
		if s["do"] == "marker":
			_spots = marker_route(sim.arena, int(s["count"]))
		elif s["do"] in ["landing", "bell"]:
			# Pick the widest solid floor. Never mark a chasm or require a high-jump build.
			var floor_rect: Array = sim.arena["solids"][0]
			for solid: Array in sim.arena["solids"]:
				if float(solid[2]) > float(floor_rect[2]):
					floor_rect = solid
			for k in int(s["count"]):
				var x := float(floor_rect[0]) + 0.5 * float(floor_rect[2])
				if s["do"] == "landing":
					x = _landing_x(sim.arena, floor_rect, 1 if k % 2 == 0 else -1)
				_spots.append(Vector2(x, float(floor_rect[1])))
	_begin_step()


## The button that started or resumed the match must not also attack.
func hold_input() -> void:
	_wait_release = true


func advance(local_inputs: PackedInt32Array) -> int:
	if sim == null:
		return 0
	var inputs := local_inputs.duplicate()
	if _wait_release and not inputs.is_empty():
		if inputs[0] == 0:
			_wait_release = false
		inputs[0] = 0
	if sim.S[C.H.PHASE] == C.Ph.FIGHT:
		if showing or kind == "riposte":
			_teach(inputs)
		elif _feeding():
			_feed(inputs)
		if not passive and not reedbank.is_empty():
			_reedbank_style(inputs)
		if not restriction.is_empty():
			_rules(inputs)
	sim.step(inputs)
	if sim.S[C.H.PHASE] == C.Ph.FIGHT and outcome == 0:
		fight_ticks += 1
		_watch()
	elif reason == "" and outcome == 0 and sim.S[C.H.PHASE] == C.Ph.GAME_SET and _total(C.F.STOCKS) <= 0:
		# The last side standing ends the match inside the simulation, before the referee sees it.
		if _score_reached():
			outcome = 1
		else:
			reason = "stocks"
	_events.append_array(sim.events)
	return 1


func poll_events() -> Array:
	var out := _events
	_events = []
	return out


func status() -> Dictionary:
	return {"ping": 0, "rollback": 0, "stalled": false, "quality": 4, "desync": false}


func finish() -> void:
	sim = null
	_events = []


func value(slot: int, field: int) -> int:
	return int(sim.S[C.H.SIZE + slot * C.F.SIZE + field]) if sim != null else 0


func put(slot: int, field: int, number: int) -> void:
	sim.S[C.H.SIZE + slot * C.F.SIZE + field] = number


# ---------------------------------------------------------------- progress
func goal() -> int:
	return int(steps[step]["count"]) if step < steps.size() else 0


## Progress in the current step.
func amount() -> int:
	return _reading(str(steps[step]["do"])) if step < steps.size() else 0


func _total(field: int) -> int:
	return value(0, field) + (value(1, field) if heroes == 2 else 0)


func _reading(what: String) -> int:
	match what:
		"hit":
			return _total(C.F.HITS) - int(_base["hit"])
		"damage":
			return (_total(C.F.DMG_DEALT) - int(_base["damage"])) / 10
		"survive":
			return (fight_ticks - _step_tick) / C.TICK_RATE
		"knockout":
			return _total(C.F.KOS)
		"combo":
			return int(counts["combo"])
	return int(counts[what]) - int(_base.get(what, 0))


func _begin_step() -> void:
	_base = counts.duplicate()
	_base["hit"] = _total(C.F.HITS)
	_base["damage"] = _total(C.F.DMG_DEALT)
	_step_tick = fight_ticks
	counts["combo"] = 0
	if kind == "demo" and step < steps.size():
		_lesson_move = str(steps[step]["do"])
		if _lesson_move == "punch":
			_lesson_move = "light"
		elif _lesson_move == "kick":
			_lesson_move = "heavy" if kick_button(enemies[0]) == C.IN_HEAVY else "light_down"
		showing = DEMONSTRATIONS.has(_lesson_move)
	if step < steps.size() and steps[step]["do"] == "ultimate":
		for i in heroes:
			put(i, C.F.ULT_METER, C.ULT_MAX)


## Short patterns complement the regular AI. No forced hits, teleporting or
## recovery overrides. Counter drills still give the instructor priority.
func _reedbank_style(inputs: PackedInt32Array) -> void:
	for seat: int in reedbank:
		if seat >= inputs.size() or value(seat, C.F.GROUNDED) == 0 or value(seat, C.F.STATE) in [C.St.KO, C.St.RESPAWN]:
			continue
		if (showing or kind == "riposte") and seat == enemies[0]:
			continue
		var targets: Array = enemies if allies.has(seat) else ([0, 1] if heroes == 2 else [0])
		var distance := 1000000
		var toward := 0
		for slot: int in targets:
			var dx := value(slot, C.F.X) - value(seat, C.F.X)
			if value(slot, C.F.STOCKS) > 0 and absi(dx) < distance:
				distance = absi(dx)
				toward = C.IN_RIGHT if dx > 0 else C.IN_LEFT
		if distance > 285 * C.SUB:
			continue
		var beat := fight_ticks % 168
		match str(reedbank[seat]):
			"mira":
				# Two changes of level, a short guard, then the return kick.
				if beat in [0, 1, 7, 8]:
					inputs[seat] = C.IN_DOWN
				elif beat >= 10 and beat < 24:
					inputs[seat] = C.IN_BLOCK
				elif beat == 25:
					inputs[seat] = toward | C.IN_LIGHT
			"tae":
				if distance >= 136 * C.SUB and beat in [12, 96]:
					inputs[seat] = toward | C.IN_HEAVY
			"sol":
				if distance < 154 * C.SUB and beat in [7, 21, 49]:
					inputs[seat] = toward | C.IN_LIGHT


## Restrictions live entirely in this round. Neither the player's loadout nor
## the cached roster is edited. Their named opponent does the usual coaching.
func _rules(inputs: PackedInt32Array) -> void:
	for i in mini(heroes, inputs.size()):
		match restriction:
			"grounded":
				inputs[i] &= ~C.IN_JUMP
			"close", "reality":
				inputs[i] &= ~(C.IN_SPECIAL | C.IN_ULTIMATE)
			"precise":
				inputs[i] &= ~C.IN_LIGHT
			"patient":
				if fight_ticks - int(_tracks[i].last_strike) < 35:
					inputs[i] &= ~(C.IN_LIGHT | C.IN_HEAVY)
			"heavy":
				inputs[i] &= ~C.IN_WEAPON
				if value(i, C.F.WEAPON) == 0 and value(i, C.F.STOCKS) > 0:
					sim.call(&"_equip", i, 1)
				put(i, C.F.DURABILITY, value(i, C.F.DURABILITY_MAX))


## Read the equipped moveset, including custom students. Neutral Heavy is a palm
## or a punch for some students, whose grounded Down + Light is always a kick.
func kick_button(seat := 0) -> int:
	var kit: Dictionary = sim.loadouts[seat]
	return C.IN_HEAVY if kit.moves[kit.move_index.heavy_side].trail == "foot" else C.IN_DOWN | C.IN_LIGHT


func _nearest_learner(teacher: int) -> int:
	if heroes == 2 and (value(0, C.F.STOCKS) <= 0 or (value(1, C.F.STOCKS) > 0
			and absi(value(1, C.F.X) - value(teacher, C.F.X)) < absi(value(0, C.F.X) - value(teacher, C.F.X)))):
		return 1
	return 0


## Instructors use normal buttons. Let the CPU handle approach, recovery and facing.
## Show the requested technique before accepting a copy. In the exam George alternates
## his palm with a heavy strike, leaving the student an opening for a return hit.
func _teach(inputs: PackedInt32Array) -> void:
	var teacher := enemies[0]
	if teacher >= inputs.size() or value(teacher, C.F.GROUNDED) == 0:
		return
	var learner := _nearest_learner(teacher)
	var dx := value(learner, C.F.X) - value(teacher, C.F.X)
	if kind == "riposte" and (absi(dx) > 160 * C.SUB or absi(value(learner, C.F.Y) - value(teacher, C.F.Y)) > 110 * C.SUB):
		return
	if dx * value(teacher, C.F.FACING) < 0:
		inputs[teacher] = C.IN_LEFT if dx < 0 else C.IN_RIGHT
		return
	var button := int(DEMONSTRATIONS[_lesson_move]) if showing else (C.IN_SPECIAL if _swings[teacher] % 2 == 0 else C.IN_HEAVY)
	inputs[teacher] = button if fight_ticks % 6 == 0 else 0


func _feeding() -> bool:
	return passive and step < steps.size() and steps[step]["do"] in ["block", "dodge", "counter"] and not enemies.is_empty()


## In a passive defense lesson the teacher walks in, throws one light strike and waits.
func _feed(inputs: PackedInt32Array) -> void:
	var teacher := enemies[0]
	if teacher >= inputs.size() or value(teacher, C.F.GROUNDED) == 0 or value(teacher, C.F.STATE) > C.St.CROUCH:
		return
	var learner := _nearest_learner(teacher)
	# In the dojo the third seat starts on the side platform, above the students.
	if value(teacher, C.F.PLATFORM) >= 0 and value(learner, C.F.Y) > value(teacher, C.F.Y):
		inputs[teacher] = C.IN_DOWN | C.IN_JUMP
		return
	var dx := value(learner, C.F.X) - value(teacher, C.F.X)
	var toward := C.IN_LEFT if dx < 0 else C.IN_RIGHT
	if absi(dx) > FEED_REACH * C.SUB or dx * value(teacher, C.F.FACING) < 0:
		inputs[teacher] = toward | C.IN_WALK
	elif absi(value(learner, C.F.Y) - value(teacher, C.F.Y)) <= 70 * C.SUB and (fight_ticks - _step_tick) % FEED_TICKS == FEED_TICKS - 1:
		inputs[teacher] = C.IN_LIGHT


## World position of the current marker, INF when this step has none.
func marker() -> Vector2:
	if step >= steps.size() or steps[step]["do"] not in ["marker", "bell", "landing"] or outcome != 0:
		return Vector2.INF
	return _spots[mini(amount(), _spots.size() - 1)]


## A high jumper descending through a low platform lands there instead of
## reaching the floor. Search on the same side for the nearest open column.
static func _landing_x(arena: Dictionary, floor_rect: Array, side: int) -> float:
	var width := float(floor_rect[2])
	var center := float(floor_rect[0]) + 0.5 * width
	var offset := width * 0.11
	for n in ceili(width / 16.0):
		for direction: int in [1, -1]:
			var distance := offset + direction * n * 8.0
			if distance < MARKER_REACH + 8 or distance > width * 0.5 - MARKER_REACH:
				continue
			var x := center + side * distance
			var clear := true
			for p: Array in arena.get("platforms", []):
				var height := float(floor_rect[1]) - float(p[1])
				if height > 0 and height < 240 and x > float(p[0]) - 48 and x < float(p[0] + p[2]) + 48:
					clear = false
					break
			if clear:
				return x
	return center + side * offset


## Respect the last two trips where possible. Flat courses have only two
## endpoints, so alternate them instead of repeating the current mark.
static func marker_route(arena: Dictionary, count: int) -> Array[Vector2]:
	var spots: Array[Vector2] = []
	for p: Array in arena.get("platforms", []):
		spots.append(Vector2(float(p[0]) + float(p[2]) * 0.5, float(p[1])))
	for s: Array in arena.get("solids", []):
		for part: float in ([0.14, 0.86] if float(s[2]) > 700.0 else [0.5]):
			spots.append(Vector2(float(s[0]) + float(s[2]) * part, float(s[1])))
	var out: Array[Vector2] = []
	var remember := mini(2, spots.size() - 1)
	var at := Vector2(float(arena["spawns"][0][0]), float(arena["spawns"][0][1]))
	for n in count:
		var best := spots[0]
		var far := -1.0
		for q in spots:
			var used := out.slice(maxi(0, out.size() - remember)).has(q)
			if not used and at.distance_to(q) > far:
				far = at.distance_to(q)
				best = q
		out.append(best)
		at = best
	return out


# ---------------------------------------------------------------- referee
## A score attack continues for a personal best, but losing the last stock
## cannot take away a qualifying score. Other mission types require survival.
func _score_reached() -> bool:
	return to_the_bell and goal() > 0 and amount() >= goal()



func _watch() -> void:
	for track in _tracks:
		track.opening = maxi(0, int(track.opening) - 1)
		track.landed = false
	for e: Array in sim.events:
		_note(e)
	if jump_limit >= 0 and jumps > jump_limit:
		_lose("jumps")
		return
	for i in heroes:
		_resolve_dodges(_tracks[i])
		_watch_duck(i, _tracks[i])
		counts["combo"] = maxi(int(counts["combo"]), value(i, C.F.COMBO_HITS))
	if refill:
		for i in enemies:
			if value(i, C.F.STOCKS) < full_stocks:
				put(i, C.F.STOCKS, full_stocks)
	in_ring = false
	for i in heroes:
		_watch_recovery(i, _tracks[i])
		if _watch_marker(i):
			break
	_watch_boss()
	if outcome != 0:
		return
	# Out of stocks loses at once. In a team battle the partner may still win it.
	if _total(C.F.STOCKS) <= 0 and (allies.is_empty() or protect or kind == "assist"):
		if _score_reached():
			_decide(true)
		else:
			_lose("stocks")
		return
	if protect:
		if heroes == 2 and (value(0, C.F.STOCKS) < 1 or value(1, C.F.STOCKS) < 1):
			_lose("ally")
			return
		for i in allies:
			if value(i, C.F.STOCKS) <= 0:
				_lose("ally")
				return
	if limit > 0 and _total(C.F.DMG_TAKEN) >= limit * 10:
		_lose("limit")
		return
	if steps.is_empty():
		return
	# One tick before the clock runs out, so the simulation never ranks the sides itself.
	var bell := int(sim.cfg.get("time", 0)) > 0 and sim.S[C.H.TIME_LEFT] <= 1
	if to_the_bell:
		if bell:
			_decide(amount() >= goal())
	elif amount() >= goal() or (bell and _stood_long_enough()):
		step_done.emit(step)
		if step + 1 >= steps.size():
			_decide(true)
		else:
			step += 1
			_begin_step()
			target_changed.emit(marker())
	elif bell:
		_lose("time")


## The last bell comes one tick early, so a stand as long as the match still counts. A shorter one does not.
func _stood_long_enough() -> bool:
	return steps[step]["do"] == "survive" and step == steps.size() - 1 and fight_ticks - _step_tick >= goal() * C.TICK_RATE - 2


func _note(e: Array) -> void:
	var who := int(e[1])
	var hero := who >= 0 and who < heroes
	match int(e[0]):
		C.Ev.JUMP, C.Ev.DJUMP:
			if hero:
				jumps += 1
				_tracks[who].jumped = true
		C.Ev.LAND:
			if hero:
				_tracks[who].landed = _tracks[who].jumped
				_tracks[who].jumped = false
		C.Ev.SWING, C.Ev.SPECIAL, C.Ev.ULTIMATE:
			# A special emits SWING and then SPECIAL in the same tick.
			if who >= 0 and int(e[0]) != C.Ev.SPECIAL:
				_swings[who] += 1
			if (showing or (exam and kind == "riposte")) and who == enemies[0] and int(e[0]) == C.Ev.SWING:
				var move := str(sim.loadouts[who].moves[int(e[4])].id).trim_prefix("weapon_")
				_exam_strike = move == "special_n" or move.begins_with("heavy")
				if showing and move.begins_with(_lesson_move):
					showing = false
			if hero:
				_tracks[who].last_strike = fight_ticks
				if int(e[0]) == C.Ev.SWING and not (value(who, C.F.FLAGS) & C.FL_AIR_START):
					_note_strike(sim.loadouts[who].moves[int(e[4])])
				counts["ultimate"] += int(int(e[0]) == C.Ev.ULTIMATE)
				counts["signatures"] += int(int(e[0]) == C.Ev.SPECIAL)
		C.Ev.ULT_IMPACT:
			counts["ult_hits"] += int(hero and int(e[4]) >= 0)
		C.Ev.PICKUP:
			counts["pickups"] += int(hero)
		C.Ev.THROW:
			counts["throw"] += int(hero)
		C.Ev.BLOCKED:
			if hero:
				counts["block"] += 1
				_open_counter(_tracks[who], int(e[4]))
				_tracks[who].pending.erase(int(e[4]))
		C.Ev.COUNTER:
			if hero:
				_open_counter(_tracks[who], int(e[4]))
				_tracks[who].pending.erase(int(e[4]))
		C.Ev.DODGE, C.Ev.ROLL:
			if hero:
				_note_dodge(who)
		C.Ev.HIT:
			if hero:
				# Allow a beginner to miss indefinitely without being launched off the mat.
				if _feeding() and int(e[4]) == enemies[0]:
					put(who, C.F.KBX, 0)
					put(who, C.F.KBY, 0)
					put(who, C.F.DAMAGE, maxi(0, value(who, C.F.DAMAGE) - int(e[5])))
				_tracks[who].pending.erase(int(e[4]))
				_tracks[who].opening = 0
				_tracks[who].jumped = false
			elif int(e[4]) >= 0 and int(e[4]) < heroes and enemies.has(who):
				if restriction == "control":
					put(who, C.F.KBX, 0)
					put(who, C.F.KBY, 0)
				_note_hit(int(e[6]), who, int(e[4]))
		C.Ev.KO:
			if hero:
				_tracks[who].off = 0
				_tracks[who].opening = 0
				_tracks[who].jumped = false
				_tracks[who].pending.clear()


## Practice scores a grounded attack when it actually starts, even in empty space.
## The older light/heavy objectives still require a hit (see _note_hit).
func _note_strike(move: Dictionary) -> void:
	var id := str(move.id)
	if not (id.begins_with("light") or id.begins_with("heavy")):
		return
	var limb := str(move.get("trail", ""))
	if limb not in ["hand", "foot"]:
		return
	var practice := "punch" if limb == "hand" else "kick"
	counts[practice] += 1
	if showing:
		# Early practice can earn the bonus, but the student must still copy the demonstration.
		_base[practice] = counts[practice]


## One duck is one trip down. Kicking from a crouch does not count as a second one.
func _watch_duck(who: int, track: Dictionary) -> void:
	var state := value(who, C.F.STATE)
	if state == C.St.CROUCH and value(who, C.F.GROUNDED) == 1:
		counts["duck"] += int(not track.ducked)
		track.ducked = true
	elif not (value(who, C.F.IN_PREV) & C.IN_DOWN):
		track.ducked = false


## A move that connects several times is still one technique.
func _note_hit(force: int, victim: int, who := 0) -> void:
	var track := _tracks[who]
	if track.credited == _swings[who]:
		return
	track.credited = _swings[who]
	if force >= LAUNCH_FORCE:
		counts["launch"] += 1
	if _tracks[who].opening > 0 and (kind != "riposte" or track.reply == victim):
		counts["counter"] += 1
		_tracks[who].opening = 0
	var index := value(who, C.F.MOVE)
	var id := str(sim.loadouts[who].moves[index].id) if index >= 0 else ""
	var weapon: Dictionary = sim.loadouts[who].get("weapon", {})
	if value(who, C.F.WEAPON) == 1 and (id.begins_with("weapon_") or str(weapon.get("kind", "")) in ["short_bow", "longbow"]):
		counts["armed"] += 1
	id = id.trim_prefix("weapon_")
	for family: String in ["light", "heavy", "special", "air"]:
		if id.begins_with(family) and not showing:
			counts[family] += 1


## A dodge counts when a close opponent is attacking toward the hero and that attack ends without a hit.
func _note_dodge(who: int) -> void:
	for i in enemies:
		var dx := (value(who, C.F.X) - value(i, C.F.X)) / C.SUB
		var dy := (value(who, C.F.Y) - value(i, C.F.Y)) / C.SUB
		var ultimate := value(i, C.F.ULT_STAGE) > 0
		var aimed := dx * value(i, C.F.FACING) >= -40 and absi(dx) <= THREAT_X and absi(dy) <= THREAT_Y
		if ultimate or (value(i, C.F.STATE) == C.St.ATTACK and aimed):
			if exam and kind == "riposte" and not _exam_strike:
				continue
			_tracks[who].pending[i] = _swings[i]


func _open_counter(track: Dictionary, attacker: int) -> void:
	if exam and kind == "riposte" and not _exam_strike:
		return
	track.opening = COUNTER_TICKS
	track.reply = attacker


func _resolve_dodges(track: Dictionary) -> void:
	for i: int in track.pending.keys():
		if _swings[i] == track.pending[i] and (value(i, C.F.STATE) == C.St.ATTACK or value(i, C.F.ULT_STAGE) > 0):
			continue
		track.pending.erase(i)
		counts["dodge"] += 1
		track.opening = COUNTER_TICKS
		track.reply = i


func _watch_recovery(who: int, track: Dictionary) -> void:
	var state := value(who, C.F.STATE)
	if state == C.St.KO or state == C.St.RESPAWN:
		track.off = 0
		return
	var x := value(who, C.F.X)
	var grounded := value(who, C.F.GROUNDED) == 1
	if not grounded and state != C.St.LEDGE and state != C.St.LEDGE_CLIMB and (x < _left or x > _right):
		track.off += 1
	elif grounded:
		if track.off >= OFFSTAGE_TICKS and x >= _left and x <= _right:
			counts["recover"] += 1
		track.off = 0


func _watch_marker(who := 0) -> bool:
	var track := _tracks[who]
	var at := marker()
	if at == Vector2.INF or value(who, C.F.STATE) in [C.St.KO, C.St.RESPAWN]:
		return false
	var feet := Vector2(value(who, C.F.X), value(who, C.F.Y)) / C.SUB
	if kind in ["bell", "landing"]:
		var radius := BELL_REACH if kind == "bell" else MARKER_REACH
		in_ring = value(who, C.F.GROUNDED) == 1 and absf(feet.x - at.x) <= radius and absf(feet.y - at.y) <= 4.0
		if not in_ring or value(who, C.F.STATE) in [C.St.HITSTUN, C.St.TUMBLE, C.St.GRABBED, C.St.THROWN, C.St.DOWN, C.St.GUARDBREAK]:
			in_ring = false
			return false
		if kind == "bell":
			bell_ticks += 1
			counts["bell"] = bell_ticks / C.TICK_RATE
		elif track.landed:
			counts["landing"] += 1
			if amount() < goal():
				target_changed.emit(marker())
		return kind == "bell" or track.landed
	if absf(feet.x - at.x) <= MARKER_REACH and at.y - feet.y >= -24.0 and at.y - feet.y <= 130.0:
		counts["marker"] += 1
		if amount() < goal():
			target_changed.emit(marker())
		return true
	return false


func _watch_boss() -> void:
	if enemies.is_empty():
		return
	var falls := _total(C.F.KOS) if exam else value(enemies[0], C.F.FALLS)
	while phase < phases.size() and falls >= int(phases[phase]["falls"]):
		if bool(phases[phase].get("ultimate", false)):
			put(enemies[0], C.F.ULT_METER, C.ULT_MAX)
		phase += 1
		phase_started.emit(phase - 1)
	if secret_falls > 0 and falls >= secret_falls and _total(C.F.STOCKS) > 0:
		secret = true
		_decide(true)


func _lose(why: String) -> void:
	reason = why
	_decide(false)


func _decide(won: bool) -> void:
	if outcome != 0 or sim.S[C.H.PHASE] != C.Ph.FIGHT:
		return
	outcome = 1 if won else -1
	if not won and reason == "":
		reason = "time"
	var winner := 1 if heroes == 2 and value(0, C.F.STOCKS) <= 0 else 0
	if not won:
		winner = enemies[0] if not enemies.is_empty() else -1
		for i in enemies:
			if value(i, C.F.STOCKS) > value(winner, C.F.STOCKS):
				winner = i
	sim.call(&"_end_match", winner, 0)
