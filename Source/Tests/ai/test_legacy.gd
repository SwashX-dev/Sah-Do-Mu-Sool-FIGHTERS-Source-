extends SceneTree
## Computer players and the 2.0 content: five new fighters with their own temperament, both bows, borrowed ultimates,
## every rarity and custom fighters. Sections are independent, so they run on two worker threads.
## --part=bow,style_jovanni runs only those sections. The match results do not depend on the thread count.
@warning_ignore_start("integer_division")
const C = preload("res://Scripts/sim/sim_const.gd")
const Sim = preload("res://Scripts/sim/match_sim.gd")
const Arts = preload("res://Scripts/sim/ultimate_arts.gd")
const Arrows = preload("res://Scripts/sim/arrows.gd")
const Brain = preload("res://Scripts/ai/ai_brain.gd")
const Moves = preload("res://Scripts/ai/ai_moves.gd")
const Runner = preload("res://Tests/ai/arena_runner.gd")
const StorySetup = preload("res://Scripts/story/story_setup.gd")
const Custom = preload("res://Scripts/story/custom_fighter.gd")
const H: int = C.H.SIZE
const F: int = C.F.SIZE
const SUB: int = C.SUB
const FIRST_TEN := ["noel", "kyle", "kaden", "gavin", "isaiah", "logan", "nolan", "mason", "owen", "jonathan"]
const NEW := ["jovanni", "natalie", "annemarie", "younggeorge", "mastergeorge"]
const NEW_WEAPONS := ["steel_sword", "spear", "fans", "training_cane", "cane", "short_bow", "longbow"]
const BOWS := ["short_bow", "longbow"]

var content: Node
var _lock := Mutex.new()
var _reports: Array[PackedStringArray] = []
var _sections: Array[Callable] = []
var _names := PackedStringArray()


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	await process_frame
	content = root.get_node("/root/Content")
	var all := {"books": _books, "buttons": _buttons, "bow": _bow_flight, "archer": _archer, "arrows": _arrow_defence,
		"cast": _borrowed_ultimates, "answer": _answers, "pursuit": _pursuit, "survival": _survival,
		"rarities": _rarities, "custom": _custom, "matches": _matches}
	for id: String in NEW:
		all["style_" + id] = _style.bind(id)
	var wanted := PackedStringArray(all.keys())
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--part="):
			wanted = arg.trim_prefix("--part=").split(",")
	# Custom fighter validation looks up Content through the scene tree.
	# A mutex protects the loadout cache, but only the main thread can do that lookup.
	var main := PackedInt32Array()
	var workers := PackedInt32Array()
	for name: String in wanted:
		if name in ["custom", "survival"]:
			main.append(_sections.size())
		else:
			workers.append(_sections.size())
		_sections.append(all[name])
		_names.append(name)
		_reports.append(PackedStringArray())
	for i: int in main:
		_run_section(i)
	if not workers.is_empty():
		var work := func(i: int) -> void: _run_section(workers[i])
		var group := WorkerThreadPool.add_group_task(work, workers.size(), 2)
		WorkerThreadPool.wait_for_group_task_completion(group)
	var failed := 0
	for lines: PackedStringArray in _reports:
		for line: String in lines:
			print(line)
			failed += int(line.begins_with("FAIL"))
		if lines.is_empty() or not lines[-1].begins_with("DONE"):
			print("FAIL a section stopped early")
			failed += 1
	quit(1 if failed else 0)


func _run_section(index: int) -> void:
	var out := PackedStringArray()
	var start := Time.get_ticks_msec()
	_sections[index].call(out)
	out.append("DONE %s in %.1f s" % [_names[index], (Time.get_ticks_msec() - start) / 1000.0])
	_reports[index] = out


func check(out: PackedStringArray, ok: bool, what: String) -> void:
	out.append(("PASS " if ok else "FAIL ") + what)


## Content caches compiled loadouts, so only one thread at a time may ask for them.
func loads_for(cfg: Dictionary, changes: Dictionary = {}) -> Array[Dictionary]:
	_lock.lock()
	var loads: Array[Dictionary] = []
	for l: Dictionary in content.call("loadouts_for", cfg):
		loads.append(l)
	_lock.unlock()
	for i: int in changes:
		loads[i] = loads[i].duplicate()
		loads[i].merge(changes[i], true)
	return loads


func make(chars: Array, gear: Array = [], rules: Dictionary = {}, changes: Dictionary = {}, arena: String = "summit") -> Sim:
	var players: Array = []
	for i: int in chars.size():
		players.append({"name": "CPU", "char": chars[i], "rarity": rules.get("rarity", "standard"), "kind": "cpu", "team": 0,
			"gear": {"weapon": gear[i]} if i < gear.size() and gear[i] != "" else {}})
	for i: int in rules.get("teams", []).size():
		players[i].team = rules.teams[i]
	var cfg := {"seed": 200, "arena": arena, "stocks": 3, "time": 0, "balanced": false, "mode": "solo", "players": players}
	cfg.merge(rules, true)
	var sim := Sim.new()
	sim.setup(cfg, loads_for(cfg, changes), content.call("arena", arena))
	sim.S[C.H.PHASE] = C.Ph.FIGHT
	sim.S[C.H.TICK] = Sim.COUNTDOWN_TICKS
	return sim


func place(sim: Sim, slot: int, x: int, y: int = 0) -> void:
	var b := H + slot * F
	sim.S[b + C.F.X] = x * SUB
	sim.S[b + C.F.Y] = y * SUB
	sim.S[b + C.F.VX] = 0
	sim.S[b + C.F.VY] = 0
	sim.S[b + C.F.STATE] = C.St.IDLE
	sim.S[b + C.F.GROUNDED] = 1
	sim.S[b + C.F.PLATFORM] = -1 if y == 0 else sim._platform_at(x * SUB, y * SUB)
	sim.S[b + C.F.INVULN] = 0


