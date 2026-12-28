extends SceneTree
## Run only via the isolated scratch qa111.py harness. Optional arguments name the parts to run:
## kit stars roster rules custom local online collection
## The checks use screens that need the autoloads, so they are loaded after the first frame.


func _initialize() -> void:
	create_timer(150.0).timeout.connect(func() -> void:
		push_error("SELECT 2.0 timed out")
		quit(1))
	_start.call_deferred()


func _start() -> void:
	await process_frame
	var checks: RefCounted = (load("res://Tests/ui_select/roster200_checks.gd") as GDScript).new()
	checks.set("tree", self)
	await checks.call("run", OS.get_cmdline_user_args())
