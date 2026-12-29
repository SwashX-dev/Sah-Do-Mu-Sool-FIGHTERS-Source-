extends SceneTree
## One player for test_e2e.gd. Script the expansion opening, then play with random inputs.
## Options after "--": role=host|guest code=XXXXXX dir=<folder> ticks=1500 server=<ws url> filter=srflx drop=<tick> name=.. keep=1 (use the brokers as well as the server)

const C := preload("res://Scripts/sim/sim_const.gd")
const Fake := preload("res://Tests/net/fake_sim.gd")
const REAL := "res://Scripts/sim/match_sim.gd"

var opt := {"role": "host", "code": "", "dir": "", "ticks": "1500", "server": "", "filter": "", "drop": "0", "name": "Alpha", "leave": "", "keep": "", "mixed": "0"}
var net: Node
var sim: RefCounted
var session: RefCounted
var hand := RandomNumberGenerator.new()
var bits := 0
var round_no := 0
var limit := 1500
var out := {"rounds": [], "errors": [], "pings": [], "states": [], "events": 0}
var began := 0
var over := false
var dropped := false
var max_freeze := 0
var freeze := 0
var tick_wall := 0
var last_frame := 0
var hitches := []
var cues := {}
var samples := {}
var respawns := []


func _initialize() -> void:
	began = Time.get_ticks_msec()
	for a in OS.get_cmdline_user_args():
		var k := a.get_slice("=", 0)
		if opt.has(k):
			opt[k] = a.substr(k.length() + 1)
	await process_frame
	net = root.get_node("/root/Net")
	# The real App would answer match_starting with a match view of its own.
	for sig: Dictionary in net.get_signal_list():
		for c: Dictionary in net.get_signal_connection_list(sig.name):
			(c.signal as Signal).disconnect(c.callable)
	hand.seed = hash(opt.role) + Time.get_ticks_usec()
	limit = int(opt.ticks)
	net.player_name = opt.name
	net.candidate_filter = opt.filter
	if opt.server != "":
		net.config.signaling_url = opt.server
		if opt.keep == "":
			net.config.mqtt_brokers = []
	net.room_created.connect(func(code: String) -> void: _write("code", code))
	net.room_error.connect(func(kind: String, text: String) -> void:
		out.errors.append(kind)
		print("INFO error ", kind, ": ", text)
		_done())
	net.peer_joined.connect(func(info: Dictionary) -> void: out["peer"] = info)
	net.peer_left.connect(func(reason: String) -> void:
		out["peer_left"] = reason
		if session == null or round_no >= 2 or opt.leave != "":
			_done())
	net.state_changed.connect(func(s: int) -> void:
		out.states.append(s)
		if s == net.S.LOBBY and round_no == 0:
			if opt.role == "host":
				net.set_match_settings({"stocks": 10, "time": 0, "arena": "courtyard", "weapons": true, "weapon_interval": 10})
			_ready_up())
	net.ping_changed.connect(func(ms: int, q: int) -> void: out.pings.append([ms, q]))
	net.match_starting.connect(_on_match)
	net.result_checked.connect(func(ok: bool, _d: Dictionary) -> void:
		out["result_agreed"] = ok
		if round_no == 1:
			net.vote_rematch(true)
		elif opt.role == "host":
			await create_timer(0.3).timeout
			net.return_to_lobby())
	net.returned_to_lobby.connect(func() -> void:
		out["back_in_lobby"] = true
		await create_timer(0.5).timeout
		if opt.role == "guest":
			net.leave_room()
			await create_timer(0.7).timeout
			_done())
	physics_frame.connect(_tick)
	if opt.role == "host":
		net.create_room({"char": "gavin", "rarity": "standard", "code": opt.code})
	else:
		net.join_room(opt.code)
		net.set_loadout("kaden" if opt.mixed == "1" else "logan", "standard")


func _ready_up() -> void:
	await create_timer(1.6).timeout
	if net.state == net.S.LOBBY:
		out["lobby"] = net.lobby.duplicate(true)
		net.set_ready(true)