func arm(sim: Sim, slot: int) -> void:
	sim._equip(slot, 1)
	sim.S[H + slot * F + C.F.DRAW_T] = 0


func brain(slot: int, level: String = "nightmare", seed: int = 11, changes: Dictionary = {}) -> Brain:
	var cpu := Brain.new()
	cpu.setup(slot, level, seed)
	if not changes.is_empty():
		cpu._k = cpu._k.duplicate()
		cpu._k.merge(changes, true)
	return cpu


func at(sim: Sim, slot: int, field: int) -> int:
	return sim.S[H + slot * F + field]


# ---------------------------------------------------------------- reading the content

func _books(out: PackedStringArray) -> void:
	var ids: PackedStringArray = content.call("character_ids")
	check(out, (FIRST_TEN + NEW).all(func(id: String) -> bool: return ids.has(id)) and ids.size() == 15, "fifteen fighters are available to computer players: %d" % ids.size())
	check(out, Moves.STYLES.keys().all(func(id: String) -> bool: return NEW.has(id)) and Moves.STYLES.size() == 5, "only the five new fighters have a temperament, so the first ten play as before")
	var steps := {}
	var wrong: Array[String] = []
	for id: String in ids:
		var sim := make([id, "noel"])
		var book := Moves.read(sim.loadouts[0])
		if book.ult_id != id or book.crouch <= 0 or book.crouch >= book.height or book.moves.size() != sim.loadouts[0].moves.size():
			wrong.append(id)
		if NEW.has(id):
			steps[id] = book.step != null
			if book.unarmed.ground.filter(func(m: Moves.Move) -> bool: return m.counter).size() != 1:
				wrong.append(id + " counter")
		# The planned jump against a real one, held all the way.
		place(sim, 0, 0)
		place(sim, 1, 600)
		var top := 0
		var worst := 0
		for t: int in 24:
			sim.step(PackedInt32Array([C.IN_JUMP, 0]))
			var height := -at(sim, 0, C.F.Y) / SUB
			worst = maxi(worst, absi(height - book.rise[t + 1]))
			top = maxi(top, height)
		if worst > 24 or top < 100:
			wrong.append("%s jump off by %d of %d" % [id, worst, top])
	check(out, wrong.is_empty(), "bodies, counters and jump timing are read correctly: %s" % [wrong])
	check(out, steps == {"jovanni": true, "natalie": false, "annemarie": true, "younggeorge": false, "mastergeorge": true}, "evasive steps are recognised: %s" % [steps])


## Every attack a computer player can pick with a new weapon has to come out as that attack.
func _buttons(out: PackedStringArray) -> void:
	var wrong: Array[String] = []
	var count := 0
	for id: String in FIRST_TEN + NEW:
		for weapon: String in NEW_WEAPONS:
			var sim := make([id, "noel"], [weapon])
			place(sim, 0, 0)
			place(sim, 1, 500)
			arm(sim, 0)
			var cpu := brain(0)
			cpu.think(sim)
			if cpu._kit != cpu._me.armed or cpu._kit.kind != weapon or cpu._kit.shots.is_empty() == BOWS.has(weapon):
				wrong.append("%s kit %s" % [id, weapon])
			var initial := sim.save_state()
			for move: Moves.Move in cpu._kit.ground + cpu._kit.air:
				if move.kind in [Moves.Kind.SPECIAL, Moves.Kind.GRAB]:
					continue
				sim.load_state(initial)
				if move.kind == Moves.Kind.AIR:
					sim.S[H + C.F.GROUNDED] = 0
					sim.S[H + C.F.STATE] = C.St.AIR
					sim.S[H + C.F.Y] = -200 * SUB
				sim.step(PackedInt32Array([cpu._press(move, 1), 0]))
				if at(sim, 0, C.F.MOVE) != move.index or not move.id.begins_with("weapon_"):
					wrong.append("%s %s %s" % [id, weapon, move.id])
				count += 1
			for link: int in range(1, cpu._kit.combo.size()):
				sim.load_state(initial)
				sim.S[H + C.F.COMBO_T] = 5
				sim.S[H + C.F.COMBO] = link
				sim.step(PackedInt32Array([cpu._press(cpu._kit.combo[link], 1, true), 0]))
				if at(sim, 0, C.F.MOVE) != cpu._kit.combo[link].index:
					wrong.append("%s %s link %d" % [id, weapon, link])
	check(out, wrong.is_empty(), "%d attacks with the seven new weapons match their buttons: %s" % [count, wrong.slice(0, 8)])


# ---------------------------------------------------------------- bows

