extends SceneTree
## Fast AI integration regressions. Default also covers every fighter/arena.
## --focused runs only the named mechanics while arena content is being integrated.
@warning_ignore_start("integer_division")
const C = preload("res://Scripts/sim/sim_const.gd")
const Sim = preload("res://Scripts/sim/match_sim.gd")
const Arts = preload("res://Scripts/sim/ultimate_arts.gd")
const L = preload("res://Scripts/sim/loadout.gd")
const Brain = preload("res://Scripts/ai/ai_brain.gd")
const Moves = preload("res://Scripts/ai/ai_moves.gd")
const Runner = preload("res://Tests/ai/arena_runner.gd")
const H: int = C.H.SIZE
const F: int = C.F.SIZE
const ROSTER := ["noel", "kyle", "kaden", "gavin", "isaiah", "logan", "nolan", "mason", "owen", "jonathan",
	"jovanni", "natalie", "annemarie", "younggeorge", "mastergeorge"]
var content: Node
var failed := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("PASS " if ok else "FAIL ", what)
	failed += 0 if ok else 1


func make(chars: Array, teams: Array = [], rules: Dictionary = {}, gear: Array = [], arena: String = "dojo") -> Sim:
	var cfg := {"seed": 111, "arena": arena, "stocks": 3, "time": 0, "balanced": false, "mode": "solo"}
	cfg.merge(rules, true)
	var players: Array = []
	for i: int in chars.size():
		players.append({"name": "CPU", "char": chars[i], "rarity": "standard", "kind": "cpu", "difficulty": "nightmare",
			"team": teams[i] if i < teams.size() else 0, "gear": gear[i] if i < gear.size() else {}})
	cfg.players = players
	var loads: Array[Dictionary] = content.call("loadouts_for", cfg)
	var sim := Sim.new()
	sim.setup(cfg, loads, content.call("arena", arena))
	sim.S[C.H.PHASE] = C.Ph.FIGHT
	sim.S[C.H.TICK] = Sim.COUNTDOWN_TICKS
	return sim


func brain(sim: Sim, slot: int = 0, seed: int = 11) -> Brain:
	var cpu := Brain.new()
	cpu.setup(slot, "nightmare", seed)
	cpu.think(sim)
	return cpu


func place(sim: Sim, slot: int, x: int, y: int = 0) -> void:
	var b := H + slot * F
	sim.S[b + C.F.X] = x * C.SUB
	sim.S[b + C.F.Y] = y * C.SUB
	sim.S[b + C.F.VX] = 0
	sim.S[b + C.F.VY] = 0
	sim.S[b + C.F.STATE] = C.St.IDLE
	sim.S[b + C.F.GROUNDED] = 1
	sim.S[b + C.F.INVULN] = 0


func run() -> void:
	await process_frame
	content = root.get_node("/root/Content")
	var ids: PackedStringArray = content.call("character_ids")
	check(ROSTER.all(func(id: String) -> bool: return ids.has(id)), "fifteen fighters available for AI integration")
	if failed:
		quit(1)
		return
	_targeting()
	_delayed_targets()
	_team_support()
	_defend_multiple()
	_durability()
	_gear()
	_new_ultimates()
	_answer_ultimates()
	_downtime()
	_six_deterministic()
	if not OS.get_cmdline_user_args().has("--focused"):
		_matrix(ids, content.call("arena_ids"))
	else:
		print("Focused mechanics only; full fighter x arena coverage remains in the default run and test_brain.gd.")
	quit(1 if failed else 0)


func _targeting() -> void:
	var invalid: Array[String] = []
	for teams: Array in [[0, 0, 0, 0, 0, 0], [1, 1, 1, 2, 2, 2], [1, 2, 3, 1, 2, 3], [0, 0, 1, 1, 2, 2]]:
		for ff: bool in [false, true]:
			var sim := make(["noel", "kyle", "kaden", "nolan", "mason", "jonathan"], teams, {"friendly_fire": ff})
			for i: int in 6:
				var cpu := brain(sim, i)
				if not sim.can_target(i, cpu._foe_slot):
					invalid.append("%s ff=%s slot=%d target=%d" % [teams, ff, i, cpu._foe_slot])
	check(invalid.is_empty(), "all six slots select enemies in FFA, 3v3, 2v2v2 and mixed teams: %s" % [invalid])
	var tie := make(["noel", "noel", "noel"])
	place(tie, 0, 0)
	place(tie, 1, -200)
	place(tie, 2, 200)
	check(brain(tie)._foe_slot == 1, "equal target scores use stable slot order")
	var inactive := make(["noel", "noel", "noel", "noel", "noel", "noel"])
	inactive.S[H + F + C.F.STATE] = C.St.KO
	inactive.S[H + 2 * F + C.F.STATE] = C.St.RESPAWN
	inactive.S[H + 3 * F + C.F.STOCKS] = 0
	inactive.S[H + 4 * F + C.F.FLAGS] |= C.FL_ABSOLUTE
	check(brain(inactive)._foe_slot == 5, "KO, respawning, eliminated and guaranteed-launch fighters are not targets")
	var recovery := make(["noel", "kyle"])
	place(recovery, 0, 760, 60)
	recovery.S[H + C.F.GROUNDED] = 0
	recovery.S[H + C.F.STATE] = C.St.AIR
	recovery.S[H + F + C.F.STATE] = C.St.KO
	var cpu := brain(recovery)
	check(cpu._foe_slot == -1 and cpu._last != 0, "offstage recovery continues while every enemy is inactive")


