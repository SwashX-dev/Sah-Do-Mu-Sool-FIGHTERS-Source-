extends Node
## Sound effects and adaptive music. Original assets: Tools/audio/. Expansion provenance: Audio/README111.md.
##
## play_sfx("hit_heavy", {"pan": -0.4, "gain": -3.0, "pitch": 1.05})   every option is optional
## play_sfx("land", {"x": 320.0, "volume": 0.5})   "x" is a world position, panned through the camera. "volume" is linear
## play_ui("confirm")
## play_music("dojo")            crossfades. Calling it again with the same track does nothing
## play_arena_music("courtyard", "dojo")   once per match; rotates the original and new mood-matched cue
## play_sfx("nolan_censor", {"x": 320.0})   beep only, at Nolan's shout/shockwave
## set_intensity(1.0)            fades in the second stem of a stage track (last stock)
##
## A missing asset is a silent no-op with one warning per name. Variations are files name_1, name_2, ...

const SFX_DIR := "res://Audio/SFX/"
const MUSIC_DIR := "res://Audio/Music/"
const SFX_VOICES := 24
const UI_VOICES := 8
const PAN_STEPS := 4 ## panned buses per side
const PAN_WIDTH := 0.7 ## a hard pan is unpleasant on headphones
const INTENSITY_TIME := 1.6
const SILENT_DB := -80.0

## name: [max voices, cooldown ms, random pitch +-, gain dB, priority 0..3]
const RULES: Dictionary = {
	&"nolan_censor": [1, 700, 0.0, 0.0, 3],
	&"bamboo": [3, 45, 0.09, 0.0, 1], &"swords": [3, 65, 0.06, 0.0, 1], &"burst": [2, 100, 0.03, 0.0, 3],
	&"whoosh_light": [4, 30, 0.06, 0.0, 0], &"whoosh_heavy": [3, 40, 0.05, 0.0, 1],
	&"hit_light": [4, 25, 0.05, 0.0, 2], &"hit_medium": [4, 25, 0.045, 0.0, 2], &"hit_heavy": [3, 40, 0.04, 0.0, 3], &"hit_crit": [2, 60, 0.03, 0.0, 3],
	&"block": [3, 30, 0.05, 0.0, 2], &"guard_break": [2, 80, 0.03, 0.0, 3], &"grab": [2, 60, 0.05, 0.0, 1], &"throw": [2, 60, 0.05, 0.0, 1],
	&"jump": [3, 40, 0.06, 0.0, 0], &"djump": [3, 40, 0.05, 0.0, 0], &"land": [3, 50, 0.06, 0.0, 0], &"land_heavy": [2, 60, 0.05, 0.0, 1],
	&"dodge": [3, 50, 0.05, 0.0, 1], &"roll": [2, 80, 0.05, 0.0, 1], &"dive": [2, 80, 0.04, 0.0, 1], &"ground_impact": [2, 80, 0.04, 0.0, 3],
	&"ko": [2, 100, 0.02, 0.0, 3], &"respawn": [2, 100, 0.0, 0.0, 1], &"ledge": [2, 80, 0.05, 0.0, 1],
	&"count_tick": [1, 200, 0.0, 0.0, 3], &"count_fight": [1, 500, 0.0, 0.0, 3], &"game_set": [1, 1000, 0.0, 0.0, 3], &"step": [4, 60, 0.08, 0.0, 0],
	&"move": [3, 25, 0.02, 0.0, 0], &"confirm": [2, 50, 0.0, 0.0, 2], &"back": [2, 50, 0.0, 0.0, 2], &"error": [1, 120, 0.0, 0.0, 2], &"ready": [2, 100, 0.0, 0.0, 2],
	&"coin": [4, 35, 0.03, 0.0, 1], &"crate_open": [1, 200, 0.0, 0.0, 3], &"reel_tick": [4, 15, 0.03, 0.0, 0], &"reel_stop": [2, 60, 0.0, 0.0, 2],
	&"reveal_common": [1, 200, 0.0, 0.0, 3], &"reveal_rare": [1, 200, 0.0, 0.0, 3], &"reveal_epic": [1, 200, 0.0, 0.0, 3],
	&"reveal_legendary": [1, 200, 0.0, 0.0, 3], &"reveal_mythical": [1, 200, 0.0, 0.0, 3], &"update_ready": [1, 500, 0.0, 0.0, 2], &"room_joined": [1, 200, 0.0, 0.0, 2],
}
const CENTRED: Array[StringName] = [&"count_tick", &"count_fight", &"game_set"] ## announcements, never panned
const STAGE_HALF_WIDTH := 1100.0 ## world px, used when no camera is active
const DEFAULT_RULE: Array = [3, 30, 0.03, 0.0, 1]
## name: [music level dB while ducked, hold s, release s]
const DUCKS: Dictionary = {
	&"nolan_censor": [-5.0, 0.75, 0.8],
	&"ko": [-9.0, 0.8, 1.2], &"game_set": [-14.0, 2.2, 2.0], &"reveal_legendary": [-8.0, 2.0, 1.2], &"reveal_mythical": [-10.0, 3.0, 1.5],
}
const TRACKS: Array[StringName] = [&"menu", &"select", &"dojo", &"rooftop", &"temple", &"forest", &"results", &"ember_court", &"neon_current", &"cloud_temple", &"jade_wind"]
## Families follow each arena's existing music metadata, including the expansion arenas.
## No arena list or simulation RNG is involved. Original tracks and stems remain available.
const ARENA_PLAYLISTS: Dictionary = {
	&"dojo": [&"dojo", &"ember_court"],
	&"rooftop": [&"rooftop", &"neon_current"],
	&"temple": [&"temple", &"cloud_temple"],
	&"forest": [&"forest", &"jade_wind"],
}
const EXPANSION_TRACKS: Array[StringName] = [&"ember_court", &"neon_current", &"cloud_temple", &"jade_wind"]
## New cues are mastered with room for this small last-stock lift; originals use their existing stems.
const EXPANSION_INTENSITY_DB := 1.5