## The planned flight against the real arrow, for standing targets from point blank to out of range.
func _bow_flight(out: PackedStringArray) -> void:
	var wrong: Array[String] = []
	var hits := 0
	var misses := 0
	for id: String in ["noel", "kyle", "annemarie", "mastergeorge"]:
		for weapon: String in BOWS:
			for name: String in ["weapon_light_side", "weapon_heavy_side", "weapon_heavy_down", "weapon_heavy_up"]:
				for gap: int in [70, 130, 210, 320, 450, 600, 760, 950, 1200]:
					var sim := make([id, "noel"], [weapon])
					place(sim, 0, -600)
					place(sim, 1, -600 + gap)
					sim.S[H + C.F.FACING] = 1
					arm(sim, 0)
					var cpu := brain(0)
					cpu.think(sim)
					var move: Moves.Move = cpu._me.by_id[name]
					var flight := cpu._flight(move, 1, move.shot_at)
					var plan := -1
					if not flight.is_empty() and absi(flight[1]) <= cpu._foe.height / 2 + move.shot_h / 2:
						plan = move.shot_at + flight[0]
					var landed := -1
					var struck := false
					for t: int in 130:
						sim.step(PackedInt32Array([cpu._press(move, 1) if t == 0 else 0, 0]))
						for e: Array in sim.events:
							if e[0] == C.Ev.PROJECTILE_END and e[5] == C.End.HIT:
								landed = t
							elif e[0] == C.Ev.HIT and landed < 0:
								struck = struck or not _arrow_ended(sim)
						if landed >= 0 or struck:
							break
					if struck:
						continue # the limb of the bow got there first
					hits += int(landed >= 0)
					misses += int(landed < 0)
					if (landed >= 0) != (plan >= 0) or (landed >= 0 and absi(landed - plan) > 3):
						wrong.append("%s %s %s %d px: planned %d, was %d" % [id, weapon, name.trim_prefix("weapon_"), gap, plan, landed])
	check(out, wrong.is_empty() and hits > 60 and misses > 20, "arrows arrive where and when they were planned to, %d hits and %d misses, wrong: %s" % [hits, misses, wrong])
	# Also start too close for the bow's tilt. The CPU must make its own room to aim.
	for start: Vector2i in [Vector2i(-140, 0), Vector2i(-260, -205), Vector2i(120, 0)]:
		var rise := 205 if start.y == 0 else 0
		var sim := make(["noel", "noel"], ["longbow"], {}, {}, "palace")
		place(sim, 0, start.x, start.y)
		place(sim, 1, 330, -rise)
		arm(sim, 0)
		var cpu := brain(0, "nightmare", 11, {"act": 100})
		var tilt := 0
		var hit := false
		for t: int in 260:
			var bits := cpu.think(sim)
			sim.step(PackedInt32Array([bits, 0]))
			if absi(at(sim, 0, C.F.AIM)) > absi(tilt):
				tilt = at(sim, 0, C.F.AIM)
			hit = hit or _arrow_hit(sim, 0)
			if hit:
				break
		check(out, hit and (tilt < 0 if rise > 0 else tilt > 0), "an archer %s the shot for a target %s and hits (starting %d px away, %d degrees)" % ["raises" if rise else "lowers", "on a platform" if rise else "below", 330 - start.x, tilt])
	var friendly := make(["noel", "noel", "noel"], ["short_bow"], {"teams": [1, 1, 2], "friendly_fire": true})
	place(friendly, 0, -200)
	place(friendly, 1, -20)
	place(friendly, 2, 160)
	arm(friendly, 0)
	var careful := brain(0)
	careful.think(friendly)
	careful._best = null
	careful._best_score = -10000
	careful._score(careful._me.by_id.weapon_light_side, 1, false)
	check(out, careful._foe_slot == 2 and careful._best == null, "no arrow is loosed through an ally when friendly fire is on")


func _arrow_ended(sim: Sim) -> bool:
	return sim.events.any(func(e: Array) -> bool: return e[0] == C.Ev.PROJECTILE_END)


func _arrow_hit(sim: Sim, owner: int) -> bool:
	return sim.events.any(func(e: Array) -> bool: return e[0] == C.Ev.PROJECTILE_END and e[1] == owner and e[5] == C.End.HIT)


## An archer against somebody who keeps walking in.
func _archer(out: PackedStringArray) -> void:
	var seen := {}
	for weapon: String in BOWS:
		var gaps := 0
		var shots := 0
		var hits := 0
		var limbs := 0
		var full := 0
		var walked := 0
		var ticks := 0
		var falls := 0
		for id: String in ["noel", "jovanni", "natalie", "kyle"]:
			var sim := make([id, "gavin"], [weapon], {"stocks": 5}, {}, "palace")
			place(sim, 0, -200)
			place(sim, 1, 200)
			arm(sim, 0)
			var cpu := brain(0, "nightmare", 31)
			var rival := brain(1, "hard", 32)
			for t: int in 1500:
				var before := at(sim, 0, C.F.X)
				sim.step(PackedInt32Array([cpu.think(sim), rival.think(sim)]))
				if not at(sim, 0, C.F.WEAPON):
					break
				for e: Array in sim.events:
					if e[0] == C.Ev.PROJECTILE and e[1] == 0:
						shots += 1
						full += int(e[6] > 0)
					elif e[0] == C.Ev.SWING and e[1] == 0 and not cpu._me.moves[e[4]].shot:
						limbs += 1
					elif e[0] == C.Ev.KO and e[1] == 0 and e[5] < 0:
						falls += 1
				hits += int(_arrow_hit(sim, 0))
				if at(sim, 0, C.F.STATE) == C.St.ATTACK and at(sim, 0, C.F.MOVE_T) > 3 and before != at(sim, 0, C.F.X):
					walked += 1
				if at(sim, 1, C.F.STATE) < C.St.RESPAWN:
					gaps += absi(at(sim, 0, C.F.X) - at(sim, 1, C.F.X)) / SUB
					ticks += 1
		seen[weapon] = {"gap": gaps / maxi(1, ticks), "shots": shots, "hits": hits, "limbs": limbs, "charged": full, "falls": falls}
		check(out, shots >= 12 and hits >= 4 and limbs > 0, "%s: shoots from range and strikes with the limbs up close %s" % [weapon, seen[weapon]])
		check(out, walked > 40 and falls <= 1, "%s: moves with a drawn string and stays on the stage" % weapon)
	check(out, seen.longbow.gap > seen.short_bow.gap, "the longbow is played from further away than the short bow (%d and %d px)" % [seen.longbow.gap, seen.short_bow.gap])
	# The draw is held while the opponent is far, and let go when they arrive.
	var charge := []
	for gap: int in [900, 230]:
		var sim := make(["noel", "noel"], ["longbow"])
		place(sim, 0, -600)
		place(sim, 1, -600 + gap)
		arm(sim, 0)
		var cpu := brain(0, "nightmare", 3, {"combo": 100})
		cpu.think(sim)
		var bits := cpu._press(cpu._me.by_id.weapon_heavy_side, 1)
		var held := 0
		for t: int in 160:
			sim.step(PackedInt32Array([bits, 0]))
			held = maxi(held, at(sim, 0, C.F.CHARGE))
			if at(sim, 0, C.F.STATE) != C.St.ATTACK:
				break
			bits = cpu.think(sim)
		charge.append(held)
	check(out, charge[0] >= 900 and charge[1] < 400, "a long shot is drawn fully and a near one is loosed early: %s" % [charge])


