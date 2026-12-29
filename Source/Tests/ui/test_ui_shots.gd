extends SceneTree
## Opens every screen in a window and saves screenshots. Run windowed:
##   Tools/gd.sh run -s res://Tests/ui/test_ui_shots.gd -- [--size=1920x1080] [--only=menu,title] [--part=1/3] [--no-art] [--scale=1.3]
## Output: <repo>/../shots/ui/<size>/<screen>.png. Checks clipped text, focus and off-screen controls.

const T_PATH := "res://UI/theme/ui_theme.gd"
const DEFAULT_SCREENS: Array[String] = ["title", "menu", "menu_collection", "menu_more", "online", "online_join", "online_private", "online_busy", "lobby_wait", "lobby", "lobby_rules", "stats", "settings_video", "settings_audio",
	"settings_controls", "settings_buttons", "settings_accessibility", "settings_online", "settings_game", "training", "credits", "name_prompt", "update_prompt", "update_progress", "confirm", "pause", "pause_training", "boot", "wipe_cover", "wipe_reveal",
	"select_fighters", "select_arena", "select_arena_page", "select_local", "battle", "battle_six", "battle_editor", "lobby_six", "shop", "shop_weapon", "shop_loadouts",
	"collection", "collection_moves", "collection_gear", "crates", "crates_confirm", "crates_reveal", "lounge", "lounge_blackjack", "lounge_roulette", "lounge_high_card", "lounge_rules",
	"tutorial", "settings_test", "results_two", "results_six"]
const ROSTER: Array[String] = ["noel", "kyle", "kaden", "gavin", "isaiah", "logan", "nolan", "mason", "owen", "jonathan"]

var _size := Vector2i(1920, 1080)
var _suffix := ""
var _only: PackedStringArray = []
var _failed := 0
var _hold_wipe := false
var _app: Node
var _out := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	# Drive the capture with the fixture alone. A connected controller must
	# not activate the focused button while a screenshot is settling.
	root.set_disable_input(true)
	await process_frame
	var text_scale := 1.0
	var part := Vector2i(1, 1) ## run every nth screen, so several windows can share the work
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--size="):
			var p := a.trim_prefix("--size=").split("x")
			_size = Vector2i(int(p[0]), int(p[1]))
		elif a.begins_with("--only="):
			_only = a.trim_prefix("--only=").split(",")
		elif a == "--no-art":
			# Pretends the painted artwork is missing, to check the drawn version.
			for f: String in ["title_bg", "menu_bg", "menu_fg", "vignette", "panel_ink", "knot", "coin"]:
				load(T_PATH)._textures["res://Assets/UI/%s.webp" % f] = null
			_suffix = "_no_art"
		elif a.begins_with("--part="):
			var q := a.trim_prefix("--part=").split("/")
			part = Vector2i(int(q[0]), int(q[1]))
		elif a.begins_with("--scale="):
			text_scale = float(a.trim_prefix("--scale="))
			_suffix = "" if is_equal_approx(text_scale, 1.0) else "_text%d" % roundi(text_scale * 100.0)
	_app = root.get_node("/root/App")
	_app.set_meta(&"hold_boot", true)
	var settings := root.get_node("/root/Settings")
	# Never write the player's own files from a test.
	settings.set_process(false)
	settings.get("_values")["ui_text_scale"] = text_scale
	var save := root.get_node("/root/Save")
	root.mode = Window.MODE_WINDOWED
	root.borderless = true
	root.position = Vector2i(0, 0)
	root.size = _size
	_out = ProjectSettings.globalize_path("res://").path_join("../../shots/ui/%dx%d%s" % [_size.x, _size.y, _suffix]).simplify_path()
	DirAccess.make_dir_recursive_absolute(_out)
	_fake_profile(save)
	var main := (load("res://UI/Main.tscn") as PackedScene).instantiate()
	var t0 := Time.get_ticks_msec()
	root.add_child(main)
	await _idle()
	print("first screen after %d ms" % (Time.get_ticks_msec() - t0))
	for i in DEFAULT_SCREENS.size():
		var s := DEFAULT_SCREENS[i]
		if i % part.y != part.x - 1:
			continue
		if not _only.is_empty() and not _only.has(s):
			continue
		t0 = Time.get_ticks_msec()
		await _open(s)
		await _idle()
		print("%s opened in %d ms" % [s, Time.get_ticks_msec() - t0])
		await _settle(0.45)
		await _shoot(s)
		_check(s)
		await _close()
	print("%s: ui shots in %s" % ["FAIL" if _failed > 0 else "PASS", _out])
	quit(1 if _failed > 0 else 0)


