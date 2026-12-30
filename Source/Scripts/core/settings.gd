extends Node
## Player settings, stored in settings.cfg. Every change applies at once and is saved shortly after.
##
## `SPEC` describes every key, so the settings screen can be built from it:
##   type "bool" | "choice" (options) | "float" (min, max, step) | "int" (min, max, step)

signal changed(key: String, value: Variant)

const Files = preload("res://Scripts/meta/user_files.gd")

const FILE := "settings.cfg"
const SCHEMA := 1
const SAVE_DELAY := 0.5
const MIN_WINDOW := Vector2i(960, 540)
const RESOLUTIONS: Array[String] = [
	"auto", "1280x720", "1280x800", "1366x768", "1440x900", "1600x900", "1680x1050", "1920x1080", "1920x1200",
	"2560x1080", "2560x1440", "2560x1600", "2880x1800", "3440x1440", "3840x2160",
]

const SPEC := {
	"window_mode": {"section": "video", "type": "choice", "default": "borderless", "options": ["fullscreen", "borderless", "windowed"]},
	"resolution": {"section": "video", "type": "choice", "default": "auto", "options": RESOLUTIONS},
	"vsync": {"section": "video", "type": "choice", "default": "on", "options": ["off", "on", "adaptive", "mailbox"]},
	"fps_cap": {"section": "video", "type": "choice", "default": 0, "options": [0, 30, 60, 90, 120, 144, 165, 240, 360]},
	"graphics_quality": {"section": "video", "type": "choice", "default": "high", "options": ["low", "medium", "high"]},
	"particle_quality": {"section": "video", "type": "choice", "default": "high", "options": ["off", "low", "medium", "high"]},
	"screen_shake": {"section": "video", "type": "float", "default": 1.0, "min": 0.0, "max": 1.0, "step": 0.05},
	"damage_numbers": {"section": "video", "type": "bool", "default": true},

	"master_volume": {"section": "audio", "type": "float", "default": 0.9, "min": 0.0, "max": 1.0, "step": 0.05},
	"music_volume": {"section": "audio", "type": "float", "default": 0.7, "min": 0.0, "max": 1.0, "step": 0.05},
	"sfx_volume": {"section": "audio", "type": "float", "default": 0.9, "min": 0.0, "max": 1.0, "step": 0.05},
	"mute_unfocused": {"section": "audio", "type": "bool", "default": false},

	"stick_deadzone": {"section": "controls", "type": "float", "default": 0.25, "min": 0.05, "max": 0.7, "step": 0.05},
	"trigger_deadzone": {"section": "controls", "type": "float", "default": 0.3, "min": 0.05, "max": 0.9, "step": 0.05},
	"run_threshold": {"section": "controls", "type": "float", "default": 0.7, "min": 0.3, "max": 0.95, "step": 0.05},
	"tap_sprint": {"section": "controls", "type": "bool", "default": true},
	"tap_jump": {"section": "controls", "type": "bool", "default": false},
	"rumble": {"section": "controls", "type": "bool", "default": true},
	"rumble_strength": {"section": "controls", "type": "float", "default": 1.0, "min": 0.0, "max": 1.0, "step": 0.05},

	"reduce_flashing": {"section": "accessibility", "type": "bool", "default": false},
	"reduce_aura": {"section": "accessibility", "type": "bool", "default": false},
	"reduce_motion": {"section": "accessibility", "type": "bool", "default": false},
	"colorblind_colors": {"section": "accessibility", "type": "bool", "default": false},
	"ui_text_scale": {"section": "accessibility", "type": "float", "default": 1.0, "min": 0.8, "max": 1.5, "step": 0.05},
	"high_contrast_outlines": {"section": "accessibility", "type": "bool", "default": false},
	"toggle_charge": {"section": "accessibility", "type": "bool", "default": false},
	"toggle_block": {"section": "accessibility", "type": "bool", "default": false},

	"input_delay_auto": {"section": "online", "type": "bool", "default": true},
	"input_delay": {"section": "online", "type": "int", "default": 2, "min": 0, "max": 8, "step": 1},
}

