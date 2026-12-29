extends SceneTree
## Focused checks: same seed same match, honest reaction time, getting back to the stage, every character on every arena,
## four/six players at once, time per decision. Optional --shard=N/M selects
## deterministic arena partitions without changing the checks or match duration.
const C = preload("res://Scripts/sim/sim_const.gd")
const MatchSim = preload("res://Scripts/sim/match_sim.gd")
const Moves = preload("res://Scripts/ai/ai_moves.gd")
const Brain = preload("res://Scripts/ai/ai_brain.gd")
const Runner = preload("res://Tests/ai/arena_runner.gd")
const FS: int = C.F.SIZE
const HS: int = C.H.SIZE
const FOE := HS + FS
const ROSTER := ["noel", "kyle", "kaden", "gavin", "isaiah", "logan", "nolan", "mason", "owen", "jonathan",
	"jovanni", "natalie", "annemarie", "younggeorge", "mastergeorge"]
const STAGES := ["dojo", "rooftop", "temple", "forest", "courtyard", "falls", "summit"]

var content: Node
var failed := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("PASS " if ok else "FAIL ", what)
	failed += 0 if ok else 1


func make(chars: Array, arena: String, weapons: bool = true) -> MatchSim:
	var players: Array = []
	var loads: Array[Dictionary] = []
	for id: String in chars:
		players.append({"name": "CPU", "char": id, "rarity": "standard", "kind": "cpu", "local_slot": 0})
		loads.append(content.call("loadout", id, "standard", false))
	var sim := MatchSim.new()
	sim.setup({"seed": 5, "arena": arena, "stocks": 3, "time": 0, "balanced": false, "mode": "solo", "weapons": weapons, "players": players}, loads, content.call("arena", arena))
	# Focused scenarios do not need to replay the three-second countdown.
	sim.S[C.H.PHASE] = C.Ph.FIGHT
	sim.S[C.H.TICK] = MatchSim.COUNTDOWN_TICKS
	return sim


