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
	"block", "dodge", "counter", "recover", "marker", "ultimate", "survive", "bell", "landing", "knockout"]
const LAUNCH_FORCE := 350 ## event knockback at which a hit sends the victim tumbling
const COUNTER_TICKS := 75 ## time to answer after a block or a dodge
const THREAT_X := 340
const THREAT_Y := 280
const OFFSTAGE_TICKS := 8
const MARKER_REACH := 74
const BELL_REACH := 125
const DEMONSTRATIONS := {"light": C.IN_LIGHT, "heavy": C.IN_HEAVY, "special": C.IN_SPECIAL}

var sim: Sim
var kind := "duel"
var steps: Array = []
var allies: Array[int] = []
var enemies: Array[int] = []
var heroes := 1 ## human seats from slot 0, two in a cooperative boss fight
var refill := false ## opponents of an objective never run out of stocks
var full_stocks := 3
var hero_stocks := 0 ## carried between gauntlet rounds, 0 = as configured
var hero_damage := 0
var enemy_stocks := 0
var start_damage := 0 ## percent on every fighter, for one-touch matches
var limit := 0 ## the hero fails at this much damage taken, percent. 0 = no limit
var to_the_bell := false ## score attack: play the whole clock, then compare with the goal
var protect := false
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
var _credited := -1
var _pending := {} ## attacker -> attack number the hero is trying to dodge
var _opening := 0
var _off_ticks := 0
var _left := 0
var _right := 0
var _spots: Array[Vector2] = []
var _jumped := false
var _landed := false
var _lesson_move := ""
var _reply_to := -1
var _exam_strike := false


func start(p_sim: RefCounted, _cfg: Dictionary) -> void:
	sim = p_sim as Sim
	for id in DOES:
		counts[id] = 0
	counts.merge({"signatures": 0, "ult_hits": 0, "pickups": 0}, true)
	_swings.resize(C.MAX_FIGHTERS)
	if hero_stocks > 0:
		put(0, C.F.STOCKS, hero_stocks)
		put(0, C.F.DAMAGE, hero_damage)
	for i in enemies:
		if enemy_stocks > 0 or refill:
			put(i, C.F.STOCKS, enemy_stocks if enemy_stocks > 0 else full_stocks)
		if first_ultimate:
			put(i, C.F.ULT_METER, C.ULT_MAX)
	if kind == "guard":
		for i in allies:
			put(i, C.F.STOCKS, 1)
	if kind == "exchange":
		sim.call(&"_equip", 0, 1)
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
				var fraction := 0.5 if s["do"] == "bell" else (0.61 if k % 2 == 0 else 0.39)
				_spots.append(Vector2(float(floor_rect[0]) + fraction * float(floor_rect[2]), float(floor_rect[1])))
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
	if sim.S[C.H.PHASE] == C.Ph.FIGHT and (showing or kind == "riposte"):
		_teach(inputs)
	sim.step(inputs)
	if sim.S[C.H.PHASE] == C.Ph.FIGHT and outcome == 0:
		fight_ticks += 1
		_watch()
	elif reason == "" and outcome == 0 and sim.S[C.H.PHASE] == C.Ph.GAME_SET and value(0, C.F.STOCKS) <= 0:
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


func _reading(what: String) -> int:
	match what:
		"hit":
			return value(0, C.F.HITS) - int(_base["hit"])
		"damage":
			return (value(0, C.F.DMG_DEALT) - int(_base["damage"])) / 10
		"survive":
			return (fight_ticks - _step_tick) / C.TICK_RATE
		"knockout":
			return value(0, C.F.KOS)
		"combo":
			return int(counts["combo"])
	return int(counts[what]) - int(_base.get(what, 0))


func _begin_step() -> void:
	_base = counts.duplicate()
	_base["hit"] = value(0, C.F.HITS)
	_base["damage"] = value(0, C.F.DMG_DEALT)
	_step_tick = fight_ticks
	counts["combo"] = 0
	if kind == "demo" and step < steps.size():
		_lesson_move = str(steps[step]["do"])
		showing = DEMONSTRATIONS.has(_lesson_move)
	if step < steps.size() and steps[step]["do"] == "ultimate":
		put(0, C.F.ULT_METER, C.ULT_MAX)


## Instructors use normal buttons. Let the CPU handle approach, recovery and facing.
## Show the requested technique before accepting a copy. In the exam George alternates
## his palm with a heavy strike, leaving the student an opening for a return hit.
func _teach(inputs: PackedInt32Array) -> void:
	var teacher := enemies[0]
	if teacher >= inputs.size() or value(teacher, C.F.GROUNDED) == 0:
		return
	var dx := value(0, C.F.X) - value(teacher, C.F.X)
	if kind == "riposte" and (absi(dx) > 160 * C.SUB or absi(value(0, C.F.Y) - value(teacher, C.F.Y)) > 110 * C.SUB):
		return
	if dx * value(teacher, C.F.FACING) < 0:
		inputs[teacher] = C.IN_LEFT if dx < 0 else C.IN_RIGHT
		return
	var button := int(DEMONSTRATIONS[_lesson_move]) if showing else (C.IN_SPECIAL if _swings[teacher] % 2 == 0 else C.IN_HEAVY)
	inputs[teacher] = button if fight_ticks % 6 == 0 else 0