func _fake_profile(save: Node) -> void:
	var p: Dictionary = save.get("profile")
	p["username"] = "Tester"
	p["coins"] = 1240
	for id in ROSTER:
		save.call("grant", id, "standard")
	save.call("grant", "kyle", "epic")
	save.call("grant", "noel", "mythical")
	var stats: Dictionary = p["stats"]
	var c := {"matches": 48, "wins": 29, "losses": 17, "draws": 2, "kos": 121, "falls": 96, "damage": 14823, "hits": 2210, "max_combo": 11, "streak": 2, "best_streak": 6, "playtime_ticks": 60 * 60 * 214}
	stats["total"] = c.duplicate()
	stats["online"] = c.duplicate()
	stats["online"]["matches"] = 30
	stats["solo"] = c.duplicate()
	stats["solo"]["matches"] = 18
	stats["chars"] = {"kyle": c.duplicate(), "noel": c.duplicate(), "kaden": c.duplicate()}
	stats["difficulty_wins"] = {"easy": 4, "normal": 6, "hard": 1}


func _six() -> Array:
	var list: Array = []
	for i in 6:
		list.append({"slot": i, "name": ["Tester", "Opponent_16_char", "CPU 3", "CPU 4", "Wide Name W", "CPU 6"][i], "char": ROSTER[i + 4], "rarity": ["standard", "epic", "rare", "cursed", "mythical", "legendary"][i],
			"kind": "human" if i in [0, 1, 4] else "cpu", "difficulty": "hard", "team": 1 + i % 2, "ready": i != 1, "connected": true, "local_slot": i})
	return list


func _result(count: int) -> Dictionary:
	var list: Array = []
	for i in count:
		var p: Dictionary = _six()[i]
		p.merge({"kos": 5 - i, "falls": i, "damage": 412 - 47 * i, "hits": 88 - 9 * i, "max_combo": 9 - i, "stocks": maxi(0, 2 - i), "damage_taken": 180 + 31 * i,
			"damage_avoided": 96 - 11 * i, "combos": 14 - 2 * i, "ult_uses": 3 - i / 2, "pickups": i}, true)
		if count == 2:
			p["team"] = 0
		list.append(p)
	return {"mode": "solo" if count == 2 else "local", "winner": 0, "winner_team": 0 if count == 2 else 1, "local_slot": 0, "duration_ticks": 9120, "reason": "stocks", "difficulty": "hard", "players": list}


func _lobby(full: bool, six: bool = false) -> void:
	var net := root.get_node("/root/Net")
	var players: Array = [{"slot": 0, "name": "Tester", "char": "noel", "rarity": "standard", "ready": false, "connected": true}]
	if full:
		players[0]["ready"] = true
		players.append({"slot": 1, "name": "Opponent_16_char", "char": "kaden", "rarity": "epic", "ready": false, "connected": true})
	if six:
		players = _six()
	net.set("lobby", {"code": "K7MX42", "host_slot": 0, "settings": {"stocks": 3, "time": 420, "arena": "dojo", "balanced": false}, "players": players})
	net.set("_host", true)
	net.set("state", net.get("S").LOBBY if full else net.get("S").WAITING)


