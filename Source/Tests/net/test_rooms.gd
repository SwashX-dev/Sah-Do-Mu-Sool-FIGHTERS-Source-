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
	n.match_starting.connect(func(cfg: Dictionary, _slot: int) -> void: n.set_meta("match", cfg))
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


func check_weapon_row(host: Node, guest: Node) -> void:
	# Load the screen after the autoloads are ready, just as App does.
	var screen: Variant = load("res://UI/Screens/lobby.gd")
	var form: Control = screen.RoomRules.new()
	form.load_rules(host.lobby.settings, true)
	form.rules_changed.connect(host.set_match_settings)
	var weapons: Control = form._rows.weapons
	var interval: Control = form._rows.weapon_interval
	check(weapons.value() == true and interval.value() == 20 and not interval.disabled, "weapons start on, every 20 seconds")
	for seconds: int in [30, 10, 20]:
		interval._step(1)
		var synced := await until(func() -> bool: return guest.lobby.settings == host.lobby.settings, 5.0)
		check(synced and guest.lobby.settings.weapons and guest.lobby.settings.weapon_interval == seconds, "weapon interval syncs choice %d" % seconds)
	for on: bool in [false, true]:
		weapons._step(1)
		var synced := await until(func() -> bool: return guest.lobby.settings == host.lobby.settings, 5.0)
		check(synced and guest.lobby.settings.weapons == on and interval.disabled == not on, "weapons switch syncs %s" % on)
	form.load_rules(guest.lobby.settings, false)
	check(weapons.disabled and interval.disabled and interval.value() == 20, "guest sees read-only weapon rows")
	form.free()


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
	check(host._mismatch({"proto": 1, "ver": host._version(), "hash": host._content_hash()}) == "protocol", "pre-expansion protocol cannot enter or resume a match")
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
	# Rooms hold six. test_multi_rooms111 checks that a seventh is refused.
	check(await until(func() -> bool: return b.state == b.S.LOBBY and host.lobby.players.size() == 3, 30.0), "a third player joins the same room (%s)" % err(b))
	b.leave_room()
	check(await until(func() -> bool: return host.lobby.players.size() == 2 and a.lobby.players.size() == 2, 8.0), "the room goes back to two players")
	host.set_meta("left", "")
	var clash := make(NetScript, "Foxtrot")
	clash.create_room({"code": code})
	check(await until(func() -> bool: return err(clash) != "" or clash.state == clash.S.WAITING, 25.0) and err(clash) == "network", "a second host cannot open the same code")
	# Lobby sync.
	await check_weapon_row(host, a)
	host.set_loadout("isaiah", "standard")
	a.set_loadout("logan", "rare")
	check(await until(func() -> bool: return host.lobby.players[1].char == "logan" and a.lobby.players[0].char == "isaiah", 5.0), "expanded roster reaches both peers")
	host.set_match_settings({"stocks": 2, "time": 99999, "arena": "falls", "weapon_interval": 30})
	check(await until(func() -> bool: return a.lobby.settings.stocks == 2, 5.0) and a.lobby.settings.time == 420 and a.lobby.settings.arena == "falls" and a.lobby.settings.weapon_interval == 30, "new arena and interval reach guest, out of range value ignored")
	a.set_match_settings({"stocks": 9, "weapons": false})
	a.set_ready(true)
	check(await until(func() -> bool: return host.lobby.players[1].ready, 5.0) and host.lobby.settings.stocks == 2 and host.lobby.settings.weapons, "guest can ready up but not change settings")
	host.set_match_settings({"weapons": false})
	check(await until(func() -> bool: return not a.lobby.players[1].ready and not a.lobby.settings.weapons, 5.0), "disabling weapons clears ready")
	# Giving up a match without leaving the room.
	host.set_ready(true)
	a.set_ready(true)
	check(await until(func() -> bool: return a.state == a.S.IN_MATCH and host.state == host.S.IN_MATCH, 8.0), "match starts when both are ready")
	if not host.has_meta("match"): # nothing below can run
		print("RESULT FAIL")
		quit(1)
		return
	var cfg: Dictionary = host.get_meta("match")
	var digest: String = host._cfg_check(cfg)
	check(not cfg.weapons and cfg.weapon_interval == 30 and cfg.arena == "falls" and cfg.players[1].rarity == "rare" and a._cfg_check(a.get_meta("match")) == digest, "match configurations agree including disabled weapons and rarity")
	for change: Dictionary in [{"weapons": true}, {"weapon_interval": 20}]:
		var changed := cfg.duplicate(true)
		changed.merge(change, true)
		check(host._cfg_check(changed) != digest, "match handshake checks %s" % [change])
	a.return_to_lobby()
	check(await until(func() -> bool: return host.get_meta("left") == "forfeit", 5.0) and host.state == host.S.IN_MATCH, "host told that the guest gave up")
	host.report_result({"winner": 0, "players": []})
	host.return_to_lobby()
	check(host.state == host.S.LOBBY and a.state == a.S.LOBBY and host.lobby.players.size() == 2, "both are back in the lobby")
	# An unrepairable desync ends the match on both sides.
	host.set_match_settings({"arena": "summit", "weapons": true, "weapon_interval": 10})
	check(await until(func() -> bool: return a.lobby.settings.arena == "summit" and a.lobby.settings.weapons, 5.0), "room can re-enable weapons after a forfeit")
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
