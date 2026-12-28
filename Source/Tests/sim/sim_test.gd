extends SceneTree
## Shared helpers for the simulation tests.
const C = preload("res://Scripts/sim/sim_const.gd")
const Loadout = preload("res://Scripts/sim/loadout.gd")
const MatchSim = preload("res://Scripts/sim/match_sim.gd")
const ContentScript = preload("res://Scripts/core/content.gd")

var content: Node
var passed := 0
var failed := 0


func _initialize() -> void:
	content = ContentScript.new()
	check(content.errors.is_empty(), "content loads without errors %s" % [content.errors])
	run()
	content.free()
	print("%s: %d passed, %d failed" % [get_script().resource_path.get_file(), passed, failed])
	quit(1 if failed > 0 else 0)


func run() -> void:
	pass


func check(ok: bool, what: String) -> void:
	if ok:
		passed += 1
		print("PASS ", what)
	else:
		failed += 1
		print("FAIL ", what)


func make(chars: Array, opt: Dictionary = {}) -> MatchSim:
	var players: Array = []
	for i in chars.size():
		var teams: Array = opt.get("teams", [])
		players.append({"name": "P%d" % (i + 1), "char": chars[i], "rarity": opt.get("rarity", "standard"), "team": teams[i] if i < teams.size() else 0})
	var cfg := {"seed": 7, "arena": opt.get("arena", "dojo"), "stocks": opt.get("stocks", 3), "time": opt.get("time", 0),
		"balanced": opt.get("balanced", false), "mode": opt.get("mode", "local"), "players": players}
	for key: String in ["weapons", "weapon_interval", "ultimates", "friendly_fire"]:
		if opt.has(key):
			cfg[key] = opt[key]
	var sim := MatchSim.new()
	sim.setup(cfg, content.loadouts_for(cfg), content.arena(cfg["arena"]))
	if opt.get("skip", true):
		while sim.S[C.H.PHASE] == C.Ph.COUNTDOWN:
			sim.step(PackedInt32Array([0, 0, 0, 0, 0, 0]))
	return sim


func g(sim: MatchSim, i: int, f: int) -> int:
	return sim.S[C.H.SIZE + i * C.F.SIZE + f]


func put(sim: MatchSim, i: int, f: int, v: int) -> void:
	sim.S[C.H.SIZE + i * C.F.SIZE + f] = v


func place(sim: MatchSim, i: int, x: int, facing: int, damage: int = 0) -> void:
	put(sim, i, C.F.X, x * C.SUB)
	put(sim, i, C.F.Y, 0)
	put(sim, i, C.F.GROUNDED, 1)
	put(sim, i, C.F.PLATFORM, -1)
	put(sim, i, C.F.FACING, facing)
	put(sim, i, C.F.DAMAGE, damage)


func air(sim: MatchSim, i: int, x: int, y: int) -> void:
	place(sim, i, x, g(sim, i, C.F.FACING), g(sim, i, C.F.DAMAGE))
	put(sim, i, C.F.Y, y * C.SUB)
	put(sim, i, C.F.GROUNDED, 0)
	put(sim, i, C.F.STATE, C.St.AIR)


func go(sim: MatchSim, a: int, b: int = 0, ticks: int = 1) -> void:
	for t in ticks:
		sim.step(PackedInt32Array([a, b, 0, 0]))


func has_event(sim: MatchSim, type: int, fighter: int = -99) -> bool:
	for e: Array in sim.events:
		if e[0] == type and (fighter == -99 or e[1] == fighter):
			return true
	return false