const PLAYER_COLORS: Array[Color] = [Color("#e8483f"), Color("#3f8ef0"), Color("#f0b83a"), Color("#46b86a"), Color("#b17cf5"), Color("#29cacf")]
## Okabe-Ito colours, distinct for the common kinds of colour blindness.
const PLAYER_COLORS_SAFE: Array[Color] = [Color("#d55e00"), Color("#56b4e9"), Color("#f0e442"), Color("#cc79a7"), Color("#009e73"), Color("#f5f5f5")]

const VIDEO_WINDOW_KEYS: Array[String] = ["window_mode", "resolution"]
const AUDIO_KEYS: Array[String] = ["master_volume", "music_volume", "sfx_volume"]

## The directory that holds settings.cfg. Tests may point it elsewhere before calling load_file().
var dir := ""
## "new", "ok", "recovered" (from the backup) or "reset" (damaged, defaults in use).
var load_status := "new"

var _values: Dictionary = {}
var _dirty := false
var _save_in := 0.0
var _display := false
var _window_locked := false


func _init() -> void:
	_values = _defaults()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_display = DisplayServer.get_name() != "headless"
	for arg: String in OS.get_cmdline_args():
		if arg in ["--resolution", "--position", "--windowed", "-w", "--fullscreen", "-f", "--maximized", "-m", "--write-movie"]:
			_window_locked = true
	if dir == "":
		dir = Files.base()
	load_file()
	apply_all()


func _process(delta: float) -> void:
	if not _dirty:
		return
	_save_in -= delta
	if _save_in <= 0.0:
		save_file()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST, NOTIFICATION_EXIT_TREE, NOTIFICATION_APPLICATION_PAUSED:
			if _dirty:
				save_file()
			if what == NOTIFICATION_EXIT_TREE:
				Files.cleanup()
		NOTIFICATION_APPLICATION_FOCUS_OUT:
			if get_value("mute_unfocused"):
				AudioServer.set_bus_mute(0, true)
		NOTIFICATION_APPLICATION_FOCUS_IN:
			_apply_audio()


# ---- Values ----

func get_value(key: String, default: Variant = null) -> Variant:
	return _values.get(key, default)


## Checks and clamps the value, applies it, and saves it shortly after. Unknown keys are ignored.
func set_value(key: String, value: Variant) -> void:
	if not SPEC.has(key):
		push_warning("Unknown setting: %s" % key)
		return
	var clean: Variant = _sanitize(key, value)
	if clean == _values[key]:
		return
	_values[key] = clean
	_touch()
	_apply_key(key)
	changed.emit(key, clean)


## Resets every setting, or only one section ("video", "audio", "controls", "accessibility", "online").
func reset_defaults(section: String = "") -> void:
	var defaults := _defaults()
	for key: String in SPEC:
		if section == "" or SPEC[key]["section"] == section:
			set_value(key, defaults[key])


func keys(section: String = "") -> PackedStringArray:
	var out := PackedStringArray()
	for key: String in SPEC:
		if section == "" or SPEC[key]["section"] == section:
			out.append(key)
	return out


func spec(key: String) -> Dictionary:
	return SPEC.get(key, {})


## The resolutions that fit the current screen. "auto" is always first.
func available_resolutions() -> PackedStringArray:
	var out := PackedStringArray()
	var limit := Vector2i(100000, 100000)
	if _display:
		limit = DisplayServer.screen_get_size(DisplayServer.window_get_current_screen())
	for option: String in RESOLUTIONS:
		var size := _parse_size(option)
		if option == "auto" or (size.x <= limit.x and size.y <= limit.y):
			out.append(option)
	return out


func player_color(slot: int) -> Color:
	var colors := PLAYER_COLORS_SAFE if get_value("colorblind_colors") else PLAYER_COLORS
	return colors[posmod(slot, colors.size())]


## Shake strength after accessibility. 0 with reduced motion.
func shake_scale() -> float:
	return 0.0 if get_value("reduce_motion") else float(get_value("screen_shake"))