## Arrows are seen late like everything else, and a CPU that decides to defend mostly gets out of their way.
func _arrow_defence(out: PackedStringArray) -> void:
	var hit := {0: 0, 100: 0}
	var flown := 0
	var ways := {}
	var early: Array[String] = []
	for will: int in [0, 100]:
		for id: String in FIRST_TEN + NEW:
			for weapon: String in BOWS:
				var sim := make([id, "noel"], ["", weapon])
				place(sim, 0, -260)
				place(sim, 1, 160 if weapon == "short_bow" else 420)
				sim.S[H + F + C.F.FACING] = -1
				arm(sim, 1)
				var cpu := brain(0, "nightmare", 5, {"defend": will})
				var shoot := C.IN_HEAVY | C.IN_LEFT
				var born := {}
				for t: int in 420:
					cpu.think(sim)
					var bits := cpu._defend(at(sim, 0, C.F.STATE)) if at(sim, 0, C.F.STATE) <= C.St.JUMPSQUAT or at(sim, 0, C.F.STATE) in [C.St.BLOCK, C.St.BLOCKSTUN] else 0
					if at(sim, 0, C.F.STATE) == C.St.JUMPSQUAT or t < cpu._hold_jump_until - Sim.COUNTDOWN_TICKS:
						bits |= C.IN_JUMP
					for k: int in cpu._arrow_seen.size():
						if cpu._arrow_seen[k] >= 0 and born.has(k) and cpu._arrow_seen[k] >= born[k] - 1 and sim.S[C.H.TICK] - born[k] < cpu._delay:
							early.append(id)
					sim.step(PackedInt32Array([bits, shoot if t % 105 == 10 else 0]))
					for e: Array in sim.events:
						if e[0] == C.Ev.PROJECTILE:
							born[e[4]] = sim.S[C.H.TICK]
							flown += 1
					hit[will] += int(_arrow_hit(sim, 1))
					# Stand where the next arrow comes, unhurt. Earlier arrows would otherwise launch it out of the line.
					if t % 105 == 100 and at(sim, 0, C.F.STATE) < C.St.RESPAWN:
						sim.S[H + C.F.DAMAGE] = 0
						sim.S[H + C.F.HITSTUN] = 0
						sim.S[H + C.F.HITLAG] = 0
						sim.S[H + C.F.FLAGS] = 0
						place(sim, 0, -260)
					if at(sim, 0, C.F.STATE) in [C.St.BLOCK, C.St.CROUCH, C.St.JUMPSQUAT, C.St.ROLL]:
						ways[at(sim, 0, C.F.STATE)] = true
	flown /= 2
	check(out, hit[0] * 10 >= flown * 8, "arrows hit a CPU that does not defend (%d of %d)" % [hit[0], flown])
	check(out, hit[100] * 4 <= flown, "a CPU that watches the archer usually evades or guards (%d of %d hit)" % [hit[100], flown])
	check(out, ways.size() >= 3, "it ducks, jumps and guards, depending on the arrow: states %s" % [ways.keys()])
	check(out, early.is_empty(), "no arrow is answered before the reaction time has passed: %s" % [early.slice(0, 5)])


# ---------------------------------------------------------------- ultimates

## The cast follows ultimate_id, whatever the body.
func _borrowed_ultimates(out: PackedStringArray) -> void:
	var missed: Array[String] = []
	var stray: Array[String] = []
	for ult: String in FIRST_TEN + NEW:
		for body: String in ["noel", "kaden", "jonathan"]:
			var sim := make([body, "noel"], [], {"weapons": false}, {0: {"ultimate_id": ult}})
			place(sim, 0, 0)
			place(sim, 1, -110)
			sim.S[H + C.F.ULT_METER] = C.ULT_MAX
			sim.S[H + C.F.DAMAGE] = 300
			var cpu := brain(0, "nightmare", 15)
			var worked := false
			for t: int in 150:
				var bits := cpu.think(sim)
				var steering := ult in ["jonathan", "kaden"] and bits & ~(C.IN_LEFT | C.IN_RIGHT) == 0
				if at(sim, 0, C.F.ULT_STAGE) and bits and not steering:
					stray.append("%s with %s" % [body, ult])
				sim.step(PackedInt32Array([bits, 0]))
				if at(sim, 0, C.F.ULT_USES) == 0:
					continue
				match ult:
					"mason": worked = at(sim, 0, C.F.DAMAGE) == 0
					"gavin", "logan": worked = at(sim, 0, C.F.ULT_T) > 0
					_: worked = worked or sim.events.any(func(e: Array) -> bool: return e[0] == C.Ev.ULT_IMPACT) and at(sim, 1, C.F.DAMAGE) > 0
				if worked:
					break
			if not worked:
				missed.append("%s with %s" % [body, ult])
	check(out, missed.is_empty(), "fifteen ultimates work from three different bodies, missed %s" % [missed])
	check(out, stray.is_empty(), "no input is wasted while a cast is locked: %s" % [stray])
	# High Honor is an answer. Young George's hands need contact. Nobody spends a meter out of reach.
	var far: Array[String] = []
	for ult: String in ["jovanni", "natalie", "annemarie", "younggeorge"]:
		var sim := make([ult, "noel"], [], {"weapons": false})
		place(sim, 0, -500)
		place(sim, 1, 400)
		sim.S[H + C.F.ULT_METER] = C.ULT_MAX
		if brain(0, "nightmare", 4).think(sim) & C.IN_ULTIMATE:
			far.append(ult)
	check(out, far.is_empty(), "ultimates are saved while the opponent is out of reach: %s" % [far])
	# Met on the move, with the meter full. A slow strike is seen long before it lands, a quicker one just in time.
	var unanswered: Array[String] = []
	for rival: String in ["noel", "gavin", "mastergeorge"]:
		for swing: int in [C.IN_HEAVY | C.IN_LEFT, C.IN_HEAVY | C.IN_DOWN]:
			var parry := make(["natalie", rival], [], {"weapons": false})
			place(parry, 0, 0)
			place(parry, 1, 80)
			parry.S[H + C.F.ULT_METER] = C.ULT_MAX
			parry.S[H + F + C.F.FACING] = -1
			var natalie := brain(0, "nightmare", 8, {"defend": 100, "act": 0, "punish": 0})
			natalie.think(parry)
			natalie._mode = Brain.Mode.IDLE
			natalie._mode_until = 1000
			natalie._read_at = 1000
			var countered := false
			for t: int in 60:
				parry.step(PackedInt32Array([natalie.think(parry), swing if t == 0 else 0]))
				countered = countered or at(parry, 0, C.F.ULT_USES) == 1 and parry.events.any(func(e: Array) -> bool: return e[0] == C.Ev.COUNTER and e[1] == 0)
			if not countered:
				unanswered.append("%s %d" % [rival, swing])
	check(out, unanswered.is_empty(), "Natalie answers a swing with High Honor, unanswered: %s" % [unanswered])


