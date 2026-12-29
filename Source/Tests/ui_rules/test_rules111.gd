extends SceneTree
## Headless rules + six-slot integration checks. Run only through qa111.py.

var failed := 0
var passed := 0


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", label])
	if ok:
		passed += 1
	else:
		failed += 1


func _run() -> void:
	await process_frame
	var timeout := create_timer(40)
	timeout.timeout.connect(func() -> void: quit(2))
	var model: GDScript = load("res://Scripts/meta/match_rules.gd")
	var rules_script: GDScript = load("res://UI/widgets/rules_form.gd")
	var battle_script: GDScript = load("res://UI/Screens/battle.gd")
	var lobby_script: GDScript = load("res://UI/Screens/lobby.gd")
	var editor_script: GDScript = load("res://UI/widgets/battle_slot_editor.gd")
	for script: GDScript in [model, rules_script, battle_script, lobby_script, editor_script]:
		check(script != null and script.can_instantiate(), "script compiles: " + script.resource_path)
	if failed > 0:
		quit(1)
		return
	var settings: Node = root.get_node("Settings")
	settings.call("set_value", "reduce_motion", true)
	var legacy: Dictionary = model.normalize({"stocks": 5, "time": 240, "arena": "dojo", "balanced": true, "weapons": false})
	check(legacy.stocks == 5 and legacy.time == 240 and not legacy.weapons, "legacy rules preserve valid values")
	check(legacy.ultimates and legacy.bonuses and not legacy.friendly_fire, "missing expansion flags have backward-compatible defaults")
	var competitive: Dictionary = model.preset("competitive", legacy)
	check(not competitive.weapons and competitive.balanced and not competitive.bonuses, "competitive removes all three advantages")
	var classic: Dictionary = model.preset("classic", competitive)
	check(classic.weapons and classic.ultimates and not classic.balanced and classic.bonuses, "classic restores gameplay defaults")
	check(not model.preset("unarmed").weapons, "unarmed disables weapons")
	check(model.preset("chaos").ultimates and model.preset("chaos").weapons, "chaos enables weapons and ultimates")
	check(model.normalize({"weapon_interval": 0}).weapon_interval > 0, "weapons off never creates a zero interval")
	check(model.teams_for("3v3", 6) == [1, 1, 1, 2, 2, 2], "3v3 teams")
	check(model.teams_for("2v2v2", 6) == [1, 1, 2, 2, 3, 3], "2v2v2 teams")
	check(model.roster_error([{"team": 0}, {"team": 0}]) == "", "FFA zero teams remain opponents")
	check(model.roster_error([{"team": 1}, {"team": 1}]) != "", "allied-only roster cannot start")
	check(model.roster_error([{"team": 1}, {"team": 2, "connected": false}]) != "", "disconnected human prevents start")
	var board_script: GDScript = load("res://UI/widgets/battle_board.gd")
	var format_row: Control = (load("res://UI/widgets/cycler.gd") as GDScript).make("Match format", model.FORMATIONS, "ffa")
	for sample: Array in [[[1, 2, 1, 2, 1, 2], "3v3"], [[1, 1, 2, 2, 3, 3], "2v2v2"], [[1, 2, 2, 1], "2v2"], [[1, 2, 2], "custom"], [[0, 1, 2], "custom"], [[0, 0, 0], "ffa"], [[], "ffa"]]:
		var seats: Array = (sample[0] as Array).map(func(team: int) -> Dictionary: return {"team": team})
		board_script.show_format(format_row, seats)
		check(format_row.call("value") == sample[1], "format row shows %s for teams %s" % [sample[1], sample[0]])
	format_row.call("select", "ffa3")
	board_script.show_format(format_row, [{"team": 0}, {"team": 0}, {"team": 0}])
	check(format_row.call("value") == "ffa3", "a chosen 3-player FFA stays selected")
	board_script.show_format(format_row, [{"team": 0}, {"team": 0}])
	check(format_row.call("value") == "ffa", "a player leaving makes it a plain free-for-all")
	format_row.free()
	var content: Node = root.get_node("Content")
	var arenas: PackedStringArray = content.call("arena_ids")
	check(rules_script.arena_options().size() == arenas.size() + 1, "every content arena plus random is available (%d arenas)" % arenas.size())
	check(model.resolve_arena("random", 12345) == model.resolve_arena("random", 12345), "random arena resolves reproducibly")
	check(arenas.has(model.resolve_arena("random", 12345)), "random arena is a real arena")
	var form: Control = rules_script.new()
	root.add_child(form)
	form.call("load_rules", legacy, false)
	var rows: Dictionary = form.get("_rows")
	# How a room finds its arena only matters online.
	var arena_keys: Array = load("res://Networking/protocol.gd").ARENA_KEYS
	var wanted: Array = model.DEFAULTS.keys().filter(func(key: String) -> bool: return key not in arena_keys) + ["preset"]
	check(rows.size() == wanted.size() and rows.has_all(wanted), "every host rule and the preset have a row (%d)" % rows.size())
	check(rows.values().all(func(c: Control) -> bool: return bool(c.get("disabled"))), "guests cannot edit any rule")
	check(rows.time.call("value") == 240, "legacy custom duration is visible")
	form.call("load_rules", legacy, true)
	form.call("_apply_preset", "chaos")
	check(form.get("requested_slots") == 6, "chaos requests six participants")
	check(not bool(rows.weapons.get("disabled")), "weapons switch remains directly accessible")
	form.queue_free()
	var battle: Control = (load("res://UI/Screens/battle.tscn") as PackedScene).instantiate()
	root.add_child(battle)
	battle.size = Vector2(1920, 1080)
	battle.call("enter", {"mode": "local", "settings": legacy})
	check((battle.get("players") as Array).size() == 2, "custom setup defaults to human plus CPU")
	battle.call("_set_formation", "ffa6")
	var cfg: Dictionary = battle.call("build_config")
	check(cfg.players.size() == 6 and cfg.players.filter(func(p: Dictionary) -> bool: return p.kind == "cpu").size() == 5, "one local human plus five CPUs")
	check(cfg.players[0].local_slot == 0 and cfg.players[5].local_slot == -1, "only humans consume input slots")
	check(cfg.custom and cfg.mode == "local" and cfg.weapons == legacy.weapons, "custom local configuration carries rules")
	check(cfg.players.all(func(p: Dictionary) -> bool: return p.has("gear") and p.has("team") and p.has("difficulty")), "every participant carries gear/team/CPU difficulty")
	battle.call("_set_formation", "3v3")
	cfg = battle.call("build_config")
	check(cfg.players.map(func(p: Dictionary) -> int: return p.team) == [1, 1, 1, 2, 2, 2], "formation applies to actual roster")
	var players: Array = battle.get("players")
	players[3] = {"kind": "human", "char": cfg.players[0].char, "rarity": cfg.players[0].rarity, "team": 2,
		"device": "kb2", "input": {"type": "keyboard", "profile": "kb2"}}
	battle.call("_refresh")
	cfg = battle.call("build_config")
	check(cfg.players[3].local_slot == 1 and battle.call("_input_error") == "", "nonadjacent humans map to sequential local input slots")
	players[3].input.profile = "kb1"
	check(battle.call("_input_error") != "", "duplicate keyboard assignment blocks start")
	players[3].input.profile = "kb2"
	battle.call("_set_formation", "2v2")
	check((battle.get("players") as Array).size() == 4, "smaller presets remove CPUs and preserve local humans")
	var editor: Control = editor_script.new()
	editor.call("setup_slot", {"kind": "cpu", "char": "random", "difficulty": "nightmare", "team": 3}, 1, false)
	root.add_child(editor)
	var selection: Dictionary = editor.call("selection")
	check((content.call("character_ids") as PackedStringArray).has(selection.char) and selection.difficulty == "nightmare" and selection.team == 3, "CPU editor resolves random fighter while preserving level and team")
	editor.queue_free()
	var preference: Dictionary = model.preset("unarmed", {"arena": "random"})
	battle.call("_set_rules", preference)
	cfg = battle.call("build_config")
	check(cfg.arena != "random" and cfg.rules_preference.arena == "random", "random preference survives resolved match config")
	var restored: Control = battle_script.new()
	root.add_child(restored)
	restored.size = Vector2(1920, 1080)
	restored.call("enter", {"config": cfg})
	check((restored.get("players") as Array).size() == 4 and restored.get("settings").arena == "random", "return to custom battle preserves roster and arena preference")
	# A fresh offline Net fixture exercises the real room API without opening signaling.
	var net_script: GDScript = load("res://Networking/net.gd")
	var net: Node = net_script.new()
	root.add_child(net)
	net.set_process(false)
	net.set("_host", true)
	net.set("state", net_script.S.WAITING)
	net.set("_settings", model.normalize({"arena": "random"}))
	var host: Dictionary = net.call("_new_player", 0, {"name": "Rules host", "char": "noel", "rarity": "standard"})
	net.set("lobby", {"code": "TESTER", "host_slot": 0, "players": [host], "settings": model.normalize({"arena": "random"})})
	for i in 5:
		net.call("add_cpu", "noel", "normal", 0)
	check(net.get("lobby").players.size() == 6, "online host can add five CPUs with no guests")
	net.call("add_cpu", "noel", "normal", 0)
	check(net.get("lobby").players.size() == 6, "online CPU additions respect six-fighter capacity")
	net.call("set_cpu", 5, "kyle", "nightmare", 2)
	check(net.get("lobby").players[5].difficulty == "nightmare" and net.get("lobby").players[5].team == 2, "online CPU replacement and team changes use live API")
	net.set_meta("config", {})
	net.connect("match_starting", func(match_config: Dictionary, _slot: int) -> void: net.set_meta("config", match_config))
	net.call("set_ready", true)
	var online_cfg: Dictionary = net.get_meta("config")
	check(online_cfg.get("players", []).size() == 6 and net.get("state") == net_script.S.IN_MATCH, "one online human plus five CPUs starts without remote acknowledgements")
	check(online_cfg.get("arena", "random") != "random" and net.get("lobby").settings.arena == "random", "online arena resolves while room preference remains random")
	net.queue_free()
	for scale: float in [1.0, 1.5]:
		settings.call("set_value", "ui_text_scale", scale)
		var screen: Control = lobby_script.new()
		root.add_child(screen)
		screen.size = Vector2(1920, 1080)
		screen.call("enter", {})
		await process_frame
		await process_frame
		check((screen.get("_cards") as Array).size() == 6, "online lobby has six cards at text scale %.1f" % scale)
		var board: Control = screen.get("_board")
		check(board.get_global_rect().end.x <= 1920 and board.size.x > 900, "board fits 1080p design canvas at text scale %.1f" % scale)
		screen.queue_free()
		await process_frame
	battle.queue_free()
	restored.queue_free()
	await process_frame
	print("RULES111: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)