func _delayed_targets() -> void:
	var sim := make(["noel", "noel", "noel"])
	place(sim, 0, 0)
	place(sim, 1, 100)
	place(sim, 2, 600)
	var cpu := brain(sim)
	place(sim, 1, 2000)
	place(sim, 2, 40)
	var first := -1
	for t: int in cpu._delay + 2:
		sim.S[C.H.TICK] += 1
		cpu.think(sim)
		if cpu._foe_slot == 2:
			first = t
			break
	check(first == cpu._delay, "target changes respect the reaction delay (%d)" % first)
	var pickup := make(["noel", "noel"])
	place(pickup, 0, 0)
	place(pickup, 1, 600)
	pickup.S[C.H.PICKUP_T] = 0
	pickup.S[C.H.PICKUP_X] = 0
	pickup.S[C.H.PICKUP_Y] = 0
	var watcher := brain(pickup)
	pickup.S[C.H.PICKUP_T] = 1000
	first = -1
	for t: int in watcher._delay + 2:
		pickup.S[C.H.TICK] += 1
		watcher.think(pickup)
		if watcher._seen_pickup().is_empty():
			first = t
			break
	check(first == watcher._delay, "another fighter collecting a weapon is seen only after the reaction delay")


func _team_support() -> void:
	var sim := make(["noel", "noel", "noel", "noel", "noel", "noel"], [1, 1, 1, 2, 2, 2])
	for i: int in 6:
		place(sim, i, [0, 180, -600, 200, -100, 600][i])
	sim.S[H + F + C.F.STATE] = C.St.GRABBED
	sim.S[H + F + C.F.GRAB_OTHER] = 3
	check(brain(sim)._foe_slot == 3, "a CPU prioritizes rescuing a grabbed teammate")
	var friendly := make(["noel", "noel", "noel"], [1, 1, 2], {"friendly_fire": true})
	place(friendly, 0, 0)
	place(friendly, 1, 50)
	place(friendly, 2, 90)
	var cpu := brain(friendly)
	var move: Moves.Move = cpu._me.by_id.light1
	check(cpu._foe_slot == 2 and cpu._would_hit_ally(move, 1), "friendly-fire mode keeps enemies as targets and detects an ally in the strike")
	cpu._best = null
	cpu._best_score = -10000
	cpu._score(move, 1, false)
	check(cpu._best == null, "a strike through an ally is declined when friendly fire is enabled")


func _defend_multiple() -> void:
	var sim := make(["noel", "noel", "noel"])
	place(sim, 0, 0)
	place(sim, 1, 90)
	place(sim, 2, -45)
	sim.S[H + F + C.F.MARK] = 1
	sim.S[H + F + C.F.MARKS] = 2
	sim.S[H + 2 * F + C.F.FACING] = 1
	sim.S[H + 2 * F + C.F.STATE] = C.St.GRAB_TRY
	sim.S[H + 2 * F + C.F.MOVE] = sim.loadouts[2].move_index.grab
	var cpu := Brain.new()
	cpu.setup(0, "nightmare", 11)
	cpu._k = cpu._k.duplicate()
	cpu._k.defend = 100
	cpu.think(sim)
	check(cpu._foe_slot == 1 and cpu._threat_slot == 2 and cpu._last & (C.IN_JUMP | C.IN_DODGE) != 0, "defends against a second opponent while retaining the marked target")