func _on_match(cfg: Dictionary, slot: int) -> void:
	round_no += 1
	bits = 0
	cues = {}
	samples = {}
	respawns = []
	out["cfg"] = cfg
	out["slot"] = slot
	if ResourceLoader.exists(REAL):
		var content := root.get_node("/root/Content")
		var l: Array[Dictionary] = []
		for p: Dictionary in cfg.players:
			l.append(content.loadout(p.char, p.rarity, cfg.balanced))
		sim = (load(REAL) as GDScript).new()
		sim.setup(cfg, l, content.arena(cfg.arena))
		out["sim"] = "match_sim"
		# Confirm a clean start before staging the first round. No test setup
		# carries into the rematch, which plays from the normal spawn points.
		var fresh: bool = sim.S[C.H.PICKUP_INDEX] == 0 and sim.S[C.H.PICKUP_T] > 0
		var mixed: bool = opt.mixed == "1"
		fresh = fresh and sim.S[C.H.OTHER_INDEX] == 0 and sim.S[C.H.OTHER_T] == (sim.S[C.H.PICKUP_T] if mixed else -1)
		for i in 2:
			var o := C.H.SIZE + i * C.F.SIZE
			var site := C.OTHER_SITE if mixed and i == 1 else 0
			fresh = fresh and sim.S[o + C.F.PICKUP_SLOT] == site
			for field: int in [C.F.WEAPON, C.F.DRAW_T, C.F.ULT_METER, C.F.ULT_T, C.F.ULT_AGE, C.F.ULT_STAGE, C.F.MARK, C.F.ULT_AUX2, C.F.RATE_ACCUM]:
				fresh = fresh and sim.S[o + field] == 0
			if round_no == 1:
				sim.S[o + C.F.X] = sim.S[C.H.PICKUP_X + site] + (0 if mixed else i * 100 * C.SUB)
				sim.S[o + C.F.ULT_METER] = C.ULT_MAX
		if round_no == 1:
			sim.S[C.H.PICKUP_T] = 10
			if mixed:
				sim.S[C.H.OTHER_T] = 12
		out["fresh"] = fresh
	else:
		sim = Fake.new()
		sim.setup(cfg, [{}, {}] as Array[Dictionary], {})
		out["sim"] = "fake_sim"
	session = net.create_session()
	session.start(sim, cfg)
	tick_wall = Time.get_ticks_msec()