func run() -> void:
	await process_frame
	content = root.get_node("/root/Content")
	var runner := Runner.new()
	runner.content = content
	var ids: PackedStringArray = content.call("character_ids")
	var arenas: PackedStringArray = content.call("arena_ids")
	check(ROSTER.all(func(id: String) -> bool: return ids.has(id)), "all fifteen fighters are available")
	check(STAGES.all(func(id: String) -> bool: return arenas.has(id)), "the original seven arenas are among the %d installed" % arenas.size())
	if failed:
		quit(1)
		return
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--shard="):
			var spec := arg.trim_prefix("--shard=").split("/")
			var valid := spec.size() == 2 and spec[0].is_valid_int() and spec[1].is_valid_int()
			var part := int(spec[0]) if valid else -1
			var total := int(spec[1]) if valid else 0
			check(valid and total > 0 and total <= arenas.size() and part >= 0 and part < total, "valid arena shard")
			if failed:
				quit(1)
				return
			var subset := PackedStringArray()
			for k: int in arenas.size():
				if k % total == part:
					subset.append(arenas[k])
			arenas = subset
			print("Arena shard %d/%d: %s; all other checks remain enabled" % [part, total, arenas])

	var one := runner.play([ids[0], ids[1]], ["hard", "expert"], arenas[0], 77, 2, 120)
	var two := runner.play([ids[0], ids[1]], ["hard", "expert"], arenas[0], 77, 2, 120)
	var other := runner.play([ids[0], ids[1]], ["hard", "expert"], arenas[0], 78, 2, 120)
	check(one["checksum"] == two["checksum"] and one["ticks"] == two["ticks"], "the same seed plays the same match")
	check(one["checksum"] != other["checksum"], "another seed plays another match")

	for level: String in Brain.LEVELS:
		_reaction(level)
	_check_overhangs()
	_weapons(ids, arenas)
	_ultimates(arenas)
	_recovery(ids, arenas)

	var think := 0.0
	var games := 0
	var pickups := 0
	var ultimates := 0
	var bad: Array[String] = []
	# Round robin. Both players count toward roster coverage and every pair
	# meets once before the next cycle starts.
	var order := Array(ids)
	if order.size() % 2:
		order.append(ids[0])
	var calls: Array[Array] = []
	for k: int in arenas.size():
		for i: int in range(order.size() >> 1):
			calls.append([[order[i], order[-i - 1]], ["nightmare", "nightmare"], arenas[k], 300 + i * 10 + k, 2, 120])
		order.insert(1, order.pop_back())
	var results := runner.play_all(calls)
	for k: int in arenas.size():
		for i: int in range(order.size() >> 1):
			var game := k * (order.size() >> 1) + i
			var a: String = calls[game][0][0]
			var b: String = calls[game][0][1]
			var r := results[game]
			think += r["think_us"]
			pickups += r["pickups"]
			ultimates += r["ultimates"]
			games += 1
			var played: bool = r["done"] and r["hits"][0] + r["hits"][1] >= 10
			# A powerful fighter can take two stocks in just a few hits. Both
			# must have attacked, with two credited KOs and no self-destructs.
			# Give the reversed match four stocks to demonstrate a full exchange.
			if (not played and r["done"] and r["kos"].max() == 2 and r["sd"].max() == 0
					and not r["moves"][0].is_empty() and not r["moves"][1].is_empty()):
				var back := runner.play([b, a], ["nightmare", "nightmare"], arenas[k], 300 + i * 10 + k, 4, 120)
				played = back["done"] and back["sd"].max() == 0 and back["hits"].min() > 0 and back["hits"][0] + back["hits"][1] >= 10
				print("  Quick finish %s vs %s on %s, hits %s, four-stock return leg %s" % [a, b, arenas[k], r["hits"], back["hits"]])
			if not played:
				bad.append("%s vs %s on %s" % [a, b, arenas[k]])
	check(bad.is_empty(), "every character plays a full match on every arena %s" % [bad])
	check(pickups > 0 and ultimates > 0, "ordinary matches produced %d pickups and %d ultimates" % [pickups, ultimates])
	print("  average think %.0f us over %d Nightmare matches" % [think / games, games])
	check(think / games < 150.0, "a decision takes under 150 us")
	var four := runner.play(["logan", "gavin", "isaiah", "kyle"], ["easy", "normal", "hard", "expert"], "falls", 9, 2, 180)
	check(four["done"], "four players finish a match: %d s, winner %d" % [four["ticks"] / 60, four["winner"]])
	var six := runner.play(["nolan", "mason", "owen", "jonathan", "kaden", "gavin"], ["hard", "expert", "nightmare", "hard", "expert", "nightmare"], arenas[0], 19, 2, 120)
	check(six["done"] and six["hits"].all(func(h: int) -> bool: return h > 0), "six-player FFA finishes with every CPU participating")
	quit(1 if failed > 0 else 0)


## Two identical matches. In the second one the opponent suddenly attacks. The computer player must not
## behave differently until its reaction time has passed.
func _reaction(level: String) -> void:
	var delay: int = Brain.LEVELS[level]["delay"]
	var earliest := 999
	var reacted := 0
	var touched := 0
	const TRIALS := 40
	for trial: int in TRIALS:
		var sims: Array[MatchSim] = [make(["noel", "noel"], "dojo"), make(["noel", "noel"], "dojo")]
		var brains: Array[Brain] = [Brain.new(), Brain.new()]
		for brain: Brain in brains:
			brain.setup(0, level, trial * 97 + 3)
		var surprise := 20 + trial
		for t: int in surprise + 60:
			var bits := PackedInt32Array([0, 0])
			for i: int in 2:
				bits[i] = brains[i].think(sims[i])
			if bits[0] != bits[1]:
				earliest = mini(earliest, t - surprise)
				reacted += 1
				break
			sims[0].step(PackedInt32Array([bits[0], 0]))
			sims[1].step(PackedInt32Array([bits[1], (C.IN_JUMP | C.IN_LEFT) if t >= surprise else 0]))
			# A hit, a miss or a shove changes its own body. It may feel that at once, so the trial ends there.
			if sims[0].S.slice(HS, HS + FS) != sims[1].S.slice(HS, HS + FS):
				touched += 1
				break
	check(earliest >= delay and reacted > 0, "%s reacts no sooner than %d ticks (earliest %d, reacted in %d of %d, touched first in %d)" % [level, delay, earliest, reacted, TRIALS, touched])