## World position of the current marker, INF when this step has none.
func marker() -> Vector2:
	if step >= steps.size() or steps[step]["do"] not in ["marker", "bell", "landing"] or outcome != 0:
		return Vector2.INF
	return _spots[mini(amount(), _spots.size() - 1)]


## Always the farthest surface that was not used in the last two trips, so the route crosses the whole stage.
static func marker_route(arena: Dictionary, count: int) -> Array[Vector2]:
	var spots: Array[Vector2] = []
	for p: Array in arena.get("platforms", []):
		spots.append(Vector2(float(p[0]) + float(p[2]) * 0.5, float(p[1])))
	for s: Array in arena.get("solids", []):
		for part: float in ([0.14, 0.86] if float(s[2]) > 700.0 else [0.5]):
			spots.append(Vector2(float(s[0]) + float(s[2]) * part, float(s[1])))
	var out: Array[Vector2] = []
	var at := Vector2(float(arena["spawns"][0][0]), float(arena["spawns"][0][1]))
	for n in count:
		var best := spots[0]
		var far := -1.0
		for q in spots:
			var used := out.slice(maxi(0, out.size() - 2)).has(q)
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
	_opening = maxi(0, _opening - 1)
	_landed = false
	for e: Array in sim.events:
		_note(e)
	if jump_limit >= 0 and jumps > jump_limit:
		_lose("jumps")
		return
	_resolve_dodges()
	counts["combo"] = maxi(int(counts["combo"]), value(0, C.F.COMBO_HITS))
	if refill:
		for i in enemies:
			if value(i, C.F.STOCKS) < full_stocks:
				put(i, C.F.STOCKS, full_stocks)
	_watch_recovery()
	_watch_marker()
	_watch_boss()
	if outcome != 0:
		return
	# Out of stocks loses at once. In a team battle the partner may still win it.
	if value(0, C.F.STOCKS) <= 0 and (heroes == 1 and allies.is_empty() or protect or kind == "assist"):
		if _score_reached():
			_decide(true)
		else:
			_lose("stocks")
		return
	if protect:
		for i in allies:
			if value(i, C.F.STOCKS) <= 0:
				_lose("ally")
				return
	if limit > 0 and value(0, C.F.DMG_TAKEN) >= limit * 10:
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
	elif bell:
		_lose("time")


## The last bell comes one tick early, so a stand as long as the match still counts. A shorter one does not.
func _stood_long_enough() -> bool:
	return steps[step]["do"] == "survive" and step == steps.size() - 1 and fight_ticks - _step_tick >= goal() * C.TICK_RATE - 2


func _note(e: Array) -> void:
	var who := int(e[1])
	match int(e[0]):
		C.Ev.JUMP, C.Ev.DJUMP:
			if who == 0:
				jumps += 1
				_jumped = true
		C.Ev.LAND:
			if who == 0:
				_landed = _jumped
				_jumped = false
		C.Ev.SWING, C.Ev.SPECIAL, C.Ev.ULTIMATE:
			# A special emits SWING and then SPECIAL in the same tick.
			if who >= 0 and int(e[0]) != C.Ev.SPECIAL:
				_swings[who] += 1
			if (showing or (exam and kind == "riposte")) and who == enemies[0] and int(e[0]) == C.Ev.SWING:
				var move := str(sim.loadouts[who].moves[int(e[4])].id).trim_prefix("weapon_")
				_exam_strike = move == "special_n" or move.begins_with("heavy")
				if showing and move.begins_with(_lesson_move):
					showing = false
			if who == 0:
				counts["ultimate"] += int(int(e[0]) == C.Ev.ULTIMATE)
				counts["signatures"] += int(int(e[0]) == C.Ev.SPECIAL)
		C.Ev.ULT_IMPACT:
			counts["ult_hits"] += int(who == 0 and int(e[4]) >= 0)
		C.Ev.PICKUP:
			counts["pickups"] += int(who == 0)
		C.Ev.THROW:
			counts["throw"] += int(who == 0)
		C.Ev.BLOCKED:
			if who == 0:
				counts["block"] += 1
				_open_counter(int(e[4]))
				_pending.erase(int(e[4]))
		C.Ev.COUNTER:
			if who == 0:
				_open_counter(int(e[4]))
				_pending.erase(int(e[4]))
		C.Ev.DODGE, C.Ev.ROLL:
			if who == 0:
				_note_dodge()
		C.Ev.HIT:
			if who == 0:
				_pending.erase(int(e[4]))
				_opening = 0
				_jumped = false
			elif int(e[4]) == 0 and enemies.has(who):
				_note_hit(int(e[6]), who)
		C.Ev.KO:
			if who == 0:
				_off_ticks = 0
				_opening = 0
				_jumped = false
				_pending.clear()


