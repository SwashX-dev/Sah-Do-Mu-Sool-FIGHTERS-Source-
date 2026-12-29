extends SceneTree
## Loads one map at a time, including loose development assets and imported builds.
const View = preload("res://Scripts/match/arena_view.gd")
const Catalog = preload("res://Scripts/match/arena_catalog.gd")
const C = preload("res://Scripts/sim/sim_const.gd")
var failures := 0
var content: Node
var thumbs := {}
var id := ""


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", id, " ", message)


func _run() -> void:
	content = root.get_node("Content")
	if AudioServer.get_bus_index(&"SFX") == -1:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.get_bus_count() - 1, "SFX")
	var targets := OS.get_cmdline_user_args()
	if targets.is_empty():
		targets = content.arena_ids()
		check(targets.size() == 40, "all 40 arenas installed")
	for item in targets:
		id = item
		var card := Catalog.thumbnail(content, id)
		check(card != null and card.get_width() >= 200 and card.get_height() >= 100, "readable card")
		if card != null:
			var checksum := card.get_image().get_data().hex_encode().sha256_text()
			check(not thumbs.has(checksum), "unique card")
			thumbs[checksum] = true
		if id in Catalog.NEW:
			var before := failures
			await _stage()
			print("PASS " if failures == before else "FAIL ", id, " presentation")
	# The mixer releases finished Vorbis playbacks on its own thread.
	await create_timer(0.30).timeout
	print("Arena presentation failures = ", failures)
	quit(int(failures > 0))


func _stage() -> void:
	var arena: Dictionary = content.arena(id)
	check(not arena.is_empty(), "installed")
	if arena.is_empty():
		return
	var dir: String = content.arena_dir(id)
	var view := View.new()
	root.add_child(view)
	view.setup(arena, dir)
	check(not view.missing_art and view._layers.size() >= 2 and view.art.has_all(["stage", "platform"]), "stage, platform and layers")
	check(view._layers.front().p != view._layers.back().p, "parallax depth")
	check(not view._swarms.is_empty() or view.environment.layer_file != "", "animated scenery")
	for name: String in ["stage", "platform"]:
		var measure: Dictionary = view.art[name]
		check(measure.left >= 0 and measure.left < measure.right and measure.right < measure.size[0] and measure.top_y >= 0 and measure.top_y < measure.size[1], "surface alignment metadata " + name)
	var fx := view.environment
	check(fx != null and not fx.sound.playing, "silent preview")
	if fx.layer_file != "":
		check(arena.layers.any(func(layer: Dictionary) -> bool: return layer.file == fx.layer_file), "effect anchor exists")
	if id in ["seoul", "subway"]:
		check(fx.transit.lead_car != null and fx.transit.carriage != null, "metro carriages")
	fx.start([{"char": "kyle"}, {"char": "mastergeorge"}], null)
	var sound := fx.sound.stream as AudioStreamOggVorbis
	check(sound != null and sound.loop and sound.get_length() > 15 and fx.sound.playing and fx.sound.bus == &"SFX", "looping arena SFX")
	var state := PackedInt64Array()
	state.resize(C.H.SIZE + 2 * C.F.SIZE)
	state[C.H.COUNT] = 2
	state[C.H.SIZE + C.F.STOCKS] = 3
	state[C.H.SIZE + C.F.SIZE + C.F.STOCKS] = 2
	fx.match_state(state, 7200)
	check(fx.entrance.is_finite() == (id == "hall"), "George entrance only at Hall")
	if id == "original":
		check(view.reflection > 0, "floor reflections")
	if fx.stadium:
		check(fx.stadium.clock == "2:00" and fx.stadium.stocks == PackedInt32Array([3, 2]), "scoreboard reads snapshot")
	for elapsed: float in [0.7, 3.35, 6.0, 11.65]:
		view.update(elapsed - fx.time, Vector2.ZERO, 1.0, Vector2(1920, 1080))
		await process_frame
		if id == "thunder" and elapsed == 3.35:
			check(fx.storm > 0.9, "storm lighting")
		if id == "train" and elapsed == 11.65:
			check(fx.tunnel > 0.9, "tunnel dimming")
	state[C.H.PHASE] = C.Ph.GAME_SET
	fx.match_state(state, 0)
	check(not fx.entrance.is_finite(), "entrance clears")
	if fx.stadium:
		check(fx.stadium.won == 0.0 and fx.stadium.clock == "FINAL", "crowd celebration")
	fx.reduced = true
	fx.flash = 0
	view.update(0.3, Vector2(60, -120), 1.25, Vector2(1280, 720))
	await process_frame
	check(fx.storm == 0, "suppressed lightning")
	var ref: WeakRef = weakref(fx.sound)
	view.free()
	check(ref.get_ref() == null, "arena audio leaves with the view")
