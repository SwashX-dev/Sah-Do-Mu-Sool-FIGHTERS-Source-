extends SceneTree
## Hostile input: random bytes, truncations, wrong types and out of range values must be rejected quietly.

const C := preload("res://Scripts/sim/sim_const.gd")
const Proto := preload("res://Networking/protocol.gd")
const PeerLink := preload("res://Networking/peer_link.gd")
const NetConfig := preload("res://Networking/net_config.gd")
const Rollback := preload("res://Networking/rollback_session.gd")
const Mqtt := preload("res://Networking/mqtt_client.gd")
const Fake := preload("res://Tests/net/fake_sim.gd")
var fails := 0
var rng := RandomNumberGenerator.new()


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func noise(n: int) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(n)
	for i in n:
		b[i] = rng.randi() & 255
	return b


func ctl(d: Variant) -> Dictionary:
	return Proto.parse_ctl(JSON.stringify(d).to_utf8_buffer())


func _init() -> void:
	rng.seed = 5
	var lob := {"settings": Proto.DEFAULT_SETTINGS.duplicate(),
			"players": [{"slot": 0, "id": "abcd1234abcd1234", "name": "Alpha", "char": "noel", "rarity": "standard", "ready": true, "connected": true},
			{"slot": 1, "id": "ffff1111ffff1111", "name": "Bravo", "char": "kyle", "rarity": "standard", "ready": false, "connected": true}]}
	check(ctl({"t": "lobby", "lobby": lob}).lobby.players[1].name == "Bravo", "valid lobby accepted")
	for bad_id: String in ["", lob.players[0].id]:
		var ambiguous := lob.duplicate(true)
		ambiguous.players[1].id = bad_id
		check(Proto.clean_lobby(ambiguous).is_empty(), "A human identity must be present and unique")
	var displaced := lob.duplicate(true)
	displaced["you"] = 0
	check(Proto.clean_lobby(displaced).is_empty(), "A guest cannot be assigned the host's seat")
	var defaults := Proto.clean_settings({}, {}, PackedStringArray())
	check(defaults.weapons and defaults.weapon_interval == 20, "default room spawns weapons every 20 s")
	var custom := Proto.clean_settings({"weapons": false, "weapon_interval": 30}, defaults, PackedStringArray())
	check(not custom.weapons and custom.weapon_interval == 30, "weapon rule can be disabled")
	check(Proto.clean_settings({"weapons": 1, "weapon_interval": 5}, custom, PackedStringArray()) == custom, "invalid local changes keep previous rules")
	for key: String in ["weapons", "weapon_interval"]:
		var invalid := lob.duplicate(true)
		invalid.settings.erase(key)
		check(ctl({"t": "lobby", "lobby": invalid}).is_empty(), "missing %s rejected on the wire" % key)
	for change: Dictionary in [{"weapons": 1}, {"weapons": "false"}, {"weapon_interval": 0}, {"weapon_interval": 15}, {"weapon_interval": 20.5}, {"weapon_interval": "30"}]:
		var invalid := lob.duplicate(true)
		invalid.settings.merge(change, true)
		check(ctl({"t": "lobby", "lobby": invalid}).is_empty(), "invalid weapon rule rejected %s" % [change])
	check(ctl({"t": "ready", "on": true}) == {"t": "ready", "on": true}, "valid ready accepted")
	check(not ctl({"t": "ready", "on": true, "evil": [1]}).has("evil"), "unknown fields dropped")
	var bad: Array = [null, 5, [], "x", {}, {"t": 5}, {"t": "nope"}, {"t": "ready"}, {"t": "ready", "on": 1}, {"t": "ready", "on": "true"},
		{"t": "loadout", "char": "../x", "rarity": "standard", "name": "A"}, {"t": "loadout", "char": "noel", "rarity": ["a"], "name": "A"},
		{"t": "loadout", "char": "n".repeat(33), "rarity": "standard", "name": "A"}, {"t": "resync", "mid": 0, "req": 1}, {"t": "resync", "mid": 1.5, "req": 1},
		{"t": "resync", "mid": 1e300, "req": 1}, {"t": "result", "mid": 1, "winner": 9, "stocks": [], "kos": [], "ticks": 1},
		{"t": "result", "mid": 1, "winner": 0, "stocks": [1, 2, 3, 4, 5, 6, 7], "kos": [], "ticks": 1}, {"t": "result", "mid": 1, "winner": 0, "stocks": [-1], "kos": [], "ticks": 1},
		{"t": "start_go", "mid": 1, "n": "zz", "check": ""}, {"t": "welcome", "slot": 0, "token": "a".repeat(32), "lobby": lob}, {"t": "lobby", "lobby": []},
		{"t": "lobby", "lobby": {"settings": lob.settings, "players": []}}, {"t": "lobby", "lobby": {"settings": lob.settings, "players": [lob.players[1]]}},
		{"t": "lobby", "lobby": {"settings": {"stocks": 9999, "time": 1, "arena": "dojo", "balanced": false}, "players": lob.players}},
		{"t": "lobby", "lobby": {"settings": lob.settings, "players": [lob.players[0], lob.players[0], lob.players[0], lob.players[0], lob.players[0]]}}]
	var leaked := 0
	for b: Variant in bad:
		if not ctl(b).is_empty():
			leaked += 1
			print("  leaked ", b)
	check(leaked == 0, "%d malformed messages rejected" % bad.size())
	leaked = 0
	for _i in 20000:
		var b := noise(rng.randi() % 80)
		if b.size() > 0 and rng.randf() < 0.5:
			b[0] = [0x7B, 1, 4][rng.randi() % 3]
		if not Proto.parse_ctl(b).is_empty() or not Proto.decode_state(b, 40).is_empty():
			leaked += 1
	check(leaked == 0, "20000 random packets rejected on the reliable channel")
	check(ctl({"t": "ready", "on": true, "pad": "x".repeat(9000)}).is_empty(), "oversized message rejected")

	var good := Proto.encode_input(77, 1, 50, 3, 40, 30, 0xDEADBEEF, 41, PackedInt32Array([C.IN_WEAPON, C.IN_ULTIMATE, 0xFFFFFF]))
	var d := Proto.decode_input(good)
	check(d.mid == 77 and d.tick == 50 and d.cs == 0xDEADBEEF and d.inputs[2] == C.IN_MASK, "input packet round trip, bits masked")
	check(d.inputs[0] == C.IN_WEAPON and d.inputs[1] == C.IN_ULTIMATE, "both new inputs survive the 16-bit packet")
	_test_taps()
	leaked = 0
	for n in good.size():
		if not Proto.decode_input(good.slice(0, n)).is_empty():
			leaked += 1
	check(leaked == 0, "truncated input packets rejected")
	var sim := Fake.new()
	sim.setup({"seed": 3}, [{}, {}] as Array[Dictionary], {})
	var s := Rollback.new()
	s.configure(77, 0, 2, false)
	s.send_unreliable = func(_b: PackedByteArray) -> void: pass
	s.send_reliable = func(_v: Variant) -> void: pass
	s.start(sim, {})
	for _i in 30000:
		var b := good.duplicate() if rng.randf() < 0.7 else noise(30 + 2 * (rng.randi() % 60))
		for _k in 1 + rng.randi() % 4:
			b[rng.randi() % b.size()] = rng.randi() & 255
		s.on_input_packet(1, b)
		if _i % 10 == 0:
			s.advance(PackedInt32Array([rng.randi() & C.IN_MASK]))
	check(s.tick >= 0 and s.tick - s.confirmed_tick() <= Rollback.MAX_ROLLBACK + 1 and s.confirmed_tick() < s.tick + 512, "30000 corrupted input packets: session still consistent")
	var st := Proto.encode_state(77, 1, 10, sim.save_state())
	check(Proto.decode_state(st, 40).state == sim.save_state(), "state packet round trip")
	check(Proto.decode_state(st, 41).is_empty() and Proto.decode_state(st.slice(0, st.size() - 5), 40).is_empty(), "wrong size and cut state rejected")
	s = Rollback.new()
	s.configure(77, 1, 2, false)
	s.start(sim, {})
	sim.step(PackedInt32Array([1, 2]))
	var before := sim.checksum()
	s.on_state_packet(st)
	check(sim.checksum() == before, "state that was never asked for is ignored")
	var ref := PackedInt64Array()
	ref.resize(Proto.Arrows.offset(2) + Proto.Arrows.region_size(2)) # somebody has a bow
	ref[C.H.COUNT] = 2
	for slot: int in C.PICKUP_SLOTS.slice(1): # only one weapon class in this match
		ref[C.H.PICKUP_T + slot] = -1
	for i in 2:
		ref[C.H.SIZE + i * C.F.SIZE + C.F.FACING] = 1
	check(Proto.state_ok(ref, ref, []), "plausible match state accepted")
	leaked = 0
	for v: Array in [[C.H.COUNT, 9], [C.H.PHASE, 77], [C.H.SIZE + C.F.STATE, 500], [C.H.SIZE + C.F.MOVE, 9999], [C.H.SIZE + C.F.X, 1 << 40], [C.H.SIZE + C.F.FACING, 0], [C.H.SIZE + C.F.GRAB_OTHER, 7], [C.H.SIZE + C.F.STOCKS, -5]]:
		var t := ref.duplicate()
		t[v[0]] = v[1]
		if Proto.state_ok(t, ref, []):
			leaked += 1
	check(leaked == 0, "states with impossible values rejected")
	var snapshot := ref.duplicate()
	snapshot[C.H.TICK] = 300
	snapshot[C.H.SIZE + C.F.HITS] = 2
	snapshot[C.H.SIZE + C.F.DMG_DEALT] = 180
	check(Proto.state_ok(snapshot, ref, []), "match counters within the elapsed time are accepted")
	_test_combat_state(snapshot, ref)
	_test_marks_and_stats()
	for field: int in [C.H.TICK, C.H.SIZE + C.F.KOS, C.H.SIZE + C.F.DMG_DEALT, C.H.SIZE + C.F.MAX_COMBO]:
		var invalid := snapshot.duplicate()
		invalid[field] = 1 << 60
		check(not Proto.state_ok(invalid, ref, []), "out-of-range match counter rejected at %d" % field)
	snapshot[C.H.SIZE + C.F.STATE] = C.St.LEDGE
	var arena := {"ledges": [[0, 0, 1]]}
	check(Proto.state_ok(snapshot, ref, [], arena), "ledge belongs to the selected arena")
	snapshot[C.H.SIZE + C.F.LEDGE_ID] = 1
	check(not Proto.state_ok(snapshot, ref, [], arena), "missing ledge rejected before resuming")

	check(Proto.clean_name("  Al\u0007pha\n\u202Eevil  ") == "Alphaevil", "control and direction characters removed from names")
	check(Proto.clean_name("x".repeat(500)).length() == Proto.NAME_MAX and Proto.clean_name(12) == "Player" and Proto.clean_name("\u200B ") == "Player", "name length and type bounded")
	check(Proto.clean_name("Jos\u00E9 \uD55C\uAE00") == "Jos\u00E9 \uD55C\uAE00", "normal letters from other scripts kept")
	check(ctl({"t": "loadout", "char": "noel", "rarity": "standard", "name": "\uD55C\uAE00 \u0E01\u00E9"}).get("name") == "\uD55C\uAE00 \u0E01\u00E9", "names in other scripts pass the encoding check")
	check(Proto.normalise_code(" k7m-x42 ") == "K7MX42" and Proto.normalise_code("K7MX4") == "" and Proto.normalise_code("K7MX4O") == "", "room codes normalised and checked")
	check(PeerLink.clean_candidates([["0", 0, "candidate:1 1 UDP 1 192.0.2.1 5 typ host"], ["0", 0, "evil"], ["0", -1, "candidate:"], [1, 2], "x", ["0", 0, "candidate:\nx"]]).size() == 1, "only well formed candidates pass")
	check(NetConfig.clean({"stun": ["http://x", 5, "stun:a:1"], "turn": [{"urls": ["file:///x"]}, 7], "mqtt_brokers": ["ws://plain"], "signaling_url": "javascript:1"}) == {"signaling_url": "", "mqtt_brokers": [], "stun": ["stun:a:1"], "turn": [], "force_relay": false}, "config entries checked")
	var m := Mqtt.new()
	for _i in 5000:
		m._buf = noise(rng.randi() % 200)
		m._parse()
	check(true, "MQTT parser survived 5000 random buffers")
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(1 if fails > 0 else 0)


