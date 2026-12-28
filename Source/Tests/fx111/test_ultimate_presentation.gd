extends SceneTree
## Headless contract checks only. Visual inspection is a separate parent-owned
## render pass; this test never opens a window, plays sound or touches devices.

const C = preload("res://Scripts/sim/sim_const.gd")
const Timeline = preload("res://Scripts/match/ultimate_timeline.gd")
const Expansion = preload("res://Scripts/match/ultimate_expansion.gd")
const Ultimate = preload("res://Scripts/match/ultimate_fx.gd")
const Callout = preload("res://Scripts/match/ultimate_callout.gd")
const Fighter = preload("res://Scripts/match/fighter_view.gd")
const FX = preload("res://Scripts/match/fx.gd")
const Camera = preload("res://Scripts/match/camera.gd")
var failed := 0
var checks := 0


class PickupSim:
	extends RefCounted
	func pickup_kind(slot: int) -> String:
		return {0: "staff", 4: "dual_swords", 8: "batons", 12: "sword", 16: "fans", 20: "spear"}.get(slot, "")
	func dropped_weapons() -> Array:
		return [{"owner": 4, "slot": 8, "x": 320 * C.SUB, "y": 0,
			"durability": 215, "durability_max": 1800}]


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		push_error(label)
	print(("PASS " if ok else "FAIL ") + label)