## The same cast against somebody who stands still and somebody who defends.
func _answers(out: PackedStringArray) -> void:
	for ult: String in NEW:
		var taken := [0, 0]
		var traps := 0
		var punished := 0
		var cases := 0
		for victim: String in ["noel", "gavin", "owen", "kaden", "jovanni", "mastergeorge"]:
			for gap: int in [110, 230, 380]:
				cases += 1
				for smart: int in 2:
					var sim := make([ult, victim], [], {"weapons": false})
					place(sim, 0, 0)
					place(sim, 1, gap)
					sim.S[H + C.F.FACING] = 1
					sim.S[H + F + C.F.FACING] = -1
					sim.S[H + C.F.ULT_METER] = C.ULT_MAX
					var cpu := brain(1, "nightmare", 7 + gap, {"defend": 100})
					var late := 0
					for t: int in 168:
						var bits := cpu.think(sim) if smart else 0
						sim.step(PackedInt32Array([C.IN_ULTIMATE if t == 0 else 0, bits if t > cpu._delay else 0]))
						if t > cpu._delay + 12:
							traps += int(sim.events.any(func(e: Array) -> bool: return e[0] == C.Ev.COUNTER and e[1] == 0))
						late = maxi(late, at(sim, 0, C.F.DAMAGE))
						if not at(sim, 0, C.F.ULT_STAGE) and t > 1:
							break
					taken[smart] += at(sim, 1, C.F.DAMAGE)
					punished += int(smart == 1 and late > 0)
		out.append("  %s: average damage %d standing, %d defending; caster hit back in %d of %d, walked into the counter %d times" % [ult, taken[0] / cases / 10, taken[1] / cases / 10, punished, cases, traps])
		check(out, taken[1] * 2 <= taken[0], "a CPU that reads %s's ultimate takes at most half the damage" % ult)
		check(out, traps == 0, "it never swings into a waiting counter")
		check(out, punished * 4 >= cases, "it uses the opening %s leaves" % ult)
	var early: Array[String] = []
	for ult: String in NEW:
		for age: int in Arts.DURATION[ult]:
			var stage := Arts.stage_at(ult, age)
			if stage > 0 and not Arts.exposed(ult, stage) and age > Brain._guarded_until(ult):
				early.append("%s %d" % [ult, age])
	check(out, early.is_empty(), "protected ages of the new ultimates match the simulation: %s" % [early])


## Survival opponents must cross the islands and follow a student who respawns above the bridge.
func _pursuit(out: PackedStringArray) -> void:
	for arena: String in ["reeds", "caldera"]:
		for match_seed: int in [11, 48]:
			for start: String in ["spawn", "platform", "unarmed"]:
				var sim := make(["noel", "mastergeorge"], [], {"weapons": start != "unarmed", "seed": match_seed, "no_george": 0}, {}, arena)
				var cpu := brain(1, "expert", match_seed + 7919) # MatchView's slot seed
				if start != "spawn" and arena == "reeds":
					place(sim, 0, -700)
					place(sim, 1, 455, -260)
				elif start != "spawn":
					place(sim, 0, 0, -335)
					place(sim, 1, 302)
				var first := -1
				var again := -1
				for t: int in 45 * C.TICK_RATE:
					sim.step(PackedInt32Array([0, cpu.think(sim)]))
					if at(sim, 0, C.F.DAMAGE) > 0 and at(sim, 0, C.F.STATE) < C.St.RESPAWN:
						if first < 0 and at(sim, 0, C.F.STOCKS) == 3:
							first = t
						if at(sim, 0, C.F.STOCKS) == 2:
							again = t
							break
				check(out, first >= 0 and again > first, "Master George reaches the idle student before and after respawn on %s (%s, seed %d, ticks %d and %d)" % [arena, start, match_seed, first, again])


