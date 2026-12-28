extends "res://Tests/net/test_recovery112.gd"
## 2.0 rooms: George and custom fighter rules, room text and voice. Complete Net nodes over in-memory links, no sockets.
## Run only through qa111.py. Options: only=<name,name>, see PARTS200.

const Custom := preload("res://Scripts/story/custom_fighter.gd")
const PARTS200 := ["wire", "george", "george_cpus", "customs", "forged_customs", "host_cheats", "text", "text_limits", "audience", "voice", "voice_limits", "voice_in_match", "flood"]


func _initialize() -> void:
	await process_frame
	var parts := PARTS200
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("only="):
			parts = Array(arg.substr(5).split(","))
	for part: String in parts:
		var at := Time.get_ticks_msec()
		await call(part)
		print("INFO %s took %.1f s" % [part, (Time.get_ticks_msec() - at) / 1000.0])
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(0 if fails == 0 else 1)


func listen(net: Node) -> void:
	for key: String in ["texts", "frames", "refused", "unsaid"]:
		net.set_meta(key, [])
	net.room_text.connect(func(sender: int, id: String, text: String, team: bool) -> void: net.get_meta("texts").append([sender, id, text, team]))
	net.voice_packet.connect(func(sender: int, id: String, seq: int, bytes: PackedByteArray, team: bool) -> void: net.get_meta("frames").append([sender, id, seq, bytes, team]))
	net.room_text_refused.connect(func(reason: String) -> void: net.get_meta("unsaid").append(reason))
	net.loadout_rejected.connect(func(kind: String, message: String) -> void: net.get_meta("refused").append([kind, message]))


func open(humans: int, cpus: int = 0) -> Array:
	var group := await room(humans, cpus)
	for net: Node in group:
		listen(net)
	return group


func frames(count: int = 4) -> void:
	for i in count:
		await process_frame


func build(changes: Dictionary = {}) -> Dictionary:
	var out := {"name": "Test Hero", "base": "noel", "moveset": "kaden", "ultimate": "owen", "stats": Custom.preset("Aerial Specialist"), "gear": {}}
	out.merge(changes, true)
	return out


func seat(net: Node, slot: int) -> Dictionary:
	return net.lobby.players[slot]


func same_everywhere(group: Array) -> bool:
	return group.all(func(net: Node) -> bool: return net.lobby.players == group[0].lobby.players)


