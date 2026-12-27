@warning_ignore_start("integer_division")
extends Node
## Windowed smoke run of the match view. Drives scripted inputs, saves screenshots and prints frame times.
## Tools/gd.sh run res://Tests/match/smoke_view.tscn -- arena=dojo p1=kyle p2=noel script=combo shots=200,240 out=NAME

const C = preload("res://Scripts/sim/sim_const.gd")
const View = preload("res://Scripts/match/match_view.tscn")

var opt := {"arena": "dojo", "p1": "kyle", "p2": "noel", "r1": "standard", "r2": "standard", "script": "combo", "shots": "200", "out": "view",
	"stocks": "3", "last": "0", "hold": "0", "mode": "local", "boxes": "0", "damage": "0", "dist": "0", "close": "0", "prof": "0", "fps": "0", "w": "1600", "h": "900"}
var mv: Node2D
var shots: Array[int] = []
var last := 0
var times: PackedFloat32Array = []
var cpu: PackedFloat32Array = []
var gpu: PackedFloat32Array = []
var tick := 0
var clock0 := 0
var tick0 := 0
var upd: PackedFloat32Array = []


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() == 2:
			opt[kv[0]] = kv[1]
	for s in str(opt["shots"]).split(","):
		shots.append(int(s))
	last = maxi(int(opt["last"]), shots.max() + 4)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(int(opt["w"]), int(opt["h"])))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	mv = View.instantiate()
	Engine.max_fps = int(opt["fps"])
	var kind := "cpu" if opt["script"] == "cpu" else "human"
	mv.setup({"seed": 11, "arena": opt["arena"], "stocks": int(opt["stocks"]), "time": 420, "balanced": false, "mode": opt["mode"], "difficulty": "hard",
		"players": [{"name": "P1", "char": opt["p1"], "rarity": opt["r1"], "kind": kind, "local_slot": 0},
			{"name": "P2", "char": opt["p2"], "rarity": opt["r2"], "kind": kind, "local_slot": 1}]})
	if kind != "cpu":
		mv.input_override = _inputs
	mv.finished.connect(func(r: Dictionary) -> void: print("RESULT ", JSON.stringify(r)))
	add_child(mv)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	if opt["boxes"] == "1":
		mv._boxes.visible = true


func _press(t: int, from: int, len_: int, bits: int) -> int:
	return bits if t >= from and t < from + len_ else 0


func _inputs(t: int, sim: RefCounted) -> PackedInt32Array:
	tick = t
	var f := t - 180
	var a := 0
	var b := 0
	if f == 1 and (int(opt["damage"]) > 0 or int(opt["dist"]) > 0):
		var s: PackedInt64Array = sim.save_state()
		var x0 := C.H.SIZE
		var x1 := C.H.SIZE + C.F.SIZE
		if int(opt["dist"]) > 0:
			s[x0 + C.F.X] = -int(opt["dist"]) * C.SUB / 2
			s[x1 + C.F.X] = int(opt["dist"]) * C.SUB / 2
		s[x1 + C.F.DAMAGE] = int(opt["damage"]) * 10
		sim.load_state(s)
	match str(opt["script"]):
		"combo":
			for k in 6:
				a |= _press(f, 6 + k * 11, 2, C.IN_LIGHT)
		"seq": # hold=<bits>:<at>:<len>;...
			for p in str(opt["hold"]).split(";"):
				var q := p.split(":")
				if q.size() >= 3:
					var bits := _press(f, int(q[1]), int(q[2]), int(q[0]))
					if q.size() > 3:
						b |= bits
					else:
						a |= bits
	return PackedInt32Array([a, b])


## prof=1: the view's own script time per frame (update plus draw building), measured from outside.
func _profile(delta: float) -> void:
	var t0 := Time.get_ticks_usec()
	mv._process(delta)
	mv.fx._process(delta)
	upd.append((Time.get_ticks_usec() - t0) / 1000.0)


func _process(delta: float) -> void:
	if tick >= 200 and clock0 == 0 and Engine.time_scale == 1.0:
		clock0 = Time.get_ticks_usec()
		tick0 = tick
	if opt["prof"] == "1" and mv.sim and tick > 60:
		if mv.is_processing():
			mv.set_process(false)
			mv.fx.set_process(false)
		_profile(delta)
	if tick > 60 or opt["script"] == "cpu":
		times.append(delta / Engine.time_scale)
		cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid()))
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()))
	if mv.sim:
		tick = int(mv._cur[C.H.TICK])
	if float(opt["close"]) > 0.0 and mv.cam:
		mv.cam.zoom_max = float(opt["close"])
		mv.cam._zoom = float(opt["close"])
		mv.cam._center = (mv.fighters[0].position + mv.fighters[1].position) * 0.5 + Vector2(0, -80)
		mv.cam.bounds = Rect2(-3000, -3000, 6000, 6000)
	if not shots.is_empty() and tick >= shots[0]:
		var n: int = shots.pop_front()
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_webp("res://../../shots/view/%s_%d.webp" % [opt["out"], n], true, 0.9)
	if tick >= last or (mv._done and shots.is_empty()):
		_report()


func _report() -> void:
	print("SPEED %.2f ticks per second at max_fps=%s" % [(tick - tick0) / ((Time.get_ticks_usec() - clock0) / 1000000.0), opt["fps"]])
	set_process(false)
	times.sort()
	cpu.sort()
	gpu.sort()
	var n := times.size()
	if n > 10:
		print("PERF frames=%d median=%.2fms p95=%.2fms p99=%.2fms | render cpu median=%.2fms gpu median=%.2fms p95=%.2fms | draws=%d fx=%d" % [n, times[n / 2] * 1000.0, times[int(n * 0.95)] * 1000.0,
			times[int(n * 0.99)] * 1000.0, cpu[n / 2], gpu[n / 2], gpu[int(n * 0.95)], Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), mv.fx._made])
	if upd.size() > 10:
		upd.sort()
		var sum := 0.0
		for u in upd:
			sum += u
		print("CPU view update mean=%.2fms median=%.2fms p95=%.2fms max=%.2fms" % [sum / upd.size(), upd[upd.size() / 2], upd[int(upd.size() * 0.95)], upd[-1]])
	get_tree().quit()
