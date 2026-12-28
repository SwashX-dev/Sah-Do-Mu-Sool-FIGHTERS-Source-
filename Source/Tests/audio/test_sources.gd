extends SceneTree
## Check the compressed sources independently of Godot's imported stream cache.
## Run in the isolated QA project with the Dummy driver.

const Catalog := preload("res://Audio/music_catalog.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures += 1


## A cold Dummy mixer can start later than the scene clock on a busy runner.
## Require an actual decoder loop, not an initial position of 0.
static func crossed_loop(player: AudioStreamPlayer) -> bool:
	var playback := player.get_stream_playback()
	var deadline := Time.get_ticks_msec() + 4000
	while player.playing and playback != null and playback.get_loop_count() == 0 and Time.get_ticks_msec() < deadline:
		await player.get_tree().process_frame
	var loops := playback.get_loop_count() if playback != null else 0
	var position := player.get_playback_position()
	print("INFO loop count %d, position %.3f s" % [loops, position])
	return player.playing and loops > 0 and position >= 0 and position < 5


func _run() -> void:
	await process_frame
	var player := AudioStreamPlayer.new()
	player.bus = &"Music"
	root.add_child(player)
	var hashes := {}
	for id: StringName in Catalog.TITLES:
		var path := "res://Audio/Music/%s.ogg" % id
		var stream := AudioStreamOggVorbis.load_from_file(path)
		var digest := FileAccess.get_sha256(path)
		var meta := ConfigFile.new()
		var loaded := meta.load(path + ".import") == OK
		var looped: bool = loaded and meta.get_value("params", "loop", false) and float(meta.get_value("params", "loop_offset", -1)) == 0
		_check(stream != null and looped and digest != "" and not hashes.has(digest), "%s distinct Vorbis with authored loop" % id)
		hashes[digest] = true
		if stream == null:
			continue
		stream.loop = looped
		player.stream = stream
		player.play(stream.get_length() - 0.1)
		_check(await crossed_loop(player), "%s source passes the wrap" % id)
		player.stop()
	player.queue_free()
	var director := root.get_node("AudioDirector")
	var settings := root.get_node("Settings")
	var previous: float = settings.call("get_value", "music_volume")
	var sfx := AudioServer.get_bus_index(&"SFX")
	var fx_db := AudioServer.get_bus_volume_db(sfx)
	settings.call("set_value", "music_volume", 0.0)
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index(&"Music")) and is_equal_approx(AudioServer.get_bus_volume_db(sfx), fx_db), "music slider mutes independently")
	settings.call("set_value", "music_volume", previous)
	director.call("play_music", &"menu")
	var box := VBoxContainer.new()
	root.add_child(box)
	var controls := load("res://Audio/music_controls.gd") as GDScript
	controls.populate(box)
	_check(box.get_child_count() == 5 and box.get_child(1).call("value") == &"menu", "settings shows the current track")
	if box.get_child_count() == 5:
		box.get_child(0).call("_step", -1)
		_check(director.get("music_mode") == &"shuffle", "shuffle selectable through settings")
		box.get_child(2).emit_signal("pressed")
		_check(director.get("music_paused") and box.get_child(2).get("value_text") == "Resume", "pause reflected by the row")
		box.get_child(4).emit_signal("pressed")
		_check(not director.get("music_paused") and box.get_child(1).call("value") != &"menu", "next resumes and updates the title")
		box.get_child(3).emit_signal("pressed")
		_check(box.get_child(1).call("value") == &"menu", "previous follows history")
	box.queue_free()
	await process_frame
	director.call("stop_music", 0.01)
	director.queue_free()
	await create_timer(0.25).timeout
	print("%s audio sources, %d failed" % ["PASS" if failures == 0 else "FAIL", failures])
	quit(1 if failures else 0)
