extends SceneTree
## Every listed sound and track loads and plays, loops are flagged, and the director's mixing rules hold.
## Tools/gd.sh test res://Tests/audio/test_audio.gd

const SFX: Array[StringName] = [
	&"bamboo", &"swords", &"burst", &"nolan_censor",
	&"whoosh_light", &"whoosh_heavy", &"hit_light", &"hit_medium", &"hit_heavy", &"hit_crit", &"block", &"guard_break", &"grab", &"throw", &"jump", &"djump",
	&"land", &"land_heavy", &"dodge", &"roll", &"dive", &"ground_impact", &"ko", &"respawn", &"ledge", &"count_tick", &"count_fight", &"game_set", &"step",
]
const UI: Array[StringName] = [
	&"move", &"confirm", &"back", &"error", &"ready", &"coin", &"crate_open", &"reel_tick", &"reel_stop", &"reveal_common", &"reveal_rare", &"reveal_epic",
	&"reveal_legendary", &"reveal_mythical", &"update_ready", &"room_joined",
]
const OFTEN: Array[StringName] = [&"whoosh_light", &"whoosh_heavy", &"hit_light", &"hit_medium", &"hit_heavy", &"hit_crit", &"block", &"jump", &"djump", &"land", &"dodge", &"step", &"move", &"reel_tick"]
const STAGES: Array[StringName] = [&"dojo", &"rooftop", &"temple", &"forest"]
const TRACKS: Array[StringName] = [&"menu", &"select", &"results", &"dojo", &"rooftop", &"temple", &"forest"]
const NEW_TRACKS: Array[StringName] = [&"ember_court", &"neon_current", &"cloud_temple", &"jade_wind"]
const LEGACY_TRACKS: Array[StringName] = [
	&"legacy", &"first_steps", &"friendly_rivalry", &"the_championship", &"evening_practice", &"instructors_trial",
	&"crimson_authority", &"rising_master", &"high_honor", &"final_stock", &"victory_ceremony", &"midnight_training",
]
const MAX_MB := 30.0 ## Existing SFX, originals, stems and the four 1.1.1 cues.
const LEGACY_MB := 24.0

var _fails := 0
var _audio: Node


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		_fails += 1


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _playing(voices: Array, sound: StringName) -> int:
	var n := 0
	for v: Object in voices:
		var player: AudioStreamPlayer = v.get("player")
		if player.playing and v.get("sound") == sound:
			n += 1
	return n


func _count_bus(voices: Array, sound: StringName, bus: StringName, volume_db: float) -> bool:
	for v: Object in voices:
		var player: AudioStreamPlayer = v.get("player")
		if v.get("sound") == sound and player.playing and player.bus == bus and absf(player.volume_db - volume_db) < 0.05:
			return true
	return false


func _current() -> Object:
	return (_audio.get("_decks") as Array)[_audio.get("_deck")]


func _await_track(track: StringName) -> bool:
	for i: int in 600:
		if _current().get("track") == track:
			return true
		await process_frame
	return false


func _run() -> void:
	await process_frame
	_audio = root.get_node("/root/AudioDirector")
	_test_buses()
	await _test_sounds()
	await _test_rules()
	await _test_music()
	await _test_expansion_music()
	_test_arena_rotation()
	await _test_censor()
	await _test_legacy()
	_test_routing()
	await _test_player()
	await _test_controls()
	_test_size()
	_audio.call("stop_music", 0.01)
	_audio.queue_free()
	await _wait(0.25)
	print("%s audio, %d failed" % ["PASS" if _fails == 0 else "FAIL", _fails])
	quit(1 if _fails > 0 else 0)


func _test_buses() -> void:
	for bus: StringName in [&"Music", &"SFX", &"UI"]:
		_check(AudioServer.get_bus_index(bus) > 0, "bus %s exists" % bus)
	var i := AudioServer.get_bus_index(&"SFX pan -4")
	_check(AudioServer.get_bus_send(AudioServer.get_bus_index(&"UI")) == &"SFX", "UI follows the SFX volume")
	_check(i > 0 and AudioServer.get_bus_send(i) == &"SFX", "panned buses feed SFX")


