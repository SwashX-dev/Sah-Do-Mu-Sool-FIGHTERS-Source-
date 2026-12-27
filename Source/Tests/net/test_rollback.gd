extends SceneTree
## Two rollback sessions over a simulated bad network in virtual time.
## Both must end on the checksum an offline run with the same inputs gives.
## Options after "--": ticks=3000 sim=fake part=0..4 (run a fifth of the cases, for parallel runs)

const C := preload("res://Scripts/sim/sim_const.gd")
const Rollback := preload("res://Networking/rollback_session.gd")
const Fake := preload("res://Tests/net/fake_sim.gd")
const REAL := "res://Scripts/sim/match_sim.gd"

var fails := 0
var now_us := 0
var wire: Array = [] ## [deliver at us, to, reliable, payload]
var last_reliable := [0, 0]
var rng := RandomNumberGenerator.new()
var net := {}
var use_real := false
var ticks := 3000
var only := -1
var cut := [-1, -1]


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _initialize() -> void:
	await process_frame
	use_real = ResourceLoader.exists(REAL)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("ticks="):
			ticks = int(a.substr(6))
		if a.begins_with("part="):
			only = int(a.substr(5))
		if a == "sim=fake":
			use_real = false
	print("INFO simulation: %s" % ("match_sim.gd" if use_real else "fake_sim.gd"))
	var cases := [
		{"name": "ideal", "lat": 0, "jit": 0, "loss": 0.0},
		{"name": "lan", "lat": 2, "jit": 1, "loss": 0.0},
		{"name": "40 ms one way", "lat": 40, "jit": 8, "loss": 0.02},
		{"name": "80 ms, 5% loss", "lat": 80, "jit": 20, "loss": 0.05},
		{"name": "120 ms, 10% loss, heavy jitter", "lat": 120, "jit": 40, "loss": 0.10},
		{"name": "0 to 200 ms random, 10% loss, reordering", "lat": 0, "jit": 200, "loss": 0.10},
		{"name": "200 ms, 10% loss", "lat": 200, "jit": 15, "loss": 0.10},
		{"name": "clock drift 1%, late start", "lat": 50, "jit": 10, "loss": 0.03, "drift": 1.01, "offset": 400},
		{"name": "eight second blackout", "lat": 40, "jit": 5, "loss": 0.02, "cut": [600, 720]},
		{"name": "corrupted state, host resync", "lat": 60, "jit": 10, "loss": 0.05, "corrupt": 500},
	]
	for i in cases.size():
		if only < 0 or i % 5 == only:
			run_case(cases[i], 1000 + i)
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(1 if fails > 0 else 0)


func make_sim(cfg: Dictionary) -> RefCounted:
	if not use_real:
		var f := Fake.new()
		f.setup(cfg, [{}, {}] as Array[Dictionary], {})
		return f
	var content := root.get_node("/root/Content")
	var l: Array[Dictionary] = []
	for p: Dictionary in cfg.players:
		l.append(content.loadout(p.char, p.rarity, cfg.balanced))
	var sim: RefCounted = (load(REAL) as GDScript).new()
	sim.setup(cfg, l, content.arena(cfg.arena))
	return sim


func make_cfg(rng_seed: int) -> Dictionary:
	var ids := ["noel", "kyle"]
	return {"seed": rng_seed, "arena": "dojo", "stocks": 10, "time": 0, "balanced": false, "mode": "online", "difficulty": "normal",
			"players": [{"name": "Alpha", "char": ids[0], "rarity": "standard", "kind": "human", "local_slot": 0},
			{"name": "Bravo", "char": ids[1], "rarity": "standard", "kind": "remote", "local_slot": 0}]}


func post(to: int, reliable: bool, payload: Variant) -> void:
	var lost: bool = rng.randf() < net.loss or cut[0] >= 0
	if lost and not reliable:
		return
	var at: int = now_us + int((net.lat + rng.randf() * net.jit) * 1000.0)
	if reliable:
		at = maxi(at + (int(net.lat) * 2000 if lost else 0), last_reliable[to] + 1)
		last_reliable[to] = at
	wire.append([at, to, reliable, payload])