func _durability() -> void:
	var sim := make(["noel", "noel"])
	place(sim, 0, 0)
	place(sim, 1, 600)
	sim.S[C.H.PICKUP_T] = 1000
	sim.S[H + C.F.WEAPON_DROP_X] = 20 * C.SUB
	sim.S[H + C.F.WEAPON_DROP_Y] = 0
	sim.S[H + C.F.WEAPON_DROP_DUR] = 12
	sim.S[H + C.F.WEAPON_DROP_MAX] = 3300
	var cpu := brain(sim)
	sim.step(PackedInt32Array([cpu._last, 0]))
	check(sim.S[H + C.F.WEAPON] == 1 and sim.S[H + C.F.DURABILITY] == 11 and sim.S[H + C.F.DURABILITY_MAX] == 3300, "collects a nearby dropped weapon without resetting its durability")
	for t: int in 12:
		sim.step(PackedInt32Array([cpu.think(sim), 0]))
	cpu.think(sim)
	check(sim.S[H + C.F.WEAPON] == 0 and cpu._kit == cpu._me.unarmed, "weapon expiration immediately restores the unarmed AI kit")
	var low := make(["noel", "noel"])
	place(low, 0, 0)
	place(low, 1, 65)
	low.S[H + C.F.WEAPON] = 1
	low.S[H + C.F.DURABILITY] = 1
	low.S[H + C.F.DURABILITY_MAX] = 3300
	var worn := brain(low)
	worn._best = null
	worn._best_score = -10000
	worn._score(worn._kit.combo[0], 1, false)
	check(worn._best == null, "does not commit to a weapon strike that will break before contact")
	var disabled := make(["owen", "noel"], [], {"weapons": false, "ultimates": false})
	place(disabled, 0, 0)
	place(disabled, 1, 100)
	disabled.S[H + C.F.WEAPON] = 1 # stale legacy assignment must not choose the armed kit
	disabled.S[H + C.F.ULT_METER] = C.ULT_MAX
	var plain := brain(disabled)
	check(plain._kit == plain._me.unarmed and plain._weapon() == -1 and plain._ultimate() == 0, "disabled weapon and ultimate rules override stale state")
	var slowed := make(["noel", "nolan"])
	slowed.S[H + C.F.SLOW_T] = 100
	var slow := brain(slowed)
	check(slow._attack_rate == 75 and slow._mobility == 100, "Nolan's attack slow affects attack prediction without slowing movement")


func _gear() -> void:
	var wrong: Array[String] = []
	for id: String in ROSTER:
		for weapon: String in ["wood_staff", "batons", "reinforced", "practice_sword"]:
			var gear := {"weapon": weapon, "outfit": "sleeveless", "attribute": "footwork", "style": "kick"}
			var sim := make([id, "noel"], [], {}, [gear, {}])
			place(sim, 0, 0)
			place(sim, 1, 500)
			sim._equip(0, 1)
			var cpu := brain(sim)
			var initial := sim.save_state()
			if cpu._me.run != sim.loadouts[0].p[L.P.RUN]:
				wrong.append(id + " movement " + weapon)
			for move: Moves.Move in cpu._kit.ground + cpu._kit.air:
				if move.kind in [Moves.Kind.SPECIAL, Moves.Kind.GRAB]:
					continue
				sim.load_state(initial)
				if move.kind == Moves.Kind.AIR:
					sim.S[H + C.F.GROUNDED] = 0
					sim.S[H + C.F.STATE] = C.St.AIR
					sim.S[H + C.F.Y] = -200 * C.SUB
				sim.step(PackedInt32Array([cpu._press(move, 1), 0]))
				if sim.S[H + C.F.MOVE] != move.index:
					wrong.append(id + " " + weapon + " " + move.id)
			var competitive := make([id, "noel"], [], {"bonuses": false}, [gear, {}])
			var ordinary: Dictionary = content.call("loadout", id, "standard", false)
			if competitive.loadouts[0].p != ordinary.p or competitive.loadouts[0].duration != ordinary.duration:
				wrong.append(id + " bonuses disabled")
		OS.delay_msec(1)
	check(wrong.is_empty(), "all fifteen CPUs use the four gear weapon kits and respect disabled bonuses: %s" % [wrong])