func _test_taps() -> void:
	var sim := Fake.new()
	sim.setup({"seed": 1}, [{}, {}] as Array[Dictionary], {})
	var session := Rollback.new()
	session.configure(1, 0, 2, true)
	session.adaptive_delay = false
	session.start(sim, {})
	session.on_input_packet(1, Proto.encode_input(1, 1, 0, 0, -1, -1, 0, 0, PackedInt32Array()))
	var neutral := PackedInt32Array([0])
	for i in Rollback.MAX_ROLLBACK:
		session.advance(neutral)
	var taps := C.IN_WEAPON | C.IN_ULTIMATE
	check(session.advance(PackedInt32Array([taps])) == 0, "late remote inputs stall prediction")
	var remote := PackedInt32Array()
	remote.resize(24)
	session.on_input_packet(1, Proto.encode_input(1, 1, session.tick, 0, -1, -1, 0, 0, remote))
	session.advance(neutral)
	check(session._inputs[0][session._last[0]] == taps, "weapon and ultimate taps survive a stall")
	session.advance(neutral)
	session.delay -= 1
	session.advance(PackedInt32Array([taps]))
	session.advance(neutral)
	check(session._inputs[0][session._last[0]] == taps, "new taps survive a shorter adaptive delay")


func _test_combat_state(snapshot: PackedInt64Array, ref: PackedInt64Array) -> void:
	var b := C.H.SIZE
	var state := snapshot.duplicate()
	var fighters := [{"id": "logan"}, {"id": "kyle"}]
	state[C.H.PICKUP_T] = 600
	state[C.H.PICKUP_INDEX] = 1
	state[b + C.F.WEAPON] = 1
	state[b + C.F.ULT_T] = 1799
	state[b + C.F.ULT_AGE] = 1
	state[b + C.F.ULT_STAGE] = 1
	state[b + C.F.MARK] = 2
	state[b + C.F.MARKS] = 2 << 2
	state[b + C.F.SIZE + C.F.ULT_AUX2] = 15
	var packet := Proto.encode_state(1, 1, state[C.H.TICK], state)
	var decoded := Proto.decode_state(packet, ref.size())
	check(decoded.state == state and Proto.state_ok(decoded.state, ref, fighters), "armed and marked fighter, active slowdown and pickup clock round trip")
	for v: Array in [[C.H.PICKUP_T, -2], [C.H.PICKUP_T, 1201], [C.H.PICKUP_INDEX, -1], [C.H.PICKUP_X, 1 << 40],
			[C.H.OTHER_T, 0], [C.H.THIRD_T, 0], [C.H.FOURTH_T, 30], [C.H.OTHER_INDEX, -1], [C.H.OTHER_Y, 1 << 40], [b + C.F.PICKUP_SLOT, C.OTHER_SITE],
			[b + C.F.DRAW_T, C.DRAW_TICKS + 1], [b + C.F.DRAW_X, 1 << 40], [b + C.F.WEAPON, 2], [b + C.F.MARK, 1], [b + C.F.MARK, 3], [b + C.F.ULT_METER, C.ULT_MAX + 1],
			[b + C.F.ULT_T, -1], [b + C.F.ULT_AGE, 2], [b + C.F.ULT_STAGE, 6], [b + C.F.ULT_AUX, 1 << 45],
			[b + C.F.ULT_AUX2, -1], [b + C.F.RATE_ACCUM, 1 << 30], [b + C.F.IN_PREV, 65535]]:
		var bad := state.duplicate()
		bad[v[0]] = v[1]
		check(not Proto.state_ok(bad, ref, fighters), "bad expansion state at %d rejected" % v[0])
	var off := {"weapons": false}
	state[C.H.PICKUP_T] = -1
	check(not Proto.state_ok(state, ref, fighters, {}, off), "disabled room rejects equipped weapons")
	state[b + C.F.WEAPON] = 0
	check(Proto.state_ok(state, ref, fighters, {}, off), "disabled room still supports ultimates")