func deliver(sessions: Array) -> void:
	var keep := []
	var due := []
	for w: Array in wire:
		if w[0] <= now_us:
			due.append(w)
		else:
			keep.append(w)
	wire = keep
	due.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for w: Array in due:
		var s: RefCounted = sessions[w[1]]
		if not w[2]:
			s.on_input_packet(1 - w[1], w[3])
		elif w[3] is PackedByteArray:
			s.on_state_packet(w[3])
		elif w[3].t == "resync":
			s.on_resync_request(w[3].req)


func next_bits(r: RandomNumberGenerator, cur: int) -> int:
	# Held directions with bursts of buttons, close to how a person plays.
	if r.randf() < 0.12:
		cur = (cur & ~15) | [0, C.IN_LEFT, C.IN_RIGHT, C.IN_RIGHT, C.IN_LEFT, C.IN_DOWN, C.IN_UP][r.randi() % 7]
	for b: int in [C.IN_JUMP, C.IN_LIGHT, C.IN_HEAVY, C.IN_SPECIAL, C.IN_BLOCK, C.IN_GRAB, C.IN_DODGE]:
		if cur & b:
			if r.randf() < 0.25:
				cur &= ~b
		elif r.randf() < 0.02:
			cur |= b
	return cur


func run_case(c: Dictionary, rng_seed: int) -> void:
	net = c
	rng.seed = rng_seed
	wire = []
	last_reliable = [0, 0]
	now_us = 0
	cut = [-1, -1]
	var cfg := make_cfg(rng_seed)
	var sims := [make_sim(cfg), make_sim(cfg)]
	var ss := [Rollback.new(), Rollback.new()]
	var hands := [RandomNumberGenerator.new(), RandomNumberGenerator.new()]
	var bits := [0, 0]
	var got := [[], []]
	var next := [0, int(c.get("offset", 0)) * 1000]
	var period := [16667.0, 16667.0 * float(c.get("drift", 1.0))]
	var carry := [0.0, 0.0]
	for p in 2:
		hands[p].seed = rng_seed * 7 + p
		var s: RefCounted = ss[p]
		s.configure(77, p, 2, p == 0)
		s.clock = func() -> int: return now_us / 1000
		s.ping_ms = int(c.lat * 2 + c.jit)
		s.jitter_ms = int(c.jit * 0.3)
		s.send_unreliable = func(b: PackedByteArray) -> void: post(1 - p, false, b)
		s.send_reliable = func(v: Variant) -> void: post(1 - p, true, v)
		s.start(sims[p], cfg)
	var frames := 0
	var stall_run := 0
	var worst_stall := 0
	var worst_gap := 0
	var corrupted := false
	var inputs_log := [{}, {}]
	while (ss[0].tick < ticks or ss[1].tick < ticks) and frames < ticks * 6:
		var who := 0 if next[0] <= next[1] else 1
		now_us = next[who]
		deliver(ss)
		if c.has("cut"):
			cut[0] = 1 if ss[0].tick >= c.cut[0] and frames < c.cut[0] * 2 + 240 + int(c.cut[1]) else -1
		if c.has("corrupt") and not corrupted and ss[1].tick >= c.corrupt:
			corrupted = true
			var bad: PackedInt64Array = sims[1].save_state()
			bad[C.H.SIZE + C.F.X if use_real else 4] += 5000
			sims[1].load_state(bad)
		if ss[who].tick < ticks:
			bits[who] = next_bits(hands[who], bits[who])
			var n: int = ss[who].advance(PackedInt32Array([bits[who]]))
			if n == 0 and who == 0:
				stall_run += 1
				worst_stall = maxi(worst_stall, stall_run)
			elif who == 0:
				stall_run = 0
		else:
			ss[who]._send_inputs()
		got[who].append_array(ss[who].poll_events())
		if ss[0].tick > 60 and ss[1].tick > 60 and not c.has("cut"):
			worst_gap = maxi(worst_gap, absi(ss[0].tick - ss[1].tick))
		for p in 2:
			var l: int = ss[p]._last[p]
			for t in range(maxi(0, l - 6), l + 1):
				inputs_log[p][t] = ss[p]._inputs[p][t % 512]
		var step: float = period[who] + carry[who]
		next[who] += int(step)
		carry[who] = step - int(step)
		frames += 1
	# Let the last packets arrive and settle.
	cut = [-1, -1]
	for _i in 200:
		now_us += 16667
		for p in 2:
			ss[p]._send_inputs()
		deliver(ss)
		for p in 2:
			ss[p]._correct()
			ss[p]._exchange_checks()
	for p in 2:
		got[p].append_array(ss[p].poll_events())
	var truth := make_sim(cfg)
	var truth_events := {}
	for t in ticks:
		truth.step(PackedInt32Array([inputs_log[0].get(t, 0), inputs_log[1].get(t, 0)]))
		for e: Array in truth.events:
			var k := "%d/%d/%d" % [e[0], e[1], e[4]]
			truth_events[k] = int(truth_events.get(k, 0)) + 1
	var sums := [sims[0].checksum(), sims[1].checksum(), truth.checksum()]
	var a: Dictionary = ss[0].stats
	var b: Dictionary = ss[1].stats
	print("INFO %s: %.1f s for %d ticks, delay %d/%d, rollbacks %d/%d, deepest %d/%d, resim %d/%d, stalls %d/%d, skips %d/%d, extra %d/%d, worst freeze %d frames, tick gap %d, checks %d/%d, resyncs %d" % [
			c.name, now_us / 1e6 - 3.3, ticks, ss[0].delay, ss[1].delay, a.rollbacks, b.rollbacks, a.max_rollback, b.max_rollback, a.resim_ticks, b.resim_ticks,
			a.stalls, b.stalls, a.skips, b.skips, a.extra, b.extra, worst_stall, worst_gap, a.checks, b.checks, b.resyncs])
	check(ss[0].tick >= ticks and ss[0].tick == ss[1].tick, "%s: both reached tick %d" % [c.name, ticks])
	check(sums[0] == sums[1] and sums[0] == sums[2], "%s: identical state on both sides and offline (%08x)" % [c.name, sums[2]])
	check(a.max_rollback <= Rollback.MAX_ROLLBACK and b.max_rollback <= Rollback.MAX_ROLLBACK, "%s: rollback stays inside the window" % c.name)
	if c.has("corrupt"):
		check(b.desyncs >= 1 and b.resyncs >= 1 and not ss[1].desynced, "%s: desync found and repaired" % c.name)
		return
	check(a.desyncs + b.desyncs == 0 and a.checks > ticks / 60, "%s: no desync over %d checks" % [c.name, a.checks])
	for p in 2:
		var seen := {}
		for e: Array in got[p]:
			var k := "%d/%d/%d" % [e[0], e[1], e[4]]
			seen[k] = int(seen.get(k, 0)) + 1
		var missing := 0
		var extra := 0
		var total := 0
		var held_ok := true
		for k: String in truth_events:
			total += truth_events[k]
			missing += maxi(0, truth_events[k] - int(seen.get(k, 0)))
			extra += maxi(0, int(seen.get(k, 0)) - truth_events[k])
			if Rollback.HELD_EVENTS.has(int(k.get_slice("/", 0))):
				held_ok = held_ok and int(seen.get(k, 0)) == truth_events[k]
		for k: String in seen:
			if not truth_events.has(k):
				extra += seen[k]
		check(missing <= total * 0.02 and extra <= maxf(3.0, total * 0.12) and held_ok, "%s: player %d events shown once (%d real, %d missing, %d mispredicted)" % [c.name, p, total, missing, extra])