## A student who stays on one rim and blocks at the last moment keeps the trial
## going long enough to exercise the next weapon spawn and expiring equipment.
func _survival(out: PackedStringArray) -> void:
	var stats := {}
	for i: int in Custom.STATS.size():
		stats[Custom.STATS[i]] = int("41256555155"[i])
	var build := Custom.validated({"base": "mason", "name": "Student", "moveset": "kyle", "ultimate": "isaiah",
		"height_cm": 160, "look": {"build": "lean"}, "gear": {}, "stats": stats})
	if build.is_empty():
		check(out, false, "survival student build is valid")
		return
	var mission := {"kind": "survive", "opponents": ["mastergeorge"], "arena": "caldera", "goal": 180,
		"boss": true, "chapter": 3, "weapons": true, "stocks": 3}
	for match_seed: int in [953397618, 368432424, 1048757557, 1282006081]:
		var cfg := StorySetup.config(content, mission, [StorySetup.student(build)], "expert", 0, match_seed)
		var sim := Sim.new()
		sim.setup(cfg, loads_for(cfg), content.call("arena", "caldera"))
		var cpu := brain(1, "expert", match_seed + 7919)
		var student := brain(0, "nightmare", 22 if match_seed == 368432424 else 21)
		var now := 0
		var last := 0
		var longest := 0
		for tick: int in 180 * C.TICK_RATE + Sim.COUNTDOWN_TICKS:
			var input := _guard_rim(sim, student.think(sim))
			sim.step(PackedInt32Array([input, cpu.think(sim)]))
			if sim.S[C.H.PHASE] != C.Ph.FIGHT:
				continue
			now += 1
			for e: Array in sim.events:
				if e[1] == 1 and e[0] in [C.Ev.SWING, C.Ev.GRAB, C.Ev.ULTIMATE]:
					last = now
			longest = maxi(longest, now - last)
		check(out, last > 0 and longest < 15 * C.TICK_RATE, "Master George stays engaged on Caldera (seed %d, last attack %d, longest pause %d ticks)" % [match_seed, last, longest])


func _guard_rim(sim: Sim, fallback: int) -> int:
	if sim.S[C.H.PHASE] != C.Ph.FIGHT or not at(sim, 0, C.F.GROUNDED):
		return fallback
	var x := at(sim, 0, C.F.X) / SUB
	var y := at(sim, 0, C.F.Y) / SUB
	var gap := absi(x - at(sim, 1, C.F.X) / SUB)
	var enemy := at(sim, 1, C.F.STATE)
	if at(sim, 0, C.F.STATE) == C.St.BLOCKSTUN:
		return 0
	if at(sim, 1, C.F.ULT_STAGE):
		var age := at(sim, 1, C.F.ULT_AGE) - gap / 64
		return C.IN_BLOCK if age >= 58 and age <= 64 else 0
	if enemy == C.St.GRAB_TRY and gap < 175:
		return C.IN_DODGE if at(sim, 0, C.F.STATE) != C.St.SPOTDODGE else 0
	if enemy == C.St.ATTACK and gap <= 310 and absi(at(sim, 1, C.F.Y) / SUB - y) < 330 and not at(sim, 1, C.F.HIT_MASK) & 1:
		var mt := at(sim, 1, C.F.MOVE_T)
		for h: Dictionary in sim.move_def(1).hits:
			if h.to >= mt and h.from <= mt + 2:
				return C.IN_BLOCK
	if y == 0 and absi(x) > 518:
		return C.IN_RIGHT if x < 0 else C.IN_LEFT
	if y == 0 and absi(x) < 310:
		return C.IN_LEFT if x < 0 else C.IN_RIGHT
	return 0


# ---------------------------------------------------------------- temperament

## The same fighter without a temperament.
class Plain extends "res://Scripts/ai/ai_brain.gd":
	func _bind(sim: RefCounted) -> void:
		super(sim)
		_evade = 0
		_slide = 0
		_weave = 0
		_feint_until = 0
		_calm = 0
		_counter = 0
		_patience = 0
		_spacing = 0
		_sweep = 0
		_me.style = {}
		_me.armed.carry = int(Moves.CARRY.get(_me.armed.kind, 60))
		_me.unarmed.carry = 60


## One fighter in the same fights with and without a temperament, so only its own effect is measured.
func _style(out: PackedStringArray, id: String) -> void:
	var with := _habits(id, false)
	var without := _habits(id, true)
	out.append("  %s with:    %s" % [id, with])
	out.append("  %s without: %s" % [id, without])
	check(out, with.countered > without.countered and with.counter > without.counter, "%s invites attacks and counters them (%d of %d, %d of %d without a temperament)" % [id, with.countered, with.counter, without.countered, without.counter])
	match id:
		"jovanni":
			check(out, with.turn_rate > without.turn_rate and with.feints > 20, "Jovanni feints and changes direction more often")
			check(out, with.step > without.step + 20 and with.sides > without.sides, "Jovanni slips in and out and changes sides")
		"natalie":
			check(out, with.tip > without.tip, "Natalie strikes with the end of her reach")
			check(out, with.spacing > without.spacing, "Natalie keeps her distance")
		"annemarie":
			check(out, with.guard + with.counter > without.guard + without.counter, "Annemarie waits behind her guard and redirects")
		"younggeorge":
			check(out, with.wait < without.wait, "Young George waits less")
			var cracked := _against_guard(id, false)
			var held := _against_guard(id, true)
			check(out, cracked > held, "Young George gets through a guard: %d damage, %d without a temperament" % [cracked, held])
		"mastergeorge":
			check(out, with.walk_share > without.walk_share * 2, "Master George walks where he would run")
			check(out, with.turn_rate < without.turn_rate, "Master George wastes less movement")
	# Character is not an excuse for losing. Two standard errors of the difference are chance.
	var spread := sqrt(with.variance + without.variance) * 2.0
	check(out, with.margin >= without.margin - spread, "%s is not weaker for it: margin %d a match, %d without, chance %d" % [id, with.margin, without.margin, spread])