func wire() -> void:
	check(Proto.PROTOCOL >= 5, "room rules require protocol 5 or newer")
	var base := Proto.clean_settings({}, {}, PackedStringArray())
	check(base.no_george == 1 and base.custom_fighters == false, "a new room excludes Master George and custom fighters")
	check(Proto.clean_settings({"no_george": 2, "custom_fighters": true}, base, PackedStringArray()).no_george == 2, "both rules can be changed")
	for bad: Dictionary in [{"no_george": 3}, {"no_george": -1}, {"no_george": 0.5}, {"no_george": true}, {"no_george": "0"}, {"custom_fighters": 1}]:
		check(Proto.clean_settings(bad, base, PackedStringArray()) == base, "rule %s is ignored" % [bad])
	var lob := {"settings": Proto.DEFAULT_SETTINGS.duplicate(), "players": [{"slot": 0, "id": "01".repeat(8), "char": "noel", "rarity": "standard"}, {"slot": 1, "id": "02".repeat(8), "char": "kyle", "rarity": "standard", "custom": build()}]}
	var got := Proto.parse_ctl(Proto.encode_ctl({"t": "lobby", "lobby": lob}))
	check(not got.is_empty() and got.lobby.players[1].custom == build() and not got.lobby.players[0].has("custom") and got.lobby.players[0].voice == false, "a custom fighter arrives with whole numbers")
	for key: String in ["no_george", "custom_fighters"]:
		var cut_down := lob.duplicate(true)
		cut_down.settings.erase(key)
		check(Proto.parse_ctl(Proto.encode_ctl({"t": "lobby", "lobby": cut_down})).is_empty(), "a lobby without %s is refused" % key)
	var cpu := lob.duplicate(true)
	cpu.players[1]["kind"] = "cpu"
	check(Proto.parse_ctl(Proto.encode_ctl({"t": "lobby", "lobby": cpu})).is_empty(), "a CPU cannot be a custom fighter")
	for bad: Variant in [5, [], {}, {"stats": {"power": 1.5}}, {"stats": [6]}, {"gear": {"weapon": {"damage": 9}}}, {"Name": "x"}, {"name": "x".repeat(65)}, {"look": {"a": 1e12}}]:
		check(Proto.parse_ctl(Proto.encode_ctl({"t": "loadout", "char": "noel", "rarity": "standard", "name": "A", "custom": bad})).is_empty(), "custom shape %s is refused" % [str(bad).left(40)])
	check([Proto.character_allowed("mastergeorge", 0), Proto.character_allowed("mastergeorge", 1), Proto.character_allowed("younggeorge", 1), Proto.character_allowed("younggeorge", 2), Proto.character_allowed("noel", 2)] == [true, false, true, false, true], "No George levels")

	check(Proto.clean_text("  hi\n\u0007 there\u202E \u200B!  ") == "hi there !", "chat lines are cleaned (%s)" % Proto.clean_text("  hi\n\u0007 there\u202E \u200B!  "))
	check(Proto.clean_text("x".repeat(900)).length() == Proto.TEXT_MAX and Proto.clean_text(7) == "" and Proto.clean_text(" \t\n") == "", "chat length and type are bounded")
	var emoji := "gg " + String.chr(0x1F44A)
	check(Proto.parse_ctl(Proto.encode_ctl({"t": "say", "text": emoji, "team": false, "aud": ""})).get("text") == emoji and Proto.clean_text(emoji) == emoji, "emoji pass")
	for bytes: Array in [[0xF0, 0x80, 0x80, 0x80], [0xF4, 0x90, 0x80, 0x80], [0xF5, 0x80, 0x80, 0x80], [0xF0, 0x9F, 0x91], [0xED, 0xA0, 0x80]]:
		check(not Proto.utf8_ok(PackedByteArray(bytes)), "broken text %s is refused" % [bytes])

	var frame := PackedByteArray([1, 2, 3])
	var aud := "0123456789abcdef"
	var out := Proto.decode_voice(Proto.encode_voice(frame, 65537, true, aud), false)
	check(out == {"seq": 1, "team": true, "aud": aud, "id": "", "bytes": frame}, "voice from a guest carries its audience")
	out = Proto.decode_voice(Proto.encode_voice(frame, 9, false, aud, "00ff00ff00ff00ff"), true)
	check(out == {"seq": 9, "team": false, "aud": aud, "id": "00ff00ff00ff00ff", "bytes": frame}, "voice from the host names the speaker")
	out = Proto.decode_voice(Proto.encode_voice(frame, 9, true, aud, "00ff00ff00ff00ff"), true)
	check(out.id == "00ff00ff00ff00ff" and out.aud == aud and out.bytes == frame, "both together")
	check(Proto.decode_voice(PackedByteArray([6, 0, 0, 0, 1, 2, 3, 4, 5, 6, 7, 8]), false).is_empty(), "voice without a payload behind the audience is refused")
	for bad: Dictionary in [{"team": true, "aud": ""}, {"team": true, "aud": "xyz"}, {"team": false, "aud": aud}, {"team": true}]:
		var line := {"t": "say", "text": "x"}
		line.merge(bad)
		check(Proto.parse_ctl(Proto.encode_ctl(line)).is_empty(), "a line with audience %s is refused" % [bad])
	var people := [{"id": "aa", "team": 1, "connected": true, "slot": 0}, {"id": "bb", "team": 1, "connected": true, "slot": 1}, {"id": "cc", "team": 2, "connected": true, "slot": 2}]
	var known := Proto.audience(people)
	var turned := people.duplicate(true)
	turned.reverse()
	turned.append({"id": "dd", "team": 1, "connected": true, "kind": "cpu"})
	check(Proto.is_hex(known, 16) and Proto.audience(turned) == known, "the audience ignores order, slots and CPUs")
	var listening := people.duplicate(true)
	listening[2]["voice"] = true
	check(Proto.audience(listening) == known and Proto.audience(listening, true) != Proto.audience(people, true), "who is listening counts for voice only")
	# The global chat validates messages of the same name with its own list of fields.
	var elsewhere := {"say": {"text": ["s", 50]}, "hello": {"name": ["s", 16]}, "votes": {"n": ["i", 0, 9]}}
	check(Proto.validate({"t": "say", "text": "x"}, elsewhere) == {"t": "say", "text": "x"} and Proto.validate({"t": "hello", "name": "A"}, elsewhere) == {"t": "hello", "name": "A"} \
			and Proto.validate({"t": "votes", "n": 3}, elsewhere) == {"t": "votes", "n": 3}, "room rules do not leak into other lists of messages")
	for change: Array in [[1, "team", 2], [1, "connected", false], [2, "team", 1], [1, "id", "ee"]]:
		var other := people.duplicate(true)
		other[change[0]][change[1]] = change[2]
		check(Proto.audience(other) != known, "it changes with %s" % change[1])
	var full := PackedByteArray()
	full.resize(Proto.VOICE_MAX)
	check(not Proto.decode_voice(Proto.encode_voice(full, 0, false, aud), false).is_empty(), "largest voice frame accepted")
	full.append(0)
	check(Proto.decode_voice(Proto.encode_voice(full, 0, false, aud), false).is_empty() and Proto.decode_voice(Proto.encode_voice(PackedByteArray(), 0, false, aud), false).is_empty(), "too large and empty frames refused")
	var rng := RandomNumberGenerator.new()
	rng.seed = 200
	var leaked := 0
	for i in 5000:
		var b := PackedByteArray()
		b.resize(rng.randi() % 40)
		for k in b.size():
			b[k] = rng.randi() & 255
		for from_host: bool in [false, true]:
			var d := Proto.decode_voice(b, from_host)
			if not d.is_empty() and (b[0] != (7 if from_host else 6) or b[1] > 1 or d.bytes.is_empty()):
				leaked += 1
	check(leaked == 0, "5000 random voice packets")


