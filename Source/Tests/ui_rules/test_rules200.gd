extends SceneTree
## No George Mode, custom fighters in custom matches and rooms, the roster of fifteen, and the way from
## a room lobby to text and voice chat and back. Run only through qa111.py.

const MASTER := "mastergeorge"
const YOUNG := "younggeorge"

var failed := 0
var passed := 0
var finished: PackedStringArray = [] ## A script error ends a section early without failing a check.
var model: GDScript
var custom_script: GDScript
var save: Node
var content: Node
var app: Node
var net: Node


## Stands in for the chat and voice services, so no connection or microphone is used.
class Service extends Node:
	signal changed()
	var opened := 0
	var waiting := 0
	func open_room() -> void: opened += 1
	func unread(_channel: String) -> int: return waiting


func _initialize() -> void:
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	print("%s %s" % ["PASS" if ok else "FAIL", label])
	if ok:
		passed += 1
	else:
		failed += 1


## A legal 44-star build. `change` replaces top-level fields.
func build(change: Dictionary = {}) -> Dictionary:
	var data := {"name": "Test Hero", "base": "noel", "moveset": "kaden", "ultimate": "owen",
		"stats": custom_script.preset("Aerial Specialist"), "gear": {"outfit": "hoodie"}}
	data.merge(change, true)
	return data


func fighters(row: Control) -> Array:
	return (row.get("options") as Array).map(func(o: Array) -> String: return str(o[0]))


func settle() -> void:
	while app.get("_busy"):
		await process_frame
	await process_frame