class Voice:
	var player: AudioStreamPlayer
	var sound: StringName = &""
	var started: int = 0
	var priority: int = 0


class Deck:
	var player: AudioStreamPlayer
	var track: StringName = &""
	var layered: AudioStreamSynchronized = null
	var level: float = 0.0
	var target: float = 0.0
	var rate: float = 1.0


var _banks: Dictionary = {}
var _last_variation: Dictionary = {}
var _last_time: Dictionary = {}
var _warned: Dictionary = {}
var _sfx_voices: Array[Voice] = []
var _ui_voices: Array[Voice] = []
var _decks: Array[Deck] = []
var _deck: int = 0
var _wanted: StringName = &""
var _wanted_fade: float = 0.0
var _loading: PackedStringArray = []
var _intensity: float = 0.0
var _intensity_target: float = 0.0
var _duck_db: float = 0.0
var _duck_target: float = 0.0
var _duck_hold: float = 0.0
var _duck_release: float = 1.0
var _rng := RandomNumberGenerator.new()
var _arena_music_cursor: Dictionary = {}


func _init() -> void:
	# Autoloads are all constructed before the first _ready, so Settings finds these buses in apply_all().
	_ensure_buses()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_ensure_buses()
	for i: int in SFX_VOICES:
		_sfx_voices.append(_make_voice(&"SFX"))
	for i: int in UI_VOICES:
		_ui_voices.append(_make_voice(&"UI"))
	for i: int in 2:
		var deck := Deck.new()
		deck.player = AudioStreamPlayer.new()
		deck.player.bus = &"Music"
		add_child(deck.player)
		_decks.append(deck)
	for sound: StringName in RULES:
		_bank(sound)


