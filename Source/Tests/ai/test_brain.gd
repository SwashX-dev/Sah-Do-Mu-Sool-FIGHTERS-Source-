extends SceneTree
## Focused checks: same seed same match, honest reaction time, getting back to the stage, every character on every arena,
## four players at once, time per decision.
const C = preload("res://Scripts/sim/sim_const.gd")
const MatchSim = preload("res://Scripts/sim/match_sim.gd")
const Brain = preload("res://Scripts/ai/ai_brain.gd")
const Runner = preload("res://Tests/ai/arena_runner.gd")
const FS: int = C.F.SIZE
const HS: int = C.H.SIZE

var content: Node
var failed := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, what: String) -> void:
	print("PASS " if ok else "FAIL ", what)
	failed += 0 if ok else 1


func make(chars: Array, arena: String) -> MatchSim:
	var players: Array = []
	var loads: Array[Dictionary] = []
	for id: String in chars:
		players.append({"name": "CPU", "char": id, "rarity": "standard", "kind": "cpu", "local_slot": 0})
		loads.append(content.call("loadout", id, "standard", false))
	var sim := MatchSim.new()
	sim.setup({"seed": 5, "arena": arena, "stocks": 3, "time": 0, "balanced": false, "mode": "solo", "players": players}, loads, content.call("arena", arena))
	return sim


func run() -> void:
	await process_frame
	content = root.get_node("/root/Content")
	var runner := Runner.new()
	runner.content = content
	var ids: PackedStringArray = content.call("character_ids")
	var arenas: PackedStringArray = content.call("arena_ids")

	var one := runner.play([ids[0], ids[1]], ["hard", "expert"], arenas[0], 77, 2, 120)
	var two := runner.play([ids[0], ids[1]], ["hard", "expert"], arenas[0], 77, 2, 120)
	var other := runner.play([ids[0], ids[1]], ["hard", "expert"], arenas[0], 78, 2, 120)
	check(one["checksum"] == two["checksum"] and one["ticks"] == two["ticks"], "the same seed plays the same match")
	check(one["checksum"] != other["checksum"], "another seed plays another match")

	for level: String in Brain.LEVELS:
		_reaction(level)
	_recovery(ids, arenas)

	var think := 0.0
	var games := 0
	var bad: Array[String] = []
	for i: int in ids.size():
		for k: int in arenas.size():
			var r := runner.play([ids[i], ids[(i + k) % ids.size()]], ["nightmare", "nightmare"], arenas[k], 300 + i * 10 + k, 2, 120)
			think += r["think_us"]
			games += 1
			if not r["done"] or r["hits"][0] + r["hits"][1] < 10:
				bad.append("%s on %s" % [ids[i], arenas[k]])
	check(bad.is_empty(), "every character plays a full match on every arena %s" % [bad])
	print("  average think %.0f us over %d Nightmare matches" % [think / games, games])
	check(think / games < 150.0, "a decision takes under 150 us")
	var four := runner.play([ids[0], ids[1], ids[2 % ids.size()], ids[0]], ["easy", "normal", "hard", "expert"], arenas[0], 9, 2, 180)
	check(four["done"], "four players finish a match: %d s, winner %d" % [four["ticks"] / 60, four["winner"]])
	quit(1 if failed > 0 else 0)


## Two identical matches. In the second one the opponent suddenly attacks. The computer player must not
## behave differently until its reaction time has passed.
func _reaction(level: String) -> void:
	var delay: int = Brain.LEVELS[level]["delay"]
	var earliest := 999
	var reacted := 0
	var touched := 0
	for trial: int in 40:
		var sims: Array[MatchSim] = [make(["noel", "noel"], "dojo"), make(["noel", "noel"], "dojo")]
		var brains: Array[Brain] = [Brain.new(), Brain.new()]
		for brain: Brain in brains:
			brain.setup(0, level, trial * 97 + 3)
		var surprise := 200 + trial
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
	check(earliest >= delay and reacted > 0, "%s reacts no sooner than %d ticks (earliest %d, reacted in %d of 40, touched first in %d)" % [level, delay, earliest, reacted, touched])


## Drops a fighter beside the stage with a double jump and special left. Counts how often it gets back.
func _recovery(ids: PackedStringArray, arenas: PackedStringArray) -> void:
	for level: String in ["easy", "hard", "nightmare"]:
		var back := 0
		var tries := 0
		var lost := {}
		for id: String in ids:
			for arena: String in arenas:
				var edge := 0
				for ledge: Array in content.call("arena", arena)["ledges"]:
					edge = maxi(edge, int(ledge[0]))
				for spot: Vector2i in [Vector2i(120, -200), Vector2i(220, -60), Vector2i(150, 120), Vector2i(320, -260), Vector2i(60, 200)]:
					for side: int in [-1, 1]:
						tries += 1
						if _comes_back(id, arena, level, Vector2i(side * (edge + spot.x), spot.y), tries):
							back += 1
						else:
							lost["%s %s" % [id, spot]] = int(lost.get("%s %s" % [id, spot], 0)) + 1
		print("  %s recovers %d of %d. Lost: %s" % [level, back, tries, lost])
		check(float(back) / tries >= (0.8 if level == "easy" else 0.92), "%s gets back to the stage" % level)


func _comes_back(id: String, arena: String, level: String, at: Vector2i, trial: int) -> bool:
	var sim := make([id, "noel"], arena)
	var brain := Brain.new()
	brain.setup(0, level, trial)
	for t: int in 185:
		sim.step(PackedInt32Array([brain.think(sim), 0]))
	sim.S[HS + C.F.X] = at.x * 256
	sim.S[HS + C.F.Y] = at.y * 256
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
	return true
