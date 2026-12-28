extends SceneTree
## One complete copy of the game for test_app_online.gd: real menus, lobby, match view, HUD and results, driven by key events.
## Options after "--": role=host|guest dir=<folder> end=leave|crash|host_leave|host_crash shots=<folder, needs a window>

const Brain := preload("res://Scripts/ai/ai_brain.gd")
const C := preload("res://Scripts/sim/sim_const.gd")

var opt := {"role": "host", "dir": "", "end": "leave", "shots": "", "server": ""}
var out := {"steps": [], "failed": "", "results": []}
var app: Node
var net: Node
var brain: RefCounted


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if opt.has(a.get_slice("=", 0)):
			opt[a.get_slice("=", 0)] = a.substr(a.find("=") + 1)
	create_timer(170.0).timeout.connect(func() -> void: _fail("time limit"))
	_run()


func _fail(why: String) -> void:
	if out.failed == "":
		out.failed = "%s (screen %s, net state %s)" % [why, app.get("current") if app else "", net.get("state") if net else ""]
	_finish()


func _finish() -> void:
	_write("json", JSON.stringify(out))
	quit(0 if out.failed == "" else 1)


func _write(ext: String, text: String) -> void:
	var path: String = str(opt.dir).path_join("%s.%s" % [opt.role, ext])
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	f.store_string(text)
	f.close()
	DirAccess.rename_absolute(path + ".tmp", path)


func key(code: Key, typed := 0) -> void:
	for down: bool in [true, false]:
		hold(code, down, typed if down else 0)
	Input.flush_buffered_events()
	await process_frame
	await process_frame


func hold(code: Key, down: bool, typed := 0) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.unicode = typed
	e.pressed = down
	Input.parse_input_event(e)


func until(cond: Callable, seconds: float, what: String) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while not cond.call():
		if Time.get_ticks_msec() > end:
			_fail("waited too long for: " + what)
			return false
		await process_frame
	out.steps.append(what)
	return true


func wait(seconds: float) -> void:
	await create_timer(seconds).timeout


func shot(label: String) -> void:
	if opt.shots == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("%s/online_%s_%s.png" % [opt.shots, opt.role, label])


func on(screen: StringName) -> Callable:
	return func() -> bool: return app.get("current") == screen and not app.get("_busy")


## Moves the focus to the menu entry with this text and presses Enter.
func press(text: String) -> void:
	for n: Node in (app.get("screen") as Node).find_children("*", "BaseButton", true, false):
		var b := n as BaseButton
		var label: String = str(b.get_meta(&"label")) if b.has_meta(&"label") else str(b.get("text"))
		if b.is_visible_in_tree() and not b.disabled and label.to_lower() == text.to_lower():
			b.grab_focus()
			await key(KEY_ENTER)
			return
	_fail("no button called " + text)