func _new_ultimates() -> void:
	var missed: Array[String] = []
	for id: String in ["nolan", "mason", "owen", "jonathan"]:
		var sim := make([id, "noel"], [], {"weapons": false})
		place(sim, 0, 0)
		place(sim, 1, -100)
		sim.S[H + C.F.ULT_METER] = C.ULT_MAX
		sim.S[H + C.F.DAMAGE] = 300
		var cpu := Brain.new()
		cpu.setup(0, "nightmare", 15)
		for t: int in 155:
			sim.step(PackedInt32Array([cpu.think(sim), 0]))
		if sim.S[H + C.F.ULT_USES] != 1:
			missed.append(id + " activation")
		if id == "mason":
			if sim.S[H + C.F.DAMAGE] != 0 or sim.S[H + C.F.ULT_T] <= 0:
				missed.append(id + " healing")
		elif sim.S[H + C.F.HITS] == 0:
			missed.append(id + " hit")
	check(missed.is_empty(), "new ultimate decisions produce their simulated effects: %s" % [missed])
	var support := make(["mason", "noel", "noel"], [1, 1, 2])
	place(support, 0, 0)
	place(support, 1, 100)
	place(support, 2, 1100)
	support.S[H + C.F.ULT_METER] = C.ULT_MAX
	var mason := brain(support)
	support.step(PackedInt32Array([mason._last, 0, 0]))
	check(support.S[H + F + C.F.GUARD_T] > 0, "Mason can choose protection for a nearby ally before enemies reach him")
	var aim := make(["jonathan", "noel"])
	place(aim, 0, 0)
	place(aim, 1, 200)
	aim.S[H + C.F.ULT_T] = 60
	aim.S[H + C.F.ULT_STAGE] = 3
	aim.S[H + C.F.ULT_AGE] = 44
	aim.S[H + C.F.ULT_X] = 0
	var jonathan := brain(aim)
	check(jonathan._last == C.IN_RIGHT, "Jonathan adjusts the landing point during the final aiming window")
	aim.S[H + C.F.ULT_AGE] = Sim.JUDGMENT_LOCK
	aim.S[C.H.TICK] += 1
	check(jonathan.think(aim) == 0, "Jonathan respects the locked dive trajectory")


## One scripted caster against a CPU that always tries to defend.
func _cast(id: String, victim: String, gap: int, level: String = "nightmare") -> Dictionary:
	var sim := make([id, victim], [], {"weapons": false})
	place(sim, 0, 0)
	place(sim, 1, gap)
	sim.S[H + C.F.FACING] = 1
	sim.S[H + F + C.F.FACING] = -1
	sim.S[H + C.F.ULT_METER] = C.ULT_MAX
	var cpu := Brain.new()
	cpu.setup(1, level, 7 + gap)
	cpu._k = cpu._k.duplicate()
	cpu._k.defend = 100
	var out := {"hit": false, "early": 0}
	for t: int in 113:
		var bits := cpu.think(sim)
		# Hold still until the windup is visible, so every case starts from the same distance.
		sim.step(PackedInt32Array([C.IN_ULTIMATE if t == 0 else 0, bits if t > cpu._delay else 0]))
		var age := sim.S[H + C.F.ULT_AGE]
		var until: int = 66 if id == "owen" else Sim.JUDGMENT_LAND
		if age <= until and (sim.S[H + C.F.ULT_MASK] & 2 or sim.S[H + C.F.HITS] > 0):
			out.hit = true
		for e: Array in sim.events:
			if e[0] == C.Ev.SWING and e[1] == 1 and sim.S[H + C.F.ULT_STAGE] and age + int(cpu._me.moves[e[4]].first) <= Brain._guarded_until(id):
				print("  Early swing: %s %s against %s at age %d, gap %d" % [victim, cpu._me.moves[e[4]].id, id, age, gap])
				out.early += 1
	return out


func _answer_ultimates() -> void:
	for id: String in ["owen", "jonathan"]:
		var hits := 0
		var cases := 0
		var early := 0
		for victim: String in ROSTER:
			for gap: int in [120, 260, 420, 560]:
				var r := _cast(id, victim, gap)
				cases += 1
				hits += int(r.hit)
				early += int(r.early)
		print("%s direct hits on a defending CPU: %d of %d" % [id, hits, cases])
		check(hits * 4 <= cases, "a CPU that reads %s's ultimate usually evades it (%d of %d hit)" % [id, hits, cases])
		check(early == 0, "a CPU does not swing at %s while the ultimate protects him (%d)" % [id, early])
	var wrong: Array[String] = []
	for id: String in ROSTER:
		var sim := make([id, "noel"])
		sim.S[H + C.F.ULT_T] = Sim.ULT_DURATION[id]
		var until := Brain._guarded_until(id)
		for age: int in [until, until + 1]:
			sim.S[H + C.F.ULT_AGE] = age
			sim.S[H + C.F.ULT_STAGE] = 1
			if id == "mason":
				continue
			if Arts.has(id):
				# Flashstep opens in the middle and High Honor is a stance, so ask by stage at every age.
				for t: int in range(1, Arts.DURATION[id]):
					var stage := Arts.stage_at(id, t)
					sim.S[H + C.F.ULT_AGE] = t
					sim.S[H + C.F.ULT_STAGE] = stage
					if sim._can_hit(H + F, 0, H) != (stage == 0 or Arts.exposed(id, stage)) or (t > until and not sim._can_hit(H + F, 0, H)):
						wrong.append("%s %d" % [id, t])
				break
			if Sim.ULT_BOXES.has(id):
				sim.S[H + C.F.ULT_STAGE] = 2 if age <= until else 3
			elif Sim.ULT_INTRO.has(id) or id == "nolan":
				sim.S[H + C.F.ULT_STAGE] = 1 if age <= until else 0
			if sim._can_hit(H + F, 0, H) != (age > until):
				wrong.append("%s %d" % [id, age])
	check(wrong.is_empty(), "the CPU's protected-ultimate ages match the simulation for all fifteen fighters: %s" % [wrong])