func _exit_tree() -> void:
	for voice: Voice in _sfx_voices + _ui_voices:
		voice.player.stop()
	for deck: Deck in _decks:
		deck.player.stop()


# ---- public API ----

func play_sfx(sound: StringName, opts: Dictionary = {}) -> void:
	var pan := float(opts.get("pan", 0.0))
	if opts.has("x") and not opts.has("pan") and sound not in CENTRED:
		pan = _pan_of(float(opts["x"]))
	var gain := float(opts.get("gain", 0.0))
	if opts.has("volume"):
		gain += linear_to_db(clampf(float(opts["volume"]), 0.0001, 2.0))
	_play(sound, _sfx_voices, _pan_bus(pan), gain, float(opts.get("pitch", 1.0)))


func play_ui(sound: StringName) -> void:
	_play(sound, _ui_voices, &"UI", 0.0, 1.0)


## Call once when a match is built, passing the arena's music field as fallback_track.
## Rotation is per music family across arenas and rematches, and never touches saved data.
func play_arena_music(arena_id: StringName, fallback_track: StringName = &"dojo", fade: float = 0.8) -> void:
	play_music(_next_arena_track(arena_id, fallback_track), fade)


func _arena_playlist(fallback_track: StringName) -> Array[StringName]:
	var choices: Array[StringName] = []
	for track: StringName in ARENA_PLAYLISTS.get(fallback_track, [fallback_track]):
		if ResourceLoader.exists(MUSIC_DIR + track + ".ogg"):
			choices.append(track)
	# A custom arena with absent music still gets the familiar dojo score.
	if choices.is_empty() and fallback_track != &"dojo":
		return _arena_playlist(&"dojo")
	return choices


func _next_arena_track(arena_id: StringName, fallback_track: StringName) -> StringName:
	var choices := _arena_playlist(fallback_track)
	if choices.is_empty():
		return &""
	var first := posmod(int(arena_id.hash()), choices.size())
	var cursor := int(_arena_music_cursor.get(fallback_track, first))
	var index := posmod(cursor, choices.size())
	# Avoid repeating a custom fallback track already playing when another option exists.
	if choices.size() > 1 and choices[index] == _wanted:
		index = (index + 1) % choices.size()
	_arena_music_cursor[fallback_track] = index + 1
	return choices[index]


func play_music(track: StringName, fade: float = 0.8) -> void:
	if track == &"":
		stop_music(fade)
		return
	if track == _wanted:
		return
	var path := MUSIC_DIR + track + ".ogg"
	if not ResourceLoader.exists(path):
		_warn_once(track, "music")
		stop_music(fade)
		return
	_drop_loading()
	_wanted = track
	_wanted_fade = maxf(fade, 0.01)
	_intensity_target = 0.0
	_loading.append(path)
	var layer := MUSIC_DIR + track + "_intensity.ogg"
	if ResourceLoader.exists(layer):
		_loading.append(layer)
	for p: String in _loading:
		ResourceLoader.load_threaded_request(p)


func stop_music(fade: float = 0.8) -> void:
	_drop_loading()
	_wanted = &""
	for deck: Deck in _decks:
		deck.target = 0.0
		deck.rate = 1.0 / maxf(fade, 0.01)


## 0 = base arrangement, 1 = the full arrangement. Eases over INTENSITY_TIME.
func set_intensity(v: float) -> void:
	_intensity_target = clampf(v, 0.0, 1.0)


## Lowers the music for a moment. Called automatically for the sounds in DUCKS.
func duck(level_db: float, hold: float, release: float) -> void:
	_duck_target = minf(_duck_target, level_db) if _duck_hold > 0.0 else level_db
	_duck_hold = maxf(_duck_hold, hold)
	_duck_release = maxf(release, 0.05)


# ---- one-shots ----