func george() -> void:
	var group := await open(3)
	var host: Node = group[0]
	var guest: Node = group[1]
	guest.set_loadout("kyle", "rare")
	await settle(group)
	guest.set_ready(true)
	guest.set_loadout("mastergeorge", "grandmaster")
	await frames()
	check(guest.get_meta("refused").size() == 1 and guest.get_meta("refused")[0][0] == "no_george" and guest._me.char == "kyle", "Master George is refused with a reason: %s" % [guest.get_meta("refused")])
	check(seat(host, 1).char == "kyle" and seat(host, 1).ready, "the previous fighter and Ready stay")
	guest._send({"t": "loadout", "char": "mastergeorge", "rarity": "grandmaster", "name": "Guest1", "gear": {}})
	await frames()
	check(seat(host, 1).char == "kyle" and seat(group[2], 1).char == "kyle", "a modified guest cannot take him either")
	guest.set_loadout("younggeorge", "rare")
	await settle(group)
	check(seat(host, 1).char == "younggeorge" and same_everywhere(group), "Young George is allowed by the default rule")
	host.set_loadout("younggeorge", "standard")
	host.set_match_settings({"no_george": 2})
	await settle(group)
	check(not seat(host, 0).char in Proto.GEORGES and not seat(host, 1).char in Proto.GEORGES and same_everywhere(group), "excluding both replaces everybody who had one")
	check(host.get_meta("refused").size() == 1 and guest.get_meta("refused").size() == 2 and "playing" in guest.get_meta("refused")[1][1], "both are told once: %s" % [guest.get_meta("refused")[-1]])
	check(await start(group) and await play(group, 35), "the room can start after the replacement")
	await close_all()

	group = await open(2)
	host = group[0]
	guest = group[1]
	host.set_match_settings({"no_george": 0})
	await settle(group)
	guest.set_loadout("mastergeorge", "transcendent")
	host.set_loadout("noel", "grandmaster")
	await settle(group)
	check(seat(host, 1).char == "mastergeorge" and seat(host, 1).rarity == "grandmaster" and seat(host, 0).rarity == "standard" and same_everywhere(group), "Grandmaster belongs to Master George and he has nothing else")
	check(await start(group), "a room that allows him starts")
	check(guest.get_meta("cfg").players[1].char == "mastergeorge" and guest._cfg_check(guest.get_meta("cfg")) == host._cfg_check(host.get_meta("cfg")), "both sides agree on him")
	await close_all()

	# Equipped before joining: the rules of the room are only known afterwards.
	group = await open(1)
	host = group[0]
	guest = make("Late")
	listen(guest)
	var w := pair(host, guest)
	guest._load_identity({"char": "mastergeorge", "rarity": "grandmaster"})
	guest._cid = "ab".repeat(16)
	guest._pub = "late"
	guest._room = host._room.duplicate()
	guest._set_state(guest.S.CONNECTING)
	guest._attempt = {"nj": "cd".repeat(16), "link": w[1]}
	host._pending[w[0]] = {"nj": guest._attempt.nj, "cid": guest._cid, "pub": "late", "slot": -1, "at": Time.get_ticks_msec(), "resume": false}
	guest._on_link_open(w[1])
	await until(func() -> bool: return guest.state == guest.S.LOBBY)
	await settle([host, guest])
	check(guest.get_meta("refused").size() == 1 and seat(host, 1).char != "mastergeorge" and guest._me.char == seat(host, 1).char, "joining with Master George ends with an allowed fighter")
	check(await start([host, guest]), "and that player can start")
	await close_all()


func george_cpus() -> void:
	var group := await open(1, 3)
	var host: Node = group[0]
	host.add_cpu("mastergeorge", "hard")
	host.set_cpu(1, "mastergeorge", "hard", 0)
	check(host.lobby.players.size() == 4 and seat(host, 1).char == "noel" and host.get_meta("refused").size() == 2, "a CPU cannot be Master George")
	for i in range(1, 4):
		host.set_cpu(i, "random", "normal", 0)
	for level in 3:
		host.set_match_settings({"no_george": level})
		var seen := {}
		var wrong := 0
		for number in 600:
			for p: Dictionary in host._build_cfg(host.lobby, number * 7907).players.slice(1):
				seen[p.char] = true
				wrong += int(not Proto.character_allowed(p.char, level) or (p.char == "mastergeorge") != (p.rarity == "grandmaster"))
		var roster: int = root.get_node("Content").character_ids().size()
		check(wrong == 0 and seen.size() == roster - level, "random CPUs with rule %d: %d of %d fighters, none excluded" % [level, seen.size(), roster])
	host.set_match_settings({"no_george": 0})
	host.set_cpu(2, "mastergeorge", "hard", 0)
	check(seat(host, 2).rarity == "grandmaster", "allowed, the CPU gets his tier")
	host.set_match_settings({"no_george": 1})
	check(seat(host, 2).char == "random" and seat(host, 2).rarity == "standard", "forbidden again, that CPU becomes random")
	host.create_room({"lounge": true})
	await close_all()