## Damage done in ten seconds to somebody who only guards.
func _against_guard(id: String, plain: bool) -> int:
	var total := 0
	for trial: int in 6:
		var sim := make([id, "noel"], [], {"weapons": false, "ultimates": false})
		place(sim, 0, -150)
		place(sim, 1, 60)
		var cpu: Brain = Plain.new() if plain else Brain.new()
		cpu.setup(0, "expert", 70 + trial)
		for t: int in 600:
			sim.step(PackedInt32Array([cpu.think(sim), C.IN_BLOCK]))
		total += at(sim, 0, C.F.DMG_DEALT)
	return total


func _habits(id: String, plain: bool) -> Dictionary:
	var s := {"turns": 0, "ground": 0, "walk": 0, "moving": 0, "step": 0, "counter": 0, "countered": 0, "swings": 0, "tips": 0,
		"gap": 0, "near": 0, "guard": 0, "sides": 0, "waiting": 0, "feints": 0, "dealt": 0, "taken": 0}
	var game := 0
	var squares := 0.0
	for rival: String in ["gavin", "owen", "noel", "kaden", "jonathan", "logan"]:
		for arena: String in ["market", "summit", "dojo", "palace"]:
			game += 1
			var sim := make([id, rival], [], {"stocks": 9, "seed": 200 + game}, {}, arena)
			var cpu: Brain = Plain.new() if plain else Brain.new()
			cpu.setup(0, "expert", 20 + game)
			var foe := brain(1, "expert", 40 + game)
			var way := 0
			var side := 0
			for t: int in 2400:
				var feint := cpu._feint_until
				var bits := cpu.think(sim)
				s.feints += int(cpu._feint_until > feint)
				sim.step(PackedInt32Array([bits, foe.think(sim)]))
				var st := at(sim, 0, C.F.STATE)
				var gap := at(sim, 1, C.F.X) - at(sim, 0, C.F.X)
				if st <= C.St.CROUCH:
					s.ground += 1
					var now := (1 if bits & C.IN_RIGHT else 0) - (1 if bits & C.IN_LEFT else 0)
					if now != 0 and now != way:
						s.turns += int(way != 0)
						way = now
					s.waiting += int(cpu._mode in [Brain.Mode.HOVER, Brain.Mode.RETREAT, Brain.Mode.IDLE])
					s.moving += int(st in [C.St.WALK, C.St.RUN, C.St.SPRINT])
					s.walk += int(st == C.St.WALK)
					if absi(gap) < 420 * SUB and at(sim, 1, C.F.STATE) <= C.St.CROUCH:
						s.gap += absi(gap) / SUB
						s.near += 1
				s.guard += int(st == C.St.BLOCK)
				if absi(gap) < 200 * SUB and signi(gap) != side:
					s.sides += int(side != 0)
					side = signi(gap)
				for e: Array in sim.events:
					if e[0] == C.Ev.COUNTER and e[1] == 0:
						s.countered += 1
					elif e[0] == C.Ev.SWING and e[1] == 0:
						var move: Moves.Move = cpu._me.moves[e[4]]
						s.step += int(move.step)
						s.counter += int(move.counter)
						if move.kind == Moves.Kind.GROUND and move.reach > 0 and not move.shot:
							s.swings += 1
							s.tips += int(absi(gap) / SUB * 100 >= move.reach * 62)
			var dealt := at(sim, 0, C.F.DMG_DEALT)
			var taken := at(sim, 0, C.F.DMG_TAKEN)
			s.dealt += dealt
			s.taken += taken
			squares += float((dealt - taken) * (dealt - taken))
	s["turn_rate"] = s.turns * 1000 / maxi(1, s.ground)
	s["walk_share"] = s.walk * 100 / maxi(1, s.moving)
	s["spacing"] = s.gap / maxi(1, s.near)
	s["tip"] = s.tips * 100 / maxi(1, s.swings)
	s["wait"] = s.waiting * 100 / maxi(1, s.ground)
	s["margin"] = (s.dealt - s.taken) / game
	s["variance"] = (squares / game - float(s.margin * s.margin)) / game # of the average
	return s


# ---------------------------------------------------------------- variants and builds

## All ordinary tiers on fourteen fighters, and the Grandmaster on the one who has it.
func _rarities(out: PackedStringArray) -> void:
	var tiers: PackedStringArray = content.call("rarity_ids")
	check(out, tiers.size() == 19 and not tiers.has("grandmaster"), "nineteen ordinary tiers: %d" % tiers.size())
	var bad: Array[String] = []
	var count := 0
	for id: String in FIRST_TEN + NEW:
		var own: PackedStringArray = content.call("rarities_for", id)
		if own != (PackedStringArray(["grandmaster"]) if id == "mastergeorge" else tiers):
			bad.append(id + " tiers")
		for tier: String in own:
			var sim := make([id, "noel"], [], {"rarity": tier})
			if sim.loadouts[0].rarity != tier:
				bad.append("%s became %s" % [tier, sim.loadouts[0].rarity])
			place(sim, 0, -60)
			place(sim, 1, 60)
			var cpus: Array[Brain] = [brain(0, "nightmare", 7), brain(1, "hard", 8)]
			for t: int in 45:
				var inputs := PackedInt32Array([cpus[0].think(sim), cpus[1].think(sim)])
				if inputs[0] & ~C.IN_MASK or cpus[0]._foe_slot != 1:
					bad.append("%s %s" % [id, tier])
					break
				sim.step(inputs)
			if at(sim, 0, C.F.HITS) + at(sim, 1, C.F.HITS) + at(sim, 0, C.F.DMG_AVOIDED) + at(sim, 1, C.F.DMG_AVOIDED) == 0 and cpus[0]._me.run != sim.loadouts[0].run:
				bad.append("%s %s speed" % [id, tier])
			count += 1
	check(out, bad.is_empty() and count == 14 * 19 + 1, "computer players handle all %d fighter and rarity pairs: %s" % [count, bad.slice(0, 6)])