func _test_marks_and_stats() -> void:
	var s := PackedInt64Array()
	s.resize(Proto.Arrows.offset(6))
	s[C.H.COUNT] = 6
	s[C.H.TICK] = 90
	s[C.H.PHASE] = C.Ph.FIGHT
	for slot: int in C.PICKUP_SLOTS:
		s[C.H.PICKUP_T + slot] = -1
	for i in 6:
		s[C.H.SIZE + i * C.F.SIZE + C.F.FACING] = 1
	var ref := s.duplicate()
	var rules := {"weapons": false}
	var fighters := [{"id": "kyle"}, {"id": "mason"}, {"id": "noel"}, {"id": "owen"}, {"id": "nolan"}, {"id": "custom", "ultimate_id": "kyle"}]
	var b := C.H.SIZE + C.F.SIZE
	s[b + C.F.MARK] = 6
	s[b + C.F.MARKS] = 1 | (2 << 10)
	s[b + C.F.KOS] = 2
	s[b + C.F.AERIAL_KOS] = 2
	s[b + C.F.DODGES] = 1
	s[b + C.F.RECOVERIES] = 2
	var decoded := Proto.decode_state(Proto.encode_state(77, 1, 90, s), ref.size())
	check(decoded.get("state") == s and Proto.state_ok(s, ref, fighters, {}, rules), "six seats retain two independent marks, custom ultimate and result counters")
	for change: Array in [[C.F.MARK, 0], [C.F.MARK, 3], [C.F.MARKS, 0], [C.F.MARKS, 1], [C.F.MARKS, -1],
			[C.F.MARKS, 3 << 10], [C.F.MARKS, (2 << 10) | 4], [C.F.MARKS, (2 << 10) | 16], [C.F.MARKS, (2 << 10) | (1 << 12)],
			[C.F.AERIAL_KOS, 3], [C.F.AERIAL_KOS, -1], [C.F.DODGES, 91], [C.F.RECOVERIES, 91], [C.F.AERIAL_HIT, 2],
			[C.F.OFFSTAGE, -1], [C.F.EVADED, 2], [C.F.AIR_SHOTS, 8], [C.F.AIR_SHOTS, -1]]:
		var bad := s.duplicate()
		bad[b + change[0]] = change[1]
		check(not Proto.state_ok(bad, ref, fighters, {}, rules), "invalid combat field %d = %d rejected" % change)
	s[C.H.PHASE] = C.Ph.GAME_SET
	check(not Proto.state_ok(s, ref, fighters, {}, rules), "no marks after game set")
	s[b + C.F.MARK] = 0
	s[b + C.F.MARKS] = 0
	check(Proto.state_ok(s, ref, fighters, {}, rules), "final statistics survive clearing both marks")
	for event: int in [C.Ev.MARK_FADE, C.Ev.BLESSING, C.Ev.EVADE]:
		check(event in Rollback.HELD_EVENTS, "event %d waits for confirmed input" % event)