func customs() -> void:
	var group := await open(3)
	var host: Node = group[0]
	var guest: Node = group[1]
	guest.set_loadout("", "", build())
	check(guest.get_meta("refused").size() == 1 and guest.get_meta("refused")[0][0] == "no_custom", "custom fighters are off in a new room")
	host.set_match_settings({"custom_fighters": true})
	await settle(group)
	guest.set_loadout("", "", build({"gear": {"weapon": "spear", "nonsense": "x"}}))
	host.set_loadout("", "", build({"moveset": "mastergeorge", "ultimate": "kyle", "name": "Host Hero"}))
	await settle(group)
	var p := seat(group[2], 1)
	check(p.get("custom", {}).get("moveset") == "kaden" and p.custom.ultimate == "owen" and p.char == "noel" and p.rarity == "standard" and p.gear == p.custom.gear and not p.custom.gear.has("nonsense"), "a custom fighter reaches the third player normalized: %s" % [p])
	check(seat(guest, 0).get("custom", {}).get("moveset") == "mastergeorge", "Master George's technique is allowed, he himself is not")
	guest.set_loadout("", "", build({"base": "mastergeorge"}))
	check(guest.get_meta("refused")[-1][0] == "no_george" and guest._me.custom.base == "noel", "his body falls under No George Mode")
	check(await start(group) and await play(group, 65), "a match with two custom fighters plays")
	var digest: String = host._cfg_check(host.get_meta("cfg"))
	check(group.all(func(net: Node) -> bool: return net._cfg_check(net.get_meta("cfg")) == digest and net.get_meta("cfg").players[1].custom == p.custom and not net.get_meta("cfg").players[2].has("custom") and net.create_session().stats.desyncs == 0), "everybody plays the same builds")
	var changed: Dictionary = host.get_meta("cfg").duplicate(true)
	changed.players[1].custom.stats.jump = 5
	check(host._cfg_check(changed) != digest, "one star more or less changes the start check")
	var compiled: Array = root.get_node("Content").loadouts_for(host.get_meta("cfg"))
	check(compiled[1].get("ultimate_id") == "owen" and compiled[1].id == "noel" and compiled[1].stars.jump == 6, "the compiled fighter has the chosen body, stars and ultimate")
	for net: Node in group:
		finish(net)
	for net: Node in group:
		net.vote_rematch(true)
	check(await until(func() -> bool: return group.all(func(net: Node) -> bool: return net.get_meta("starts") == 2)), "rematch with the same builds")
	for net: Node in group:
		finish(net)
	host.return_to_lobby()
	await until(func() -> bool: return all_state(group, host.S.LOBBY))
	host.set_match_settings({"custom_fighters": false})
	await settle(group)
	check(host.lobby.players.all(func(q: Dictionary) -> bool: return not q.has("custom")) and same_everywhere(group) and guest.get_meta("refused")[-1][0] == "no_custom", "switching them off again replaces them")
	check(await start(group), "and the room still starts")
	await close_all()

	# Where Master George is allowed, a build on his body still gets nothing of his.
	group = await open(2)
	host = group[0]
	guest = group[1]
	host.set_match_settings({"custom_fighters": true, "no_george": 0})
	await settle(group)
	guest.set_loadout("mastergeorge", "grandmaster", build({"base": "mastergeorge", "moveset": "mastergeorge", "ultimate": "mastergeorge"}))
	host.set_loadout("mastergeorge", "grandmaster")
	await settle(group)
	check(seat(host, 1).char == "mastergeorge" and seat(host, 1).rarity == "standard" and seat(host, 0).rarity == "grandmaster", "his body in a custom build sits as standard, he himself as Grandmaster")
	check(await start(group), "that room starts")
	for net: Node in group:
		var fighters: Array = net.get_meta("cfg").players
		check(fighters[1].rarity == "standard" and fighters[1].has("custom") and fighters[0].rarity == "grandmaster" and not fighters[0].has("custom"), "the match config of slot %d says the same" % net.local_slot())
	compiled = root.get_node("Content").loadouts_for(host.get_meta("cfg"))
	check(compiled[1].rarity == "standard" and compiled[1].stars.power == Custom.preset("Aerial Specialist").power and compiled[0].rarity == "grandmaster" and compiled[0].stars.power == 7, "and so do the compiled fighters (power %d and %d)" % [compiled[1].stars.power, compiled[0].stars.power])
	await close_all()


func forged_customs() -> void:
	var group := await open(2)
	var host: Node = group[0]
	var guest: Node = group[1]
	host.set_match_settings({"custom_fighters": true})
	guest.set_loadout("kyle", "rare")
	await settle(group)
	var stats := func(changes: Dictionary) -> Dictionary:
		var out := Custom.preset("Balanced Fighter")
		out.merge(changes, true)
		return out
	var forged := {
		"45 stars": {"stats": stats.call({"power": 5})}, "43 stars": {"stats": stats.call({"power": 3})}, "seven stars": {"stats": stats.call({"power": 7, "speed": 1})},
		"two sixes": {"stats": stats.call({"power": 6, "speed": 6, "jump": 2, "weight": 2})}, "zero": {"stats": stats.call({"power": 0, "speed": 6, "jump": 6})},
		"an extra stat": {"stats": stats.call({"luck": 0})}, "a missing stat": {"stats": {"power": 4}}, "unknown moveset": {"moveset": "nobody"},
		"unknown ultimate": {"ultimate": "../x"}, "no name": {"name": "\u200B"}, "a giant": {"height_cm": 999}}
	for what: String in forged:
		guest._send({"t": "loadout", "char": "kaden", "rarity": "transcendent", "name": "Guest1", "gear": {}, "custom": build(forged[what])})
		await frames(3)
		check(seat(host, 1).char == "kyle" and seat(host, 1).rarity == "rare" and not seat(host, 1).has("custom"), "%s: the host keeps the old seat" % what)
	guest.set_loadout("", "", build({"stats": stats.call({"power": 6})}))
	check(guest.get_meta("refused").size() == 1 and guest.get_meta("refused")[0][0] == "bad_custom", "an honest game refuses it before sending")
	guest._send({"t": "loadout", "char": "kaden", "rarity": "transcendent", "name": "Guest1", "gear": {"power": "x"}, "custom": build()})
	await frames(3)
	check(host._peers[1].bad == 1 and seat(host, 1).char == "kyle", "made up gear keys count as a broken message")
	guest._send({"t": "loadout", "char": "kaden", "rarity": "transcendent", "name": "Guest1", "gear": {}, "custom": build({"width_pct": 5})})
	await frames(3)
	check(seat(host, 1).get("custom", {}).get("width_pct", 0) >= 80 and seat(host, 1).rarity == "standard", "size and rarity come from the build, not from the message")
	await close_all()


