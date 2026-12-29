extends "res://Tests/net/test_loop210.gd"
## In-memory broker hop only, no Internet. Both participants use production
## WebRTC, lobby protocol, MatchView, AI, result exchange and profile services.
## Like test_trials210, accelerate the fight with controlled blast positions.
const Boss := preload("res://Scripts/story/boss_progress.gd")
const Progress := preload("res://Scripts/story/story_progress.gd")
const Bank := preload("res://Scripts/match/sprite_bank.gd")
var boards := []
var configs := [{}, {}]
var profiles := []
var checks := [false, false]
var received := []
var flow: GDScript
var store: Node


# Accelerate from inside step so a rollback replays the same test conditions.
# The production physics still performs the KO, respawn and end checks.
class Accelerated extends "res://Scripts/sim/match_sim.gd":
	var referee: WeakRef

	func step(inputs: PackedInt32Array) -> void:
		if S[C.H.PHASE] == C.Ph.FIGHT:
			var ref: RefCounted = referee.get_ref() if referee else null
			if ref != null and ref.kind == "technique":
				var target: Vector2 = ref.marker()
				if target.is_finite():
					ref.put(1, C.F.X, roundi(target.x * C.SUB))
					ref.put(1, C.F.Y, roundi(target.y * C.SUB))
				else:
					ref.put(1, C.F.HITS, ref.value(1, C.F.HITS) + 1)
			else:
				for i in range(2, n):
					var b := C.H.SIZE + i * C.F.SIZE
					if S[b + C.F.STATE] not in [C.St.KO, C.St.RESPAWN]:
						S[b + C.F.Y] = 4000 * C.SUB
						S[b + C.F.GROUNDED] = 0
		super.step(inputs)


func _initialize() -> void:
	create_timer(160).timeout.connect(func() -> void:
		print("FAIL room timeout")
		quit(1))
	await process_frame
	if not Files.is_temporary():
		quit(1)
		return
	store = root.get_node("Save")
	flow = load("res://Scripts/coop/coop_flow.gd")
	for path in ["res://Scripts/coop/coop_hud.gd", "res://UI/Screens/coop.gd", "res://Scripts/coop/coop_flow.gd", "res://Scripts/coop/coop_endless.gd"]:
		check((load(path) as GDScript).can_instantiate(), "loaded " + path)
	if fails == 0:
		await _ui()
		if await _open():
			await _trial()
			if check(in_sync(), "party intact for campaign"):
				await _campaign()
			if check(in_sync(), "party intact for Endless"):
				await _endless()
			if check(in_sync(), "party intact for departure test"):
				await _loss()
	for v: Node in boards:
		v.queue_free()
	for dir: String in profiles:
		Files.remove_dir(dir)
	root.get_node("AudioDirector").stop_music(0)
	await close_all()
	await create_timer(0.6).timeout
	print("RESULT ", "PASS" if fails == 0 else "FAIL")
	quit(int(fails > 0))


func _ui() -> void:
	for mode: String in ["trials", "story", "endless"]:
		var screen: Control = load("res://UI/Screens/coop.tscn").instantiate()
		root.add_child(screen)
		screen.enter({"mode": mode})
		await process_frame
		check(screen.first_focus() != null and screen.mode == mode, mode + " has a private-room entry")
		screen.queue_free()
		await process_frame