## Once the CPU has passed the last platform, release the crossing input
## while still rising. A real gap between two landing sites keeps that input.
func _check_overhangs() -> void:
	for arena: String in ["celestial", "forgotten", "monastery", "lotus"]:
		var sim := make(["owen", "noel"], arena)
		var brain := Brain.new()
		brain.setup(0, "nightmare", 5)
		brain.think(sim)
		for side: int in [-1, 1]:
			var outer := 0
			for pl: Array in content.call("arena", arena)["platforms"]:
				outer = maxi(outer, (int(pl[0]) + (int(pl[2]) if side > 0 else 0)) * side)
			var gap := arena == "lotus"
			brain._x = side * (320 if gap else outer + 1)
			brain._y = -100
			brain._vy = -C.SUB
			brain._cross = side
			brain._cross_y = 0
			brain._hold_jump_until = 0
			var bits := brain._leap()
			check((bits != 0) == gap and brain._cross == (side if gap else 0),
				"cross only toward a landing on %s, direction %d" % [arena, side])


## The middle of the stage, or beside the gap on this side when the middle is open air.
func _solid_start(arena: String, side: int) -> int:
	var stage: Dictionary = content.call("arena", arena)
	var best := 9999
	for floor_at: Array in stage["solids"] + stage["platforms"]:
		if int(floor_at[1]) != 0:
			continue
		if floor_at[0] <= -100 and floor_at[0] + floor_at[2] >= 10:
			return 0
		if floor_at[0] > 0:
			best = mini(best, int(floor_at[0]) + 130)
	return best * side # every stage is symmetric


