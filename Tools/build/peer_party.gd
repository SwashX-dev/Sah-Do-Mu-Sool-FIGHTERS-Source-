extends SceneTree
## Two isolated clients meet by room code, make friends, then join a new
## co-op session through an invitation. Only the first code is shared.
const C = preload("res://Scripts/sim/sim_const.gd")
const Sim = preload("res://Scripts/sim/match_sim.gd")
var net: Node
var app: Node
var friends: Node
var cfg := {}
var host := false


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 4 or not str(ProjectSettings.get_setting("application/config/custom_user_dir_name")).begins_with("QA_"):
		quit(2)
		return
	await process_frame
	net = root.get_node("Net")
	app = root.get_node("App")
	friends = root.get_node("Friends")
	host = args[0] == "host"
	await app.goto(&"menu")
	var ok := await play(args[1], args[2])
	net.leave_room()
	root.get_node("AudioDirector").stop_music(0)
	await create_timer(0.7).timeout
	print("PASS paired trial" if ok else "FAIL paired trial")
	quit(0 if ok else 1)


func until(label: String, condition: Callable) -> bool:
	var end := Time.get_ticks_msec() + 40000
	while Time.get_ticks_msec() < end:
		if condition.call():
			print("PASS ", label)
			return true
		await process_frame
	print("FAIL ", label, " net state ", net.state)
	return false


func play(code: String, tag: String) -> bool:
	if not await until("identity", func(): return friends.friend_code() != ""):
		return false
	# Headless startup disables public discovery. Only this dedicated CI
	# client, in a fresh test directory, opts in to the real broker routes.
	if OS.get_environment("GITHUB_ACTIONS") == "true" and str(ProjectSettings.get_setting("application/config/custom_user_dir_name")).begins_with("QA_party_"):
		friends._cfg = net.config
	friends.set_option("enabled", true)
	if not await until("presence transport", friends.is_online):
		return false
	net.player_name = ("Alpha" if host else "Bravo") + tag
	if host:
		net.create_room({"code": code})
	else:
		net.join_room(code)
	if not await until("party", func(): return net.state == net.S.LOBBY and friends.party.size() == 1):
		return false
	var peer: String = friends.party.keys()[0]
	if friends.party[peer].name != ("Bravo" if host else "Alpha") + tag:
		print("FAIL unexpected party member")
		return false
	if host:
		if friends.request(peer) != "":
			return false
	else:
		if not await until("request delivery", func(): return friends.entries("incoming").has(peer)):
			return false
		if friends.accept(peer) != "":
			return false
	if not await until("mutual friendship", func(): return friends.entries("friends").has(peer) and friends.live.has(peer)):
		return false
	# Allow the last presence reply to arrive before leaving the original room.
	await create_timer(2.0 if host else 1.0).timeout
	net.leave_room()
	await app.goto(&"menu")
	if host:
		if not net.host_coop({"mode":"trials"}):
			return false
		if not await until("invitable", friends.can_offer):
			return false
		await app.goto(&"coop", {"room":true})
		if friends.invite(peer) != "":
			return false
	else:
		if not await until("invited to Trials", func(): return friends.invites.has(peer) and friends.invites[peer].mode == "trials"):
			return false
		if friends.join(peer) != "":
			return false
	if not await until("seated via invitation", func():
		return net.state == net.S.LOBBY and net.is_coop() and net.lobby.players.size() == 2 and app.current == &"coop" and not app.is_blocked()):
		return false
	if net.room_info().mode != "trials" or net.lobby.code == code or net.invite_slots() != 0:
		return false
	# Drive the actual network session without also starting a rendered match.
	for hook: Dictionary in net.get_signal_connection_list("match_starting"):
		if hook.callable.get_object() == app:
			net.disconnect("match_starting", hook.callable)
	net.match_starting.connect(func(config: Dictionary, _slot: int): cfg = config)
	net.set_loadout("isaiah" if host else "logan", "standard")
	if not await until("loadouts", func(): return net.lobby.players[0].char == "isaiah" and net.lobby.players[1].char == "logan"):
		return false
	await create_timer(1.0).timeout
	net.set_ready(true)
	if not await until("started", func(): return net.state == net.S.IN_MATCH and not cfg.is_empty()):
		return false
	if cfg.players[2].char != "mastergeorge" or cfg.players[0].team != cfg.players[1].team:
		return false
	var sim := Sim.new()
	var content := root.get_node("Content")
	sim.setup(cfg, content.loadouts_for(cfg), content.arena(cfg.arena))
	var session: RefCounted = net.create_session()
	session.start(sim, cfg)
	var end := Time.get_ticks_msec() + 45000
	while Time.get_ticks_msec() < end and not session.failed:
		if session.tick < 620:
			var bits := C.IN_RIGHT if host else C.IN_LEFT
			if session.tick % 50 > 28:
				bits = C.IN_LIGHT if host else C.IN_SPECIAL
			session.advance(PackedInt32Array([bits]))
		else:
			session._correct()
			session._exchange_checks()
			session._send_inputs()
			if session.confirmed_tick() >= 600 and session._dirty < 0 and session.stats.checks > 0 and session.stats.desyncs == 0:
				print("PASS Master George tick 600 checksum ", session.checksum_at(600))
				await create_timer(2.0).timeout
				return true
		await physics_frame
	return false
