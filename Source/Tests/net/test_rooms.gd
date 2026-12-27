extends SceneTree
## Room rules with several Net instances in one process, over a real connection.
## Options after "--": server=<ws url>. Without it the public brokers are used.

const NetScript := preload("res://Networking/net.gd")
const Proto := preload("res://Networking/protocol.gd")

var fails := 0
var server := ""


class OtherVersion extends "res://Networking/net.gd":
	func _version() -> String:
		return "0.9.0"


class OtherContent extends "res://Networking/net.gd":
	func _content_hash() -> String:
		return "modified"


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func make(script: GDScript, who: String) -> Node:
	var n: Node = script.new()
	n.name = "Net" + who
	root.add_child(n)
	n.player_name = who
	if server != "":
		n.config.signaling_url = server
		n.config.mqtt_brokers = []
	n.set_meta("err", "")
	n.set_meta("left", "")
	n.room_error.connect(func(kind: String, text: String) -> void:
		n.set_meta("err", kind)
		print("INFO %s: %s" % [who, text]))
	n.peer_left.connect(func(why: String) -> void: n.set_meta("left", why))
	return n


func until(cond: Callable, seconds: float) -> bool:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		if cond.call():
			return true
		await process_frame
	return false


func err(n: Node) -> String:
	return n.get_meta("err")


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("server="):
			server = a.substr(7)
	await process_frame
	var host := make(NetScript, "Alpha")
	var a := make(NetScript, "Bravo")
	var b := make(NetScript, "Charlie")
	var old := make(OtherVersion, "Delta")
	var mod := make(OtherContent, "Echo")
	a.join_room("K7M")
	check(err(a) == "invalid_code" and a.state == a.S.OFFLINE, "short code refused at once")
	var t := Time.get_ticks_msec()
	b.join_room(Box_code())
	# A pair that finds no usable path: only relay candidates, and no relay is configured.
	var far_host := make(NetScript, "Golf")
	var far := make(NetScript, "Hotel")
	far_host.candidate_filter = "relay"
	far.candidate_filter = "relay"
	far_host.create_room()
	far_host.room_created.connect(func(c: String) -> void:
		far.set_meta("t", Time.get_ticks_msec())
		far.join_room(c))
	host.create_room({"settings": {"stocks": 5, "arena": "../evil"}})
	check(await until(func() -> bool: return host.state == host.S.WAITING, 25.0), "room open")
	var code: String = host.lobby.code
	check(host.lobby.settings.stocks == 5 and host.lobby.settings.arena == "dojo", "bad setting ignored, good one kept")
	old.join_room(code)
	mod.join_room(code.to_lower())
	check(await until(func() -> bool: return err(old) == "version", 25.0), "other version refused with its own message (%s)" % err(old))
	check(await until(func() -> bool: return err(mod) == "content", 25.0), "modified content refused (%s)" % err(mod))
	check(await until(func() -> bool: return err(b) == "not_found", 35.0), "unknown code reported as not found after %.1f s (%s)" % [(Time.get_ticks_msec() - t) / 1000.0, err(b)])
	a.join_room(code.left(3) + "-" + code.right(3))
	check(await until(func() -> bool: return a.state == a.S.LOBBY and host.state == host.S.LOBBY, 30.0), "guest joined with a dash in the code")
	b.set_meta("err", "")
	b.join_room(code)
	check(await until(func() -> bool: return err(b) == "full", 25.0), "third player told the room is full (%s)" % err(b))
	var clash := make(NetScript, "Foxtrot")
	clash.create_room({"code": code})
	check(await until(func() -> bool: return err(clash) != "" or clash.state == clash.S.WAITING, 25.0) and err(clash) == "network", "a second host cannot open the same code")
	# Lobby sync.
	a.set_loadout("kyle", "standard")
	check(await until(func() -> bool: return host.lobby.players[1].char == "kyle", 5.0), "character change reaches the host")
	host.set_match_settings({"stocks": 2, "time": 99999})
	check(await until(func() -> bool: return a.lobby.settings.stocks == 2, 5.0) and a.lobby.settings.time == 420, "settings reach the guest, out of range value ignored")
	a.set_match_settings({"stocks": 9})
	a.set_ready(true)
	check(await until(func() -> bool: return host.lobby.players[1].ready, 5.0) and host.lobby.settings.stocks == 2, "guest can ready up but not change settings")
	host.set_match_settings({"stocks": 3})
	check(await until(func() -> bool: return not a.lobby.players[1].ready, 5.0), "changing settings clears ready")
	# Giving up a match without leaving the room.
	host.set_ready(true)
	a.set_ready(true)
	check(await until(func() -> bool: return a.state == a.S.IN_MATCH and host.state == host.S.IN_MATCH, 8.0), "match starts when both are ready")
	a.return_to_lobby()
	check(await until(func() -> bool: return host.get_meta("left") == "forfeit", 5.0) and host.state == host.S.IN_MATCH, "host told that the guest gave up")
	host.report_result({"winner": 0, "players": []})
	host.return_to_lobby()
	check(host.state == host.S.LOBBY and a.state == a.S.LOBBY and host.lobby.players.size() == 2, "both are back in the lobby")
	# An unrepairable desync ends the match on both sides.
	host.set_ready(true)
	a.set_ready(true)
	check(await until(func() -> bool: return a.state == a.S.IN_MATCH and host.state == host.S.IN_MATCH, 8.0), "second match starts")
	a.create_session().failed = true
	check(await until(func() -> bool: return host.get_meta("left") == "desync" and a.get_meta("left") == "desync", 5.0), "failed recovery ends the match on both sides")
	host.report_result({"winner": -1, "players": []})
	host.return_to_lobby()
	a.leave_room()
	check(host.state == host.S.WAITING, "the room stays open for the next player")
	a.join_room(code)
	check(await until(func() -> bool: return a.state == a.S.LOBBY and host.state == host.S.LOBBY, 30.0), "guest joined again")
	# Hostile guest: junk on both channels must not hurt the host.
	for i in 15:
		a._link.send_ctl(("{\"t\":\"loadout\",\"char\":%d}" % i).to_utf8_buffer())
		a._link.send_input(PackedByteArray([1, 2, 3]))
	a._link.send_ctl(Proto.encode_ctl({"t": "lobby", "lobby": host.lobby.duplicate(true)}))
	await create_timer(0.5).timeout
	check(host.state == host.S.LOBBY and host.lobby.players.size() == 2, "junk ignored")
	for i in 30:
		a._link.send_ctl("{\"t\":\"nonsense\"}".to_utf8_buffer())
	check(await until(func() -> bool: return host.get_meta("left") == "protocol", 5.0) and host.state == host.S.WAITING, "a guest that keeps sending junk is dropped, the room stays open")
	a.leave_room()
	a.set_meta("err", "")
	a.join_room(code)
	check(await until(func() -> bool: return a.state == a.S.LOBBY, 30.0), "the same code works again")
	host.leave_room()
	check(await until(func() -> bool: return err(a) == "closed", 8.0) and a.state == a.S.OFFLINE, "guest told that the host closed the room")
	check(await until(func() -> bool: return err(far) == "connect_failed", 45.0), "no direct path is reported as such (%s, waited up to %.1f s)" % [err(far), (Time.get_ticks_msec() - int(far.get_meta("t", 0))) / 1000.0])
	check(far_host.state == far_host.S.WAITING, "the host keeps waiting after a failed guest")
	for n: Node in [host, a, b, old, mod, clash, far, far_host]:
		n.leave_room()
	await create_timer(0.6).timeout
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(1 if fails > 0 else 0)


func Box_code() -> String:
	return (load("res://Networking/crypto_box.gd") as GDScript).random_code(Proto.ALPHABET, 6)