## The host decides, but a guest does not follow it into a match that breaks the agreed rules.
func host_cheats() -> void:
	for what: String in ["", "mastergeorge", "custom", "rarity"]:
		var group := await open(2)
		var host: Node = group[0]
		var guest: Node = group[1]
		await settle(group)
		guest.set_ready(true)
		await frames()
		var p: Dictionary = host.lobby.players[0]
		if what == "custom":
			p.merge({"custom": Custom.validated(build()), "char": "noel", "gear": {}}, true)
		elif what == "rarity":
			p.rarity = "grandmaster"
		elif what != "":
			p.merge({"char": what, "rarity": "grandmaster"}, true)
		host._sync_lobby()
		await frames()
		host._start = {}
		host._begin_match()
		await frames(8)
		if what == "":
			check(guest.state == guest.S.IN_MATCH and host.state == host.S.IN_MATCH, "the same steps with legal seats do start a match")
		else:
			check(guest.state == guest.S.LOBBY and host.state != host.S.IN_MATCH, "a host with a forbidden seat (%s) gets no match" % what)
		await close_all()


func text() -> void:
	var group := await open(4)
	var host: Node = group[0]
	var ids: Array = host.lobby.players.map(func(p: Dictionary) -> String: return p.id)
	check(group[2].send_room_text(" hello\u202E  all ") == "", "a guest writes")
	await frames()
	check(group.all(func(net: Node) -> bool: return net.get_meta("texts") == [[2, ids[2], "hello all", false]]), "everybody sees it once with the right sender, the writer too")
	check(host.send_room_text("hi") == "" and host.send_room_text("  ") == "empty" and host.send_room_text("x", true) == "no_team", "the host writes, empty and team lines without a team are refused")
	await frames()
	check(group.all(func(net: Node) -> bool: return net.get_meta("texts").size() == 2 and net.get_meta("texts")[1] == [0, ids[0], "hi", false]), "the host's line arrives everywhere")
	for net: Node in group:
		net.get_meta("texts").clear()
	# Forged senders: extra fields are dropped, and only the host may use "said".
	group[1]._link.send_ctl(JSON.stringify({"t": "say", "text": "fake", "team": false, "aud": "", "id": ids[3], "from": 3}).to_utf8_buffer())
	group[1]._send({"t": "said", "id": ids[3], "text": "fake", "team": false, "aud": ""})
	await frames()
	check([host, group[2], group[3]].all(func(net: Node) -> bool: return net.get_meta("texts") == [[1, ids[1], "fake", false]]), "a guest can only write as itself")
	for i in 4:
		host.set_team(i, [1, 2, 1, 2][i])
		host.lobby.players[i].ready = false
	await settle(group)
	for net: Node in group:
		net.get_meta("texts").clear()
	check(group[1].can_team_talk() and group[1].send_room_text("go left", true) == "", "a team line")
	await frames()
	check(group[3].get_meta("texts") == [[1, ids[1], "go left", true]] and host.get_meta("texts").is_empty() and group[2].get_meta("texts").is_empty(), "it reaches the teammate only, the host's game does not show it")
	check(await start(group) and group[1].send_room_text("in the match") == "", "writing works during a match")
	await frames()
	check(group[2].get_meta("texts").size() == 1, "and arrives")
	for net: Node in group:
		finish(net)
	host.return_to_lobby()
	await until(func() -> bool: return all_state(group, host.S.LOBBY))
	group[1].leave_room()
	await settle([host, group[2], group[3]])
	host.get_meta("texts").clear()
	check(group[3].local_slot() == 2 and group[3].send_room_text("moved up") == "", "a seat moved")
	await frames()
	check(host.get_meta("texts") == [[2, ids[3], "moved up", false]], "the id stays with the player when the slot changes")
	check(group[1].send_room_text("anybody?") == "offline", "nothing can be sent without a room")
	await close_all()


func text_limits() -> void:
	var group := await open(3)
	var host: Node = group[0]
	var sent := 0
	for i in 20:
		sent += int(group[1].send_room_text("line %d" % i) == "")
	check(sent == 5 and group[1].send_room_text("more") == "rate", "five lines at once, then a pause (%d)" % sent)
	await frames()
	check(group[2].get_meta("texts").size() == 5, "all five arrive")
	for i in 60:
		group[2]._send({"t": "say", "text": "spam %d" % i, "team": false, "aud": ""})
	await frames()
	check(host.get_meta("texts").size() <= 5 + 9 and group[1].get_meta("texts").size() <= 5 + 9 and host._peers.has(2), "the host stops a flood from a modified guest (%d lines got through)" % (host.get_meta("texts").size() - 5))
	await create_timer(1.3).timeout
	check(group[1].send_room_text("again") == "", "after a second one more goes out")
	await close_all()