func _open() -> bool:
	var ids := ["mastergeorge", "noel", "owen"]
	Bank.prepare(ids)
	if not await until(func() -> bool: return Bank.is_prepared(ids), 45):
		return check(false, "trial sprites prepared")
	for id: String in ids:
		Bank.get_bank(id)
	for i in 2:
		var net := make("East" if i == 0 else "West")
		net.match_starting.connect(func(cfg: Dictionary, slot: int) -> void: configs[slot] = cfg)
		net.coop_message.connect(func(slot: int, msg: Dictionary) -> void: received.append([slot, msg]))
		net.result_checked.connect(func(agreed: bool, _info: Dictionary) -> void:
			checks[net.local_slot()] = agreed
			net.create_session().verified = agreed and net.coop_partner_present())
		profiles.append(Files.base() + "coop%d/" % i)
		_profile(i)
		store.set_username("East" if i == 0 else "West")
		store.commit()
	var h: LocalNet = nodes[0]
	var g: LocalNet = nodes[1]
	h.host_coop({"mode": "trials"}, {"settings": {"arena": "bridge", "custom_fighters": true}})
	if not check(await until(func() -> bool: return h.state == h.S.WAITING), "two-player private trial created"):
		return false
	g.join_room(h.lobby.code)
	if not check(await until(in_sync, 40), "two peers join with a room code"):
		return false
	local_only()
	check(h._peers[1].link._pc.get_connection_state() == WebRTCPeerConnection.STATE_CONNECTED and g._link._ctl.get_ready_state() == WebRTCDataChannel.STATE_OPEN, "real WebRTC data channels")
	h.add_cpu("noel", "easy")
	check(h.invite_slots() == 0 and h.lobby.players.size() == 2 and g.is_coop(), "exactly two human seats")
	_inspect_room(h, "room")
	_inspect_room(g, "room")
	g.send_coop({"op": "pick", "id": "ignored"})
	check(await until(func() -> bool: return received.size() == 1 and received[0][0] == 1), "guest decisions arrive with authenticated seat")
	return true


## Show the actual room snapshots to the screen without replacing the
## transport or connecting the App singleton to this test's matches.
func _inspect_room(peer: LocalNet, expected: String) -> void:
	var net := root.get_node("Net")
	var old: Dictionary = net.lobby
	var phase: int = net.state
	var role: bool = net._host
	var slot: int = net._slot
	net.lobby = peer.lobby.duplicate(true)
	net.state = peer.state
	net._host = peer.is_host()
	net._slot = peer.local_slot()
	var screen: Control = load("res://UI/Screens/coop.tscn").instantiate()
	root.add_child(screen)
	screen.enter({"mode": peer.lobby.coop.mode})
	check(screen._last_view == expected and screen.first_focus() != null, "%s controls on seat %d" % [expected, peer.local_slot()])
	screen.free()
	net.lobby = old
	net.state = phase
	net._host = role
	net._slot = slot


func _profile(i: int) -> void:
	store.dir = profiles[i]
	store.load_profile()


func _start(rematch := false) -> bool:
	for v: Node in boards:
		v.queue_free()
	boards.clear()
	configs = [{}, {}]
	checks = [false, false]
	for net: LocalNet in nodes:
		if rematch:
			net.vote_rematch(true)
		else:
			net.set_ready(true)
	if not check(await until(func() -> bool: return not configs[0].is_empty() and not configs[1].is_empty(), 12), "shared start handshake"):
		return false
	for i in 2:
		var cfg: Dictionary = configs[i]
		var s: RefCounted = nodes[i].create_session()
		cfg.local_slot = i
		cfg.match_id = "net-%d-%d" % [cfg.seed, s.match_id]
		s.adaptive_delay = false
		s.delay = 4
		var view: Node = load("res://Scripts/match/match_view.tscn").instantiate()
		view.setup(cfg, s)
		root.add_child(view)
		view.process_mode = Node.PROCESS_MODE_DISABLED
		view.set_physics_process(false)
		view.set_process(false)
		var accelerated := Accelerated.new()
		accelerated.setup(cfg, view.sim.loadouts, view.sim.arena)
		accelerated.load_state(view.sim.save_state())
		view.sim = accelerated
		s._sim = accelerated
		if s.story != null:
			s.story.sim = accelerated
			accelerated.referee = weakref(s.story)
		boards.append(view)
	return true


func _fight() -> bool:
	for k in 2200:
		for view: Node in boards:
			if view._done:
				continue
			view._physics_process(1.0 / 60.0)
			if view._done:
				nodes[view.local_slot].report_result(view._result)
		if boards[0]._done and boards[1]._done:
			break
		OS.delay_msec(1)
		if k % 8 == 0:
			await process_frame
	if not check(boards[0]._done and boards[1]._done and boards[0].sim.is_winner(0), "both actual views reach the same team victory"):
		for v: Node in boards:
			print("Session ", v.session.status(), " phase ", v.sim.S[C.H.PHASE])
		return false
	return check(await until(func() -> bool: return checks == [true, true], 6), "both scores acknowledged")


