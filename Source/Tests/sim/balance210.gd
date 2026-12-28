extends "res://Tests/sim/sim_test.gd"
## Opt-in, deterministic round robin. See Documentation/BALANCE210.md for columns.
## Arguments: seed number, comma-separated profiles, optional comma-separated roster.
const Brain = preload("res://Scripts/ai/ai_brain.gd")
# A standard duel, a signature weapon start, normal pickups + meter, a matched higher tier.
const PROFILES := {
	"duel": ["rooftop", "hard", "standard", 1, 80, 400, false, false],
	"armed": ["courtyard", "expert", "standard", 1, 70, 160, true, false],
	"open": ["dojo", "hard", "standard", 2, 145, 330, true, true],
	"rare": ["courtyard", "normal", "rare", 1, 100, 230, false, true]
}

var jobs: Array[Dictionary] = []
var results: Array[Dictionary] = []


func run() -> void:
	var args := OS.get_cmdline_user_args()
	var series := int(args[0]) if args.size() else 0
	var profiles := args[1].split(",") if args.size() > 1 else PackedStringArray(PROFILES.keys())
	var roster: PackedStringArray = content.character_ids()
	var chosen := args[2].split(",") if args.size() > 2 else roster
	for profile in profiles:
		if not PROFILES.has(profile):
			check(false, "unknown profile " + profile)
			return
		var p: Array = PROFILES[profile]
		for a in roster.size():
			if not chosen.has(roster[a]):
				continue
			for b in range(a + 1, roster.size()):
				if not chosen.has(roster[b]):
					continue
				var key := 21001 + series * 100003 + PROFILES.keys().find(profile) * 1009 + a * 37 + b
				for players in [[roster[a], roster[b]], [roster[b], roster[a]]]:
					var cfg := {"arena": p[0], "seed": key, "stocks": p[3], "time": p[4],
						"weapons": p[6], "ultimates": p[7], "players": []}
					for id in players:
						cfg.players.append({"char": id, "rarity": p[2]})
					jobs.append({"profile": profile, "players": players, "cfg": cfg,
						"loads": content.loadouts_for(cfg), "arena": content.arena(p[0])})
	if jobs.is_empty():
		check(false, "no pair selected")
		return
	# All content and cached loadouts are read-only on workers. Each fight has its own RNG and state.
	results.resize(jobs.size())
	var task := WorkerThreadPool.add_group_task(_play, jobs.size(), 3)
	WorkerThreadPool.wait_for_group_task_completion(task)
	var complete := 0
	for row in results:
		if row.get("complete", false):
			complete += 1
	check(complete == jobs.size(), "%d of %d matches resolved" % [complete, jobs.size()])


func _play(index: int) -> void:
	var job: Dictionary = jobs[index]
	var cfg: Dictionary = job.cfg
	var p: Array = PROFILES[job.profile]
	var sim := MatchSim.new()
	sim.setup(cfg, job.loads, job.arena)
	var input := PackedInt32Array([0, 0])
	while sim.S[C.H.PHASE] == C.Ph.COUNTDOWN:
		sim.step(input)
	var cpu := [Brain.new(), Brain.new()]
	var stats := []
	for i in 2:
		place(sim, i, (2 * i - 1) * int(p[5]), 1 - 2 * i)
		cpu[i].setup(i, p[1], cfg.seed * 3 + i)
		if job.profile == "armed":
			sim._equip(i, 1)
		if job.profile == "rare":
			put(sim, i, C.F.ULT_METER, C.ULT_MAX)
		stats.append({"id": job.players[i], "combo_dmg": 0, "returns": 0, "trips": 0,
			"ult_dmg": 0, "armed_dmg": 0, "life_ticks": 0, "moves": {}})
	var edge := int(job.arena.ledges[1][0]) * C.SUB
	var outside := [false, false]
	var first_hit := [0, 0]
	var stock_start := [0, 0]
	var t := 0
	while sim.S[C.H.PHASE] == C.Ph.FIGHT and t < (int(cfg.time) + 40) * C.TICK_RATE:
		input[0] = cpu[0].think(sim)
		input[1] = cpu[1].think(sim)
		sim.step(input)
		t += 1
		for ev: Array in sim.events:
			var i: int = ev[1]
			match ev[0]:
				C.Ev.KO:
					stats[i].life_ticks += t - stock_start[i]
					outside[i] = false
				C.Ev.RESPAWN:
					stock_start[i] = t
				C.Ev.HIT:
					var a: int = ev[4]
					var dmg: int = ev[5]
					var chain := g(sim, a, C.F.COMBO_HITS)
					if chain == 1:
						first_hit[a] = dmg
					else:
						stats[a].combo_dmg += dmg + (int(first_hit[a]) if chain == 2 else 0)
					if g(sim, a, C.F.ULT_T) > 0:
						stats[a].ult_dmg += dmg
					if g(sim, a, C.F.WEAPON):
						stats[a].armed_dmg += dmg
					var m := g(sim, a, C.F.MOVE)
					var id: String = sim.loadouts[a].moves[m].id if m >= 0 else "other"
					var moves: Dictionary = stats[a].moves
					moves[id] = int(moves.get(id, 0)) + dmg
		for i in 2:
			var b := C.H.SIZE + i * C.F.SIZE
			if sim.S[b + C.F.STATE] in [C.St.KO, C.St.RESPAWN]:
				continue
			if outside[i]:
				if sim.S[b + C.F.GROUNDED] or sim.S[b + C.F.STATE] == C.St.LEDGE:
					outside[i] = false
					stats[i].returns += 1
			elif absi(sim.S[b + C.F.X]) > edge and not sim.S[b + C.F.GROUNDED] and sim.S[b + C.F.STATE] != C.St.LEDGE:
				outside[i] = true
				stats[i].trips += 1
	for i in 2:
		for f: String in ["DMG_DEALT", "DMG_TAKEN", "HITS", "COMBOS", "KOS", "FALLS", "ULT_USES", "PICKUPS"]:
			stats[i][f.to_lower()] = g(sim, i, C.F[f])
	var row := {"profile": job.profile, "seed": cfg.seed, "fighters": stats, "ticks": t,
		"winner": sim.S[C.H.WINNER], "timed": sim.S[C.H.R1], "complete": sim.S[C.H.PHASE] == C.Ph.GAME_SET}
	results[index] = row
	print("B210 ", JSON.stringify(row))