## Sends something the next check says is dropped. It only proves that if it really left.
func say(net: Node, line: String, team_only: bool) -> void:
	var why: String = net.send_room_text(line, team_only)
	if why != "":
		check(false, "setup: \"%s\" was not sent (%s)" % [line, why])


func speak(net: Node, frame: PackedByteArray, team_only: bool) -> void:
	if not net.send_voice(frame, team_only):
		check(false, "setup: a voice frame was not sent")


## Nothing written or spoken for one team may reach anybody the sender did not see in it. Messages are held on the
## line here while the roster changes, on the way to the host and on the way from it.
func audience() -> void:
	var frame := PackedByteArray([4, 2])
	var teams := func(host: Node, list: Array) -> void:
		for i in list.size():
			host.set_team(i, list[i])
	var clear := func(group: Array) -> void:
		for net: Node in group:
			for key: String in ["texts", "frames", "unsaid"]:
				net.get_meta(key).clear()
			net._budgets.clear() # so that no line is held back by the limit instead of the audience
	var got := func(net: Node) -> int: return net.get_meta("texts").size() + net.get_meta("frames").size()

	# Slots: 0 host, 1 sender, 2 old teammate, 3 outsider.
	var group := await open(4)
	var host: Node = group[0]
	for net: Node in group:
		net.set_voice(true)
	teams.call(host, [2, 1, 1, 2])
	await settle(group)
	check(group[1].send_room_text("control", true) == "" and group[1].send_voice(frame, true), "control: a team line and a frame")
	await frames()
	check(got.call(group[2]) == 2 and got.call(host) == 0 and got.call(group[3]) == 0, "without a change they reach the teammate and nobody else")

	clear.call(group)
	say(group[1], "for slot 2 only", true)
	speak(group[1], frame, true)
	teams.call(host, [2, 1, 2, 1]) # before the host reads them
	await settle(group)
	check(got.call(group[3]) == 0 and got.call(group[2]) == 0 and got.call(host) == 0, "to the host: teammate and outsider swapped, neither gets the old message")
	check(group[1].get_meta("unsaid") == ["changed"], "the sender hears that the line reached nobody")

	teams.call(host, [2, 1, 1, 2])
	await settle(group)
	clear.call(group)
	say(group[1], "host is not in this team", true)
	speak(group[1], frame, true)
	host.set_team(0, 1)
	await settle(group)
	check(got.call(host) == 0 and got.call(group[2]) == 0, "to the host: the host joining the team does not see it either")

	teams.call(host, [2, 1, 1, 2])
	await settle(group)
	clear.call(group)
	say(group[1], "same people again", true)
	host.set_team(2, 2)
	host.set_team(2, 1)
	await settle(group)
	check(group[2].get_meta("texts").size() == 1 and got.call(group[3]) == 0, "changed and changed back: the audience is the same, the line arrives")

	# From the host. The unreliable channel can deliver a frame after the lobby that followed it.
	clear.call(group)
	var spoken := Proto.encode_voice(frame, 50, true, host.voice_audience(), host.lobby.players[1].id)
	group[2]._on_voice_channel(group[2]._link, spoken)
	check(group[2].get_meta("frames").size() == 1, "control: the frame is good for the current teams")
	host.set_team(2, 2)
	await settle(group)
	group[2]._on_voice_channel(group[2]._link, spoken)
	host.set_team(2, 1)
	host.set_team(3, 1)
	await settle(group)
	for net: Node in [group[2], group[3]]:
		net._on_voice_channel(net._link, spoken)
	check(group[2].get_meta("frames").size() == 1 and got.call(group[3]) == 0, "from the host: a late frame counts for neither the one who left nor the one who joined")

	# A bound audience: the player began to type or talk before the change.
	teams.call(host, [2, 1, 1, 2])
	await settle(group)
	clear.call(group)
	var bound: String = group[1].team_audience()
	check(bound == host.team_audience() and bound == group[3].team_audience(), "every machine works out the same audience")
	var spoken_for: String = group[1].voice_audience()
	check(spoken_for == host.voice_audience() and spoken_for != bound, "and the same for voice")
	check(group[1].send_room_text("bound", true, bound) == "" and group[1].send_voice(frame, true, spoken_for), "accepted while nothing changed")
	teams.call(host, [2, 1, 2, 1])
	await settle(group)
	clear.call(group)
	check(group[1].send_room_text("bound", true, bound) == "changed" and not group[1].send_voice(frame, true, spoken_for), "refused before sending once the team is another one")
	await frames()
	check(group.all(func(net: Node) -> bool: return got.call(net) == 0), "and nothing left this machine")

	# Room voice: who switches voice on, or comes in, does not hear what was said before the speaker could see it.
	teams.call(host, [0, 0, 0, 0])
	group[3].set_voice(false)
	await settle(group)
	clear.call(group)
	speak(group[1], frame, false)
	host.lobby.players[3].voice = true
	host._sync_lobby()
	group[3]._voice_on = true
	await settle(group)
	check(group.all(func(net: Node) -> bool: return got.call(net) == 0), "to the host: a frame from before somebody listened in is dropped")
	check(group[1].send_voice(frame), "the next one")
	await frames()
	check(got.call(group[3]) == 1 and got.call(group[2]) == 1 and got.call(host) == 1, "is heard by everybody the speaker sees")
	var before := Proto.encode_voice(frame, 60, false, host.voice_audience(), host.lobby.players[1].id)
	group[2].set_voice(false)
	await settle(group)
	clear.call(group)
	group[3]._on_voice_channel(group[3]._link, before)
	check(got.call(group[3]) == 0, "from the host: a frame for the old listeners is dropped")
	group[2].set_voice(true)
	await settle(group)

	# Somebody else takes the seat of the old teammate.
	teams.call(host, [2, 1, 1, 2])
	await settle(group)
	clear.call(group)
	say(group[1], "for the one who left", true)
	host._peer_gone("left", 2)
	var fresh := make("Fresh")
	listen(fresh)
	join(host, fresh)
	await until(func() -> bool: return fresh.state == fresh.S.LOBBY)
	fresh.set_voice(true)
	host.set_team(3, 1)
	await settle([host, group[1], group[3], fresh])
	check(got.call(fresh) == 0 and got.call(host) == 0 and got.call(group[3]) == 0, "a new player in the old team does not get the line")
	await close_all()

	# Connections. Slot 2 is the teammate of slot 1, slot 3 is alone.
	group = await open(4)
	host = group[0]
	for net: Node in group:
		net.set_voice(true)
	teams.call(host, [2, 1, 1, 3])
	await settle(group)
	say(group[1], "then a third player drops", true)
	speak(group[1], frame, true)
	host._interrupt(3)
	for net: Node in [host, group[1], group[2]]:
		check(got.call(net) == 0, "no early delivery or sender echo before host acceptance")
	host._peers[1].link.poll()
	check(host._peers[2].link.other.get_ref().queue.all(func(m: Array) -> bool: return Proto.parse_ctl(m[1]).get("t") != "said" and m[0] == &"ctl"), "a lost connection anywhere in the room also makes it another audience")
	await settle(group)
	clear.call(group)

	host._interrupt(2)
	check(host.send_room_text("room") == "" and not host._may_hear(0, 2, false), "an interrupted listener is left out, even for the whole room")
	check(host._peers[2].link.other.get_ref().queue.all(func(m: Array) -> bool: return Proto.parse_ctl(m[1]).get("t") != "said"), "nothing is queued for them")
	await until(func() -> bool: return not host._peers[2].interrupted)
	await settle(group)
	check(group[2].get_meta("texts").is_empty(), "and it is not delivered later either")
	clear.call(group)
	say(group[1], "from a sender who is gone", false)
	speak(group[1], frame, false)
	host._interrupt(1)
	host._peers[1].link.poll()
	check(got.call(host) == 0 and host._peers[2].link.other.get_ref().queue.all(func(m: Array) -> bool: return Proto.parse_ctl(m[1]).get("t") != "said"), "an interrupted sender is not passed on")
	await settle(group)
	await frames()
	clear.call(group)
	check(group[1].send_room_text("back", true) == "" and group[1].send_voice(frame, true), "after the reconnect the team talks again")
	await frames()
	check(got.call(group[2]) == 2 and got.call(group[3]) == 0 and got.call(host) == 0, "with the right audience")

	# During a match the teams are fixed, but people can still drop out.
	check(await start(group), "a team match starts")
	clear.call(group)
	speak(group[1], frame, true)
	say(group[1], "in the match", true)
	await frames()
	check(got.call(group[2]) == 2 and got.call(host) == 0 and got.call(group[3]) == 0, "team talk works in a match")
	await close_all()