func _trial() -> void:
	if not await _start():
		return
	check(boards[0].session._brains.has(2) and boards[1].session._brains.is_empty(), "host alone controls George")
	if not await _fight():
		return
	for i in 2:
		var v: Node = boards[i]
		_profile(i)
		var balance: int = store.profile.coins
		var claim: Dictionary = flow._trial_record(v, v.session)
		check(not Boss.finish("duel", claim, v, v.session).saved, "online trial cannot claim George Slayer")
		v.session.verified = false
		check(not Boss.finish("coop", claim, v, v.session).saved, "missing result confirmation stops payment")
		v.session.verified = true
		var summary: Dictionary = flow.settle(v, v.session, v._result)
		print("Seat %d terminal=%s verified=%s trial=%s status=%s delta=%d note=%s" % [i, flow.terminal(v, v.session, v._result), v.session.verified, flow.trial_ok(v, v.session, claim), v.session.status(), store.profile.coins - balance, summary.note])
		store.load_profile()
		check(summary.won and store.profile.coins == balance + 25000 and Boss.record("coop").wins == 1 and Boss.record("duel").wins == 0, "independent profile %d earned only Twin Crimson" % i)
		flow.settle(v, v.session, v._result)
		check(store.profile.coins == balance + 25000 and Boss.record("coop").wins == 1, "replayed result pays nothing")
	if await _start(true):
		check(nodes[0].lobby.players == nodes[1].lobby.players, "rematch preserves both seats")
		nodes[0].return_to_lobby()
	await until(in_sync)


func _campaign() -> void:
	var h: LocalNet = nodes[0]
	for i in 2:
		_profile(i)
		check(Progress.set_flag("style", "kyle" if i == 0 else "noel"), "separate campaign decision on seat %d" % i)
	_profile(0)
	h.set_coop({"mode": "story", "id": "c1m01", "page": 0, "difficulty": "normal", "choices": Progress.choices()})
	if not check(await until(func() -> bool: return nodes[1].lobby.get("coop") == h.lobby.get("coop") and h.lobby.get("players", []).size() == 2), "campaign briefing synchronized"):
		return
	_inspect_room(h, "intro")
	_inspect_room(nodes[1], "intro")
	h.set_ready(true)
	nodes[1].set_ready(true)
	await until(func() -> bool: return h.lobby.players[1].ready, 2)
	check(h.state == h.S.LOBBY, "briefing holds the match")
	h.set_coop(h.lobby.coop.merged({"page": -1}, true))
	await until(func() -> bool: return nodes[1].lobby.coop == h.lobby.coop)
	if not await _start() or not await _fight():
		return
	for v: Node in boards:
		check(v.session.options.choices.style == "kyle", "both seats play the host's branch")
		var r: Dictionary = flow.settle(v, v.session, v._result)
		check(r.get("more", false) and v.session.following.round == 1, "next mission part derived from local terminal state")
	if await _start(true):
		check(boards[0].session.story.kind == "technique" and boards[1].session.story.kind == "technique", "campaign rematch loads the next objective on both PCs")
		if not await _fight():
			return
		for v: Node in boards:
			_profile(v.local_slot)
			var r: Dictionary = flow.settle(v, v.session, v._result)
			store.load_profile()
			var coins: int = store.profile.coins
			check(r.won and Progress.stars("c1m01") > 0 and Progress.unlocked("c1m02"), "guest objective work clears both profiles")
			flow.settle(v, v.session, v._result)
			check(store.profile.coins == coins and store.username() == ("East" if v.local_slot == 0 else "West"), "story first clear pays once without overwriting identity")
			check(Progress.flag("style") == ("kyle" if v.local_slot == 0 else "noel"), "personal decisions survive cooperative clear")
			nodes[v.local_slot].coop_message.connect(v.session.receive_choice)
		var host_session: RefCounted = boards[0].session
		var guest_session: RefCounted = boards[1].session
		var scene := {"op": "scene", "mid": host_session.match_id, "page": 1, "choices": host_session.options.choices}
		nodes[1].send_coop(scene)
		h.send_coop(scene)
		check(await until(func() -> bool: return guest_session.post_page == 1 and received.size() >= 3) and host_session.post_page == 0, "only host may direct the shared closing scene")
		h.set_coop(h.lobby.coop.merged({"id": "c1m02", "page": 0}, true))
		h.return_to_lobby()
	check(await until(func() -> bool: return in_sync() and nodes[1].lobby.coop == h.lobby.coop and h.lobby.coop.id == "c1m02" and h.lobby.coop.page == 0), "next mission opens together with the same party")