## Particle amount multiplier, 0 to 1.
func particle_scale() -> float:
	return float({"off": 0.0, "low": 0.35, "medium": 0.7, "high": 1.0}[get_value("particle_quality")])


# ---- Applying ----

func apply_all() -> void:
	ensure_audio_buses()
	_apply_audio()
	_apply_frame_rate()
	_apply_quality()
	_apply_window()


## Creates the Music, SFX and UI buses when they are missing. UI feeds SFX, so one slider covers both.
func ensure_audio_buses() -> void:
	for pair: Array in [["Music", "Master"], ["SFX", "Master"], ["UI", "SFX"]]:
		var bus: String = pair[0]
		if AudioServer.get_bus_index(bus) >= 0:
			continue
		var index := AudioServer.bus_count
		AudioServer.add_bus(index)
		AudioServer.set_bus_name(index, bus)
		AudioServer.set_bus_send(index, StringName(str(pair[1])))


func _apply_key(key: String) -> void:
	if key in AUDIO_KEYS or key == "mute_unfocused":
		_apply_audio()
	elif key in VIDEO_WINDOW_KEYS:
		_apply_window()
	elif key == "vsync" or key == "fps_cap":
		_apply_frame_rate()
	elif key == "graphics_quality":
		_apply_quality()


func _apply_audio() -> void:
	_set_bus("Master", float(_values["master_volume"]))
	_set_bus("Music", float(_values["music_volume"]))
	_set_bus("SFX", float(_values["sfx_volume"]))
	var ui := AudioServer.get_bus_index("UI")
	if ui >= 0:
		_set_bus("UI", 1.0 if AudioServer.get_bus_send(ui) == &"SFX" else float(_values["sfx_volume"]))


func _set_bus(bus: String, volume: float) -> void:
	var index := AudioServer.get_bus_index(bus)
	if index < 0:
		return
	AudioServer.set_bus_mute(index, volume <= 0.001)
	# Squared, so the slider feels even to the ear.
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(volume * volume, 0.0001)))


func _apply_frame_rate() -> void:
	Engine.max_fps = int(_values["fps_cap"])
	if not _display:
		return
	var modes := {
		"off": DisplayServer.VSYNC_DISABLED, "on": DisplayServer.VSYNC_ENABLED,
		"adaptive": DisplayServer.VSYNC_ADAPTIVE, "mailbox": DisplayServer.VSYNC_MAILBOX,
	}
	DisplayServer.window_set_vsync_mode(modes[_values["vsync"]])


func _apply_quality() -> void:
	if not is_inside_tree():
		return
	var root := get_tree().root
	var quality: String = _values["graphics_quality"]
	if OS.has_feature("web"):
		# Keep the logical HUD size. Let the browser scale the actual canvas
		# so Low never forces a small phone to render a 1080p viewport.
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		var lines: int = {"low": 540, "medium": 720, "high": 1080}[quality]
		JavaScriptBridge.eval("window.sdmsResolution?.(%d)" % lines, true)
		return
	# Low draws at 1080p and scales up. That is a large saving on Retina and 4K screens.
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT if quality == "low" else Window.CONTENT_SCALE_MODE_CANVAS_ITEMS


## Fullscreen modes use the native resolution of the screen. "resolution" is the window size in windowed mode.
func _apply_window() -> void:
	if OS.has_feature("android") or OS.has_feature("web") or not _display or _window_locked or not is_inside_tree():
		return
	var window := get_tree().root
	if window.is_embedded() or Engine.is_embedded_in_editor():
		return
	var screen := DisplayServer.window_get_current_screen()
	window.min_size = MIN_WINDOW
	match str(_values["window_mode"]):
		"fullscreen":
			window.mode = Window.MODE_EXCLUSIVE_FULLSCREEN
		"borderless":
			window.mode = Window.MODE_FULLSCREEN
		_:
			if window.mode != Window.MODE_WINDOWED:
				window.mode = Window.MODE_WINDOWED
			window.borderless = false
			# Screen and window sizes are both physical pixels, on Retina screens too.
			var usable := DisplayServer.screen_get_usable_rect(screen)
			var size := window_size_for(str(_values["resolution"]), usable.size)
			window.size = size
			window.position = usable.position + (usable.size - size) / 2