func voice() -> void:
	var group := await open(4)
	var host: Node = group[0]
	var ids: Array = host.lobby.players.map(func(p: Dictionary) -> String: return p.id)
	var frame := PackedByteArray([9, 8, 7])
	check(group.all(func(net: Node) -> bool: return not net.send_voice(frame)), "voice is off until somebody switches it on")
	group[1].set_voice(true)
	group[2].set_voice(true)
	await settle(group)
	check(host.room_members().map(func(m: Dictionary) -> bool: return m.voice) == [false, true, true, false], "everybody sees who has voice on")
	check(group[1].send_voice(frame), "a guest speaks")
	await frames()
	check(group[2].get_meta("frames") == [[1, ids[1], 1, frame, false]] and group[1].get_meta("frames").is_empty(), "the listener gets the frame with its speaker, there is no echo")
	check(host.get_meta("frames").is_empty() and group[3].get_meta("frames").is_empty(), "whoever has voice off gets nothing")
	host.set_voice(true)
	group[3].set_voice(true)
	for i in 4:
		host.set_team(i, [1, 2, 1, 2][i])
	await settle(group)
	for net: Node in group:
		net.get_meta("frames").clear()
	check(group[1].send_voice(frame, true) and host.send_voice(frame, true), "team voice from a guest and from the host")
	await frames()
	check(group[3].get_meta("frames").map(func(f: Array) -> Array: return [f[0], f[4]]) == [[1, true]] and group[2].get_meta("frames").map(func(f: Array) -> int: return f[0]) == [0] and host.get_meta("frames").is_empty(), "each team hears only itself")
	host.set_team(1, 0)
	await settle(group)
	check(not group[1].send_voice(frame, true), "no team voice without a team")
	# Forged packets straight on the channel.
	for net: Node in group:
		net.get_meta("frames").clear()
	var aud: String = group[1].voice_audience()
	group[1]._link.send_voice(Proto.encode_voice(frame, 5, false, aud, ids[3]))
	group[1]._link.send_voice(Proto.encode_voice(frame, 5, true, aud))
	var broken := Proto.encode_voice(frame, 5, false, aud)
	broken[1] = 9
	group[1]._link.send_voice(broken)
	await frames()
	check(group.all(func(net: Node) -> bool: return net.get_meta("frames").is_empty()), "another speaker's id, a team without a team and broken flags are dropped")
	group[3].set_voice(false)
	await settle(group)
	group[3]._link.send_voice(Proto.encode_voice(frame, 5, false, group[3].voice_audience()))
	await frames()
	check(host.get_meta("frames").is_empty(), "a player shown as silent cannot be heard")
	group[1].leave_room()
	await settle([host, group[2], group[3]])
	group[3].set_voice(true)
	await settle([host, group[2], group[3]])
	group[3]._on_voice_channel(group[3]._link, Proto.encode_voice(frame, 77, false, group[3].voice_audience(), ids[2]))
	check(group[3].get_meta("frames").size() == 1 and group[3].get_meta("frames")[0].slice(0, 2) == [1, ids[2]], "speakers are found by id after seats moved")
	cut(group[2])
	resume(host, group[2])
	await settle([host, group[2], group[3]])
	check(seat(host, 1).voice and group[2].send_voice(frame), "voice stays on over a reconnect")
	host.leave_room()
	host.create_room({"lounge": true})
	check(host._voice_on, "the choice is kept for the next room")
	await close_all()


