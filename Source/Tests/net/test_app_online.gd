extends SceneTree
## The whole online flow with two complete copies of the game over the public brokers: create a room, join by typing the code,
## change fighter, ready up, fight, compare results, rematch, and one player leaving or crashing.
## Options after "--": end=leave|crash|host_leave|host_crash window=1 (shows both games) shots=<folder>

var opt := {"end": "leave", "window": "", "shots": "", "server": ""}
var fails := 0


func check(good: bool, what: String) -> void:
	print(("PASS " if good else "FAIL ") + what)
	fails += 0 if good else 1


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if opt.has(a.get_slice("=", 0)):
			opt[a.get_slice("=", 0)] = a.substr(a.find("=") + 1)
	await process_frame
	var dir := OS.get_user_data_dir().path_join("app_online_%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	var host := spawn("host", dir)
	var code := await wait_file(dir.path_join("host.code"), 50.0)
	check(code.length() == 6, "host opened a room from the menu")
	var guest := spawn("guest", dir) if code.length() == 6 else -1
	var g := {}
	var h := {}
	if guest > 0:
		var end := Time.get_ticks_msec() + 180000
		while Time.get_ticks_msec() < end and (g.is_empty() or h.is_empty()):
			g = as_dict(await wait_file(dir.path_join("guest.json"), 0.5))
			h = as_dict(await wait_file(dir.path_join("host.json"), 0.5))
			if str(g.get("failed", "")) != "" or str(h.get("failed", "")) != "":
				break
	await create_timer(1.5).timeout
	for p: int in [host, guest]:
		if p > 0 and OS.is_process_running(p):
			OS.kill(p)
	judge(h, g)
	for role: String in ["host", "guest"]:
		var text := FileAccess.get_file_as_string(dir.path_join(role + ".log"))
		var bad := 0
		for line in text.split("\n"):
			if line.contains("SCRIPT ERROR") or line.begins_with("ERROR") or line.begins_with("USER ERROR"):
				bad += 1
				if bad <= 5:
					print("INFO %s log: %s" % [role, line])
		check(not text.contains("SCRIPT ERROR"), "%s log has no script errors" % role)
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	DirAccess.remove_absolute(dir)
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(1 if fails > 0 else 0)


func judge(h: Dictionary, g: Dictionary) -> void:
	for who: Array in [["host", h], ["guest", g]]:
		var d: Dictionary = who[1]
		print("INFO %s: %s, moved %s px, status %s" % [who[0], " > ".join(PackedStringArray(d.get("steps", []))), d.get("moved"), JSON.stringify(d.get("status1", {}))])
		check(not d.is_empty() and str(d.get("failed", "")) == "", "%s went through every step %s" % [who[0], d.get("failed", "no report")])
		check(absf(float(d.get("moved", 0.0))) > 60.0, "%s: the keyboard moves the own fighter" % who[0])
		check(d.get("agreed") == true, "%s: both games agree on the result" % who[0])
	check(h.get("seen_peer") == ["Bravo", "kaden"] and g.get("seen_peer") == ["Alpha", "kyle"], "names and fighters are exchanged: %s %s" % [h.get("seen_peer"), g.get("seen_peer")])
	var hr: Array = h.get("results", [])
	var gr: Array = g.get("results", [])
	if hr.is_empty() or gr.is_empty():
		check(false, "both games reached the results")
		return
	print("INFO result: %s" % JSON.stringify(hr[0]))
	# Each game calls its own fighter "human" and the other one "remote".
	for result: Dictionary in [hr[0], gr[0]]:
		for player: Dictionary in result["players"]:
			player.erase("kind")
	if hr[0]["players"] != gr[0]["players"]:
		print("INFO guest result: %s" % JSON.stringify(gr[0]))
	check(hr[0]["winner"] == gr[0]["winner"] and hr[0]["players"] == gr[0]["players"] and hr[0]["duration_ticks"] == gr[0]["duration_ticks"], "the results screens show the same winner and numbers")
	check(int(hr[0]["local_slot"]) == 0 and int(gr[0]["local_slot"]) == 1, "each player sees their own side")
	var pay := func(award: Dictionary) -> int: return int(award.get("base", -1))
	check([pay.call(h.get("award", {})), pay.call(g.get("award", {}))] in [[150, 50], [50, 150], [50, 50]], "winner and loser are paid: %s %s" % [h.get("award"), g.get("award")])
	var host_left: bool = opt.end.begins_with("host_")
	var survivor := gr if host_left else hr
	if survivor.size() > 1:
		var want := "forfeit" if opt.end.ends_with("leave") else "disconnect"
		check(survivor[1]["reason"] == want and int(survivor[1]["winner"]) == (1 if host_left else 0), "the player who stayed wins by %s (%s)" % [want, survivor[1]["reason"]])
	else:
		check(false, "the remaining player reached results after the opponent left")


func spawn(role: String, dir: String) -> int:
	var args := ["--path", ProjectSettings.globalize_path("res://"), "--log-file", dir.path_join(role + ".log"), "-s", "res://Tests/net/app_peer.gd", "--",
			"role=" + role, "dir=" + dir, "end=" + opt.end, "shots=" + opt.shots, "server=" + opt.server]
	if opt.window == "":
		args.push_front("--headless")
	return OS.create_process(OS.get_executable_path(), args)


func as_dict(text: String) -> Dictionary:
	# A poll expires every half second until the peer finishes its match.
	if text.is_empty():
		return {}
	var v: Variant = JSON.parse_string(text)
	return v if v is Dictionary else {}


func wait_file(path: String, seconds: float) -> String:
	var end := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < end:
		if FileAccess.file_exists(path):
			return FileAccess.get_file_as_string(path)
		await create_timer(0.1).timeout
	return ""
