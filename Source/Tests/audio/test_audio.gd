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
const MAX_MB := 30.0 ## Four additional compressed cues; source WAVs are not shipped.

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


func _test_size() -> void:
	var total := 0
	for dir: String in ["res://Audio/SFX", "res://Audio/Music"]:
		for f: String in DirAccess.get_files_at(dir):
			if f.ends_with(".wav") or f.ends_with(".ogg"):
				total += FileAccess.get_file_as_bytes(dir + "/" + f).size()
	_check(total > 0 and total / 1e6 < MAX_MB, "audio size %.1f MB under %.0f MB" % [total / 1e6, MAX_MB])