## A move that connects several times is still one technique.
func _note_hit(force: int, victim: int) -> void:
	if _credited == _swings[0]:
		return
	_credited = _swings[0]
	if force >= LAUNCH_FORCE:
		counts["launch"] += 1
	if _opening > 0 and (kind != "riposte" or _reply_to == victim):
		counts["counter"] += 1
		_opening = 0
	var index := value(0, C.F.MOVE)
	var id := str(sim.loadouts[0].moves[index].id) if index >= 0 else ""
	var weapon: Dictionary = sim.loadouts[0].get("weapon", {})
	if value(0, C.F.WEAPON) == 1 and (id.begins_with("weapon_") or str(weapon.get("kind", "")) in ["short_bow", "longbow"]):
		counts["armed"] += 1
	id = id.trim_prefix("weapon_")
	for family: String in ["light", "heavy", "special", "air"]:
		if id.begins_with(family) and not showing:
			counts[family] += 1


## A dodge counts when a close opponent is attacking toward the hero and that attack ends without a hit.
func _note_dodge() -> void:
	for i in enemies:
		var dx := (value(0, C.F.X) - value(i, C.F.X)) / C.SUB
		var dy := (value(0, C.F.Y) - value(i, C.F.Y)) / C.SUB
		var ultimate := value(i, C.F.ULT_STAGE) > 0
		var aimed := dx * value(i, C.F.FACING) >= -40 and absi(dx) <= THREAT_X and absi(dy) <= THREAT_Y
		if ultimate or (value(i, C.F.STATE) == C.St.ATTACK and aimed):
			if exam and kind == "riposte" and not _exam_strike:
				continue
			_pending[i] = _swings[i]


func _open_counter(attacker: int) -> void:
	if exam and kind == "riposte" and not _exam_strike:
		return
	_opening = COUNTER_TICKS
	_reply_to = attacker


func _resolve_dodges() -> void:
	for i: int in _pending.keys():
		if _swings[i] == _pending[i] and (value(i, C.F.STATE) == C.St.ATTACK or value(i, C.F.ULT_STAGE) > 0):
			continue
		_pending.erase(i)
		counts["dodge"] += 1
		_opening = COUNTER_TICKS
		_reply_to = i


func _watch_recovery() -> void:
	var state := value(0, C.F.STATE)
	if state == C.St.KO or state == C.St.RESPAWN:
		_off_ticks = 0
		return
	var x := value(0, C.F.X)
	var grounded := value(0, C.F.GROUNDED) == 1
	if not grounded and state != C.St.LEDGE and state != C.St.LEDGE_CLIMB and (x < _left or x > _right):
		_off_ticks += 1
	elif grounded:
		if _off_ticks >= OFFSTAGE_TICKS and x >= _left and x <= _right:
			counts["recover"] += 1
		_off_ticks = 0


func _watch_marker() -> void:
	var at := marker()
	in_ring = false
	if at == Vector2.INF or value(0, C.F.STATE) in [C.St.KO, C.St.RESPAWN]:
		return
	var feet := Vector2(value(0, C.F.X), value(0, C.F.Y)) / C.SUB
	if kind in ["bell", "landing"]:
		var radius := BELL_REACH if kind == "bell" else MARKER_REACH
		in_ring = value(0, C.F.GROUNDED) == 1 and absf(feet.x - at.x) <= radius and absf(feet.y - at.y) <= 4.0
		if not in_ring or value(0, C.F.STATE) in [C.St.HITSTUN, C.St.TUMBLE, C.St.GRABBED, C.St.THROWN, C.St.DOWN, C.St.GUARDBREAK]:
			in_ring = false
			return
		if kind == "bell":
			bell_ticks += 1
			counts["bell"] = bell_ticks / C.TICK_RATE
		elif _landed:
			counts["landing"] += 1
			if amount() < goal():
				target_changed.emit(marker())
		return
	if absf(feet.x - at.x) <= MARKER_REACH and at.y - feet.y >= -24.0 and at.y - feet.y <= 130.0:
		counts["marker"] += 1


func _watch_boss() -> void:
	if enemies.is_empty():
		return
	var falls := value(0, C.F.KOS) if exam else value(enemies[0], C.F.FALLS)
	while phase < phases.size() and falls >= int(phases[phase]["falls"]):
		if bool(phases[phase].get("ultimate", false)):
			put(enemies[0], C.F.ULT_METER, C.ULT_MAX)
		phase += 1
		phase_started.emit(phase - 1)
	if secret_falls > 0 and falls >= secret_falls and value(0, C.F.STOCKS) > 0:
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
	var winner := 0
	if not won:
		winner = enemies[0] if not enemies.is_empty() else -1
		for i in enemies:
			if value(i, C.F.STOCKS) > value(winner, C.F.STOCKS):
				winner = i
	sim.call(&"_end_match", winner, 0)
