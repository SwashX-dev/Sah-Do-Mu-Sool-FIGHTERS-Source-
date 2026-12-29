extends "res://Tests/coop/test_room.gd"
## Exercise the real App signal handlers and screens as a host. The guest
## and broker stay on this machine, using test_loop210's private route.
var app: Node
var host: Node
var guest: LocalNet
var other: Node
var preview_cfg := {}


func _initialize() -> void:
	create_timer(155).timeout.connect(func() -> void:
		print("FAIL App timeout")
		quit(1))
	await process_frame
	if not Files.is_temporary():
		quit(1)
		return
	app = root.get_node("App")
	store = root.get_node("Save")
	host = root.get_node("Net")
	guest = make("West")
	guest.match_starting.connect(func(cfg: Dictionary, _slot: int) -> void: preview_cfg = cfg)
	host.config = guest.config.duplicate(true)
	await _launch()
	host.leave_room()
	app._close_screen()
	app._set_backdrop(&"none")
	if is_instance_valid(other):
		other.queue_free()
	var director := root.get_node("AudioDirector")
	director.stop_music(0.01)
	await close_all()
	await create_timer(0.5).timeout
	app._host.queue_free()
	app.queue_free()
	director.queue_free()
	await create_timer(0.35).timeout
	print("RESULT ", "PASS" if fails == 0 else "FAIL")
	quit(int(fails > 0))


func _launch() -> void:
	await app.goto(&"coop", {"mode": "trials"})
	if not check(app.current == &"coop" and app.screen.first_focus().text == "Create Private Trial", "private trial through App"):
		return
	app.screen.first_focus().pressed.emit()
	var local := LocalRoute.new()
	local.bus = bus
	host._sig._add(local, "memory")
	if not check(await until(func() -> bool: return host.state == host.S.WAITING), "host creates a real room"):
		return
	guest.join_room(host.lobby.code)
	if not check(await until(func() -> bool: return guest.state == guest.S.LOBBY and app.screen._last_view == "room" and not app.screen._dirty, 36), "lobby shown to host after join"):
		return
	var ready := _button(app.screen, "Ready")
	if not check(ready != null and not ready.disabled, "ready available to confirmed pair"):
		return
	var balance: int = store.profile.coins
	ready.pressed.emit()
	guest.set_ready(true)
	if not check(await until(func() -> bool: return app.match_view != null and not app.is_blocked() and not app._wipe.visible and not preview_cfg.is_empty(), 48), "App launches agreed MatchView"):
		return
	var primary: Node = app.match_view
	check(primary.get_children().any(func(n: Node) -> bool:
		return n.get_script() == load("res://Scripts/coop/coop_hud.gd") and n.session == primary.session),
		"cooperative HUD attached to the active session")
	other = load("res://Scripts/match/match_view.tscn").instantiate()
	preview_cfg.local_slot = 1
	other.setup(preview_cfg, guest.create_session())
	root.add_child(other)
	for v: Node in [primary, other]:
		v.set_physics_process(false)
		var sim := Accelerated.new()
		sim.setup(v.cfg, v.sim.loadouts, v.sim.arena)
		sim.load_state(v.sim.save_state())
		v.sim = sim
		v.session._sim = sim
	for k in 1800:
		if is_instance_valid(primary) and not primary._done:
			primary._physics_process(1.0 / 60.0)
		if not other._done:
			other._physics_process(1.0 / 60.0)
			if other._done:
				guest.report_result(other._result)
		if guest.state == guest.S.RESULTS and host.state == host.S.RESULTS:
			break
		OS.delay_msec(1)
		if k % 8 == 0:
			await process_frame
	if not check(await until(func() -> bool: return app.current == &"coop" and is_instance_valid(app.screen) and app.screen._last_view == "results" and not app.is_blocked() and not app._wipe.visible, 16), "result handler returns the host to co-op"):
		return
	check(app.screen.result.get("won") == true and store.profile.coins - balance == 25000, "exact co-op payout, no ordinary PvP payout")
	check(_button(app.screen, "Rematch") != null, "party can rematch")
	app.screen.handle_back()
	check(await until(func() -> bool: return guest.state == guest.S.LOBBY and host.state == host.S.LOBBY and app.current == &"coop" and is_instance_valid(app.screen) and app.screen._last_view == "room" and not app.is_blocked() and not app._wipe.visible), "both players return to dojo together")


func _button(node: Node, caption: String) -> Button:
	for button: Node in node.find_children("*", "Button", true, false):
		if button.text == caption:
			return button as Button
	return null