## The opponent is on the other side of the arena. Reaching these pickups
## requires leaving the usual approach route and climbing to real platforms.
func _weapons(ids: PackedStringArray, arenas: PackedStringArray) -> void:
	var missed: Array[String] = []
	for k: int in arenas.size():
		var arena := arenas[k]
		var target := Vector2i(300, 0)
		for pl: Array in content.call("arena", arena)["platforms"]:
			if int(pl[1]) < target.y:
				target = Vector2i(int(pl[0] + pl[2] * 0.5), int(pl[1]))
		var sim := make([ids[k % ids.size()], "noel"], arena)
		sim.S[HS + C.F.X] = _solid_start(arena, 1 if target.x >= 0 else -1) * C.SUB
		sim.S[FOE + C.F.X] = (-460 if target.x >= 0 else 460) * C.SUB
		sim.S[C.H.PICKUP_T] = 0
		sim.S[C.H.PICKUP_X] = target.x * C.SUB
		sim.S[C.H.PICKUP_Y] = target.y * C.SUB
		var brain := Brain.new()
		brain.setup(0, "nightmare", 100 + k)
		for tick: int in 150:
			sim.step(PackedInt32Array([brain.think(sim), 0]))
			if sim.S[HS + C.F.WEAPON]:
				break
		if not sim.S[HS + C.F.WEAPON]:
			missed.append(arena)
	check(missed.is_empty(), "seeks and collects ground and high pickups, missed %s" % [missed])

	var wrong: Array[String] = []
	for id: String in ids:
		var sim := make([id, "noel"], "summit")
		sim.S[HS + C.F.WEAPON] = 1
		var brain := Brain.new()
		brain.setup(0, "hard", 7)
		brain.think(sim)
		var kit := brain._kit
		var initial := sim.save_state()
		var count := 0
		for move: Moves.Move in kit.ground + kit.air:
			if move.kind == Moves.Kind.SPECIAL or move.kind == Moves.Kind.GRAB:
				continue
			sim.load_state(initial)
			if kit.air.has(move):
				sim.S[HS + C.F.GROUNDED] = 0
				sim.S[HS + C.F.STATE] = C.St.AIR
				sim.S[HS + C.F.Y] = -200 * C.SUB
			sim.step(PackedInt32Array([brain._press(move, 1), 0]))
			if not move.id.begins_with("weapon_") or sim.S[HS + C.F.MOVE] != move.index:
				wrong.append(id + " " + move.id)
			count += 1
		if count != 12 or kit.chain_dmg <= 0 or kit.opener != sim.loadouts[0].move_index.weapon_light1:
			wrong.append(id + " combo")
		for link: int in range(1, kit.combo.size()):
			sim.load_state(initial)
			sim.S[HS + C.F.COMBO_T] = 5
			sim.S[HS + C.F.COMBO] = link
			sim.step(PackedInt32Array([brain._press(kit.combo[link], 1, true), 0]))
			if sim.S[HS + C.F.MOVE] != kit.combo[link].index:
				wrong.append(id + " " + kit.combo[link].id)
	check(wrong.is_empty(), "armed buttons and directions match the simulation, mismatches %s" % [wrong])

	var race := make(["noel", "kyle"], "dojo")
	race.S[C.H.PICKUP_T] = 0
	race.S[C.H.PICKUP_X] = race.S[FOE + C.F.X]
	race.S[C.H.PICKUP_Y] = race.S[FOE + C.F.Y]
	var observer := Brain.new()
	observer.setup(0, "expert", 77)
	var saw_at := -1
	for tick: int in observer._delay + 2:
		var bits := observer.think(race)
		if observer._foe_kit == observer._foe.armed:
			saw_at = tick
			break
		race.step(PackedInt32Array([bits, C.IN_WEAPON if tick == 0 else 0]))
	check(saw_at == 1 + observer._delay, "the opponent's new reach is seen after the reaction delay")

	var duel := make(["isaiah", "noel"], "summit")
	duel.S[HS + C.F.WEAPON] = 1
	duel.S[FOE + C.F.DAMAGE] = 1100
	duel.S[FOE + C.F.X] = duel.S[HS + C.F.X] + 90 * C.SUB
	var isaiah := Brain.new()
	isaiah.setup(0, "hard", 5)
	duel.step(PackedInt32Array([isaiah.think(duel), 0]))
	check(duel.S[HS + C.F.WEAPON] == 0, "Isaiah discards his staff for an unarmed finisher")


func _ultimates(arenas: PackedStringArray) -> void:
	var missed: Array[String] = []
	var early: Array[String] = []
	for id: String in ROSTER:
		for arena: String in arenas:
			var sim := make([id, "noel"], arena, false)
			var brain := Brain.new()
			brain.setup(0, "nightmare", 33)
			sim.S[HS + C.F.ULT_METER] = C.ULT_MAX
			# Face away from a stationary target to exercise deliberate aiming.
			sim.S[HS + C.F.X] = _solid_start(arena, 1) * C.SUB
			sim.S[FOE + C.F.X] = sim.S[HS + C.F.X] - 90 * C.SUB
			var casts := 0
			var hit := false
			for tick: int in 100:
				var bits := brain.think(sim)
				var adjusting := id == "jonathan" and sim.S[HS + C.F.ULT_AGE] >= 43 and sim.S[HS + C.F.ULT_AGE] < MatchSim.JUDGMENT_LOCK - 1 and bits & ~(C.IN_LEFT | C.IN_RIGHT) == 0
				adjusting = adjusting or id == "kaden" and sim.S[HS + C.F.ULT_AGE] >= Brain.HEAVENFALL_STEER and sim.S[HS + C.F.ULT_AGE] < Brain.HEAVENFALL_COMMIT and bits & ~(C.IN_LEFT | C.IN_RIGHT) == 0
				if bits & C.IN_WEAPON or (sim.S[HS + C.F.ULT_STAGE] and bits != 0 and not adjusting):
					early.append(id + " " + arena)
					break
				sim.step(PackedInt32Array([bits, 0]))
				for event: Array in sim.events:
					if event[0] == C.Ev.ULTIMATE:
						casts += 1
					if event[0] == C.Ev.ULT_IMPACT:
						hit = sim.S[FOE + C.F.DAMAGE] > 0
				if MatchSim.ULT_INTRO.has(id):
					hit = sim.movement_pct(1) < 100 and sim.S[HS + C.F.HITS] > 0
				if id == "mason":
					hit = sim.S[HS + C.F.ULT_T] > 0 and sim.movement_pct(0) == 115
				if hit:
					break
			if casts != 1 or not hit:
				missed.append(id + " " + arena)
		if not MatchSim.ULT_INTRO.has(id) and id != "mason":
			var far := make([id, "noel"], "summit")
			var cpu := Brain.new()
			cpu.setup(0, "nightmare", 9)
			far.S[HS + C.F.ULT_METER] = C.ULT_MAX
			far.S[FOE + C.F.X] = far.S[HS + C.F.X] + 1200 * C.SUB
			if cpu.think(far) & C.IN_ULTIMATE:
				early.append(id + " out of range")
	var fields := make(["logan", "gavin"], "summit")
	fields.S[HS + C.F.ULT_METER] = C.ULT_MAX
	fields.S[FOE + C.F.ULT_T] = 120
	var logan := Brain.new()
	logan.setup(0, "nightmare", 12)
	if logan.think(fields) & C.IN_ULTIMATE:
		early.append("Logan against immune Gavin")
	check(missed.is_empty(), "all fifteen ultimates connect or provide their buff on every stage, missed %s" % [missed])
	check(early.is_empty(), "respects disabled weapons, range and animation locks, violations %s" % [early])


