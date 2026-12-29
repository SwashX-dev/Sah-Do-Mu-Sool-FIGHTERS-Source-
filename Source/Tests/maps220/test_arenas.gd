extends SceneTree
## Godot --headless --single-threaded-scene -s res://Tests/maps220/test_arenas.gd
## Optional arguments after -- are individual arena ids for focused reruns.
@warning_ignore_start("integer_division")
const C = preload("res://Scripts/sim/sim_const.gd")
const Sim = preload("res://Scripts/sim/match_sim.gd")
const Brain = preload("res://Scripts/ai/ai_brain.gd")
const Catalog = preload("res://Scripts/match/arena_catalog.gd")
const Camera = preload("res://Scripts/match/camera.gd")
const H := C.H.SIZE
const F := C.F.SIZE
const U := C.SUB
const FIGHTERS := ["kyle", "noel", "kaden", "owen", "mason", "gavin"]
var failures := 0
var content: Node
var layouts := {}
var id := ""
var arena: Dictionary


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		printerr("FAIL ", id, " ", message)


func _run() -> void:
	content = root.get_node("Content")
	var installed: PackedStringArray = content.arena_ids()
	var targets := OS.get_cmdline_user_args()
	if targets.is_empty():
		targets = PackedStringArray(Catalog.NEW)
		check(installed.size() == 40 and installed.slice(22) == targets, "22 original plus 18 in catalog order")
		check(Catalog.info(content.arena("dojo")).competitive and not Catalog.info(content.arena("rooftop")).competitive, "mirrored tournament layouts")
		for item in installed:
			var meta := Catalog.info(content.arena(item))
			check(meta.environment != "other" and meta.new == (item in Catalog.NEW), "classification of " + item)
	check(not installed.has("random") and content.errors.is_empty(), "clean content scan")
	for target in targets:
		id = target
		var before := failures
		arena = content.arena(id)
		check(not arena.is_empty(), "installed")
		if arena.is_empty():
			continue
		_geometry()
		_spawns()
		for surface: Array in arena.solids + arena.platforms:
			_collision(surface)
		for platform: Array in arena.platforms:
			_cpu_pickup(platform)
		if arena.platforms.is_empty():
			_cpu_pickup(arena.solids[0])
		for edge: Array in arena.ledges:
			_recovery(edge)
		_replay()
		print("PASS " if failures == before else "FAIL ", id, " | ", arena.platforms.size(), " platforms")
	print("Arena physics and CPU failures = ", failures)
	quit(int(failures > 0))


func _geometry() -> void:
	var key := JSON.stringify([arena.solids, arena.platforms])
	check(not layouts.has(key), "distinct layout from " + str(layouts.get(key, "")))
	layouts[key] = id
	var camera := Camera.new()
	camera.setup(arena.camera)
	var blast: Array = arena.blast
	check(blast[0] < arena.camera[0] and blast[1] < arena.camera[1] and blast[2] > arena.camera[2] and blast[3] > arena.camera[3], "blast boundaries outside camera")
	for piece: Array in arena.solids + arena.platforms:
		for value: float in piece:
			check(value == roundf(value), "integer collision geometry")
		check(piece[2] > 0 and (piece.size() == 3 or piece[3] > 0), "positive geometry")
		var frame := Rect2(piece[0] - 60, piece[1] - 240, piece[2] + 120, 340)
		check(camera.bounds.encloses(frame), "camera covers fighter above " + str(piece))
	for edge: Array in arena.ledges:
		var matched := false
		for block: Array in arena.solids:
			if edge[1] == block[1] and ((edge[2] == -1 and edge[0] == block[0]) or (edge[2] == 1 and edge[0] == block[0] + block[2])):
				matched = true
		check(matched, "ledge aligned with solid " + str(edge))
	check(arena.ledges.size() >= 2, "has recovery ledges")
	check(camera.bounds.has_point(Vector2(arena.respawn[0], arena.respawn[1] - 190)), "respawn in view")
	camera.free()


func _game(count: int = 2) -> Sim:
	var players := []
	for i in count:
		players.append({"char": FIGHTERS[i], "rarity": "standard", "kind": "cpu"})
	var cfg := {"seed": 220, "stocks": 3, "arena": id, "weapons": true, "weapon_interval": 1, "players": players}
	var sim := Sim.new()
	sim.setup(cfg, content.loadouts_for(cfg), arena)
	sim.S[C.H.PHASE] = C.Ph.FIGHT
	sim.S[C.H.TICK] = Sim.COUNTDOWN_TICKS
	return sim