func _test_sounds() -> void:
	var bad: PackedStringArray = []
	for list: Array[StringName] in [SFX, UI]:
		var voices: Array = _audio.get("_sfx_voices") if list == SFX else _audio.get("_ui_voices")
		for sound: StringName in list:
			var bank: Array = _audio.call("_bank", sound)
			if bank.size() < (2 if sound in OFTEN else 1):
				bad.append("%s has %d variations" % [sound, bank.size()])
			for stream: AudioStream in bank:
				if stream.get_length() < 0.04 or stream.get_length() > 6.0:
					bad.append("%s is %.2f s" % [sound, stream.get_length()])
				if stream is AudioStreamOggVorbis and (stream as AudioStreamOggVorbis).loop:
					bad.append("%s loops" % sound)
			# There are more sounds than voices, and a full set rightly refuses the least important one.
			for v: Object in voices:
				(v.get("player") as AudioStreamPlayer).stop()
			if list == SFX:
				_audio.call("play_sfx", sound, {"pan": 0.5, "gain": -3.0})
			else:
				_audio.call("play_ui", sound)
			if _playing(voices, sound) != 1:
				bad.append("%s did not play" % sound)
		await _wait(0.1)
	_check(bad.is_empty(), "all %d sounds load and play %s" % [SFX.size() + UI.size(), ", ".join(bad)])


func _test_rules() -> void:
	var voices: Array = _audio.get("_sfx_voices")
	# End the previous bank test explicitly. The headless audio mixer can
	# still be playing those voices after a game-time delay on a busy Mac.
	for voice: Object in voices:
		(voice.get("player") as AudioStreamPlayer).stop()
	await process_frame
	# Several requests inside the same cooldown are one sound.
	for i: int in 5:
		_audio.call("play_sfx", &"hit_heavy")
	_check(_playing(voices, &"hit_heavy") == 1, "cooldown merges same-frame repeats")
	var last: int = _audio._last_variation[&"hit_heavy"]
	var repeats := 0
	var most := 0
	var played := 0
	for i: int in 12:
		# The mixer uses wall time. On a busy host a SceneTree timer can
		# expire during the previous hit's 40 ms cooldown.
		var previous: int = _audio._last_time[&"hit_heavy"]
		while Time.get_ticks_msec() < previous + 50:
			await process_frame
		_audio.call("play_sfx", &"hit_heavy", {"pan": -1.0})
		if _audio._last_time[&"hit_heavy"] <= previous:
			continue
		played += 1
		var v: int = (_audio.get("_last_variation") as Dictionary)[&"hit_heavy"]
		repeats += 1 if v == last else 0
		last = v
		most = maxi(most, _playing(voices, &"hit_heavy"))
	_check(played == 12, "all 12 requests outside the cooldown played")
	_check(repeats == 0, "no immediate repeat of a variation")
	_check(most == 3, "voice limit holds (%d of 3)" % most)
	var left := 0
	for v: Object in voices:
		if (v.get("player") as AudioStreamPlayer).bus == &"SFX pan -4":
			left += 1
	_check(left > 0, "pan option reaches the left bus")
	await _wait(0.2)
	_audio.call("play_sfx", &"land", {"x": 900.0, "volume": 0.5})
	_check(_count_bus(voices, &"land", &"SFX pan +3", -6.02), "world position and linear volume work")
	_audio.call("play_sfx", &"count_tick", {"x": 900.0})
	_check(_count_bus(voices, &"count_tick", &"SFX", 0.0), "announcements stay centred")
	print("(one warning about 'no_such_sound' is expected)")
	for i: int in 3:
		_audio.call("play_sfx", &"no_such_sound")
	_check((_audio.get("_warned") as Dictionary).size() == 1, "missing sound is a no-op with one warning")


func _test_music() -> void:
	for track: StringName in TRACKS:
		_audio.call("play_music", track, 0.1)
		var ok: bool = await _await_track(track)
		_check(ok and (_current().get("player") as AudioStreamPlayer).playing, "%s plays" % track)
		var base := load("res://Audio/Music/%s.ogg" % track) as AudioStreamOggVorbis
		_check(base != null and base.loop, "%s loops" % track)
		if track in STAGES:
			var layer := load("res://Audio/Music/%s_intensity.ogg" % track) as AudioStreamOggVorbis
			_check(layer != null and layer.loop and absf(layer.get_length() - base.get_length()) < 0.0001, "%s intensity stem loops at the same length (%.2f s)" % [track, base.get_length()])
			_check(base.get_length() >= 60.0, "%s is at least 60 s" % track)
	await _wait(0.4)
	_check(((_audio.get("_decks") as Array)[1 - int(_audio.get("_deck"))] as Object).get("track") == &"", "the previous track stops after the crossfade")
	var sync: AudioStreamSynchronized = _current().get("layered")
	_check(sync != null and sync.get_sync_stream_volume(1) <= -79.0, "intensity stem starts silent")
	_audio.call("set_intensity", 1.0)
	await _wait(2.0)
	_check(sync.get_sync_stream_volume(1) > -0.5, "set_intensity fades the stem in")
	var player: AudioStreamPlayer = _current().get("player")
	# The stem really crosses the loop point.
	player.seek(sync.get_sync_stream(0).get_length() - 0.3)
	await _wait(0.8)
	_check(player.playing, "stage track keeps playing past its loop point")
	_audio.call("play_sfx", &"ko")
	await _wait(0.3)
	var ducked := player.volume_db
	await _wait(2.8)
	_check(ducked < -8.0 and player.volume_db > -0.5, "ko ducks the music and it recovers (%.1f, %.1f dB)" % [ducked, player.volume_db])