func _tick() -> void:
	var now := Time.get_ticks_msec()
	if last_frame > 0 and now - last_frame > 150 and hitches.size() < 12:
		hitches.append("%d ms at %.1f s (state %d, tick %d)" % [now - last_frame, (now - began) / 1000.0, net.state, session.tick if session != null else -1])
	last_frame = now
	if Time.get_ticks_msec() - began > 100000:
		out.errors.append("test_timeout")
		_done()
		return
	if session == null or session.finished:
		return
	var opening: bool = round_no == 1 and session.tick < 290
	if not opening and hand.randf() < 0.12:
		bits = [0, C.IN_LEFT, C.IN_RIGHT, C.IN_LEFT, C.IN_RIGHT, C.IN_DOWN, C.IN_UP][hand.randi() % 7]
	var press := 0
	if opening:
		var t: int = session.tick
		if opt.role == "host" and (t in range(200, 205) or t in range(220, 225)):
			press = C.IN_WEAPON
		elif opt.mixed == "1" and opt.role == "guest" and (t in range(206, 211) or t in range(226, 231)):
			press = C.IN_WEAPON
		elif t in range(240, 245):
			press = C.IN_ULTIMATE
	elif hand.randf() < 0.1:
		press = [C.IN_JUMP, C.IN_LIGHT, C.IN_HEAVY, C.IN_SPECIAL, C.IN_GRAB, C.IN_DODGE, C.IN_WEAPON, C.IN_ULTIMATE][hand.randi() % 8]
	var n: int = session.advance(PackedInt32Array([bits | press]))
	freeze = 0 if n > 0 else freeze + 1
	if session.tick > 0:
		max_freeze = maxi(max_freeze, freeze)
	var events: Array = session.poll_events()
	out.events += events.size()
	if opt.mixed == "1" and round_no == 1 and not opening:
		for e: Array in events:
			if e[0] == C.Ev.WEAPON_SPAWN and respawns.size() < 2:
				respawns.append(e[4])
	if opening and opt.mixed == "1" and out.sim == "match_sim":
		# Let any wrong predictions roll back before comparing the same tick on both peers.
		for at: int in [212, 236]:
			var key := str(at)
			if not samples.has(key) and session.tick > at + 12 and session.confirmed_tick() >= at:
				var state: PackedInt64Array = session._state_at(at)
				var sample := []
				for i in 2:
					var o := C.H.SIZE + i * C.F.SIZE
					var site := state[o + C.F.PICKUP_SLOT]
					sample.append([state[C.H.PICKUP_T + site], state[C.H.PICKUP_INDEX + site], state[o + C.F.WEAPON], state[o + C.F.DRAW_T]])
				samples[key] = sample
	if opening:
		for e: Array in events:
			if e[0] in [C.Ev.WEAPON_SPAWN, C.Ev.PICKUP, C.Ev.DISCARD, C.Ev.ULTIMATE]:
				var key := "%s/%d" % [C.Ev.keys()[e[0]], e[1]]
				if opt.mixed == "1" and e[0] == C.Ev.WEAPON_SPAWN:
					key += "/%d" % e[4]
				cues[key] = int(cues.get(key, 0)) + 1
	if session.failed or (session.status().peer in ["left", "lost", "forfeit"]):
		_finish_round("peer " + session.status().peer)
		return
	if int(opt.drop) > 0 and not dropped and session.tick >= int(opt.drop):
		dropped = true
		print("INFO cutting the connection on purpose at tick ", session.tick)
		net._link.close()
		net._interrupt()
	if opt.leave != "" and session.tick >= int(opt.leave):
		net.leave_room()
		await create_timer(0.6).timeout
		_done()
		return
	var goal := limit if round_no == 1 else 300
	if session.tick >= goal + 30 and session.confirmed_tick() >= goal:
		_finish_round("ok")


func _finish_round(why: String) -> void:
	var goal := limit if round_no == 1 else 300
	goal -= goal % 30
	var st: Dictionary = session.stats.duplicate()
	st["cues"] = cues
	st["samples"] = samples
	st["respawns"] = respawns
	st["fresh"] = out.get("fresh", false)
	st["rules"] = [out.cfg.arena, out.cfg.weapons, out.cfg.weapon_interval, out.cfg.players[0].char, out.cfg.players[1].char]
	st.merge({"why": why, "tick": session.tick, "check_tick": goal, "checksum": session.checksum_at(goal), "seconds": (Time.get_ticks_msec() - tick_wall) / 1000.0,
			"delay": session.delay, "longest_freeze": max_freeze, "seed": out.cfg.seed})
	out.rounds.append(st)
	max_freeze = 0
	# Winner and stocks come from the shared tick, so both sides report the same thing.
	net.report_result({"winner": -1, "duration_ticks": session.tick, "players": [{"stocks": 1, "kos": st.checksum % 900}, {"stocks": 1, "kos": 0}]})
	if why != "ok":
		_done()


func _write(what: String, text: String) -> void:
	var f := FileAccess.open(opt.dir.path_join(opt.role + "." + what + ".part"), FileAccess.WRITE)
	f.store_string(text)
	f.close()
	DirAccess.rename_absolute(opt.dir.path_join(opt.role + "." + what + ".part"), opt.dir.path_join(opt.role + "." + what))


func _done() -> void:
	if over:
		return
	over = true
	out["diagnostics"] = net.diagnostics
	out["hitches"] = hitches
	_write("json", JSON.stringify(out))
	net.leave_room()
	await create_timer(0.6).timeout
	quit(0)