## The window size for a resolution option on a screen with this much room.
static func window_size_for(option: String, usable: Vector2i) -> Vector2i:
	var room := Vector2(usable) * 0.94
	var size := Vector2(_parse_size(option))
	if size.x <= 0.0:
		var width := minf(room.x * 0.9, room.y * 0.9 * 16.0 / 9.0)
		size = Vector2(width, width * 9.0 / 16.0)
	var fit := minf(1.0, minf(room.x / size.x, room.y / size.y))
	return Vector2i(size * fit).max(MIN_WINDOW)


static func _parse_size(option: String) -> Vector2i:
	var parts := option.split("x")
	if parts.size() != 2:
		return Vector2i.ZERO
	return Vector2i(parts[0].to_int(), parts[1].to_int())


# ---- File ----

func load_file() -> void:
	_values = _defaults()
	_dirty = false
	var path := dir + FILE
	var exists := FileAccess.file_exists(path)
	if _load_from(path):
		load_status = "ok"
	elif _load_from(path + ".bak"):
		load_status = "recovered"
		_touch()
	else:
		load_status = "reset" if exists else "new"


func save_file() -> bool:
	_dirty = false
	var config := ConfigFile.new()
	config.set_value("meta", "schema", SCHEMA)
	for key: String in SPEC:
		config.set_value(str(SPEC[key]["section"]), key, _values[key])
	var path := dir + FILE
	DirAccess.make_dir_recursive_absolute(dir)
	if _is_readable(path):
		DirAccess.copy_absolute(path, path + ".bak")
	return Files.write_atomic(path, config.encode_to_text())


func _load_from(path: String) -> bool:
	if not _is_readable(path):
		return false
	var config := ConfigFile.new()
	if config.parse(Files.read_text(path)) != OK:
		return false
	for key: String in SPEC:
		_values[key] = _sanitize(key, config.get_value(str(SPEC[key]["section"]), key, _values[key]))
	return true


## Only lines that look like our own file reach the parser, so a damaged file is refused quietly.
static func _is_readable(path: String) -> bool:
	var text := Files.read_text(path)
	if not text.contains("[meta]") or not text.contains("schema="):
		return false
	var line_pattern := RegEx.create_from_string("^(\\[[a-z]+\\]|[a-z_]+=(true|false|-?[0-9.]+|\"[A-Za-z0-9_]*\"))$")
	for line: String in text.split("\n"):
		if line.strip_edges() != "" and line_pattern.search(line.strip_edges()) == null:
			return false
	return true


func _touch() -> void:
	_dirty = true
	_save_in = SAVE_DELAY


static func _defaults() -> Dictionary:
	var out := {}
	for key: String in SPEC:
		out[key] = SPEC[key]["default"]
	if OS.has_feature("android") or OS.has_feature("web"):
		out["fps_cap"] = 60
		out["particle_quality"] = "medium"
		out["graphics_quality"] = "medium"
	# Development runs open in a window. Exported builds start borderless.
	if not OS.has_feature("template"):
		out["window_mode"] = "windowed"
	return out


static func _sanitize(key: String, value: Variant) -> Variant:
	var info: Dictionary = SPEC[key]
	var fallback: Variant = info["default"]
	var number: bool = typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value))
	match str(info["type"]):
		"bool":
			return value if value is bool else fallback
		"float":
			return clampf(float(value), info["min"], info["max"]) if number else fallback
		"int":
			return clampi(int(value), info["min"], info["max"]) if number else fallback
	if fallback is int:
		return int(value) if number and (info["options"] as Array).has(int(value)) else fallback
	return str(value) if (value is String or value is StringName) and (info["options"] as Array).has(str(value)) else fallback