## A custom fighter has the body of one, the moves and temperament of another and the ultimate of a third.
func _custom(out: PackedStringArray) -> void:
	var custom: GDScript = load("res://Scripts/story/custom_fighter.gd")
	_lock.lock()
	var data: Dictionary = custom.call("validated", {"base": "noel", "moveset": "jovanni", "ultimate": "mastergeorge", "name": "Test",
		"stats": custom.call("preset", "Balanced Fighter"), "gear": {"weapon": "longbow"}})
	_lock.unlock()
	check(out, not data.is_empty(), "the custom build is accepted")
	if data.is_empty():
		return
	var players := [{"char": "noel", "rarity": "standard", "kind": "cpu", "team": 0, "gear": data.get("gear", {}), "custom": data},
		{"char": "owen", "rarity": "standard", "kind": "cpu", "team": 0, "gear": {}}]
	var cfg := {"seed": 5, "arena": "summit", "stocks": 1, "time": 60, "balanced": false, "mode": "solo", "players": players}
	var loads := loads_for(cfg)
	var book := Moves.read(loads[0])
	check(out, book.id == "noel" and book.ult_id == "mastergeorge" and book.style == Moves.STYLES.jovanni and book.step != null, "body, technique and ultimate are read from their own owners")
	var sim := Sim.new()
	sim.setup(cfg, loads, content.call("arena", "summit"))
	sim.S[C.H.PHASE] = C.Ph.FIGHT
	sim.S[C.H.TICK] = Sim.COUNTDOWN_TICKS
	place(sim, 0, -300)
	place(sim, 1, 200)
	sim.S[H + C.F.ULT_METER] = C.ULT_MAX
	var cpus: Array[Brain] = [brain(0, "nightmare", 2), brain(1, "nightmare", 3)]
	var wave := false
	for t: int in 200:
		sim.step(PackedInt32Array([cpus[0].think(sim), cpus[1].think(sim)]))
		wave = wave or at(sim, 0, C.F.ULT_STAGE) == 3 and at(sim, 0, C.F.ULT_AUX) > 0
	check(out, wave, "it casts Absolute Authority from Noel's body")


# ---------------------------------------------------------------- whole matches

func _matches(out: PackedStringArray) -> void:
	var bad: Array[String] = []
	var arrows := 0
	var casts := {}
	var arenas := ["dojo", "bridge", "temple", "market", "skyline"]
	for i: int in NEW.size():
		var rival: String = FIRST_TEN[i * 2]
		var gear := [{"weapon": NEW_WEAPONS[i + 2]}, {"weapon": BOWS[i % 2]}]
		var cfg := {"stocks": 1, "time": 45, "weapon_interval": 5}
		var one := _play([NEW[i], rival], gear, arenas[i], 500 + i, cfg)
		if not one.done or one.hits[0] + one.hits[1] < 4:
			bad.append("%s vs %s %s" % [NEW[i], rival, one])
		arrows += one.arrows
		casts[NEW[i]] = one.casts
	check(out, bad.is_empty() and arrows > 0, "each new fighter finishes a match against an archer, %d arrows: %s" % [arrows, bad])
	# Six fighters with six kinds of weapon, twice.
	var six := ["jovanni", "natalie", "annemarie", "mastergeorge", "younggeorge", "gavin"]
	var kinds := [{}, {}, {}, {}, {"weapon": "short_bow"}, {"weapon": "longbow"}]
	var rules := {"stocks": 1, "time": 30, "weapon_interval": 4}
	var a := _play(six, kinds, "market", 611, rules)
	var b := _play(six, kinds, "market", 611, rules)
	check(out, a.checksum == b.checksum and a.ticks == b.ticks and a.done, "a six-player match with six weapon kinds is deterministic")
	# One stock can be over before the weapons have come around, so count over a longer fight.
	var long := rules.duplicate()
	long["stocks"] = 2
	long["time"] = 60
	var c := _play(six, kinds, "market", 611, long)
	check(out, c.done and c.pickups >= 4, "they arm themselves in a crowd: %d pickups" % c.pickups)
	rules["armed"] = true
	var both := _play(six, kinds, "market", 612, rules)
	check(out, both.done and both.arrows > 0, "both archers find room to shoot in a crowd: %d arrows" % both.arrows)


func _play(chars: Array, gear: Array, arena: String, match_seed: int, rules: Dictionary) -> Dictionary:
	var players: Array = []
	for i: int in chars.size():
		players.append({"name": "CPU", "char": chars[i], "rarity": "standard", "kind": "cpu", "team": 0, "gear": gear[i]})
	var cfg := {"seed": match_seed, "arena": arena, "balanced": false, "mode": "solo", "players": players}
	cfg.merge(rules)
	var sim := Sim.new()
	sim.setup(cfg, loads_for(cfg), content.call("arena", arena))
	for i: int in chars.size() if rules.get("armed", false) else 0:
		arm(sim, i)
	var cpus: Array[Brain] = []
	for i: int in chars.size():
		cpus.append(brain(i, "expert", match_seed + i))
	var bits := PackedInt32Array()
	bits.resize(chars.size())
	var out := {"ticks": 0, "arrows": 0, "casts": 0, "pickups": 0, "hits": []}
	while out.ticks < 6000 and sim.S[C.H.PHASE] < C.Ph.GAME_SET:
		for i: int in cpus.size():
			bits[i] = cpus[i].think(sim)
		sim.step(bits)
		out.ticks += 1
		for e: Array in sim.events:
			out.arrows += int(e[0] == C.Ev.PROJECTILE)
			out.casts += int(e[0] == C.Ev.ULTIMATE)
			out.pickups += int(e[0] == C.Ev.PICKUP)
	for i: int in chars.size():
		out.hits.append(at(sim, i, C.F.HITS))
	out["done"] = sim.S[C.H.PHASE] >= C.Ph.GAME_SET
	out["checksum"] = sim.checksum()
	return out