func _endless() -> void:
	var h: LocalNet = nodes[0]
	h.set_coop({"mode": "endless"})
	await until(func() -> bool: return nodes[1].lobby.coop == h.lobby.coop)
	if not await _start() or not await _fight():
		return
	var adapter: GDScript = load("res://Scripts/coop/coop_endless.gd")
	var records: GDScript = load("res://Scripts/endless/endless_records.gd")
	var api: GDScript = load("res://Scripts/endless/endless_run.gd")
	for v: Node in boards:
		_profile(v.local_slot)
		var before: int = store.profile.coins
		var report: Dictionary = api.report(v.session.run, v.sim)
		var outcome: Dictionary = flow.settle(v, v.session, v._result)
		store.load_profile()
		var after: int = store.profile.coins
		if not check(outcome.won and after > before and records.best("coop").wave == 1 and records.best("solo").wave == 0, "online clear saved only to this seat's cooperative record"):
			return
		var replay: Dictionary = records.commit(v.session.run, v.local_slot, report)
		check(replay.replayed and replay.coins == 0 and store.profile.coins == after, "wave receipt survives reload and pays only once")
		nodes[v.local_slot].coop_message.connect(v.session.receive_choice)
		var original: int = api.digest(v.session.run)
		check(not adapter.pick(v.session, 1 - v.local_slot, "unoffered", 1) and api.digest(v.session.run) == original, "invalid pick cannot spend partner rerolls")
	check(adapter.reroll(boards[1].session), "guest can reroll their choices")
	for v: Node in boards:
		var id: String = adapter.offers(v.session, v.local_slot)[v.local_slot].id
		var rolls: int = v.session.run.heroes[v.local_slot].rolls
		check(adapter.pick(v.session, v.local_slot, id, rolls) and not adapter.pick(v.session, v.local_slot, id, rolls), "one offered upgrade per seat")
		nodes[v.local_slot].send_coop({"op": "pick", "mid": v.session.match_id, "id": id, "rolls": rolls})
	check(await until(func() -> bool: return not boards[0].session.following.is_empty() and boards[0].session.following == boards[1].session.following), "both upgrades agree")
	if await _start(true):
		# These views run outside App, so attach the online presentation explicitly.
		for view: Node in boards:
			load("res://Scripts/coop/coop_hud.gd").attach(view, view.session)
			check(view.get_children().any(func(node: Node) -> bool:
				return node.get_script() == load("res://Scripts/endless/endless_fx.gd")),
				"co-op upgrades show their effects on seat %d" % view.local_slot)
		var run: Dictionary = boards[1].session.run
		check(api.wave(run).number == 2 and run.heroes[1].rerolls == 1 and run.heroes[0].rerolls == 2 and boards[0].session.run == run, "next wave loads with both choices")
		check(boards[0].sim.save_state() == boards[1].sim.save_state(), "same wave-start simulation with both upgrades")
		h.return_to_lobby()
	await until(in_sync)


func _loss() -> void:
	var h: LocalNet = nodes[0]
	h.set_coop({"mode": "trials"})
	await until(func() -> bool: return nodes[1].lobby.coop == h.lobby.coop)
	if not await _start():
		return
	for k in 45:
		for v: Node in boards:
			v._physics_process(1.0 / 60.0)
		await process_frame
	nodes[1].leave_room()
	check(await until(func() -> bool: return h.coop_partner_state() == "gone", 5), "departure detected")
	if not check(h.continue_coop_alone() and not h.coop_partner_present() and not boards[0].session.verified, "CPU takeover loses online reward eligibility"):
		return
	var view: Node = boards[0]
	for k in 1500:
		if view._done:
			break
		view._physics_process(1.0 / 60.0)
	_profile(0)
	var wins: int = Boss.record("coop").wins
	var result: Dictionary = flow.settle(view, view.session, view._result)
	check(view._done and view.sim.is_winner(0) and not result.won and Boss.record("coop").wins == wins, "a finished CPU-assisted practice win stays off the online record")
