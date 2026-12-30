extends Control
## Boot scene. Hands the window to the router.

func _ready() -> void:
	App.attach(self)
	if OS.has_feature("web"):
		App.screen_changed.connect(_web_started)
	Save.save_conflict.connect(_warn_conflict, CONNECT_DEFERRED)
	if Save.load_status in ["unsupported", "migration_failed", "recovery_failed"]:
		App.screen_changed.connect(_warn_profile)
	else:
		var synced := preload("res://Scripts/meta/achievements.gd").sync()
		if not synced.saved:
			App.toast.call_deferred("Achievement rewards could not be saved. Open Achievements to retry.", &"error")
	# The Web launcher already downloaded, verified and loaded the pack.
	# Opening a second loading screen would render a hidden transition and
	# upload menu textures before the first visible frame on Safari.
	if OS.has_feature("web"):
		var welcome := preload("res://UI/Screens/dedication.gd")
		# Give WebKit a separate frame to create the canvas pipeline. If
		# shader linking and all the welcome screen draws land together,
		# slow GPUs can lose their context during the next shader query.
		var surface := ColorRect.new()
		surface.color = Color("0b0809")
		surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(surface)
		await RenderingServer.frame_post_draw
		await get_tree().process_frame
		surface.queue_free()
		App.goto(&"dedication" if welcome.first_visit() else &"title")
	else:
		App.goto(&"boot")


func _web_started(id: StringName) -> void:
	if id not in [&"title", &"dedication"]:
		return
	App.screen_changed.disconnect(_web_started)
	await get_tree().process_frame
	JavaScriptBridge.eval("window.sdmsReady?.()", true)
	if not OS.is_userfs_persistent():
		App.toast("Browser storage is unavailable. Progress may be lost when you close the game.", &"error")


func _warn_profile(id: StringName) -> void:
	if id != &"title" and id != &"menu":
		return
	App.screen_changed.disconnect(_warn_profile)
	match Save.load_status:
		"unsupported":
			App.alert.call_deferred("Newer profile", "A newer version of the game saved this profile. Progress will not save in this version. Update the game before playing.")
		"migration_failed", "recovery_failed":
			App.alert.call_deferred("Profile backup failed", "The game could not safely back up your profile. Progress may not save. Check free disk space and folder permissions, then reopen the game.")


func _warn_conflict() -> void:
	App.alert("Profile changed", "Another copy of the game saved this profile. This window can no longer save. Close it and reopen the game to load your latest progress.")
