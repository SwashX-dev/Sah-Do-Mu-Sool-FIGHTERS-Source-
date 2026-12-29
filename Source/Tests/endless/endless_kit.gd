extends RefCounted
## Shared helpers of the Endless Dojo tests: simulations without a view, and a fighter that plays by itself.
const Run := preload("res://Scripts/endless/endless_run.gd")
const RunMods := preload("res://Scripts/sim/run_mods.gd")
const Sim := preload("res://Scripts/sim/match_sim.gd")
const Brain := preload("res://Scripts/ai/ai_brain.gd")
const C := preload("res://Scripts/sim/sim_const.gd")
const HS: int = C.H.SIZE
const FS: int = C.F.SIZE

var content: Node


func hero(char_id: String = "kaden", kind: String = "human", rarity: String = "standard") -> Dictionary:
	return {"char": char_id, "rarity": "grandmaster" if char_id == "mastergeorge" else rarity, "gear": {}, "name": "Tester", "kind": kind, "difficulty": "nightmare"}


func sim_of(cfg: Dictionary) -> Sim:
	var sim := Sim.new()
	sim.setup(cfg, content.loadouts_for(cfg), content.arena(cfg.arena))
	return sim


## Two fighters standing in front of each other on a flat floor, in the fight, with these modifiers.
func duel(a: Dictionary, b: Dictionary, chars: Array = ["kyle", "noel"], more: Dictionary = {}) -> Sim:
	var players: Array = []
	for i in chars.size():
		players.append({"char": chars[i], "rarity": "grandmaster" if chars[i] == "mastergeorge" else "standard", "gear": {}, "kind": "cpu", "team": 1 if i == 0 else 2, "mods": a if i == 0 else b})
	var cfg := {"seed": 11, "arena": "dojo", "stocks": 3, "time": 300, "mode": "solo", "weapons": true, "ultimates": true, "players": players, "endless": {"wave": 1}}
	cfg.merge(more, true)
	var sim := sim_of(cfg)
	sim.S[C.H.PHASE] = C.Ph.FIGHT
	sim.S[C.H.TICK] = Sim.COUNTDOWN_TICKS
	for i in chars.size():
		put(sim, i, C.F.X, (-40 + 80 * i) * C.SUB)
		put(sim, i, C.F.Y, sim._solids[1])
		put(sim, i, C.F.GROUNDED, 1)
		put(sim, i, C.F.PLATFORM, -1)
		put(sim, i, C.F.FACING, 1 if i == 0 else -1)
	return sim


func at(sim: Sim, i: int, field: int) -> int:
	return sim.S[HS + i * FS + field]


func put(sim: Sim, i: int, field: int, value: int) -> void:
	sim.S[HS + i * FS + field] = value


func region(sim: Sim, i: int, field: int) -> int:
	return sim.S[sim._run + i * RunMods.R.SIZE + field]


func idle(sim: Sim, ticks: int) -> void:
	var none := PackedInt32Array()
	none.resize(sim.n)
	for t in ticks:
		sim.step(none)


## A plain strike from a to v. The numbers are a middle attack of the game.
func strike(sim: Sim, a: int, v: int, damage: int = 100, mode: int = 1, base: int = 300, growth: int = 300) -> bool:
	return sim._damage(a, v, PackedInt64Array([0, 0, 0, 0, 0, 0, damage, 40, base, growth, 12, 0]), 1000, mode, 0, 0)


func boons(sim: Sim, kind: int) -> int:
	return sim.events.filter(func(e: Array) -> bool: return e[0] == C.Ev.BOON and e[4] == kind).size()


## Nothing in the state may leave the range a snapshot is checked against.
func sound(sim: Sim, start: PackedInt64Array) -> bool:
	return load("res://Networking/protocol.gd").state_ok(sim.S, start, sim.loadouts, sim.arena, sim.cfg) and RunMods.valid(sim.S, sim.n, sim.loadouts, sim.cfg)


## Fights the current wave with CPU brains on every seat. {report, sim, ticks, sound}. Stops after `limit` ticks.
func fight(run: Dictionary, hero_level: String = "nightmare", limit: int = 20000) -> Dictionary:
	var cfg := Run.config(run)
	var sim := sim_of(cfg)
	var start := sim.S.duplicate()
	var brains: Array = []
	for i in sim.n:
		var b := Brain.new()
		b.setup(i, hero_level if i < run.heroes.size() else cfg.players[i].difficulty, cfg.seed + i * 7919)
		brains.append(b)
	var ok := sound(sim, start)
	var ticks := 0
	while sim.S[C.H.PHASE] != C.Ph.DONE and ticks < limit:
		var inputs := PackedInt32Array()
		for b: Brain in brains:
			inputs.append(b.think(sim))
		sim.step(inputs)
		ticks += 1
		if ticks % 97 == 0:
			ok = ok and sound(sim, start)
	return {"report": Run.report(run, sim), "sim": sim, "ticks": ticks, "sound": ok and sound(sim, start), "cfg": cfg}