func _run() -> void:
	var pose_ok := true
	for id: String in Timeline.NEW_FIGHTERS:
		for age in 150:
			var pose := Timeline.hero_pose(id, age, 1)
			pose_ok = pose_ok and not pose.is_empty() and not str(pose.anim).is_empty()
			pose_ok = pose_ok and int(pose.frame) >= 0 and absf(pose.lean) <= 0.15 and (pose.shift as Vector2).length() <= 8
		pose_ok = pose_ok and Timeline.hero_pose(id, 20, 0).is_empty()
	check(pose_ok and Timeline.hero_pose("kyle", 12, 1).is_empty(), "new hero poses are seekable, bounded, and release with stage=0")
	check(Timeline.hero_pose("mason", 14, 0).is_empty(), "a prayer interruption releases Mason's pose immediately")
	check(Timeline.hero_pose("owen", 63, 3).anim == "throw_f", "Owen reaches his throw pose before the guaranteed launch")
	check(Timeline.hero_pose("jonathan", 56, 4).anim == "air_d", "Jonathan's axe pose locks at the simulation dive tick")
	var landing := Vector2(230, 60)
	var float_ball := Timeline.football(landing, 80, 1)
	var impact := Timeline.football(landing, 112, 1)
	check(Timeline.football(landing, 66).is_empty() and Timeline.football(landing, 140).is_empty(), "football has no pre-warning or expired silhouette")
	check(float_ball.center.y < landing.y - 400 and is_equal_approx(impact.center.y + impact.size.y * 0.46, landing.y), "football warning and impact share the correct landing point")
	check(Timeline.football(landing, 105, 1) == Timeline.football(landing, 105, 1), "football can reconstruct a rollback frame without history")
	var layout_ok := true
	for view: Vector2 in [Vector2(1280, 720), Vector2(1920, 1080), Vector2(2560, 1080), Vector2(960, 720)]:
		var rects: Array[Rect2] = []
		for i in 6:
			var rect: Rect2 = Callout.layout(view, i, 6).rect
			layout_ok = layout_ok and Rect2(Vector2.ZERO, view).encloses(rect)
			for prior in rects:
				layout_ok = layout_ok and not rect.intersects(prior)
			rects.append(rect)
	check(layout_ok, "six callout lanes fit 720p, 1080p, ultrawide and 4:3 without overlap")
	var tone := Timeline.censor_stream()
	check(tone == Timeline.censor_stream() and tone.data.size() == 16000 and absf(tone.get_length() - 1.0 / 3) < 0.001,
		"optional censor resource is cached, 333 ms, and created without playback")
	var harness := Node2D.new()
	root.add_child(harness)
	var fx := FX.new()
	harness.add_child(fx)
	fx.set_process(false)
	var cam := Camera.new()
	harness.add_child(cam)
	cam.set_process(false)
	var hud := CanvasLayer.new()
	harness.add_child(hud)
	var actors: Array[Fighter] = []
	var ids := ["nolan", "mason", "owen", "jonathan", "owen", "jonathan"]
	for i in 6:
		var f := Fighter.new()
		f.char_id = ids[i]
		f.height = 195 if ids[i] == "jonathan" else 165
		f.position = Vector2((i - 3) * 170, 0)
		f.facing = 1 if i % 2 == 0 else -1
		harness.add_child(f)
		f.set_process(false)
		actors.append(f)
	var view := Ultimate.new()
	harness.add_child(view)
	view.setup(actors, fx, cam, hud, false, PickupSim.new())
	var players: Array = []
	for effect: String in ["ink", "embers", "lotus", "frost", "lotus", "frost"]:
		players.append({"gear": {"effect": effect, "weapon": "batons", "skin": "gold"}})
	var original := JSON.stringify(players)
	view.set_loadouts(players)
	players[0].gear.effect = "invalid"
	check(view._effects[0] == "ink" and view._gears[0].effect == "ink", "gear data is copied per slot rather than shared with configuration")
	players[0].gear.effect = "ink"
	var state := PackedInt64Array()
	state.resize(C.H.SIZE + 6 * C.F.SIZE)
	state[C.H.COUNT] = 6
	state[C.H.PHASE] = C.Ph.FIGHT
	state[C.H.TICK] = 120
	for site: int in C.PICKUP_SLOTS:
		state[C.H.PICKUP_T + site] = 20
		state[C.H.PICKUP_X + site] = site * 40 * C.SUB
	var ages := [30, 15, 80, 50, 103, 60]
	for i in 6:
		var b := C.H.SIZE + i * C.F.SIZE
		state[b + C.F.X] = roundi(actors[i].position.x * C.SUB)
		state[b + C.F.FACING] = int(actors[i].facing)
		state[b + C.F.ULT_T] = 200
		state[b + C.F.ULT_AGE] = ages[i]
		state[b + C.F.ULT_STAGE] = 2
		state[b + C.F.ULT_TARGET] = (i + 1) % 6
		state[b + C.F.ULT_X] = (i - 2) * 130 * C.SUB
		state[b + C.F.SLOW_T] = 480
		state[b + C.F.GUARD_T] = 460
	var before := state.duplicate()
	var heard: Array = []
	view.cue.connect(func(sound: StringName, _at: Vector2, _volume: float) -> void: heard.append(sound))
	view.sync(state, 0, false)
	check(view._strip.ages == PackedFloat32Array(ages), "six simultaneous ultimate clocks stay independent")
	check(view.camera_points().size() == 10 and cam._action_weight > 0 and cam._action_zoom < 1.0, "football and axe targets contribute to blended wide camera framing")
	check(view._pickups.size() == 7 and view._pickups[2].kind == "batons" and view._pickups[3].kind == "sword"
		and view._pickups[4].kind == "fans" and view._pickups[5].kind == "spear", "six pickup sites and a dropped weapon are presented with their actual types")
	check(view._pickups[6].owner_id == actors[4].char_id and view._pickups[6].gear.get("skin") == "gold",
		"dropped weapons retain their owner and skin")
	check(not view._pickups[2].has("gear"), "shared spawns stay neutral")
	check(view._pickups[6].at == Vector2(320, 0) and view._pickups[6].durability == 215, "dropped weapon indicator preserves location and remaining durability")
	check(view.status_for(0).movement_boost == 200 and view.status_for(1).protection == 460 and view.status_for(4).attack_slow == 480, "status markers reflect buff/debuff timers in their own slots")
	var points := view.camera_points()
	points.clear()
	check(view.camera_points().size() == 10, "camera point consumers cannot mutate FX frame state")
	var pooled := fx._made
	for frame in 10:
		view.sync(state, 0, false)
	check(heard.is_empty() and fx._made == pooled and before == state, "paused or replayed snapshots never emit audio, particles or simulation changes")
	cam.reduce_motion = true
	fx.density = 0
	fx.flash_scale = 0.35
	view.sync(state, 0, false)
	check(not view._ghost.visible and view._over.visible and view._labels.visible and view.camera_points().size() == 10,
		"particle-off and reduced motion preserve warnings, status and landing framing")
	check(view.present_event([C.Ev.ULT_IMPACT, 0, 0, 0, -1, 0, 0], state) and heard == [&"nolan_censor"],
		"confirmed Nolan pulse emits exactly the censor cue")
	check(not view.present_event([C.Ev.HIT, 0, 0, 0, 1, 0, 0], state), "ordinary hit events keep the established match route")
	fx.density = 1
	for i in 6:
		view.present_event([C.Ev.WEAPON_BREAK, i, 0, 0, 0, 0, 0], state)
	var broken := 0
	for piece in fx.fragments:
		if piece.on:
			broken += 1
	check(broken == 24, "six simultaneous baton breaks each receive four pooled fragments")
	for i in 100:
		var effect: String = Expansion.EFFECTS[i % Expansion.EFFECTS.size()]
		if effect in ["aurora", "sunburst"]:
			view._accent(Vector2.ZERO, effect, true)
		else:
			fx.ultimate_accent(Vector2.ZERO, effect, Color.WHITE, true)
	check(fx._made <= FX.MAX_PARTICLES and fx.fragments.size() == 24, "overlapping purchased effects have bounded particle and fragment storage")
	fx.step(4)
	check(fx.active_count == 0, "all transient particles drain after their finite lifetimes")
	view.sync(state, 0, true)
	check(view.camera_points().is_empty() and not view._strip.visible and not view._over.visible and not view._labels.visible,
		"game set clears every persistent cinematic and target")
	check(JSON.stringify(players) == original and state == before, "presentation does not alter config or simulation data")
	harness.free()
	print("FX111: %d checks, %d failures. Headless contract checks only; visual review pending." % [checks, failed])
	quit(1 if failed else 0)
