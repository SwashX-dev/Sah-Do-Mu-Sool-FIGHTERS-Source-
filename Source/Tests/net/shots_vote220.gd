extends "res://Tests/net/test_vote_ui220.gd"
## Pictures of the arena vote for a review, not a test. Needs a renderer: run without --headless on a hidden desktop.
## Options: out=<folder>. Without a renderer it goes through the same steps and saves nothing.

const NAMES := ["Mika", "Theo", "Sana"]
const FIGHTERS := ["kaden", "gavin", "owen"]


func _initialize() -> void:
	var out := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("out="):
			out = arg.trim_prefix("out=")
	await process_frame
	app = root.get_node("App")
	net = root.get_node("Net")
	save = root.get_node("Save")
	settings = root.get_node("Settings")
	content = root.get_node("Content")
	if not load("res://Scripts/meta/user_files.gd").is_temporary():
		quit(1)
		return
	app.set_meta(&"hold_boot", true)
	app._ensure()
	net.match_starting.disconnect(app._on_match_starting)
	net.config.signaling_url = ""
	net.config.mqtt_brokers = []
	for id: String in ["temple", "seoul", "lotus"]:
		Book.toggle_favorite(save, id)
	var group := await hosted(3)
	for i in 3:
		group[i + 1].set_loadout(FIGHTERS[i], "standard")
		net.lobby.players[i + 1].name = NAMES[i]
	await settle(group)
	await shot(out, "vote_lobby")
	app.screen._open_rules()
	await idle(20)
	app.screen._rules_form._rows.arena_mode.grab_focus()
	await shot(out, "vote_rules")
	app._close_room_dialogs()
	await voting(group)
	await until(func() -> bool: return not app.screen._grid.is_processing(), 20.0)
	net.cast_arena_vote("dojo", false)
	group[1].cast_arena_vote("temple", true)
	group[2].cast_arena_vote("dojo", true)
	await shot(out, "vote_open")
	app.screen._grid.set_filter("show", "new")
	await shot(out, "vote_filtered")
	group[3].cast_arena_vote("temple", true)
	net.cast_arena_vote("dojo", true)
	await until(func() -> bool: return app.screen._reveal != null, 5.0)
	await create_timer(0.55).timeout
	await shot(out, "vote_draw", 1)
	await until(func() -> bool: return app.screen._reveal.landed(), 5.0)
	await create_timer(0.7).timeout
	await shot(out, "vote_winner", 1)
	await leave_all()
	group = await hosted(1, {"arena_count": 3})
	await voting(group)
	await until(func() -> bool: return not app.screen._grid.is_processing(), 20.0)
	await shot(out, "vote_three")
	await leave_all()
	app._close_screen()
	root.get_node("AudioDirector").stop_music(0.01)
	await create_timer(0.3).timeout
	print("RESULT PASS")
	quit()


func shot(out: String, title: String, frames: int = 40) -> void:
	await idle(frames)
	if DisplayServer.get_name() == "headless" or out == "":
		print("INFO %s on %s, nothing to save" % [title, app.current])
		return
	await RenderingServer.frame_post_draw
	print("INFO %s %s" % [title, error_string(root.get_texture().get_image().save_png(out.path_join(title + ".png")))])
