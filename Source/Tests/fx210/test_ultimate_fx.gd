extends SceneTree
## Snapshot, camera and confirmed-event contracts. No sound playback.
const C = preload("res://Scripts/sim/sim_const.gd")
const Sim = preload("res://Scripts/sim/match_sim.gd")
const Arts = preload("res://Scripts/sim/ultimate_arts.gd")
const Film = preload("res://Scripts/match/ultimate_fx.gd")
const Timeline = preload("res://Scripts/match/ultimate_timeline.gd")
const Strokes = preload("res://Scripts/match/ultimate_strokes.gd")
const Fighter = preload("res://Scripts/match/fighter_view.gd")
const FX = preload("res://Scripts/match/fx.gd")
const Cam = preload("res://Scripts/match/camera.gd")
var failures := 0
var checks := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)


func _run() -> void:
	for tick in range(55, 73):
		check(is_equal_approx(Strokes.wave_radius(tick), float(Sim.heavenfall_radius(tick)) / C.SUB), "Heavenfall radius %d" % tick)
		if tick >= 56:
			var half := (Strokes.wave_radius(tick) + Strokes.wave_radius(tick + 1)) * 0.5
			check(is_equal_approx(Strokes.wave_radius(tick + 0.5), half), "fractional wave front %d" % tick)
	check(Timeline.hero_pose("kaden", 7, 1).anim == "crouch", "coil")
	check(Timeline.hero_pose("kaden", 12, 1).anim == "jump", "liftoff")
	for age in [34, 43, 44, 51, 56, 69, 75]:
		var pose := Timeline.hero_pose("kaden", age, 2)
		check(pose.anim == "special_d" and pose.frame == {34:0, 43:0, 44:1, 51:2, 56:3, 69:4, 75:5}[age], "painted dive %d" % age)
	check(Timeline.hero_pose("owen", Sim.TOUCHDOWN_START - 1, 1).anim == "crouch", "warning pose lasts to charge")
	check(Timeline.hero_pose("owen", Sim.TOUCHDOWN_START, 2).anim == "run", "charge")
	check(Timeline.hero_pose("owen", Sim.TOUCHDOWN_LAST + 1, 4).anim == "land", "miss recovery")
	check(Timeline.hero_pose("owen", 63, 3).anim == "throw_f", "carry follow-through")
	check(Timeline.football(Vector2.ZERO, 112).impact, "football lands independently of tackle")
	var world := Node2D.new()
	root.add_child(world)
	var camera := Cam.new()
	var fx := FX.new()
	var hud := CanvasLayer.new()
	var film := Film.new()
	for node in [camera, fx, hud, film]:
		world.add_child(node)
		node.set_process(false)
	var actors: Array[Fighter] = []
	var state := PackedInt64Array()
	state.resize(C.H.SIZE + C.F.SIZE * 6)
	state[C.H.COUNT] = 6
	state[C.H.PHASE] = C.Ph.FIGHT
	var ids := ["kaden", "mason", "nolan", "owen", "annemarie", "kyle"]
	for i in 6:
		var f := Fighter.new()
		f.char_id = ids[i]
		f.height = 171
		f.position.x = (i - 3) * 160
		world.add_child(f)
		f.set_process(false)
		actors.append(f)
		var b := C.H.SIZE + i * C.F.SIZE
		state[b + C.F.X] = roundi(f.position.x * C.SUB)
		state[b + C.F.ULT_T] = 80
		state[b + C.F.ULT_AGE] = [38, 90, 30, 17, 60, 12][i]
		state[b + C.F.ULT_STAGE] = 1
		state[b + C.F.ULT_X] = 120 * C.SUB
		state[b + C.F.ULT_Y] = -40 * C.SUB
	var mason := C.H.SIZE + C.F.SIZE
	state[mason + C.F.MARK] = 6
	state[mason + C.F.MARKS] = (2 << 10) | 1
	state[mason + C.F.ULT_AUX] = 1
	film.setup(actors, fx, camera, hud, false)
	var heard: Array = []
	film.cue.connect(func(sound: StringName, _pos: Vector2, _gain: float) -> void: heard.append(sound))
	var original := state.duplicate()
	for i in 8:
		film.sync(state, 0, false)
	check(heard.is_empty() and state == original and fx.active_count == 0, "rewind is silent and immutable")
	check(film.status_for(1).mark_counts == 2049 and film.status_for(1).mark == 6, "independent mark counters")
	check(film.status_for(1).blessing, "pendant active")
	check(film.camera_points().has(Vector2(120 - float(Sim.HEAVENFALL_CORE) / C.SUB, -40)), "guided landing framed")
	check(film.camera_points().has(Vector2(120 + Arts.TEMPEST_PULL_RADIUS, -40 - Arts.TEMPEST_CENTER)), "Tempest perimeter framed")
	check(camera._action_weight > 0, "cinematic enabled")
	await process_frame
	for tick in [7, 14, 36, 45, 55, 56, 61, 67, 79, 114, 129]:
		state[C.H.SIZE + C.F.ULT_AGE] = mini(79, tick)
		state[mason + C.F.ULT_AGE] = tick
		state[mason + C.F.ULT_T] = maxi(1, 130 - tick)
		state[mason + C.F.ULT_AUX] = int(tick < 56)
		state[C.H.SIZE + C.F.SIZE * 4 + C.F.ULT_AGE] = tick
		film.sync(state, 0.5, false)
		film.project()
		await process_frame
	check(not film.status_for(1).blessing and film.status_for(1).protection > 0, "spent rescue keeps guard")
	film.present_event([C.Ev.MARK_USED, 1, 0, 0, 5, 2], state)
	check(heard.is_empty(), "boosted hit does not consume mark")
	film.present_event([C.Ev.MARK_FADE, 1, 1200 * C.SUB, 0, 5, 1], state)
	film.present_event([C.Ev.MARK_FADE, 1, 1200 * C.SUB, 0, 5, 0], state)
	check(heard == [&"ledge", &"guard_break"], "first and second falls have distinct cues")
	heard.clear()
	film.present_event([C.Ev.BLESSING, 1, 0, 0, 0], state)
	check(heard == [&"respawn"], "rescue cue")
	heard.clear()
	check(not film.present_event([C.Ev.ULT_IMPACT, 0, 0, 0, -1], state) and heard.has(&"ground_impact"), "landing keeps MatchView burst")
	heard.clear()
	film.present_event([C.Ev.ULT_IMPACT, 2, 0, 0, -1], state)
	check(heard == [&"nolan_censor"], "single censor sound")
	camera.reduce_motion = true
	fx.density = 0
	film.low_quality = true
	film.sync(original, 0, false)
	check(not film._ghost.visible and not film._air.visible and camera._action_weight == 0, "accessible motion")
	check(film._over.visible and film._labels.visible and not film.camera_points().is_empty(), "warnings still visible")
	film.sync(original, 0, true)
	check(not film._over.visible and not film._labels.visible and film.camera_points().is_empty(), "clean finish")
	world.free()
	print("FX210 %d checks, %d failures" % [checks, failures])
	quit(1 if failures else 0)
