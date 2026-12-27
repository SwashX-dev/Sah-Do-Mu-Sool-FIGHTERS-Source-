extends SceneTree
## Windowed. The real route: App opens select, two CPU-ready fighters start a match, the HUD is photographed
## in the running match and the results screen opens after a forced finish.


func _initialize() -> void:
	create_timer(50.0).timeout.connect(func() -> void:
		print("FAIL timed out")
		quit(1))
	_run()


func _run() -> void:
	await process_frame
	root.mode = Window.MODE_WINDOWED
	root.borderless = true
	root.size = Vector2i(1920, 1080)
	root.position = Vector2i.ZERO
	var out := ProjectSettings.globalize_path("res://").path_join("../../shots/select").simplify_path()
	var app := root.get_node("/root/App")
	await app.call("goto", &"menu")
	await app.call("goto", &"select", {"mode": "solo", "slots": 2})
	await create_timer(1.0).timeout
	var s: Control = app.get("screen")
	print("PASS select opened by App" if app.get("current") == &"select" else "FAIL select")
	s.call("_command", 0, "accept")
	await create_timer(0.2).timeout
	s.call("_command", 1, "accept")
	await create_timer(1.1).timeout
	s.call("_start")
	await create_timer(7.5).timeout
	var view: Node = app.get("match_view")
	print("PASS match runs" if view != null else "FAIL no match")
	if view == null:
		quit(1)
		return
	print("PASS hud attached" if view.get("hud") != null else "FAIL no hud")
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out + "/match_hud.png")
	view.emit_signal("finished", {"mode": "solo", "winner": 0, "local_slot": 0, "duration_ticks": 3000, "reason": "stocks", "difficulty": "normal", "players": [
		{"name": "Player", "char": "noel", "rarity": "standard", "kos": 3, "falls": 0, "damage": 2210, "hits": 30, "max_combo": 5, "stocks": 3},
		{"name": "CPU", "char": "kyle", "rarity": "standard", "kos": 0, "falls": 3, "damage": 300, "hits": 6, "max_combo": 2, "stocks": 0}]})
	await create_timer(3.2).timeout
	print("PASS results opened with %d coins" % int((app.get("screen").get("award") as Dictionary).get("coins", 0)) if app.get("current") == &"results" else "FAIL results: %s" % app.get("current"))
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out + "/results_after_match.png")
	quit(0)