func _test_expansion_music() -> void:
	for track: StringName in NEW_TRACKS:
		_audio.call("play_music", track, 0.05)
		var ok: bool = await _await_track(track)
		var stream := load("res://Audio/Music/%s.ogg" % track) as AudioStreamOggVorbis
		_check(ok and stream != null and stream.loop, "%s is an imported loop" % track)
		if not ok or stream == null:
			continue
		_check(stream.get_length() >= 60.0 and stream.get_length() <= 100.0, "%s is a full length arena cue" % track)
		var player: AudioStreamPlayer = _current().get("player")
		_check(player.bus == &"Music" and _current().get("layered") == null, "%s follows music settings as a single mix" % track)
		player.seek(stream.get_length() - 0.2)
		await _wait(0.5)
		_check(player.playing, "%s continues through the loop" % track)
		# UI/music requests for the current cue must not restart its playback.
		_audio.call("play_music", track, 0.05)
		_check((_audio.get("_loading") as PackedStringArray).is_empty(), "%s repeat request does not reload" % track)
	_audio.call("set_intensity", 1.0)
	await _wait(1.9)
	var player: AudioStreamPlayer = _current().get("player")
	_check(absf(player.volume_db - 1.5) < 0.05, "new music has the mastered 1.5 dB last-stock lift")
	_audio.call("set_intensity", 0.0)
	await _wait(1.9)
	_check(absf(player.volume_db) < 0.05, "new music intensity returns to base level")


func _test_arena_rotation() -> void:
	_audio.call("stop_music", 0.01)
	(_audio.get("_arena_music_cursor") as Dictionary).clear()
	var seen: Dictionary = {}
	var previous: Dictionary = {}
	var rotation_ok := true
	# More arenas than music families: tracks must alternate even when an arena ID changes.
	for i: int in 19:
		var family := STAGES[i % STAGES.size()]
		var track: StringName = _audio.call("_next_arena_track", StringName("expansion_arena_%02d" % i), family)
		var playlist: Array = _audio.call("_arena_playlist", family)
		rotation_ok = rotation_ok and playlist.size() == 2 and track in playlist and previous.get(family, &"") != track
		previous[family] = track
		seen[track] = true
	_check(rotation_ok and seen.size() == 8, "19 arena selections rotate all four originals and four additions without family repeats")
	var content := root.get_node("/root/Content")
	var real_ok := true
	var ids: PackedStringArray = content.call("arena_ids")
	for id: String in ids:
		var arena: Dictionary = content.call("arena", id)
		var family := StringName(str(arena.get("music", "dojo")))
		var track: StringName = _audio.call("_next_arena_track", StringName(id), family)
		real_ok = real_ok and ResourceLoader.exists("res://Audio/Music/%s.ogg" % track)
	_check(real_ok and not ids.is_empty(), "all %d installed arenas resolve playable music from their metadata" % ids.size())
	var fallback: Array = _audio.call("_arena_playlist", &"absent_custom_track")
	_check(fallback == [&"dojo", &"ember_court"], "missing custom arena music falls back to the dojo family")
	var custom: Array = _audio.call("_arena_playlist", &"menu")
	_check(custom == [&"menu"], "a valid custom track remains available")
	_audio.call("play_arena_music", &"dojo", &"dojo", 0.01)
	_check(_audio.get("_wanted") in [&"dojo", &"ember_court"], "public arena API requests the chosen family track")