func _spawns() -> void:
	var sim := _game(6)
	check(arena.spawns.size() == 6, "six authored spawns")
	var points := {}
	for i in 6:
		var b := H + F * i
		var pos := Vector2i(sim.S[b + C.F.X], sim.S[b + C.F.Y])
		check(not points.has(pos) and sim._surface(pos.x, pos.y), "unique supported fighter " + str(i))
		points[pos] = true
	check(not sim._pickup_sites.is_empty(), "weapon sites exist")
	for j in range(0, sim._pickup_sites.size(), 2):
		check(sim._surface(sim._pickup_sites[j], sim._pickup_sites[j + 1]), "pickup support " + str(j / 2))
	# Force simultaneous ring-outs to exercise all six real respawn offsets.
	for i in 6:
		sim.S[H + i * F + C.F.Y] = (int(arena.blast[3]) + 200) * U
		sim.S[H + i * F + C.F.GROUNDED] = 0
		sim.S[H + i * F + C.F.STATE] = C.St.AIR
	var idle := PackedInt32Array([0, 0, 0, 0, 0, 0])
	# The outermost slot can miss every intermediate beam on Thunder Peak.
	# Allow up to three seconds of free fall after the KO and respawn timers.
	for tick in Sim.KO_TICKS + Sim.RESPAWN_TICKS + 3 * C.TICK_RATE:
		sim.step(idle)
		if tick > Sim.KO_TICKS + Sim.RESPAWN_TICKS:
			var landed := true
			for i in 6:
				landed = landed and sim.S[H + F * i + C.F.GROUNDED] == 1
			if landed:
				if id == "thunder":
					print("Thunder Peak six landings by tick ", tick + 1)
				break
	for i in 6:
		var b := H + F * i
		check(sim.S[b + C.F.STOCKS] == 2 and sim.S[b + C.F.GROUNDED] == 1 and sim._surface(sim.S[b + C.F.X], sim.S[b + C.F.Y]), "simultaneous respawn " + str(i))


func _air(sim: Sim, x: int, y: int) -> void:
	sim.S[H + C.F.X] = x * U
	sim.S[H + C.F.Y] = y * U
	sim.S[H + C.F.GROUNDED] = 0
	sim.S[H + C.F.PLATFORM] = -1
	sim.S[H + C.F.STATE] = C.St.AIR
	sim.S[H + C.F.JUMPS_LEFT] = 1


func _collision(surface: Array) -> void:
	var sim := _game()
	var x := int(surface[0] + surface[2] * 0.5)
	var y := int(surface[1])
	_air(sim, x, y - 46)
	for tick in 24:
		sim.step(PackedInt32Array([0, 0]))
		if sim.S[H + C.F.GROUNDED] != 0:
			break
	check(sim.S[H + C.F.GROUNDED] == 1 and sim.S[H + C.F.Y] == y * U, "fall lands on " + str(surface))
	if surface.size() == 3:
		for tick in 12:
			sim.step(PackedInt32Array([0, 0]))
		sim.step(PackedInt32Array([C.IN_JUMP | C.IN_DOWN, 0]))
		for tick in 5:
			sim.step(PackedInt32Array([C.IN_DOWN, 0]))
		check(sim.S[H + C.F.Y] > y * U, "drop through " + str(surface))


func _cpu_pickup(platform: Array) -> void:
	var sim := _game()
	var x := int(platform[0] + platform[2] * 0.5)
	var side := 1 if x >= 0 else -1
	# Start on the ground under the approach, with the other fighter out of the way.
	sim.S[H + C.F.X] = side * 140 * U
	sim.S[H + F + C.F.X] = -side * 460 * U
	sim.S[C.H.PICKUP_X] = x * U
	sim.S[C.H.PICKUP_Y] = int(platform[1]) * U
	sim.S[C.H.PICKUP_T] = 0
	var brain := Brain.new()
	brain.setup(0, "nightmare", 220)
	for tick in 270:
		sim.step(PackedInt32Array([brain.think(sim), 0]))
		if sim.S[H + C.F.WEAPON] != 0:
			return
	check(false, "CPU failed to climb to " + str(platform))


func _recovery(edge: Array) -> void:
	var sim := _game()
	_air(sim, int(edge[0] + 120 * edge[2]), int(edge[1] - 95))
	var brain := Brain.new()
	brain.setup(0, "nightmare", 220)
	for tick in 210:
		sim.step(PackedInt32Array([brain.think(sim), 0]))
		if sim.S[H + C.F.GROUNDED] == 1 and sim.S[H + C.F.STOCKS] == 3:
			return
	check(false, "CPU return via " + str(edge))


func _replay() -> void:
	var host := _game()
	var peer := _game()
	var brains := [Brain.new(), Brain.new()]
	for i in 2:
		brains[i].setup(i, "nightmare", 112 + i)
	for tick in 720:
		var frame := PackedInt32Array([brains[0].think(host), brains[1].think(host)])
		host.step(frame)
		peer.step(frame)
		if tick % 60 == 59:
			check(host.checksum() == peer.checksum(), "same inputs at tick " + str(tick))
	check(host.S[H + C.F.HITS] + host.S[H + F + C.F.HITS] > 0, "CPUs engage")