func _play(sound: StringName, voices: Array[Voice], bus: StringName, gain: float, pitch: float) -> void:
	if voices.is_empty():
		return
	var bank: Array = _bank(sound)
	if bank.is_empty():
		_warn_once(sound, "sound")
		return
	var rule: Array = RULES.get(sound, DEFAULT_RULE)
	var now := Time.get_ticks_msec()
	if now - int(_last_time.get(sound, -100000)) < int(rule[1]):
		return
	var voice := _pick_voice(voices, sound, int(rule[0]), int(rule[4]))
	if voice == null:
		return
	_last_time[sound] = now
	var index := 0
	if bank.size() > 1:
		var last: int = _last_variation.get(sound, -1)
		index = _rng.randi_range(0, bank.size() - 1) if last < 0 else (last + _rng.randi_range(1, bank.size() - 1)) % bank.size()
	_last_variation[sound] = index
	voice.sound = sound
	voice.started = now
	voice.priority = int(rule[4])
	var spread: float = rule[2]
	voice.player.stream = bank[index]
	voice.player.bus = bus
	voice.player.volume_db = float(rule[3]) + gain
	voice.player.pitch_scale = clampf(pitch * (1.0 + _rng.randf_range(-spread, spread)), 0.25, 4.0)
	voice.player.play()
	if DUCKS.has(sound):
		var d: Array = DUCKS[sound]
		duck(d[0], d[1], d[2])


## The oldest voice of the same sound when its limit is reached, else a free one, else the oldest that is not more important.
func _pick_voice(voices: Array[Voice], sound: StringName, limit: int, priority: int) -> Voice:
	var free: Voice = null
	var oldest_same: Voice = null
	var victim: Voice = null
	var same := 0
	for voice: Voice in voices:
		if not voice.player.playing:
			if free == null:
				free = voice
			continue
		if voice.sound == sound:
			same += 1
			if oldest_same == null or voice.started < oldest_same.started:
				oldest_same = voice
		if voice.priority <= priority and (victim == null or voice.priority < victim.priority or (voice.priority == victim.priority and voice.started < victim.started)):
			victim = voice
	if same >= limit:
		return oldest_same
	return free if free != null else victim


func _bank(sound: StringName) -> Array:
	if _banks.has(sound):
		return _banks[sound]
	var bank: Array = []
	for i: int in range(1, 10):
		var found := false
		for ext: String in [".wav", ".ogg"]:
			var path := "%s%s_%d%s" % [SFX_DIR, sound, i, ext]
			if ResourceLoader.exists(path):
				var stream := load(path) as AudioStream
				if stream != null:
					bank.append(stream)
					found = true
				break
		if not found:
			break
	_banks[sound] = bank
	return bank


func _make_voice(bus: StringName) -> Voice:
	var voice := Voice.new()
	voice.player = AudioStreamPlayer.new()
	voice.player.bus = bus
	add_child(voice.player)
	return voice


# ---- music ----

func _process(delta: float) -> void:
	if not _loading.is_empty():
		_poll_loading()
	_intensity = move_toward(_intensity, _intensity_target, delta / INTENSITY_TIME)
	if _duck_hold > 0.0:
		_duck_hold -= delta
		_duck_db = move_toward(_duck_db, _duck_target, delta * 240.0)
	else:
		_duck_db = move_toward(_duck_db, 0.0, delta * absf(_duck_target) / _duck_release)
	for deck: Deck in _decks:
		if deck.track == &"":
			continue
		deck.level = move_toward(deck.level, deck.target, delta * deck.rate)
		if deck.level <= 0.0 and deck.target <= 0.0:
			deck.player.stop()
			deck.player.stream = null
			deck.layered = null
			deck.track = &""
			continue
		_apply_deck(deck)


func _apply_deck(deck: Deck) -> void:
	var lift := _intensity * EXPANSION_INTENSITY_DB if deck.track in EXPANSION_TRACKS else 0.0
	deck.player.volume_db = maxf(linear_to_db(maxf(sin(deck.level * PI * 0.5), 0.0001)) + _duck_db + lift, SILENT_DB)
	if deck.layered != null:
		deck.layered.set_sync_stream_volume(1, maxf(linear_to_db(maxf(_intensity, 0.0001)), SILENT_DB))


