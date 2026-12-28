extends RefCounted
## Plays headless CPU matches and counts what happened.
const C = preload("res://Scripts/sim/sim_const.gd")
const MatchSim = preload("res://Scripts/sim/match_sim.gd")
const Brain = preload("res://Scripts/ai/ai_brain.gd")
const F: int = C.F.SIZE
const H: int = C.H.SIZE

var content: Node
## Level values to replace, by player slot. For measuring what one value is worth.
var overrides: Dictionary = {}
## Content caches compiled loadouts, so games that run side by side ask for them one at a time.
var _lock := Mutex.new()


## Plays independent games on a few worker threads and returns the results in the same order.
## Every game has its own simulation, brains and seed, so the results equal one after the other.
## Each entry holds the arguments of play().
func play_all(games: Array[Array], threads: int = 2) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	results.resize(games.size())
	var one := func(i: int) -> void:
		results[i] = play.callv(games[i])
	var group := WorkerThreadPool.add_group_task(one, games.size(), threads)
	WorkerThreadPool.wait_for_group_task_completion(group)
	return results


## Each level plays every fighter once per arena, with the same matchups in
## both directions. Rotate opponents between arenas and between seed sets.
func schedule(first_seed: int) -> Array[Array]:
	var ids: PackedStringArray = content.call("character_ids")
	var arenas: PackedStringArray = content.call("arena_ids")
	var games: Array[Array] = []
	for k: int in arenas.size():
		for i: int in ids.size():
			var j := posmod(k + first_seed - i, ids.size())
			var swap := i > j if i != j else (games.size() % 2 == 1)
			games.append([ids[i], ids[j], arenas[k], swap])
	return games


## Returns {"winner","ticks","done","sd":[..],"falls":[..],"kos":[..],"damage":[..],"hits","combo","stocks","think_us","think_max","checksum","moves"}.
func play(chars: Array, levels: Array, arena: String, match_seed: int, stocks: int = 3, time: int = 180, rules: Dictionary = {}) -> Dictionary:
	var players: Array = []
	for i: int in chars.size():
		var teams: Array = rules.get("teams", [])
		var gear: Array = rules.get("gear", [])
		players.append({"name": "CPU", "char": chars[i], "rarity": "standard", "kind": "cpu", "local_slot": i,
			"difficulty": levels[i], "team": teams[i] if i < teams.size() else 0,
			"gear": gear[i] if i < gear.size() else {}})
	var cfg := {"seed": match_seed, "arena": arena, "stocks": stocks, "time": time, "balanced": false, "mode": "solo"}
	cfg.merge(rules, true)
	cfg["players"] = players
	_lock.lock()
	var loads: Array[Dictionary] = content.call("loadouts_for", cfg)
	_lock.unlock()
	var sim := MatchSim.new()
	sim.setup(cfg, loads, content.call("arena", arena))
	var brains: Array[Brain] = []
	for i: int in chars.size():
		var brain := Brain.new()
		brain.setup(i, levels[i], match_seed * 31 + i)
		if overrides.has(i):
			brain._k = brain._k.duplicate()
			brain._k.merge(overrides[i], true)
			brain._delay = brain._k["delay"]
		brains.append(brain)
	var inputs := PackedInt32Array()
	inputs.resize(chars.size())
	var sd: Array[int] = []
	var moves: Array[Dictionary] = []
	var sd_notes: Array[String] = []
	for i: int in chars.size():
		sd.append(0)
		moves.append({})
	var think_us := 0
	var worst := 0
	var thinks := 0
	var blocked := 0
	var pickups := 0
	var ultimates := 0
	var limit := (time + 45) * 60 + 600
	var ticks := 0
	while ticks < limit and sim.S[C.H.PHASE] < C.Ph.GAME_SET:
		for i: int in brains.size():
			var start := Time.get_ticks_usec()
			inputs[i] = brains[i].think(sim)
			var cost := Time.get_ticks_usec() - start
			think_us += cost
			worst = maxi(worst, cost)
			thinks += 1
		sim.step(inputs)
		ticks += 1
		# One low-priority headless worker; yield periodically while the user plays.
		if ticks % 120 == 0:
			OS.delay_msec(1)
		for e: Array in sim.events:
			if e[0] == C.Ev.KO and e[5] < 0:
				sd[e[1]] += 1
				sd_notes.append("%s %s side %d t%d" % [chars[e[1]], levels[e[1]], e[4], ticks])
			elif e[0] == C.Ev.SWING:
				var id: String = loads[e[1]]["moves"][e[4]]["id"]
				moves[e[1]][id] = int(moves[e[1]].get(id, 0)) + 1
			elif e[0] == C.Ev.BLOCKED:
				blocked += 1
			elif e[0] == C.Ev.PICKUP:
				pickups += 1
			elif e[0] == C.Ev.ULTIMATE:
				ultimates += 1
	var out := {"winner": sim.S[C.H.WINNER], "winner_team": sim.S[C.H.WINNER_TEAM], "ticks": ticks, "done": sim.S[C.H.PHASE] >= C.Ph.GAME_SET, "sd": sd, "sd_notes": sd_notes, "moves": moves,
		"blocked": blocked, "pickups": pickups, "ultimates": ultimates,
		"think_us": float(think_us) / maxf(1.0, thinks), "think_max": worst, "checksum": sim.checksum(),
		"falls": [], "kos": [], "damage": [], "hits": [], "combo": [], "stocks": []}
	for i: int in chars.size():
		var b := H + i * F
		out["falls"].append(sim.S[b + C.F.FALLS])
		out["kos"].append(sim.S[b + C.F.KOS])
		out["damage"].append(sim.S[b + C.F.DMG_DEALT] / 10)
		out["hits"].append(sim.S[b + C.F.HITS])
		out["combo"].append(sim.S[b + C.F.MAX_COMBO])
		out["stocks"].append(sim.S[b + C.F.STOCKS])
	return out