func _open(s: String) -> void:
	var updater := root.get_node("/root/Updater")
	var parts := s.split("_")
	match parts[0]:
		"menu":
			await _app.goto(&"menu")
			var menu: Control = _app.screen
			var page: int = {"menu": 0, "menu_collection": 2, "menu_more": 5}[s]
			menu._categories[page].grab_focus()
			if page != 0:
				menu._open_page(page)
		"settings":
			await _app.goto(&"settings", {"tab": parts[1] if s != "settings_test" else "controls"})
			if s == "settings_test":
				_app.get("screen").set("_testing", true)
				_app.get("screen").call("_show", 2)
		"select":
			await _app.goto(&"select", {"mode": "local" if s == "select_local" else "solo", "slots": 2})
			var sel: Control = _app.get("screen")
			if s == "select_local":
				sel.call("_join", "kb1")
				sel.call("_join", "pad0")
			elif s != "select_fighters":
				for i in 2:
					sel.call("_point", i, sel.get("_roster").ids.find(["kyle", "isaiah"][i]))
					for step in 2:
						if int(sel.get("players")[i]["state"]) < 3:
							sel.call("_command", i, "accept")
				await create_timer(1.0).timeout
				if not is_instance_valid(sel) or _app.get("screen") != sel or int(sel.get("step")) != 1:
					_fail(s, "selection did not reach the arena picker")
					return
				if s == "select_arena_page":
					for i in 2:
						sel.get("_setup").call("command", "page_next")
		"battle":
			var cfg := {"players": _six(), "arena": "palace", "stocks": 3, "time": 420}
			await _app.goto(&"battle", {"config": cfg} if s != "battle" else {})
			if s == "battle_editor":
				_app.get("screen").call("_edit_slot", 2)
		"shop":
			await _app.goto(&"shop", {"char": "kyle", "category": "weapon" if s == "shop_weapon" else "outfit"})
			if s == "shop_loadouts":
				_app.get("screen").call("_show_loadouts")
		"collection":
			await _app.goto(&"collection", {"char": "kyle"})
			if s != "collection":
				_app.get("screen").get("_tabs").call("select", 1 if s == "collection_moves" else 3)
		"crates":
			await _app.goto(&"crates")
			var box: Control = _app.get("screen")
			if s == "crates_confirm":
				box.call("open_crate")
			elif s == "crates_reveal":
				box.get("_idle_box").visible = false
				box.set("_result", {"char": "jonathan", "rarity": "transcendent", "duplicate": false, "refund": 0})
				box.call("_show_reveal", "transcendent", false)
				await _settle(0.8)
		"lounge":
			await _app.goto(&"lounge")
			var room: Control = _app.get("screen")
			if s != "lounge":
				room.call("_select_setup_game", "high_card" if s == "lounge_high_card" else ("roulette" if s == "lounge_roulette" else "blackjack"))
				if s == "lounge_rules":
					room.call("_show_rules")
				else:
					room.call("_start_solo")
					await _settle(0.3)
					room.call("_send", {"action": "ready", "amount": 100, "choice": "red", "confirm": true})
					await _settle(0.3)
					room.call("_send", {"action": "deal"})
					await _settle(2.6)
		"results":
			await _app.goto(&"results", {"result": _result(6 if s == "results_six" else 2), "award": {"coins": 300, "base": 100, "daily_bonus": 200, "won": true, "paid": true, "reason": "win", "balance": 1750}, "cfg": {"mode": "solo"}, "online": false})
			await _settle(2.0)
			if _app.get("current") != &"results":
				_fail(s, "left the results screen during capture")
		"online":
			await _app.goto(&"online", {"code": "K7M"} if s == "online_join" else {})
			var scr: Control = _app.get("screen")
			if s == "online_join":
				scr.get("_list").get_child(1).grab_focus()
				scr.get("_code").grab_focus()
			elif s == "online_private":
				scr.get("_list").get_child(2).grab_focus()
			elif s == "online_busy":
				scr.call("_start_busy", "Joining room K7MX42")
		"lobby":
			_lobby(s != "lobby_wait", s == "lobby_six")
			await _app.goto(&"lobby")
			if s == "lobby":
				(_app.get("screen").get("_cards")[1]).call("set_ping", 42, 3)
			elif s == "lobby_rules":
				_app.get("screen").call("_open_rules")
		"name":
			await _app.goto(&"title")
			load("res://UI/widgets/name_prompt.gd").open(true)
		"update":
			await _app.goto(&"menu")
			updater.set("latest", {"version": "1.2.0", "size": 88080384, "minimum_version": "1.1.1"})
			updater.set("state", updater.get("S").AVAILABLE if s == "update_prompt" else updater.get("S").DOWNLOADING)
			load("res://UI/widgets/update_prompt.gd").open()
			if s == "update_progress":
				updater.progress.emit(31457280, 88080384)
		"confirm":
			await _app.goto(&"menu")
			_app.confirm("Exit the game?", "Your progress is saved.", "Exit", "Stay")
			_app.toast("Room code copied.")
			_app.toast("Could not check for updates.", &"error")
		"pause":
			await _app.goto(&"menu")
			var stand_in := Control.new()
			root.add_child(stand_in)
			_app.set("match_view", stand_in)
			_app.set("match_cfg", {"mode": "training" if s == "pause_training" else "solo"})
			_app.get("screen").visible = false
			_app.call("open_pause")
			if s == "pause_training":
				_app.get("_pause").call("_open_training")
		"wipe":
			await _app.goto(&"menu")
			var wipe: ColorRect = _app.get("_wipe")
			wipe.visible = true
			(wipe.material as ShaderMaterial).set_shader_parameter(&"cover", 0.55 if s == "wipe_cover" else 1.0)
			(wipe.material as ShaderMaterial).set_shader_parameter(&"reveal", 0.0 if s == "wipe_cover" else 0.5)
			_hold_wipe = true
		_:
			await _app.goto(StringName(s))