func _poll_loading() -> void:
	for p: String in _loading:
		var status := ResourceLoader.load_threaded_get_status(p)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
	var streams: Array[AudioStream] = []
	for p: String in _loading:
		var stream := ResourceLoader.load_threaded_get(p) as AudioStream
		if stream != null:
			streams.append(stream)
	_loading.clear()
	if streams.is_empty():
		_warn_once(_wanted, "music")
		_wanted = &""
		return
	_start_deck(streams)


func _start_deck(streams: Array[AudioStream]) -> void:
	var old := _decks[_deck]
	old.target = 0.0
	old.rate = 1.0 / _wanted_fade
	_deck = 1 - _deck
	var deck := _decks[_deck]
	deck.track = _wanted
	deck.layered = null
	if streams.size() > 1:
		# One stream object with two sample-locked layers, so the stems cannot drift apart.
		var sync := AudioStreamSynchronized.new()
		sync.stream_count = 2
		sync.set_sync_stream(0, streams[0])
		sync.set_sync_stream(1, streams[1])
		deck.layered = sync
		deck.player.stream = sync
	else:
		deck.player.stream = streams[0]
	# The new track comes in faster than the old one leaves, so its opening strike is heard.
	deck.level = 0.0 if old.track != &"" else 1.0
	deck.target = 1.0
	deck.rate = 1.0 / maxf(_wanted_fade * 0.35, 0.01)
	_apply_deck(deck)
	deck.player.play()


## A threaded request has to be collected, or the engine reports a leak.
func _drop_loading() -> void:
	for p: String in _loading:
		ResourceLoader.load_threaded_get(p)
	_loading.clear()


# ---- buses ----

func _ensure_buses() -> void:
	_ensure_bus(&"Music", &"Master")
	_ensure_bus(&"SFX", &"Master")
	_ensure_bus(&"UI", &"SFX") # the same routing as Settings: one slider covers both
	for i: int in range(1, PAN_STEPS + 1):
		for side: int in [-1, 1]:
			var index := _ensure_bus(_pan_name(side * i), &"SFX")
			if AudioServer.get_bus_effect_count(index) == 0:
				var panner := AudioEffectPanner.new()
				panner.pan = PAN_WIDTH * side * i / PAN_STEPS
				AudioServer.add_bus_effect(index, panner)
	if AudioServer.get_bus_effect_count(0) == 0:
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = -0.5
		AudioServer.add_bus_effect(0, limiter)


func _ensure_bus(bus: StringName, send: StringName) -> int:
	var index := AudioServer.get_bus_index(bus)
	if index < 0:
		index = AudioServer.bus_count
		AudioServer.add_bus(index)
		AudioServer.set_bus_name(index, bus)
		AudioServer.set_bus_send(index, send)
	return index


func _pan_name(step: int) -> StringName:
	return StringName("SFX pan %+d" % step)


func _pan_bus(pan: float) -> StringName:
	var step := roundi(clampf(pan, -1.0, 1.0) * PAN_STEPS)
	return &"SFX" if step == 0 else _pan_name(step)


func _pan_of(world_x: float) -> float:
	var camera := get_viewport().get_camera_2d()
	if camera == null:
		return clampf(world_x / STAGE_HALF_WIDTH, -1.0, 1.0)
	var half := get_viewport().get_visible_rect().size.x * 0.5 / maxf(camera.zoom.x, 0.01)
	return clampf((world_x - camera.get_screen_center_position().x) / maxf(half, 1.0), -1.0, 1.0)


func _warn_once(sound: StringName, kind: String) -> void:
	if not _warned.has(sound):
		_warned[sound] = true
		push_warning("AudioDirector: no %s named '%s'" % [kind, sound])