func _test_censor() -> void:
	var voices: Array = _audio.get("_sfx_voices")
	for voice: Object in voices:
		(voice.get("player") as AudioStreamPlayer).stop()
	(_audio.get("_last_time") as Dictionary).erase(&"nolan_censor")
	var bank: Array = _audio.call("_bank", &"nolan_censor")
	_check(bank.size() == 1 and bank[0].get_length() <= 1.2, "Nolan uses one short beep-only asset")
	for i: int in 6:
		_audio.call("play_sfx", &"nolan_censor", {"x": -1100.0})
	_check(_playing(voices, &"nolan_censor") == 1, "six simultaneous censorship requests remain one voice")
	_check(_count_bus(voices, &"nolan_censor", &"SFX pan -4", 0.0), "Nolan beep follows positional SFX routing")
	for voice: Object in voices:
		if voice.get("sound") == &"nolan_censor":
			_check(is_equal_approx((voice.get("player") as AudioStreamPlayer).pitch_scale, 1.0), "censor tone has no randomized pitch")
	_check(is_equal_approx(float(_audio.get("_duck_target")), -5.0), "Nolan's beep gently ducks music")
	await _wait(1.8)
	_check(absf(float(_audio.get("_duck_db"))) < 0.1, "censor music duck recovers")


func _test_legacy() -> void:
	var tracks: Array = _audio.call("music_tracks")
	_check(tracks.size() == TRACKS.size() + NEW_TRACKS.size() + LEGACY_TRACKS.size(), "catalog contains all 23 cues without separate intensity stems")
	for track in TRACKS + NEW_TRACKS:
		_check(track in tracks, "%s retained in soundtrack" % track)
	for track: StringName in LEGACY_TRACKS:
		var stream := load("res://Audio/Music/%s.ogg" % track) as AudioStreamOggVorbis
		_check(track in tracks and stream != null and stream.loop and is_zero_approx(stream.loop_offset), "%s imported and loops from zero" % track)
		if stream == null:
			continue
		_audio.call("play_music", track, 0.07)
		var ready: bool = await _await_track(track)
		var player: AudioStreamPlayer = _current().get("player")
		_check(ready and stream.get_length() >= 60 and player.playing and player.bus == &"Music", "%s full length mix plays on Music" % track)
		_check(_audio.call("current_music") == track and not str(_audio.call("music_title")).is_empty(), "%s displays a title" % track)
		player.seek(stream.get_length() - 0.12)
		var crossed := await preload("res://Tests/audio/test_sources.gd").crossed_loop(player)
		_check(crossed, "%s playback crosses the loop point" % track)


func _test_routing() -> void:
	var chapter := 1
	for cue: StringName in [&"first_steps", &"friendly_rivalry", &"the_championship"]:
		_audio.call("play_chapter_music", chapter)
		_check(_audio.call("current_music") == cue, "chapter %d music" % chapter)
		_audio.call("play_match_music", {"story": true, "chapter": chapter, "players": [{"char": "natalie"}, {"char": "logan"}]})
		_audio.call("play_final_stock")
		_check(_audio.call("current_music") == cue, "story %d stays with chapter when hero is Natalie" % chapter)
		chapter += 1
	var roster := [{"char": "logan", "team": 1}, {"char": "natalie", "team": 2}]
	_audio.call("play_match_music", {"mode": "solo", "players": roster})
	_check(_audio.call("current_music") == &"high_honor", "Natalie gets High Honor")
	roster.append({"char": "younggeorge", "team": 2})
	_audio.call("play_match_music", {"story": true, "boss": true, "players": roster})
	_check(_audio.call("current_music") == &"rising_master", "Young George gets Rising Master")
	roster.append({"char": "mastergeorge", "team": 2})
	_audio.call("play_match_music", {"story": true, "boss": true, "players": roster})
	_audio.call("play_final_stock")
	_check(_audio.call("current_music") == &"crimson_authority", "Master George overrides other themes through the last life")
	_audio.call("play_match_music", {"mode": "training", "players": roster})
	_audio.call("play_final_stock")
	_check(_audio.call("current_music") == &"midnight_training", "training overrides featured characters and last stock")
	_audio.call("play_match_music", {"mode": "boss", "players": [{"char": "logan"}, {"char": "kaden"}]})
	_check(_audio.call("current_music") == &"instructors_trial", "ordinary boss gets Instructor's Trial")
	_audio.call("play_match_music", {"mode": "online", "players": [{"char": "natalie", "custom": {"name": "Guest"}}]}, &"forest")
	_check(_audio.call("current_music") in [&"forest", &"jade_wind"], "custom fighter with Natalie body uses arena music")
	_audio.call("play_final_stock")
	_check(_audio.call("current_music") == &"final_stock", "last stock switches an ordinary battle")
	_audio.call("play_music", &"victory_ceremony")
	_audio.call("play_final_stock")
	_check(_audio.call("current_music") == &"victory_ceremony", "late stock event cannot replace results music")
	_audio.call("play_match_music", {"stocks": 1})
	_check(_audio.call("current_music") == &"final_stock", "single-stock match starts with Final Stock")


