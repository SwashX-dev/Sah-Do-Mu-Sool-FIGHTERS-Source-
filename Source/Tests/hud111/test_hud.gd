extends SceneTree
## Run only through qa111.py. No windows, real profile, controller or audio activity.

const C = preload("res://Scripts/sim/sim_const.gd")
const Hud = preload("res://UI/hud/hud.gd")
const Plate = preload("res://UI/hud/hud_plate.gd")
const Ability = preload("res://UI/hud/hud_ability.gd")
const Overlay = preload("res://Scripts/match/overlay.gd")
const Cam = preload("res://Scripts/match/camera.gd")
const T = preload("res://UI/theme/ui_theme.gd")

class Snapshot extends RefCounted:
	var S := PackedInt64Array()
	var loadouts: Array = []
	var pickup: Dictionary = {}
	func _init() -> void:
		S.resize(C.H.SIZE + C.F.SIZE * 6)
		S[C.H.PHASE] = C.Ph.FIGHT
		S[C.H.COUNT] = 6
		S[C.H.WINNER] = -1
		S[C.H.WINNER_TEAM] = -1
		for i in 6:
			var b := C.H.SIZE + i * C.F.SIZE
			S[b + C.F.STOCKS] = 3
			S[b + C.F.STAMINA] = 1000
			S[b + C.F.GROUNDED] = 1
			S[b + C.F.TEAM] = 1 + i % 3
			loadouts.append({"stamina_max": 1000})
	func movement_pct(_slot: int) -> int:
		return 100
	func nearest_pickup(_slot: int) -> Dictionary:
		return pickup

var failures := 0
var checks := 0


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print(("PASS " if ok else "FAIL ") + message)