func _run() -> void:
	await process_frame
	app = root.get_node("/root/App")
	net = root.get_node("/root/Net")
	if opt.server != "":
		net.config.signaling_url = opt.server
		net.config.mqtt_brokers = []
	if DisplayServer.get_name() != "headless":
		root.mode = Window.MODE_WINDOWED
		root.size = Vector2i(1280, 720)
		root.position = Vector2i(40, 60) if opt.role == "host" else Vector2i(600, 300)
	var save := root.get_node("/root/Save")
	save.call("set_username", "Alpha" if opt.role == "host" else "Bravo")
	for id: String in ["kyle", "kaden"]:
		save.call("grant", id, "standard")
	save.call("equip", "kyle" if opt.role == "host" else "noel", "standard")
	net.connect("result_checked", func(agreed: bool, _d: Dictionary) -> void: out["agreed"] = agreed)
	net.connect("room_error", func(kind: String, text: String) -> void: out["error"] = "%s: %s" % [kind, text])
	await app.call("goto", &"menu")
	await app.call("goto", &"online")
	if opt.role == "host":
		await press("Create room")
		if not await until(func() -> bool: return app.get("current") == &"lobby" and str(net.get("lobby").get("code", "")) != "", 30.0, "room opened"):
			return
		_write("code", net.get("lobby").code)
	else:
		await press("Join Room")
		var code := FileAccess.get_file_as_string(str(opt.dir).path_join("host.code"))
		for ch in code:
			await key(OS.find_keycode_from_string(ch), ch.unicode_at(0))
		await key(KEY_ENTER)
	if not await until(func() -> bool: return on(&"lobby").call() and net.get("lobby").players.size() == 2, 60.0, "both players in the lobby"):
		return
	if opt.role == "host":
		net.call("set_match_settings", {"stocks": 1, "time": 120, "arena": "temple"})
		await wait(0.5)
		await shot("lobby")
		if not await until(func() -> bool: return bool(net.get("lobby").players[1].ready), 30.0, "guest is ready"):
			return
		out["seen_peer"] = [net.get("lobby").players[1].name, net.get("lobby").players[1].char]
		await press("Ready")
	else:
		await wait(0.6)
		await press("Change Character")
		if not await until(on(&"select"), 10.0, "online character select"):
			return
		await wait(0.4)
		var s: Control = app.get("screen")
		for i in 6:
			if s.get("players")[1]["char"] == "kaden":
				break
			await key(KEY_RIGHT)
		await shot("select")
		await key(KEY_ENTER)
		out["seen_peer"] = [net.get("lobby").players[0].name, net.get("lobby").players[0].char]
	if not await _play(1, false):
		return
	# Both ask for a rematch on the results screen.
	await wait(1.2)
	await shot("results")
	await press("Rematch")
	if not await _play(2, true):
		return
	var leaver := "host" if opt.end.begins_with("host_") else "guest"
	if opt.role == leaver:
		if opt.end.ends_with("crash"):
			_write("json", JSON.stringify(out))
			OS.kill(OS.get_process_id())
			return
		app.call("quit_match")
		if not await until(on(&"online"), 10.0, "left the match"):
			return
		out["coins_after"] = root.get_node("/root/Economy").call("coins")
		_finish()
		return
	if not await until(on(&"results"), 45.0, "the match ended after the %s was gone" % leaver):
		return
	out.results.append(app.get("screen").get("result"))
	await wait(1.0)
	await shot("results_left")
	if opt.role == "guest":
		if opt.end == "host_crash":
			# A failed reconnect must not time out a second time while looking at the results.
			await wait(6.0)
		if out.has("error"):
			_fail(out.error)
			return
		await press("Play Online")
		if await until(on(&"online"), 10.0, "guest is back on Play Online because the room closed"):
			_finish()
		return
	await press("Back to lobby")
	if await until(func() -> bool: return on(&"lobby").call() and net.get("lobby").players.size() == 1, 10.0, "host is back in the lobby alone"):
		_finish()


## Plays one match. The first two seconds use real key presses, then the computer brain plays the local fighter.
func _play(round_no: int, partly: bool) -> bool:
	if not await until(func() -> bool: return on(&"match").call() and app.get("match_view") != null, 30.0, "match %d started" % round_no):
		return false
	var view: Node = app.get("match_view")
	var slot: int = net.call("local_slot")
	var base := C.H.SIZE + slot * C.F.SIZE
	if not await until(func() -> bool: return int(view.get("sim").S[C.H.PHASE]) == C.Ph.FIGHT, 25.0, "match %d countdown over" % round_no):
		return false
	if round_no == 1:
		var x0: int = view.get("sim").S[base + C.F.X]
		var dir := KEY_D if slot == 0 else KEY_A
		hold(dir, true)
		await wait(0.7)
		hold(dir, false)
		out["moved"] = (int(view.get("sim").S[base + C.F.X]) - x0) / 256.0
	brain = Brain.new()
	brain.call("setup", slot, "hard", 77 + slot)
	view.set("input_override", func(_tick: int, sim: RefCounted) -> PackedInt32Array:
		var bits := PackedInt32Array([0, 0])
		bits[slot] = int(brain.call("think", sim))
		return bits)
	await wait(5.0)
	await shot("match%d" % round_no)
	var status: Dictionary = view.call("net_status")
	out["status%d" % round_no] = status
	if partly:
		return true
	if not await until(on(&"results"), 150.0, "match %d finished" % round_no):
		return false
	out.results.append(app.get("screen").get("result"))
	out["award"] = app.get("screen").get("award")
	return true