## Drops a fighter beside the stage with a double jump and special left. Counts how often it gets back.
func _recovery(ids: PackedStringArray, arenas: PackedStringArray) -> void:
	var spots := [Vector2i(120, -200), Vector2i(220, -60), Vector2i(150, 120), Vector2i(320, -260), Vector2i(60, 200)]
	for level: String in ["easy", "hard", "nightmare"]:
		var back := 0
		var tries := 0
		var lost := {}
		for i: int in ids.size():
			for k: int in arenas.size():
				OS.delay_msec(1)
				var id := ids[i]
				var arena := arenas[k]
				# Rotate all five starts across stages for each fighter, on both sides.
				var spot: Vector2i = spots[(i + k) % spots.size()]
				for ledge: Array in content.call("arena", arena)["ledges"]:
					var at := Vector2i(int(ledge[0]) + int(ledge[2]) * spot.x, int(ledge[1]) + spot.y)
					tries += 1
					if _comes_back(id, arena, level, at, tries):
						back += 1
					else:
						lost["%s %s" % [id, spot]] = int(lost.get("%s %s" % [id, spot], 0)) + 1
		print("  %s recovers %d of %d. Lost: %s" % [level, back, tries, lost])
		check(float(back) / tries >= (0.8 if level == "easy" else 0.92), "%s gets back to the stage" % level)


func _comes_back(id: String, arena: String, level: String, at: Vector2i, trial: int) -> bool:
	var sim := make([id, "noel"], arena)
	var brain := Brain.new()
	brain.setup(0, level, trial)
	sim.S[HS + C.F.X] = at.x * C.SUB
	sim.S[HS + C.F.Y] = at.y * C.SUB
	sim.S[HS + C.F.VX] = 0
	sim.S[HS + C.F.VY] = 0
	sim.S[HS + C.F.GROUNDED] = 0
	sim.S[HS + C.F.PLATFORM] = -1
	sim.S[HS + C.F.STATE] = C.St.AIR
	sim.S[HS + C.F.STATE_T] = 0
	sim.S[HS + C.F.MOVE] = -1
	sim.S[HS + C.F.JUMPS_LEFT] = 1
	for t: int in 260:
		sim.step(PackedInt32Array([brain.think(sim), 0]))
		if sim.S[HS + C.F.STATE] == C.St.KO:
			return false
		if sim.S[HS + C.F.GROUNDED] == 1:
			return true
	return false