func _initialize() -> void:
	create_timer(30).timeout.connect(func() -> void:
		print("FAIL HUD111 watchdog timeout")
		quit(1))
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var players: Array = []
	var ids := ["nolan", "mason", "owen", "jonathan", "kyle", "kaden"]
	for i in 6:
		players.append({"char": ids[i], "name": "Long Player Name %d" % (i + 1), "team": 1 + i % 3, "kind": "human" if i == 0 else "cpu", "rarity": "standard", "local_slot": 0})
	var sim := Snapshot.new()
	var cfg := {"players": players, "stocks": 3, "time": 180, "weapons": true, "ultimates": true}
	var hud := Hud.new()
	root.add_child(hud)
	hud.set_process(false)
	hud.bind(sim, cfg)
	check(hud._plates.size() == 6 and hud._plates[5].compact, "six compact slots are constructed")
	check(hud._plates[0].input_slot == 0 and hud._plates[5].input_slot == -1, "only the locally controlled fighter gets button prompts")
	var colors: Array[Color] = []
	for i in 6:
		if not colors.has(T.player_color(i)):
			colors.append(T.player_color(i))
	check(colors.size() == 6, "six shared player colors are distinct")
	for resolution: Vector2 in [Vector2(1920, 1080), Vector2(1280, 720), Vector2(2560, 1080)]:
		hud.size = resolution
		hud._layout()
		var valid := true
		var prev := Rect2()
		for p in hud._plates:
			var r := Rect2(p.position, p.size * p.scale)
			valid = valid and Rect2(Vector2.ZERO, resolution).encloses(r) and not prev.intersects(r)
			valid = valid and p.ability.position.y + p.ability.size.y <= p.size.y
			prev = r
		check(valid, "six HUD plates fit without overlap at %dx%d" % [resolution.x, resolution.y])
	hud.size = Vector2(1920, 1080)
	var b := C.H.SIZE
	sim.S[b + C.F.WEAPON] = 1
	sim.S[b + C.F.DURABILITY_MAX] = 3300
	sim.S[b + C.F.DURABILITY] = 659
	sim.S[b + C.F.SLOW_T] = 400
	sim.S[b + C.F.GUARD_T] = 400
	sim.S[b + C.F.ULT_T] = 480
	sim.S[b + C.F.ULT_AGE] = 30
	hud._read(sim.S)
	var plate := hud._plates[0]
	check(plate.durability_warning() == 1 and plate.durability_ticks == 659, "below 20% durability warns using snapshot ticks")
	check(plate.attack_slow and plate.protected, "Nolan slow and Mason ally guard coexist")
	check(plate.ability._left == 480 and plate.ability._duration == 510, "new ultimate duration is read exactly")
	sim.S[b + C.F.DURABILITY] = 329
	hud._read(sim.S)
	check(plate.durability_warning() == 2, "below 10% durability has the critical warning")
	sim.S[b + C.F.DURABILITY] = 330
	hud._read(sim.S)
	check(plate.durability_warning() == 1, "exactly 10% remains the ordinary low warning")
	sim.S[b + C.F.DURABILITY] = 2800
	hud._read(sim.S)
	check(is_equal_approx(plate._durability_shown, 2800.0 / 3300), "rollback immediately corrects a restored weapon bar")
	sim.S[b + C.F.WEAPON] = 0
	sim.S[b + C.F.ULT_STAGE] = 0
	sim.pickup = {"owner": 2, "distance": 0, "durability": 400, "durability_max": 3300}
	hud._read(sim.S)
	check(not plate.equipped and plate.can_pick_up, "a dropped weapon uses the same live pickup prompt")
	sim.S[b + C.F.HITLAG] = 3
	hud._read(sim.S)
	check(not plate.can_pick_up, "hitlag blocks the pickup prompt")
	sim.S[b + C.F.HITLAG] = 0
	sim.S[b + C.F.WEAPON] = 1
	sim.S[b + C.F.ULT_METER] = C.ULT_MAX
	var restricted := cfg.duplicate(true)
	restricted.merge({"weapons": false, "ultimates": false, "balanced": true, "bonuses": false}, true)
	hud.bind(sim, restricted)
	hud._read(sim.S)
	plate = hud._plates[0]
	check(not plate.equipped and not plate.can_pick_up, "no-weapons rule suppresses stale equipment and pickup state")
	check(not plate.ability.enabled and plate.ability._meter == 0 and plate.ability._left == 0, "no-ultimate rule suppresses stale ready/active state")
	check(hud._rule_labels[0].begins_with("COMPETITIVE") and hud._rule_labels.has("ULTIMATES OFF"), "competitive and disabled-ultimate rules are explicit")
	sim.S[C.H.PHASE] = C.Ph.GAME_SET
	sim.S[C.H.WINNER] = 2
	sim.S[C.H.WINNER_TEAM] = 3
	hud._read(sim.S)
	check(hud._winner_text == "TEAM 3 WINS", "winning team takes priority over its representative slot")
	sim.S[C.H.PHASE] = C.Ph.FIGHT
	hud.bind(sim, cfg)
	check(hud._set_t < 0 and hud._count == -1, "rebinding for rematch clears previous end and countdown presentation")
	for row: Array in [["nolan", "Slur", 510, 2], ["mason", "The Holy Rosary", 900, 0], ["owen", "Touchdown", 150, 4], ["jonathan", "Judgment Axe", 100, 4],
			["jovanni", "Flashstep", 132, 2], ["natalie", "High Honor", 480, 4], ["annemarie", "Twin Tempest", 168, 3],
			["younggeorge", "Rising Master", 150, 4], ["mastergeorge", "Absolute Authority", 150, 3]]:
		var ability := Ability.new()
		root.add_child(ability)
		ability.setup(row[0], row[1])
		ability.set_state(0, row[2] - 1, 1, row[3])
		check(ability.ACCENTS.has(row[0]) and ability._duration == row[2] and not ability.active_title().is_empty(), "%s has a distinct icon/accent and exact duration" % row[0])
		ability.free()
	sim.loadouts[0].ultimate_id = "natalie"
	sim.S[b + C.F.ULT_T] = 440
	sim.S[b + C.F.ULT_AGE] = 40
	sim.S[b + C.F.ULT_STAGE] = 2
	sim.S[b + C.F.WIND_T] = 12
	sim.S[b + C.F.GUARD_T] = 0
	hud.bind(sim, cfg)
	hud._read(sim.S)
	plate = hud._plates[0]
	check(plate.protected and plate.counter_ready and plate.wind and plate.ability._id == "natalie",
		"borrowed High Honor uses the chosen technique and shows counter plus simultaneous wind")
	sim.S[b + C.F.ULT_AUX] = 1
	sim.S[b + C.F.WIND_T] = 0
	hud._read(sim.S)
	check(plate.protected and not plate.counter_ready and not plate.wind, "counter expenditure and wind expiry leave the remaining guard visible")
	sim.S[b + C.F.ULT_T] = 0
	hud._read(sim.S)
	check(not plate.protected, "High Honor protection clears on cast cancellation")
	var overlay := Overlay.new()
	root.add_child(overlay)
	overlay.configure(cfg)
	overlay.hud_plates = hud._plates
	for resolution: Vector2 in [Vector2(1920, 1080), Vector2(1280, 720)]:
		hud.size = resolution
		hud._layout()
		overlay.size = resolution
		for edge: Vector2 in [Vector2(-300, -300), Vector2(3000, 600), Vector2(640, 2000)]:
			var points: Array[Vector2] = [edge, edge, edge, edge, edge, edge]
			var bubbles := overlay.bubble_positions(points, 36)
			var clear := true
			for i in bubbles.size():
				var r := Rect2(bubbles[i] - Vector2.ONE * 49, Vector2.ONE * 98)
				clear = clear and Rect2(Vector2.ZERO, resolution).encloses(r)
				for j in i:
					clear = clear and bubbles[i].distance_to(bubbles[j]) >= 93.9
				for p in hud._plates:
					clear = clear and not r.intersects(p.get_global_rect())
			check(clear, "six offscreen indicators avoid each other and HUD at %dx%d edge %s" % [resolution.x, resolution.y, edge])
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	root.add_child(viewport)
	var camera := Cam.new()
	viewport.add_child(camera)
	camera.setup([-1100, -880, 1100, 420])
	camera.set_hud_insets(72, 202)
	var pts: Array[Vector2] = [Vector2(-750, 0), Vector2(-450, 0), Vector2(-150, 0), Vector2(150, 0), Vector2(450, 0), Vector2(750, 0)]
	var velocities: Array[Vector2] = [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO]
	var heights: Array[float] = [152, 150, 175, 195, 160, 186]
	for i in 180:
		camera.update(1.0 / 60, pts, velocities, heights)
	var frames := true
	for i in pts.size():
		var foot := (pts[i] - camera.base_center()) * camera.current_zoom() + Vector2(960, 540)
		var head := foot - Vector2(0, heights[i] * camera.current_zoom())
		frames = frames and foot.y < 878 and head.y > 72 and foot.x >= 0 and foot.x <= 1920
	check(frames, "camera keeps six ground fighters above the HUD and below the top margin")
	camera.frame_action(Vector2(1000, -500), 1.0, 1.9, 500)
	for i in 90:
		camera.update(1.0 / 60, pts, velocities, heights)
	check(camera.position.is_finite() and camera.current_zoom() > 0 and camera.current_zoom() < 1.2, "ultimate camera cannot crop the group into a single-caster close-up")
	viewport.free()
	overlay.free()
	hud.free()
	await process_frame
	print("HUD111 %d checks, %d failures" % [checks, failures])
	quit(1 if failures > 0 else 0)