func _test_player() -> void:
	_audio.call("play_music", &"legacy", 0.1)
	_check(await _await_track(&"legacy"), "latest of many rapid requests wins")
	_audio.call("set_music_mode", &"playlist")
	var deck: Object = _current()
	var player: AudioStreamPlayer = deck.get("player")
	_audio.call("toggle_music_pause")
	_check(player.stream_paused and _audio.get("music_paused"), "playlist pause holds the player")
	_audio.call("toggle_music_pause")
	_check(not player.stream_paused, "playlist resumes")
	player.seek(player.stream.get_length() - 0.85)
	var changed: bool = await _await_track(&"first_steps")
	_check(changed and player.playing and (_current().get("player") as AudioStreamPlayer).playing, "ordered play crossfades as a loop approaches its end")
	_audio.call("skip_music", -1)
	_check(_audio.call("current_music") == &"legacy", "previous track")
	_audio.call("select_music", &"dojo")
	var stage_ready: bool = await _await_track(&"dojo")
	var stage: AudioStreamSynchronized = _current().get("layered")
	_check(stage_ready and stage != null, "playlist accepts original synchronized arrangements")
	if stage_ready and stage != null:
		(_current().get("player") as AudioStreamPlayer).seek(stage.get_sync_stream(0).get_length() - 0.85)
		_check(await _await_track(&"ember_court"), "playlist advances at the end of an adaptive arrangement")
	_audio.call("select_music", &"legacy")
	_audio.call("set_music_mode", &"shuffle")
	var order: Array[StringName] = [&"legacy"]
	var shuffled := true
	for i in range(1, 23):
		_audio.call("skip_music")
		var id: StringName = _audio.call("current_music")
		shuffled = shuffled and id not in order
		order.append(id)
	_check(shuffled, "a shuffle cycle plays every track exactly once")
	_audio.call("skip_music", -1)
	_check(_audio.call("current_music") == order[-2], "shuffle previous retraces history")
	_audio.call("skip_music")
	_check(_audio.call("current_music") == order[-1], "shuffle next restores that path")
	_audio.call("skip_music")
	_check(_audio.call("current_music") != order[-1], "shuffle boundary avoids repeating the prior cue")
	_audio.call("set_music_mode", &"repeat")
	_audio.call("select_music", &"crimson_authority")
	_audio.call("play_music", &"evening_practice")
	_audio.call("select_music", &"absent")
	_check(_audio.call("current_music") == &"crimson_authority", "repeat overrides screens and rejects unknown tracks")
	_audio.call("set_music_mode", &"auto")
	_check(await _await_track(&"evening_practice"), "automatic mode restores the latest screen")


func _test_controls() -> void:
	var box := VBoxContainer.new()
	root.add_child(box)
	var controls := load("res://Audio/music_controls.gd") as GDScript
	controls.populate(box)
	_check(box.get_child_count() == 5, "settings provides all five soundtrack controls")
	if box.get_child_count() == 5:
		var item := box.get_child(1)
		_check(item.call("value") == &"evening_practice", "settings shows the playing title")
		item.call("_step", 1)
		_check(_audio.call("current_music") == &"instructors_trial" and box.get_child(0).call("value") == &"repeat", "choosing a track enters repeat")
		box.get_child(2).emit_signal("pressed")
		_check(_audio.get("music_paused") and box.get_child(2).get("value_text") == "Resume", "settings pause button updates")
		box.get_child(3).emit_signal("pressed")
		_check(not _audio.get("music_paused") and item.call("value") == &"evening_practice", "previous resumes and updates title")
		box.get_child(4).emit_signal("pressed")
		_check(item.call("value") == &"instructors_trial", "next updates title")
	box.queue_free()
	await process_frame
	_audio.call("set_music_mode", &"auto")
	_check(_audio.get_signal_connection_list(&"music_changed").is_empty(), "closing soundtrack tab releases listeners")


func _test_size() -> void:
	var total := 0
	var added := 0
	for dir: String in ["res://Audio/SFX", "res://Audio/Music"]:
		for f: String in DirAccess.get_files_at(dir):
			if f.ends_with(".wav") or f.ends_with(".ogg"):
				var bytes := FileAccess.get_file_as_bytes(dir + "/" + f).size()
				if dir.ends_with("Music") and StringName(f.get_basename()) in LEGACY_TRACKS:
					added += bytes
				else:
					total += bytes
	_check(total > 0 and total / 1e6 < MAX_MB, "existing audio %.1f MB under %.0f MB" % [total / 1e6, MAX_MB])
	_check(added > 0 and added / 1e6 < LEGACY_MB, "Legacy audio %.1f MB under %.0f MB" % [added / 1e6, LEGACY_MB])
