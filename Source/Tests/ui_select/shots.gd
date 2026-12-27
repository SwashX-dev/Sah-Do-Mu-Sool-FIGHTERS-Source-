extends SceneTree
## Windowed. Opens the screens in several states and saves pictures to <repo>/../shots/select/.
## Tools/gd.sh run -s res://Tests/ui_select/shots.gd -- [filter] [WxH] [text=1.4] [calm]
## Runs with a throwaway profile (see Scripts/meta/user_files.gd), so the player's save is never touched.

const Fixtures = preload("res://Tests/ui_select/fixtures.gd")

var out := ""
var only := ""
var suffix := ""
var saved := 0
var scale_to := 1.0
var host: Control
var calm := false


func _initialize() -> void:
	_run()


func n(id: String) -> Node:
	return root.get_node("/root/" + id)


func _run() -> void:
	var view := Vector2i(1920, 1080)
	for a in OS.get_cmdline_user_args():
		if a.contains("x") and a.split("x")[0].is_valid_int():
			view = Vector2i(int(a.split("x")[0]), int(a.split("x")[1]))
			suffix = "_" + a
		elif a.begins_with("text="):
			scale_to = float(a.trim_prefix("text="))
			suffix += "_" + a.replace("=", "")
		elif a == "calm":
			calm = true
			suffix += "_calm"
		else:
			only = a
	create_timer(75.0).timeout.connect(func() -> void:
		print("FAIL timed out")
		quit(1))
	await process_frame
	root.mode = Window.MODE_WINDOWED
	root.borderless = true
	root.size = view
	root.position = Vector2i.ZERO
	out = ProjectSettings.globalize_path("res://").path_join("../../shots/select").simplify_path()
	DirAccess.make_dir_recursive_absolute(out)
	Fixtures.fill(n("Content"))
	_profile()
	n("Settings").call("set_value", "ui_text_scale", scale_to)
	n("Settings").call("set_value", "reduce_motion", calm)
	n("Settings").call("set_value", "reduce_flashing", calm)
	var script: GDScript = load("res://Tests/ui_select/scenarios.gd")
	host = Control.new()
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(host)
	await script.new().run(self)
	print("%s shots saved: %d in %s" % ["PASS" if saved > 0 else "FAIL", saved, out])
	quit(0 if saved > 0 else 1)


func _profile() -> void:
	var save := n("Save")
	for item: Array in [["noel", "standard"], ["noel", "rare"], ["noel", "mythical"], ["kyle", "standard"], ["kyle", "epic"], ["kyle", "cursed"]]:
		save.call("grant", item[0], item[1])
	for id: String in ["gavin", "isaiah", "logan"]:
		save.call("grant", id, "standard")
	save.get("profile")["coins"] = 1450
	save.get("profile")["username"] = "Player0042"


func wants(id: String) -> bool:
	return only == "" or id.begins_with(only)


func open(id: String, args: Dictionary) -> Control:
	for c in host.get_children():
		if c.has_method("leave"):
			c.call("leave")
		host.remove_child(c)
		c.queue_free()
	var s := (load("res://UI/Screens/%s.tscn" % id) as PackedScene).instantiate() as Control
	s.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(s)
	s.call("enter", args)
	await process_frame
	return s


func wait(t: float) -> void:
	await create_timer(t).timeout


func shot(id: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/%s%s.png" % [out, id, suffix])
	saved += 1
