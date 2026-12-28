extends SceneTree
## For the integration renderer. Synthetic release, disposable profile, no network.

const Founders := preload("res://Scripts/meta/founders.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
var directory := ""
var failed := false


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	await process_frame
	var args := OS.get_cmdline_user_args()
	if not Files.is_temporary() or DisplayServer.get_name() == "headless" or args.is_empty():
		quit(1)
		return
	directory = args[0]
	DirAccess.make_dir_recursive_absolute(directory)
	Founders.test_response = [0, 200, PackedStringArray(["Date: Tue, 29 Dec 2026 12:34:56 GMT"]),
		'{"tag_name":"v2.1.0","published_at":"2026-12-28T18:23:47Z","draft":false,"prerelease":false}'.to_utf8_buffer()]
	var app := root.get_node("App")
	await app.goto(&"events")
	await create_timer(0.3).timeout
	await _snap("active")
	app.screen._action.pressed.emit()
	await create_timer(0.65).timeout
	await _snap("claim")
	await create_timer(1.8).timeout
	await _snap("owned")
	quit(1 if failed or not Founders.status().claimed else 0)


func _snap(id: String) -> void:
	await RenderingServer.frame_post_draw
	if root.get_texture().get_image().save_png(directory.path_join("events_" + id + ".png")) != OK:
		failed = true