func _run() -> void:
	await process_frame
	create_timer(150).timeout.connect(func() -> void:
		print("FAIL timed out")
		quit(2))
	model = load("res://Scripts/meta/match_rules.gd")
	custom_script = load("res://Scripts/story/custom_fighter.gd")
	save = root.get_node("Save")
	content = root.get_node("Content")
	app = root.get_node("App")
	net = root.get_node("Net")
	for path: String in ["res://UI/Screens/battle.gd", "res://UI/Screens/lobby.gd", "res://UI/Screens/online.gd", "res://UI/widgets/battle_slot_editor.gd"]:
		var script: GDScript = load(path)
		check(script != null and script.can_instantiate(), "script compiles: " + path)
	if failed > 0 or not model.can_instantiate():
		quit(1)
		return
	root.get_node("Settings").call("set_value", "reduce_motion", true)
	_rules()
	_fighters()
	_offline()
	_editor()
	await _create_pane()
	await _room()
	var sections := PackedStringArray(["rules", "fighters", "offline", "editor", "create", "room"])
	check(finished == sections, "every section ran to its end (%s)" % ", ".join(finished))
	# Let the mixer retire the menu stream before SceneTree tears down.
	root.get_node("AudioDirector").stop_music(0.0)
	await create_timer(0.6).timeout
	print("RULES200: %d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


func _rules() -> void:
	var offline: Dictionary = model.normalize({})
	var room: Dictionary = model.normalize({}, true)
	check(offline.no_george == 1 and room.no_george == 1, "Master George is excluded by default, offline and online")
	check(offline.custom_fighters and not room.custom_fighters, "custom fighters are allowed offline and need the host online")
	for bad: Variant in [3, -1, 1.5, "0", true, null]:
		check(model.normalize({"no_george": bad}).no_george == 1, "invalid No George value %s keeps the default" % str(bad))
	for bad: Variant in [1, "true", null]:
		check(not model.normalize({"custom_fighters": bad}, true).custom_fighters, "invalid custom fighter value %s never opens a room" % str(bad))
	for mode: int in 3:
		var strict: Dictionary = model.preset("competitive", {"no_george": mode})
		check(strict.no_george == maxi(1, mode), "competitive turns No George mode %d into %d" % [mode, maxi(1, mode)])
		check(model.preset("classic", {"no_george": mode}).no_george == mode, "classic leaves No George mode %d alone" % mode)
	# One profile record serves the offline screens and rooms.
	check(model.remember({"no_george": 2, "custom_fighters": true}), "offline rules are saved")
	check(model.remember(model.normalize({"no_george": 0, "stocks": 5}, true), true), "room rules are saved")
	check(model.saved().custom_fighters and model.saved().stocks == 5, "a room without custom fighters keeps them offline")
	model.remember({"custom_fighters": false})
	model.remember(model.normalize({"custom_fighters": true}, true), true)
	check(not model.saved().custom_fighters, "a room with custom fighters does not switch them on offline")
	model.remember({})
	var rules_form: GDScript = load("res://UI/widgets/rules_form.gd")
	for mode: int in 3:
		check(rules_form.summary({"no_george": mode}).contains("No George Mode " + rules_form.george_text(mode)), "the summary names No George mode %d" % mode)
	finished.append("rules")


func _fighters() -> void:
	var ids: PackedStringArray = content.call("character_ids")
	check(ids.size() == 15, "fifteen fighters are installed (%d: %s)" % [ids.size(), ", ".join(ids)])
	for mode: int in 3:
		var banned: Array = [[], [MASTER], [MASTER, YOUNG]][mode]
		var rules: Dictionary = model.normalize({"no_george": mode})
		var wrong: Array = []
		for id in ids:
			if model.fighter_error({"char": id}, rules).is_empty() == (id in banned):
				wrong.append(id)
		check(wrong.is_empty(), "mode %d excludes exactly %s %s" % [mode, banned, wrong])
		var seen := {}
		for i in 600:
			seen[model.random_character(false, rules)] = true
		check(not banned.any(func(id: String) -> bool: return seen.has(id)), "600 random picks in mode %d respect the rule" % mode)
		check(seen.size() == ids.size() - banned.size(), "every allowed fighter can be drawn in mode %d (%d)" % [mode, seen.size()])
		for base: String in ["noel", YOUNG, MASTER]:
			var seat := {"char": base, "custom": build({"base": base})}
			check(model.fighter_error(seat, rules).is_empty() == (base not in banned), "custom fighter with the body of %s in mode %d" % [base, mode])
	var strict: Dictionary = model.normalize({"no_george": 2})
	check(model.fighter_error({"char": "noel", "custom": build({"moveset": MASTER, "ultimate": MASTER})}, strict).is_empty(), "his technique alone stays available to a custom fighter")
	check(not model.fighter_error({"char": "noel", "custom": build()}, model.normalize({"custom_fighters": false})).is_empty(), "custom fighters are refused when they are off")
	var greedy := build()
	greedy.stats = (greedy.stats as Dictionary).duplicate()
	greedy.stats.power = 6
	for bad: Array in [[greedy, "over the star budget"], [build({"base": "nobody"}), "with an unknown body"], [build({"stats": {}}), "without stats"], ["text", "that is not a build"]]:
		check(not model.fighter_error({"char": "noel", "custom": bad[0]}, model.normalize({})).is_empty(), "custom fighter %s is refused" % bad[1])
	check(not model.fighter_error({"char": "nobody"}, strict).is_empty(), "an unknown fighter is refused")
	check(model.fighter_error({"kind": "cpu", "char": "random"}, strict).is_empty(), "a random CPU seat is allowed")
	check(model.roster_error([{"char": "noel"}, {"char": MASTER}], strict).begins_with("Slot 2:"), "the roster message names the seat")
	finished.append("fighters")


func _battle(args: Dictionary) -> Control:
	var battle: Control = (load("res://UI/Screens/battle.tscn") as PackedScene).instantiate()
	root.add_child(battle)
	battle.size = Vector2(1920, 1080)
	battle.call("enter", args)
	return battle


func _offline() -> void:
	save.profile["inventory"] = {"noel": ["standard"], YOUNG: ["standard"], MASTER: ["grandmaster"]}
	save.profile["equipped"] = {"char": MASTER, "rarity": "grandmaster"}
	var battle := _battle({"settings": {}})
	var players: Array = battle.get("players")
	var start: Button = battle.get("_start_button")
	check(players[0].char != MASTER and not start.disabled, "an equipped Master George gives way to an allowed fighter (%s)" % players[0].char)
	battle.free()
	battle = _battle({"settings": {"no_george": 0}})
	players = battle.get("players")
	start = battle.get("_start_button")
	check(players[0].char == MASTER and players[0].rarity == "grandmaster", "without the rule he is chosen in his only form")
	players[1].merge(model.seat_fields(MASTER, "transcendent", false), true)
	battle.call("_refresh")
	var cfg: Dictionary = battle.call("build_config")
	check(cfg.players.all(func(p: Dictionary) -> bool: return p.char == MASTER and p.rarity == "grandmaster"), "he never plays in an ordinary rarity, CPU included")
	check((content.call("loadouts_for", cfg) as Array).size() == 2, "both seats compile")
	battle.call("_set_rules", {"no_george": 1})
	check(players[1].char != MASTER, "the rule replaces a CPU Master George at once (%s)" % players[1].char)
	check(players[0].char == MASTER and start.disabled, "a player keeps the seat but cannot start with him")
	check(str((battle.get("_status") as Label).text).contains("No George Mode"), "the status says why: " + str((battle.get("_status") as Label).text))
	battle.call("_start")
	check(not battle.get("_starting"), "Start refuses a previously selected Master George")
	battle.call("_set_rules", {"no_george": 0})
	check(not start.disabled, "lifting the rule gives the player's choice back")
	# Custom fighters for a person and for a CPU.
	var hero := build()
	players[0].merge(model.seat_fields("noel", "standard", true, hero), true)
	players[1].merge(model.seat_fields("noel", "standard", false, build({"name": "CPU Hero", "base": "kyle"})), true)
	battle.call("_refresh")
	check(not start.disabled, "a match of two custom fighters can start")
	cfg = battle.call("build_config")
	check(cfg.no_george == 0 and cfg.custom_fighters, "the match config carries both rules")
	var seat: Dictionary = cfg.players[0]
	check(seat.char == "noel" and seat.rarity == "standard" and seat.custom.moveset == "kaden" and seat.custom.ultimate == "owen", "the config carries body, moveset and ultimate")
	check(seat.gear == seat.custom.gear and seat.gear.get("outfit") == "hoodie", "a custom fighter wears the gear of the build")
	check(cfg.players[1].custom.base == "kyle" and cfg.players[1].char == "kyle" and cfg.players[1].local_slot == -1, "a CPU can play a custom fighter")
	var compiled: Array = content.call("loadouts_for", cfg)
	check(compiled.size() == 2 and compiled.all(func(l: Dictionary) -> bool: return l.has("custom") and l.ultimate_id == "owen"), "both builds reach the simulation")
	var restored := _battle({"config": cfg})
	check(restored.get("players")[0].custom == seat.custom and not (restored.get("_start_button") as Button).disabled, "coming back from a match keeps the custom fighters")
	restored.free()
	battle.call("_set_rules", {"custom_fighters": false})
	check(not players[1].has("custom") and players[0].has("custom") and start.disabled, "switching custom fighters off replaces the CPU and asks the player")
	battle.call("_set_rules", {})
	players[0].custom.stats.power = 6
	battle.call("_refresh")
	check(start.disabled, "a build changed past its budget cannot start")
	battle.free()
	finished.append("offline")


func _editor() -> void:
	var script: GDScript = load("res://UI/widgets/battle_slot_editor.gd")
	check(custom_script.save_slot(2, build()), "a custom fighter is saved in the third slot")
	var devices := [["kb1", "Keyboard left", {"type": "keyboard", "profile": "kb1"}]]
	for mode: int in 3:
		for kind: String in ["cpu", "human"]:
			var editor: Control = script.new()
			editor.call("setup_slot", {"kind": kind, "char": MASTER, "rarity": "grandmaster"}, 1, true, devices, false, "normal", true, model.normalize({"no_george": mode}))
			root.add_child(editor)
			var offered := fighters(editor.get("_rows").char)
			check(offered.has(MASTER) == (mode == 0) and offered.has(YOUNG) == (mode < 2), "%s fighter list follows mode %d" % [kind, mode])
			check(offered.has("custom:2") and not offered.has("custom:0"), "%s fighter list shows filled custom slots only, mode %d" % [kind, mode])
			var answer: Dictionary = editor.call("selection")
			check((answer.char == MASTER and answer.rarity == "grandmaster") if mode == 0 else (answer.char != MASTER and model.fighter_error(answer, model.normalize({"no_george": mode})).is_empty()), "%s selection in mode %d is legal (%s, %s)" % [kind, mode, answer.char, answer.rarity])
			editor.free()
	var editor: Control = script.new()
	editor.call("setup_slot", {"kind": "cpu", "char": "kyle"}, 1, true, devices, false, "hard", true, model.normalize({}))
	root.add_child(editor)
	if editor.get("_rows").char.call("value") == "kyle":
		editor.get("draft").char = "custom:2"
		editor.call("_refresh")
	var picked: Dictionary = editor.call("selection")
	check(picked.char == "noel" and picked.custom.name == "Test Hero" and picked.rarity == "standard" and picked.difficulty == "hard", "a CPU seat takes the saved custom fighter")
	editor.get("draft").char = "kyle"
	editor.call("_refresh")
	check(not (editor.call("selection") as Dictionary).has("custom"), "going back to a roster fighter leaves no custom data behind")
	editor.free()
	# The seat keeps its fighter after the creator slot was changed.
	custom_script.save_slot(2, build({"name": "Renamed"}))
	editor = script.new()
	editor.call("setup_slot", {"kind": "human", "device": "kb1", "char": "noel", "custom": custom_script.validated(build())}, 0, true, devices, false, "normal", true, model.normalize({}))
	root.add_child(editor)
	check((editor.call("selection") as Dictionary).custom.name == "Test Hero", "an edited creator slot does not swap a seated fighter")
	editor.free()
	editor = script.new()
	editor.call("setup_slot", {}, 1, true, devices, false, "normal", true, model.normalize({"custom_fighters": false}))
	root.add_child(editor)
	check(fighters(editor.get("_rows").char).all(func(id: String) -> bool: return not id.begins_with("custom")), "custom fighters are not offered when they are off")
	editor.free()
	finished.append("editor")


func _seat_room(guest: bool) -> void:
	net.set("_host", not guest)
	net.set("_slot", 1 if guest else 0)
	net.set("state", net.S.LOBBY)
	var rules: Dictionary = model.normalize({}, true)
	net.set("_settings", rules)
	var me: Dictionary = net.call("_new_player", 0, {"name": "Host", "char": "noel", "rarity": "standard"})
	var other: Dictionary = net.call("_new_player", 1, {"name": "Guest", "char": "kyle", "rarity": "standard"})
	net.set("_me", (other if guest else me).duplicate(true))
	net.set("lobby", {"code": "ABCDEF", "host_slot": 0, "players": [me, other], "settings": rules.duplicate(), "lounge": false})


func _create_pane() -> void:
	await app.call("goto", &"online")
	await settle()
	var screen: Control = app.get("screen")
	check(app.get("current") == &"online", "the online screen opens")
	var create: Control = (screen.get("_panes") as Array)[0]
	var row: Array = create.find_children("*", "Control", true, false).filter(func(c: Node) -> bool: return c.get("label_text") == "No George Mode")
	check(row.size() == 1 and row[0].call("value") == 1, "Create Room shows No George Mode")
	if row.size() == 1:
		row[0].call("_step", 1)
		check((screen.get("_quick") as Dictionary).get("no_george") == 2, "its choice goes into the new room")
	for scale: float in [1.0, 1.5]:
		root.get_node("Settings").call("set_value", "ui_text_scale", scale)
		await app.call("goto", &"online")
		await settle()
		screen = app.get("screen")
		for pane: int in [0, 2]:
			screen.call("_show", pane)
			await process_frame
			await process_frame
			var panel: Control = (screen.get("_panes")[pane] as Control).get_parent().get_parent()
			var bottom := panel.get_global_rect().end.y
			var limit := float(1080 - 104)
			check(bottom <= limit, "online pane %d ends above the prompt bar at text scale %.1f (%d of %d)" % [pane, scale, bottom, limit])
	root.get_node("Settings").call("set_value", "ui_text_scale", 1.0)
	finished.append("create")


func _room() -> void:
	_seat_room(false)
	# With a room open the online screen leads on to the lobby. Going round must not collect old listeners.
	for i in 3:
		await app.call("goto", &"online")
		await settle()
	var screen: Control = app.get("screen")
	check(app.get("current") == &"lobby" and screen != null, "the lobby opens")
	var listeners: Array = net.get_signal_connection_list(&"peer_joined").map(func(c: Dictionary) -> Object: return c.callable.get_object())
	check(listeners.count(screen) == 1 and not net.get_signal_connection_list(&"peer_joined").any(func(c: Dictionary) -> bool: return str(c.callable).contains("lambda")), "one lobby listener for joining players, none left over from closed lobbies")
	var george: Control = screen.get("_george")
	check(george.call("value") == 1 and not george.get("disabled"), "the host sees the No George row in the room")
	george.call("_step", 1)
	check(net.lobby.settings.no_george == 2 and not net.lobby.settings.custom_fighters, "the host changes the room rule directly")
	net.call("set_match_settings", {"no_george": 0})
	net.call("add_cpu", MASTER, "normal", 0)
	check(net.lobby.players[2].char == MASTER and net.lobby.players[2].rarity == "grandmaster", "an open room accepts a CPU Master George")
	net.call("set_match_settings", {"no_george": 1})
	check(net.lobby.players[2].char != MASTER, "the host's game removes him when the rule comes back (%s)" % net.lobby.players[2].char)
	for i in 3:
		screen.call("_add_cpu")
	check(net.lobby.players.size() == 6 and model.roster_error(net.lobby.players, net.lobby.settings).is_empty(), "Add CPU fills the room with allowed fighters")
	check(not (screen.call("_cpu_rules") as Dictionary).custom_fighters, "a room never offers custom fighters to CPUs")
	net.call("set_match_settings", {"custom_fighters": true})
	net.call("set_loadout", "noel", "standard", custom_script.validated(build()))
	check(net.lobby.players[0].get("custom", {}).get("name") == "Test Hero", "the host allows custom fighters and takes one")
	check(str(screen.get("_cards")[0].call("_fighter_text")).begins_with("Test Hero"), "the seat shows the custom fighter")
	var toasts: Node = app.get("_toasts")
	for old: Node in toasts.get_children():
		old.free()
	net.call("set_match_settings", {"custom_fighters": false})
	check(not net.lobby.players[0].has("custom"), "switching custom fighters off clears the seat")
	check(toasts.get_child_count() == 1, "the player is told once that the fighter was replaced (%d)" % toasts.get_child_count())
	# A state the host's game would never send still cannot be readied.
	net.lobby.players[1].char = MASTER
	screen.call("_refresh")
	check((screen.get("_ready_btn") as Button).disabled and str((screen.get("_status") as Label).text).contains("No George Mode"), "the lobby will not ready an excluded fighter")
	check(not str(screen.get("_cards")[1].get("_problem")).is_empty(), "the seat is marked")
	net.lobby.players[1].char = "kyle"
	screen.call("_refresh")
	# Chat and voice. The room has to survive both ways of opening them.
	for service: String in ["Social", "Voice"]:
		check(root.get_node(service).has_method(&"open_room"), "%s opens in place from the lobby" % service)
	var before: Dictionary = net.lobby.duplicate(true)
	var chat := Service.new()
	chat.waiting = 12
	screen.set("_social", chat)
	screen.call("_refresh_chat")
	check((screen.get("_chat") as Button).text.contains("9+"), "unread room messages show on the button")
	(screen.get("_chat") as Button).pressed.emit()
	check(chat.opened == 1 and app.get("current") == &"lobby", "text chat opens over the lobby")
	screen.set("_social", null)
	chat.free()
	for id: StringName in [&"social", &"voice"]:
		await app.call("goto", id)
		await settle()
		check(app.get("current") == id, "the %s screen opens from the lobby" % id)
		await app.call("back")
		await settle()
		check(app.get("current") == &"lobby" and net.lobby == before and net.state == net.S.LOBBY, "Back from %s returns to the same room and rules" % id)
	_seat_room(true)
	await app.call("goto", &"lobby")
	await settle()
	screen = app.get("screen")
	check(screen.get("_george").get("disabled") and screen.get("_weapons").get("disabled"), "a guest sees the room rules but cannot change them")
	check(not (screen.get("_chat") as Button).disabled and not (screen.get("_voice") as Button).disabled, "a guest can open chat and voice")
	for scale: float in [1.0, 1.5]:
		root.get_node("Settings").call("set_value", "ui_text_scale", scale)
		await app.call("goto", &"lobby")
		await settle()
		screen = app.get("screen")
		var board: Control = screen.get("_board")
		var leave: Control = (screen.get("_chat") as Control).get_parent()
		check(leave.size.x <= 470 and board.get_global_rect().end.x <= 1920, "lobby controls fit their column at text scale %.1f (%d)" % [scale, leave.size.x])
	root.get_node("Settings").call("set_value", "ui_text_scale", 1.0)
	# The room closed while another screen was open.
	net.set("lobby", {})
	net.set("state", net.S.OFFLINE)
	await app.call("goto", &"lobby")
	await settle()
	await settle()
	check(app.get("current") == &"online", "a closed room leads to the online screen, not an empty lobby (%s)" % app.get("current"))
	screen = app.get("screen")
	check((screen.get("_rules").get("rules") as Dictionary).custom_fighters == false, "a private match starts with custom fighters off")
	finished.append("room")
