extends SceneTree
## Parent only. Run in the isolated QA clone with Dummy audio, passing
## -- ABSOLUTE_OUTPUT_FOLDER [fighter IDs...]. Headless validates the poses only.
const View = preload("res://Scripts/match/match_view.gd")
const C = preload("res://Scripts/sim/sim_const.gd")
const SHOTS := {
	"kaden": [8, 16, 38, 51, 56, 63, 68],
	"kyle": [14, 38],
	"mason": [20, 57],
	"nolan": [32, 46],
	"owen": [18, 29, 103, 113],
	"annemarie": [52, 103, 118],
	"natalie": [23, 120],
}
var output: String
var failed := false
var held := PackedInt32Array([0, 0])


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not str(ProjectSettings.get_setting("application/config/custom_user_dir_name")).begins_with("SDMS_QA_111_") or args.is_empty():
		push_error("Use the QA clone and pass the output path")
		quit(1)
		return
	output = args[0]
	if not output.is_absolute_path() or DirAccess.make_dir_recursive_absolute(output) != OK:
		quit(1)
		return
	await process_frame
	# Keep this a silent capture, also during MatchView._ready.
	var audio := root.get_node_or_null("AudioDirector")
	if audio:
		root.remove_child(audio)
		audio.free()
	for id: String in SHOTS:
		if args.size() == 1 or args.has(id):
			await _fight(id)
	quit(1 if failed else 0)


func _fight(id: String) -> void:
	var view := View.new()
	var players := [{"name":id.capitalize(), "char":id, "rarity":"standard", "kind":"human"},
		{"name":"Noel", "char":"noel", "rarity":"standard", "kind":"human"}]
	view.setup({"players":players, "mode":"local", "arena":"dojo", "stocks":3, "seed":211, "time":180, "weapons":false, "ultimates":true})
	view.input_override = func(_t: int, _s: RefCounted) -> PackedInt32Array: return held
	root.add_child(view)
	view._audio = null
	view._controls = null
	view.set_process(false)
	view.set_physics_process(false)
	view.fx.set_process(false)
	var s := view.sim.S
	while s[C.H.PHASE] == C.Ph.COUNTDOWN:
		view.sim.step(PackedInt32Array([0, 0]))
		s = view.sim.S
	var gap := 96 if id == "kyle" else (720 if id == "kaden" else 360)
	for i in 2:
		var b := C.H.SIZE + i * C.F.SIZE
		s[b + C.F.X] = (i * 2 - 1) * gap * C.SUB / 2
		s[b + C.F.Y] = 0
		s[b + C.F.GROUNDED] = 1
		s[b + C.F.PLATFORM] = -1
		s[b + C.F.FACING] = 1 - 2 * i
		s[b + C.F.ULT_METER] = C.ULT_MAX if i == 0 else 0
	view._cur = s.duplicate()
	view._prev = view._cur
	view._tick_fighters()
	for t in 20:
		view._process(1.0 / 60)
	for tick in range(SHOTS[id].back() + 1):
		held[0] = C.IN_ULTIMATE if tick == 0 else 0
		view._physics_process(1.0 / 60)
		view._prev = view._cur
		view.fx.step(1.0 / 60)
		view._process(1.0 / 60)
		if tick in SHOTS[id]:
			if view._cur[C.H.SIZE + C.F.ULT_T] <= 0:
				push_error("No cast for " + id)
				failed = true
			await _save("%s_%03d" % [id, tick])
			if id == "kyle" and tick == 38:
				var b := C.H.SIZE + C.F.SIZE
				if view._cur[b + C.F.MARK] != 1:
					push_error("Mark missed")
					failed = true
				else:
					# Inspect the same pose with a one-stock mark for comparison.
					view._cur[b + C.F.MARKS] = 1
					view._process(1.0 / 60)
					await _save("kyle_remaining_one")
			if id == "mason" and tick == 57:
				view._cur[C.H.SIZE + C.F.ULT_AUX] = 0
				view._process(1.0 / 60)
				await _save("mason_blessing_spent")
				view._cur[C.H.SIZE + C.F.ULT_T] = 19
				view._process(1.0 / 60)
				await _save("mason_expiring")
	view.free()
	await process_frame


func _save(label: String) -> void:
	await process_frame
	if DisplayServer.get_name() == "headless":
		print("Sampled ", label)
		return
	await RenderingServer.frame_post_draw
	var err := root.get_texture().get_image().save_png(output.path_join(label + ".png"))
	if err != OK:
		push_error("Capture failed for " + label)
		failed = true
	else:
		print("Saved ", label)