func _downtime() -> void:
	var sim := make(["noel", "noel"])
	place(sim, 0, 0)
	place(sim, 1, 400)
	sim.S[H + F + C.F.STATE] = C.St.KO
	sim.S[C.H.PICKUP_T] = 0
	sim.S[C.H.PICKUP_X] = 300 * C.SUB
	sim.S[C.H.PICKUP_Y] = 0
	sim.S[H + F + C.F.STATE_D] = 9999
	var cpu := brain(sim)
	for t: int in 90:
		sim.step(PackedInt32Array([cpu.think(sim), 0]))
	check(cpu._foe_slot == -1 and sim.S[H + C.F.WEAPON] == 1, "a CPU fetches a weapon while its only opponent is out")
	# The fighter in hand decides the throw, not the one being chased.
	var crowd := make(["noel", "noel", "noel"])
	place(crowd, 0, 0)
	place(crowd, 1, 48)
	place(crowd, 2, -60)
	crowd.S[H + C.F.STATE] = C.St.GRAB_HOLD
	crowd.S[H + C.F.STATE_T] = 20
	crowd.S[H + C.F.GRAB_OTHER] = 1
	crowd.S[H + F + C.F.STATE] = C.St.GRABBED
	crowd.S[H + F + C.F.GRAB_OTHER] = 0
	crowd.S[H + F + C.F.DAMAGE] = 1500
	crowd.S[H + 2 * F + C.F.MARK] = 1
	crowd.S[H + 2 * F + C.F.MARKS] = 2
	var hands := brain(crowd)
	check(hands._foe_slot == 2 and hands._last & (C.IN_LEFT | C.IN_RIGHT) != 0, "a damaged captive is thrown off the stage even while another enemy is the target")


func _six_deterministic() -> void:
	var runner := Runner.new()
	runner.content = content
	var chars := ["nolan", "mason", "owen", "jonathan", "gavin", "kaden"]
	var levels := ["easy", "normal", "hard", "expert", "nightmare", "hard"]
	for teams: Array in [[0, 0, 0, 0, 0, 0], [1, 1, 1, 2, 2, 2], [1, 2, 3, 1, 2, 3]]:
		var rules := {"teams": teams, "gear": [{"weapon": "batons"}, {}, {}, {"weapon": "practice_sword"}, {}, {}]}
		var one := runner.play(chars, levels, "dojo", 111, 1, 8, rules)
		var two := runner.play(chars, levels, "dojo", 111, 1, 8, rules)
		check(one.done and two.done and one.checksum == two.checksum and one.ticks == two.ticks, "six-player deterministic full match %s" % [teams])
		if teams[0] > 0 and one.winner >= 0:
			check(one.winner_team == teams[one.winner], "team match reports the selected winning side")


func _matrix(ids: PackedStringArray, arenas: PackedStringArray) -> void:
	# The release check owns the final arena count; this covers whatever is installed.
	check(ids.size() == 15 and not arenas.is_empty(), "fifteen fighters on every installed arena (%d)" % arenas.size())
	var bad: Array[String] = []
	var scenarios := 0
	for arena: String in arenas:
		for i: int in ids.size():
			var sim := make([ids[i], ids[(i + 1) % ids.size()]], [], {}, [], arena)
			var cpus: Array[Brain] = [Brain.new(), Brain.new()]
			for slot: int in 2:
				cpus[slot].setup(slot, "nightmare", 111 + i)
			for t: int in 36:
				var inputs := PackedInt32Array([cpus[0].think(sim), cpus[1].think(sim)])
				for slot: int in 2:
					if inputs[slot] & ~C.IN_MASK or cpus[slot]._foe_slot != 1 - slot:
						bad.append("%s on %s" % [ids[i], arena])
						break
				sim.step(inputs)
			scenarios += 1
		OS.delay_msec(2)
	check(bad.is_empty(), "valid deterministic input/target decisions across %d character-arena scenarios: %s" % [scenarios, bad])