func _close() -> void:
	if _hold_wipe:
		_hold_wipe = false
		(_app.get("_wipe") as Control).visible = false
	var current: Control = _app.get("screen")
	if current != null and current.get("_service") is Node:
		current.call("_return_to_setup")
	var modals: Array = _app.get("_modals")
	while not modals.is_empty():
		var m: Control = modals[-1]
		m.emit_signal(&"answered", false)
		_app.call("close_modal", m)
		await process_frame
	if _app.get("_pause") != null:
		_app.call("close_pause")
		var v: Node = _app.get("match_view")
		_app.set("match_view", null)
		v.queue_free()
	for t in _app.get("_toasts").get_children():
		t.free()
	root.get_node("/root/Net").set("state", 0)
	root.get_node("/root/Net").set("lobby", {})
	root.get_node("/root/Net").set("_host", false)
	root.get_node("/root/Updater").set("state", 0)
	root.get_node("/root/Updater").set("latest", {})
	await process_frame


func _idle() -> void:
	await process_frame
	while bool(_app.get("_busy")) or not _hold_wipe and (_app.get("_wipe") as Control).visible:
		await process_frame


func _settle(seconds: float) -> void:
	await create_timer(seconds, true, false, true).timeout


func _shoot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img == null or img.is_empty():
		_fail(name, "no image, run this with a window")
		return
	# A screen that is one flat colour did not render.
	var small := img.duplicate() as Image
	small.resize(64, 36, Image.INTERPOLATE_BILINEAR)
	var low := 1.0
	var high := 0.0
	for y in 36:
		for x in 64:
			var v := small.get_pixel(x, y).v
			low = minf(low, v)
			high = maxf(high, v)
	if high - low < 0.1:
		_fail(name, "the screen is blank")
	img.save_png(_out.path_join(name + ".png"))
	print("shot %s %s" % [name, img.get_size()])


func _fail(where: String, what: String) -> void:
	_failed += 1
	print("FAIL %s: %s" % [where, what])


func _check(name: String) -> void:
	var view := root.get_visible_rect()
	var top: Node = _app.get("_modals")[-1] if not (_app.get("_modals") as Array).is_empty() else (_app.get("_pause") if _app.get("_pause") != null else _app.get("screen"))
	_walk(name, top, view, false)
	var f := root.gui_get_focus_owner()
	# Character select draws a focus of its own for every player.
	if not (name in ["title", "boot"] or name.begins_with("select_")) and f == null:
		_fail(name, "nothing has focus")
	elif f != null and not top.is_ancestor_of(f):
		_fail(name, "focus is outside the top layer: %s" % f)


func _walk(where: String, n: Node, view: Rect2, in_scroll: bool) -> void:
	if n is Control:
		var c := n as Control
		if not c.is_visible_in_tree():
			return
		var r := c.get_global_rect()
		var is_text := (c is Label and (c as Label).text != "") or c is Button
		if is_text and r.size.x > 0:
			if r.position.x < -1 or r.end.x > view.size.x + 1 or (not in_scroll and (r.position.y < -1 or r.end.y > view.size.y + 1)):
				_fail(where, "off screen: '%s' %s" % [str(c.get("text")), r])
			# Text outside scroll areas must stay above the line over the key prompts.
			var bar: Variant = _app.get("screen").get("prompts") if _app.get("screen") != null else null
			if c is Label and not in_scroll and bar is Control and _app.get("screen").is_ancestor_of(c) and not (bar as Control).is_ancestor_of(c) and r.end.y > view.size.y - 92.0:
				_fail(where, "runs into the prompt bar: '%s' ends at %d" % [(c as Label).text.left(40), r.end.y])
			if c is Label and (c as Label).autowrap_mode == TextServer.AUTOWRAP_OFF:
				var l := c as Label
				var need := l.get_theme_font(&"font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size(&"font_size")).x
				if l.clip_text and need > r.size.x + 1:
					_fail(where, "clipped: '%s' needs %d has %d" % [l.text, need, r.size.x])
	for ch in n.get_children():
		_walk(where, ch, view, in_scroll or n is ScrollContainer)
