extends SceneTree
## Belt cloth: hangs at rest, sleeps, wakes, never stretches or explodes, and behaves the same at any frame rate.

const Belt = preload("res://Scripts/match/belt.gd")
var failed := 0


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		failed += 1


func make(color: String = "#141418") -> Belt:
	var b := Belt.new()
	root.add_child(b)
	b.set_process(false)
	b.configure({"color": color, "length_px": 46, "width_px": 7})
	return b


func run(b: Belt, seconds: float, fps: float, path: Callable) -> void:
	var n := int(seconds * fps)
	for i in n:
		var t := (i + 1) / fps
		var q: Array = path.call(t)
		b.advance(1.0 / fps, (q[0] as Vector2) + (q[1] as Vector2), q[2], q[3], q[0])


func _initialize() -> void:
	var ribbon := make()
	check(ribbon.width + 2 * ribbon.outline <= 4.5, "solid tails stay within the painted belt width")
	ribbon.configure({"dahn_bo_nim": true})
	check(ribbon.width + 2 * ribbon.outline <= 5.5 and ribbon.BAND_EDGES.size() == 10, "narrow striped tails retain five bands")
	ribbon.free()
	for dir: float in [1.0, -1.0]:
		var carry := make()
		carry.stride_speed = dir * 515.0
		var clear := true
		for tick in 60:
			var hip := Vector2(tick * dir * 515.0 / 60.0, -88.0 + 8.0 * sin(tick * 1.2))
			carry.advance(1.0 / 60.0, hip, 0.17, dir, Vector2(hip.x, 0.0))
			for k in 2:
				clear = clear and (carry.tip(k) - hip).x * dir < -11.0 and carry.stretch() < 1.01
		check(clear, "both tails clear the waist during a run facing %d" % int(dir))
		carry.free()
	var knot := Vector2(4, -88)
	var still := func(_t: float) -> Array: return [Vector2.ZERO, knot, 0.0, 1.0]
	var b := make()
	run(b, 3.0, 60.0, still)
	check(b.tip(0).y > knot.y + 38.0 and b.stretch() < 1.05, "hangs down at rest: %.1f px below the knot" % (b.tip(0).y - knot.y))
	check(b.asleep, "sleeps when idle")
	b.add_gust(Vector2(6000, 0))
	run(b, 0.1, 60.0, still)
	check(not b.asleep and b.tip(0).x > knot.x + 8.0, "a gust wakes it and pushes it: %.1f px" % (b.tip(0).x - knot.x))
	# the painted idle of every character moves the knot up to 8 px at 8 fps: the tails must keep hanging
	for who: String in ["Kyle", "Kaden", "Noel"]:
		var js: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://Characters/%s/sprites/sprites.json" % who))
		var knots: Array = []
		for f: Dictionary in js["anims"]["idle"]:
			knots.append([Vector2(float(f["belt"][0]) - float(f["pivot"][0]), float(f["belt"][1]) - float(f["pivot"][1])) / float(js["px_per_unit"]), deg_to_rad(float(f["belt"][2]))])
		var c := make()
		var worst := 999.0
		for i in 900:
			var kn: Array = knots[int(i / 160.0 * 8.0) % knots.size()]
			c.advance(1.0 / 160.0, kn[0], kn[1], 1.0, Vector2.ZERO)
			for k in 2:
				worst = minf(worst, (c.tip(k).y - (kn[0] as Vector2).y) / [1.0, 0.84][k])
		check(worst > 36.0, "%s idle: tails keep hanging, worst %.1f of 45 px" % [who, worst])
	# running trails behind
	var jog := func(t: float) -> Array: return [Vector2(t * 560.0, 0), knot, 0.0, 1.0]
	var tips: Array[Vector2] = []
	for fps: float in [30.0, 60.0, 144.0, 240.0]:
		var r := make()
		run(r, 1.5, fps, jog)
		tips.append(r.tip(0) - (Vector2(1.5 * 560.0, 0) + knot))
	check(tips[0].x < -12.0, "trails when running: %.1f px" % tips[0].x)
	var spread := 0.0
	for t in tips:
		spread = maxf(spread, t.distance_to(tips[1]))
	check(spread < 12.0, "same shape at 30, 60, 144 and 240 fps: %.1f px apart" % spread)
	# abuse: teleports, flips, spins, huge gusts, long frames, non-finite input
	var d := make("#ffffff")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var top := 0.0
	var finite := true
	for i in 3000:
		var o := Vector2(rng.randf_range(-900, 900), rng.randf_range(-900, 300)) if i % 40 == 0 else d.owner_pos + Vector2(rng.randf_range(-30, 30), rng.randf_range(-30, 30))
		if i % 7 == 0:
			d.add_gust(Vector2(rng.randf_range(-20000, 20000), rng.randf_range(-20000, 20000)))
		d.advance([0.001, 0.016, 0.1, 0.4][i % 4], o + knot, rng.randf_range(-PI, PI), 1.0 if i % 11 < 5 else -1.0, o)
		top = maxf(top, d.stretch())
		finite = finite and d.tip(0).is_finite() and d.tip(1).is_finite() and d.tip(0).distance_to(o + knot) < 60.0
	d.advance(0.016, Vector2(NAN, 0), 0.0, 1.0, Vector2.ZERO)
	check(finite and d.tip(0).is_finite() and top < 1.3, "survives teleports, flips, spins and bad input: longest segment %.2fx" % top)
	var fl := make()
	fl.floor_y = 0.0
	run(fl, 2.0, 60.0, func(_t: float) -> Array: return [Vector2.ZERO, Vector2(0, -20), 0.0, 1.0])
	check(fl.tip(0).y <= 0.0, "rests on the floor: %.1f" % fl.tip(0).y)
	var t0 := Time.get_ticks_usec()
	run(make(), 5.0, 60.0, jog)
	print("INFO solver cost per 60 fps frame: %.3f ms" % ((Time.get_ticks_usec() - t0) / 300000.0))
	quit(1 if failed > 0 else 0)
