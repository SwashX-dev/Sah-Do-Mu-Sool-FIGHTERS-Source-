extends Node
## Loaded from a temporary override only on hosted macOS software renderers.
## The regular packaged startup test drives every transition and simulation tick.
var seen := {}
var current := ""
var age := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Release exports may ignore the editor's --disable-render-loop switch.
	# Drive the renderer here and leave physics and UI processing untouched.
	RenderingServer.render_loop_enabled = false
	var window := get_window()
	window.mode = Window.MODE_WINDOWED
	window.min_size = Vector2i(480, 270)
	window.size = Vector2i(960, 540)
	print("MAC sampling active ", not RenderingServer.render_loop_enabled)


func _process(_dt: float) -> void:
	var app := get_node_or_null("/root/App")
	if app == null or not OS.get_cmdline_user_args().has("--smoke-test"):
		return
	var key := str(app.current)
	var view: Node = app.match_view
	if is_instance_valid(view):
		if view.sim == null or view.sim.S.is_empty() or view.sim.S[0] < 181:
			return
		key = "fight%d" % view.fighters.size()
	if key == "" or seen.has(key):
		return
	if key != current:
		current = key
		age = 0
	age += 1
	if app.is_blocked() or (is_instance_valid(app._wipe) and app._wipe.visible):
		age = 0
		return
	if age < (1 if is_instance_valid(view) else 3):
		return
	RenderingServer.force_draw(true, 1.0 / 60.0)
	var img := get_viewport().get_texture().get_image()
	if img == null or img.is_empty() or not key.is_valid_identifier():
		return
	var path := OS.get_environment("SDMS_FRAME_DIR").path_join(key + ".png")
	if img.save_png(path) == OK:
		seen[key] = true
		print("MAC FRAME ", key, " ", img.get_size())
