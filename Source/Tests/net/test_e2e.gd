extends SceneTree
## End to end: two separate Godot processes create and join a room by code and play.
## Options after "--": mode=brokers|server|fallback ticks=1500 filter=srflx drop=<tick> leave=<tick>
##   mixed=0 runs staff only, mixed=1 runs staff and swords. By default run both unless testing a disconnect.
##   brokers  signaling through the public MQTT brokers over the real internet (default)
##   fallback a self-hosted server is configured but down, so the brokers take over
##   server   signaling through a local copy of "Multiplayer Server" (needs node and npm install)

const C := preload("res://Scripts/sim/sim_const.gd")
var opt := {"mode": "brokers", "ticks": "1500", "filter": "", "drop": "0", "leave": "", "mixed": ""}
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
	var both: bool = opt.mixed == "" and opt.leave == "" and int(opt.drop) == 0
	await run_pair(server, keep)
	if both and fails == 0:
		opt.mixed = "1"
		opt.ticks = "840"
		await run_pair(server, keep)
	for p in pids:
		OS.kill(p)
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(1 if fails > 0 else 0)


func run_pair(server: String, keep: String) -> void:
	var dir := OS.get_user_data_dir().path_join("net_test_%d_%d" % [OS.get_process_id(), int(opt.mixed == "1")])
	DirAccess.make_dir_recursive_absolute(dir)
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
	for role: String in ["host", "guest"]:
		var path := dir.path_join(role + ".log")
		if not FileAccess.file_exists(path):
			continue
		var log_text := FileAccess.get_file_as_string(path)
		check(not log_text.contains("SCRIPT ERROR"), "%s script ran without errors" % role)
		if fails > 0:
			print("INFO %s: %s" % [role, log_text.right(1200)])
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)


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
			check(a.why == "ok" and b.why == "ok" and a.check_tick == b.check_tick and a.checksum == b.checksum and a.checksum > 0 and a.seed == b.seed, "round %d: equal checksums at tick %d (%08x), same seed" % [i + 1, a.check_tick, int(a.checksum)])
			check(a.desyncs == 0 and b.desyncs == 0 and a.checks >= a.check_tick / 30 - 2, "round %d: %d periodic checks, no desync" % [i + 1, a.checks])
			# Reports come through JSON, which decodes numeric entries as floats.
			var guest := "kaden" if opt.mixed == "1" else "logan"
			check(a.rules == b.rules and a.rules == ["courtyard", true, 10.0, "gavin", guest], "round %d: arena, weapon interval and fighters agree" % [i + 1])
			if h.sim == "match_sim":
				check(a.fresh and b.fresh, "round %d: both started with fresh weapons and meters" % [i + 1])
				if i == 0 and a.check_tick >= 270:
					var want := {"WEAPON_SPAWN/-1": 1.0, "PICKUP/0": 1.0, "DISCARD/0": 1.0, "ULTIMATE/0": 1.0, "ULTIMATE/1": 1.0}
					if opt.mixed == "1":
						want.erase("WEAPON_SPAWN/-1")
						want.merge({"WEAPON_SPAWN/-1/0": 1.0, "WEAPON_SPAWN/-1/%d" % C.OTHER_SITE: 1.0, "PICKUP/1": 1.0, "DISCARD/1": 1.0})
						check_mixed(a.samples, b.samples)
						if a.check_tick >= 840:
							check(a.respawns == b.respawns and a.respawns == [0.0, float(C.OTHER_SITE)], "both peers confirmed the independent staff and sword respawns")
					check(a.cues == want and b.cues == want, "pickup, discard and both timed ultimates shown exactly once on each peer")
		check(h.rounds[0].seed != h.rounds[1].seed, "rematch uses a new seed")
	check(h.get("result_agreed") == true and g.get("result_agreed") == true, "results cross-checked")
	check(h.get("back_in_lobby") == true and g.get("back_in_lobby") == true, "both returned to the lobby")
	check(h.get("peer_left") == "left", "host told that the guest left")


func check_mixed(a: Dictionary, b: Dictionary) -> void:
	var draw: Array = a.get("212", [])
	var discard: Array = a.get("236", [])
	var ok: bool = draw.size() == 2 and discard.size() == 2 and draw == b.get("212") and discard == b.get("236")
	if ok:
		for i in 2:
			ok = ok and draw[i][1] == 1 and draw[i][2] == 1 and draw[i][3] > 0 and draw[i][3] <= C.DRAW_TICKS
			ok = ok and discard[i] == [draw[i][0] - 24.0, 1.0, 0.0, 0.0]
		ok = ok and draw[0][0] < draw[1][0] and draw[0][3] < draw[1][3]
	check(ok, "both peers agree on separate staff and sword clocks, draws and discards")


func spawn(role: String, dir: String, more: Array) -> int:
	var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--log-file", dir.path_join(role + ".log"), "-s", "res://Tests/net/e2e_peer.gd", "--",
			"role=" + role, "dir=" + dir, "ticks=" + opt.ticks, "filter=" + opt.filter, "mixed=" + opt.mixed]
	args.append_array(more)
	return OS.create_process(OS.get_executable_path(), args)


func wait_file(path: String, seconds: float) -> String:
	var until := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < until:
		if FileAccess.file_exists(path):
			return FileAccess.get_file_as_string(path)
		await create_timer(0.1).timeout
	return ""
