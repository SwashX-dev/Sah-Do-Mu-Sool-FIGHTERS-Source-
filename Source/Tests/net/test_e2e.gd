extends SceneTree
## End to end: two separate Godot processes create and join a room by code and play.
## Options after "--": mode=brokers|server|fallback ticks=1500 filter=srflx drop=<tick> leave=<tick>
##   brokers  signaling through the public MQTT brokers over the real internet (default)
##   fallback a self-hosted server is configured but down, so the brokers take over
##   server   signaling through a local copy of "Multiplayer Server" (needs node and npm install)

var opt := {"mode": "brokers", "ticks": "1500", "filter": "", "drop": "0", "leave": ""}
var fails := 0
var pids: Array[int] = []


func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var k := a.get_slice("=", 0)
		if opt.has(k):
			opt[k] = a.substr(k.length() + 1)
	await process_frame
	var dir := OS.get_user_data_dir().path_join("net_test_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	var server := ""
	if opt.mode == "server":
		var port := 20000 + OS.get_process_id() % 20000
		OS.set_environment("PORT", str(port))
		var js := ProjectSettings.globalize_path("res://").path_join("../Multiplayer Server/server.js").simplify_path()
		pids.append(OS.create_process("node", [js]))
		server = "ws://127.0.0.1:%d" % port
		await create_timer(1.0).timeout
	var keep := ""
	if opt.mode == "fallback":
		server = "ws://127.0.0.1:9" # nothing listens here
		keep = "1"
	var t0 := Time.get_ticks_msec()
	var host := spawn("host", dir, ["name=Alpha", "server=" + server, "keep=" + keep])
	var code: String = await wait_file(dir.path_join("host.code"), 25.0)
	check(code.length() == 6, "room created (%s)" % code)
	if code.length() == 6:
		var guest := spawn("guest", dir, ["name=Bravo", "server=" + server, "code=" + code, "keep=" + keep, "drop=" + opt.drop, "leave=" + opt.leave])
		var gt: String = await wait_file(dir.path_join("guest.json"), 110.0)
		var ht: String = await wait_file(dir.path_join("host.json"), 20.0)
		print("INFO total %.1f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
		var h: Variant = JSON.parse_string(ht)
		var g: Variant = JSON.parse_string(gt)
		check(h is Dictionary and g is Dictionary, "both processes reported")
		if h is Dictionary and g is Dictionary:
			judge(h, g)
		var closing := Time.get_ticks_msec() + 8000
		while (OS.is_process_running(host) or OS.is_process_running(guest)) and Time.get_ticks_msec() < closing:
			await create_timer(0.1).timeout
		for p: int in [host, guest]:
			if OS.is_process_running(p):
				OS.kill(p)
	else:
		if OS.is_process_running(host):
			OS.kill(host)
	for p in pids:
		OS.kill(p)
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(1 if fails > 0 else 0)


func judge(h: Dictionary, g: Dictionary) -> void:
	for who: Array in [["host", h], ["guest", g]]:
		var d: Dictionary = who[1].get("diagnostics", {})
		var routes := []
		for r: Dictionary in d.get("routes", []):
			routes.append("%s %s" % [str(r.url).get_slice("/", 2), ("ready in %d ms" % r.ready_after_ms) if r.ready_after_ms >= 0 else "not ready (%s)" % r.error])
		print("INFO %s: keys %s ms, first route %s ms, room %s ms, offer %s ms, connected %s ms, lobby %s ms | %s" % [who[0], d.get("keys_ms"), d.get("first_route_ms"),
				d.get("room_ms", "-"), d.get("offer_ms", "-"), d.get("connected_ms", "-"), d.get("lobby_ms", "-"), ", ".join(routes)])
		var pings: Array = who[1].pings
		var sum := 0.0
		var top := 0.0
		for p: Array in pings:
			sum += p[0]
			top = maxf(top, p[0])
		print("INFO %s: ping average %.0f ms, highest %.0f ms over %d samples, errors %s, simulation %s" % [who[0], sum / maxf(1, pings.size()), top, pings.size(), who[1].errors, who[1].get("sim")])
		if not who[1].get("hitches", []).is_empty():
			print("INFO %s process was paused by the machine: %s" % [who[0], ", ".join(who[1].hitches)])
		for r: Dictionary in who[1].rounds:
			print("INFO %s round: %s" % [who[0], JSON.stringify(r)])
	if opt.leave != "":
		check(h.get("peer_left") == "forfeit", "host told that the guest left mid match (%s)" % h.get("peer_left"))
		return
	if int(opt.drop) > 0:
		var gd: Dictionary = g.get("diagnostics", {})
		check(int(gd.get("reconnects", 0)) == 1, "connection cut mid match and restored (%s ms after the last packet)" % gd.get("reconnect_ms", "-"))
	check(h.errors.is_empty() and g.errors.is_empty(), "no errors")
	check(str(h.get("peer", {}).get("name")) == "Bravo" and str(g.get("peer", {}).get("name")) == "Alpha", "names exchanged")
	check(int(g.get("lobby", {}).get("settings", {}).get("stocks", 0)) == 10, "host settings reached the guest")
	check(h.rounds.size() == 2 and g.rounds.size() == 2, "match and rematch played")
	if h.rounds.size() == 2 and g.rounds.size() == 2:
		for i in 2:
			var a: Dictionary = h.rounds[i]
			var b: Dictionary = g.rounds[i]
			check(a.why == "ok" and a.check_tick == b.check_tick and a.checksum == b.checksum and a.checksum > 0 and a.seed == b.seed, "round %d: equal checksums at tick %d (%08x), same seed" % [i + 1, a.check_tick, int(a.checksum)])
			check(a.desyncs == 0 and b.desyncs == 0 and a.checks >= a.check_tick / 30 - 2, "round %d: %d periodic checks, no desync" % [i + 1, a.checks])
		check(h.rounds[0].seed != h.rounds[1].seed, "rematch uses a new seed")
	check(h.get("result_agreed") == true and g.get("result_agreed") == true, "results cross-checked")
	check(h.get("back_in_lobby") == true and g.get("back_in_lobby") == true, "both returned to the lobby")
	check(h.get("peer_left") == "left", "host told that the guest left")


func spawn(role: String, dir: String, more: Array) -> int:
	var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--log-file", dir.path_join(role + ".log"), "-s", "res://Tests/net/e2e_peer.gd", "--",
			"role=" + role, "dir=" + dir, "ticks=" + opt.ticks, "filter=" + opt.filter]
	args.append_array(more)
	return OS.create_process(OS.get_executable_path(), args)


func wait_file(path: String, seconds: float) -> String:
	var until := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < until:
		if FileAccess.file_exists(path):
			return FileAccess.get_file_as_string(path)
		await create_timer(0.1).timeout
	return ""