func voice_limits() -> void:
	var group := await open(3)
	for net: Node in group:
		net.set_voice(true)
	await settle(group)
	var big := PackedByteArray()
	big.resize(Proto.VOICE_MAX + 1)
	check(not group[1].send_voice(big) and not group[1].send_voice(PackedByteArray()), "wrong sizes are not sent")
	big.resize(168)
	var sent := 0
	for i in 200:
		sent += int(group[1].send_voice(big))
	check(sent >= 30 and sent <= 33, "a burst ends at the limit (%d)" % sent)
	for i in 500:
		group[2]._link.send_voice(Proto.encode_voice(big, i, false, group[2].voice_audience()))
	await frames()
	var heard: int = group[1].get_meta("frames").size()
	check(heard >= 50 and heard <= 70 and group[0]._peers.has(2), "the host cuts a voice flood down without ending the game (%d of 500)" % heard)
	await create_timer(1.2).timeout
	# The suggested codec: 168 bytes every 20 ms.
	group[2].get_meta("frames").clear()
	sent = 0
	var began := Time.get_ticks_msec()
	while Time.get_ticks_msec() - began < 2000:
		if sent < (Time.get_ticks_msec() - began) / 20:
			sent += int(group[1].send_voice(big))
		await process_frame
	await frames()
	check(sent >= 95 and group[2].get_meta("frames").size() == sent, "two seconds of ordinary speech pass complete (%d frames)" % sent)
	await close_all()


func voice_in_match() -> void:
	var group := await open(3, 1)
	for net: Node in group:
		net.set_voice(true)
	await settle(group)
	check(await start(group), "a match with voice starts")
	var frame := PackedByteArray()
	frame.resize(168)
	var spoken := [0]
	var ok: bool = await until(func() -> bool:
		var done := true
		for net: Node in group:
			spoken[0] += int(net.send_voice(frame))
			step(net)
			done = done and net.create_session().tick >= 240
		return done, 40.0)
	check(ok and spoken[0] > 60, "240 ticks with everybody talking (%d frames)" % spoken[0])
	check(group.all(func(net: Node) -> bool: return net.create_session().stats.desyncs == 0 and net.create_session().stats.bad_packets == 0 and net.create_session().stats.checks > 0 and not net.get_meta("frames").is_empty()), "voice changes nothing in the match")
	await close_all()


## A modified guest that sends as fast as it can must not stop the others.
func flood() -> void:
	var group := await open(3)
	var host: Node = group[0]
	check(await start(group) and await play(group, 35), "three players play")
	var junk := Proto.encode_relay(PackedByteArray([16, 1, 2, 3, 4, 5, 6, 7]), 1, 0)
	var before: int = host.create_session().stats.bad_packets
	for i in 10000:
		group[1]._link.send_input(junk)
	# One sender has a bucket of 3,000, refilling at 1,500/s even while
	# the in-memory link drains. Check that contract on fast and slow hosts.
	var began := Time.get_ticks_msec()
	host._process(0.0)
	var elapsed := Time.get_ticks_msec() - began
	var allowed := 3000 + floori(1500.0 * elapsed / 1000.0)
	var taken: int = host.create_session().stats.bad_packets - before
	check(taken > 0 and taken < 10000 and taken <= allowed, "input limit holds (%d accepted, max %d in %d ms)" % [taken, allowed, elapsed])
	check(await play([host, group[1], group[2]], 90), "the match goes on")
	check(group.all(func(net: Node) -> bool: return net.create_session().stats.desyncs == 0 and net.create_session().stats.max_rollback <= net.Rollback.MAX_ROLLBACK), "without a desync and within ten ticks of rollback")
	await close_all()
