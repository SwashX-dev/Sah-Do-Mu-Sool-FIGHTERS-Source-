extends SceneTree
## Run only through qa111.py RESULTS res://Tests/results/test_results.gd.
## UI network/router doubles never open a room or launch a match.

const Data = preload("res://UI/Screens/results_data.gd")

## Loaded once the autoloads exist. A preload here compiles the screen too early and it never runs.
var Results: GDScript
var checks := 0
var failures := 0


class RouterDouble:
	extends Node
	var starts: Array = []
	var routes: Array = []
	var clears := 0
	func start_match(cfg: Dictionary) -> void:
		starts.append(cfg.duplicate(true))
	func goto(id: StringName, args: Dictionary = {}) -> void:
		routes.append([id, args.duplicate(true)])
	func clear_history() -> void:
		clears += 1


class NetworkDouble:
	extends Node
	signal rematch_changed(votes: Array)
	signal peer_left(reason: String)
	signal lobby_changed(lobby: Dictionary)
	var lobby: Dictionary = {}
	var votes: Array = []
	var slot := 0
	var host := true
	var peer := true
	var state := 6
	var returns := 0
	var leaves := 0
	var submitted: Array = []
	func is_host() -> bool:
		return host
	func local_slot() -> int:
		return slot
	func has_peer() -> bool:
		return peer
	func rematch_votes() -> Array:
		return votes.duplicate()
	func vote_rematch(yes: bool) -> void:
		submitted.append(yes)
		votes.resize(lobby.players.size())
		votes[slot] = yes
		rematch_changed.emit(votes.duplicate())
	func return_to_lobby() -> void:
		returns += 1
	func leave_room() -> void:
		leaves += 1


func _initialize() -> void:
	create_timer(45).timeout.connect(func() -> void:
		print("FAIL results test timeout")
		quit(1))
	_run.call_deferred()


func check(condition: bool, what: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		print("FAIL ", what)


func fixture(count := 6) -> Dictionary:
	var players: Array = []
	for i in count:
		players.append({"name": "Player %d" % (i + 1), "char": ["noel", "kyle", "kaden"][i % 3],
			"rarity": "standard", "team": 1 + i % 2, "kind": "cpu" if i % 3 == 2 else "human",
			"local_slot": i, "difficulty": ["easy", "normal", "hard"][i % 3], "connected": true,
			"gear": {"banner": ["studio", "crimson", "dragon", "midnight"][i % 4], "skin": "gold"},
			"kos": i + 1, "falls": 1, "damage": 123.4 + i, "damage_taken": 88.0 + i,
			"damage_avoided": 23.6 + i, "combos": 4 + i, "max_combo": 7, "hits": 12 + i,
			"stocks": 2, "ult_uses": 2, "pickups": 3})
	var cfg := {"mode": "solo", "custom": count > 2, "players": players.duplicate(true), "local_slot": 0,
		"seed": 17, "match_id": "previous-match", "arena": "random", "stocks": 4, "time": 300,
		"weapons": false, "ultimates": true, "balanced": true, "bonuses": false, "friendly_fire": true,
		"weapon_interval": 25, "difficulty": "hard"}
	return {"result": {"mode": "solo", "winner": 0, "winner_team": 1, "local_slot": 0,
		"duration_ticks": 9120, "reason": "stocks", "players": players}, "cfg": cfg,
		"award": {"coins": 300, "base": 100, "daily_bonus": 200, "paid": true, "reason": "win", "balance": 1750}}


func _run() -> void:
	await process_frame
	Results = load("res://UI/Screens/results.gd")
	check(Results != null and Results.can_instantiate(), "the results screen compiles")
	if failures:
		quit(1)
		return
	root.size = Vector2i(1920, 1080)
	root.get_node("Settings").call("set_value", "reduce_motion", true)
	root.get_node("Settings").call("set_value", "rumble", false)
	_models()
	await _offline_actions()
	await _network_actions()
	await _layouts_and_input()
	print("RESULTS: %d/%d checks passed" % [checks - failures, checks])
	for file: String in ["UI/Screens/results_data.gd", "UI/Screens/results_table.gd", "Tests/results/test_results.gd"]:
		print("UID ", file, " ", ResourceUID.id_to_text(ResourceUID.create_id()))
	root.get_node("AudioDirector").queue_free()
	await process_frame
	quit(1 if failures else 0)


func _models() -> void:
	for count in range(2, 7):
		var f := fixture(count)
		var data := Data.new(f.result, f.cfg)
		check(data.players.size() == count, "%d fighter columns" % count)
		for slot in count:
			check(data.is_winner(slot) == (slot % 2 == 0), "%d-player team win slot %d" % [count, slot])
		check(data.headline() == "VICTORY", "%d-player local ally victory" % count)
		f.result.local_slot = 1
		check(Data.new(f.result, f.cfg).headline() == "DEFEAT", "%d-player enemy defeat" % count)
		f.result.mode = "local"
		check(Data.new(f.result, f.cfg).headline() == "TEAM 1 WINS", "%d-player shared local headline" % count)
	var f := fixture()
	f.result.local_slot = 4
	check(Data.new(f.result, f.cfg).headline() == "VICTORY", "nonrepresentative winning ally receives victory")
	f.result.winner = 1
	f.result.winner_team = 0
	for p: Dictionary in f.result.players:
		p.team = 0
	var data := Data.new(f.result, f.cfg)
	check(data.winners == [1], "team zero remains FFA")
	f.result.reason = "no_contest"
	data = Data.new(f.result, f.cfg)
	check(data.headline() == "NO CONTEST" and data.winners.is_empty() and data.mvps.is_empty(), "no contest overrides stale winner and MVP")
	f = fixture()
	f.result.players[0].kos = 9
	f.result.players[2].kos = 9
	f.result.players[0].damage = 400
	f.result.players[2].damage = 400
	f.result.players[0].combos = 8
	f.result.players[2].combos = 8
	data = Data.new(f.result, f.cfg)
	check(data.mvps == [0, 2], "exact MVP ties share designation")
	f.result.players[2].falls = 0
	check(Data.new(f.result, f.cfg).mvps == [2], "MVP tie prefers fewer falls")
	f.result.players[1].kos = 99
	check(Data.new(f.result, f.cfg).mvps == [2], "MVP belongs to winning side")
	f.result.winner = -1
	f.result.winner_team = -1
	check(Data.new(f.result, f.cfg).mvps == [1], "draw compares all fighters")
	f.result.reason = "disconnect"
	check(Data.new(f.result, f.cfg).mvps.is_empty(), "disconnected match has no artificial MVP")
	data = Data.new({"players": [{"name": "A"}, {"name": "B"}], "winner": -1})
	check(data.headline() == "DRAW" and data.mvps.is_empty(), "legacy sparse draw is supported")
	check(Data.stat_text({}, "damage_taken") == "0%" and Data.stat_text({}, "pickups") == "0", "missing extended stats default to zero")
	check(Data.stat_text({"damage_avoided": 23.6}, "damage_avoided") == "24%", "damage uses already-converted percentage units")
	check(Data.stat({"damage": -7}, "damage") == 0 and Data.stat({"damage": NAN}, "damage") == 0, "invalid presentation counters are bounded")
	f = fixture()
	f.result.players[0].erase("gear")
	f.result.players[0].erase("team")
	data = Data.new(f.result, f.cfg)
	check(data.players[0].gear.banner == "studio" and data.players[0].team == 1, "legacy results use match config gear and team")
	data.players[0].gear.banner = "midnight"
	check(f.cfg.players[0].gear.banner == "studio", "result presentation does not mutate match config")
	var keys: Array = []
	for page: Array in Data.PAGES:
		for row: Array in page:
			keys.append(row[0])
	check(keys.size() == 11 and keys.has("damage_taken") and keys.has("damage_avoided") and keys.has("combos") and keys.has("ult_uses") and keys.has("pickups"), "both pages contain every legacy and new counter")


func open_screen(args: Dictionary, net: NetworkDouble = null) -> Control:
	var screen: Control = Results.new()
	var router := RouterDouble.new()
	root.add_child(router)
	screen.set("_app", router)
	if net != null:
		root.add_child(net)
		screen.set("_net", net)
	root.add_child(screen)
	screen.size = Vector2(1920, 1080)
	screen.enter(args)
	await process_frame
	await process_frame
	return screen


func close_screen(screen: Control) -> void:
	var router: Node = screen.get("_app")
	screen.call("leave")
	screen.queue_free()
	router.queue_free()
	await process_frame


func _offline_actions() -> void:
	var snapshot: Dictionary = root.get_node("Save").get("profile").duplicate(true)
	var f := fixture()
	var original := f.duplicate(true)
	var screen := await open_screen(f)
	check(screen.get("_sub").text.contains("2:32"), "duration uses sixty simulation ticks per second")
	check(screen.get("_coin").shown == 300 and screen.get("_coin_lines").text.contains("1,750"), "settled award and balance display without re-awarding")
	var router: RouterDouble = screen.get("_app")
	screen.call("_on_rematch")
	screen.call("_on_rematch")
	check(router.starts.size() == 1, "double activation launches one local rematch")
	var started: Dictionary = router.starts[0]
	check(not started.has("match_id"), "rematch cannot reuse settlement ID")
	started.seed = original.cfg.seed
	started["match_id"] = original.cfg.match_id
	check(started == original.cfg and f == original, "rematch preserves fighters, CPUs, teams, gear, arena and all rules without mutating source")
	await close_screen(screen)
	screen = await open_screen(f)
	router = screen.get("_app")
	check(screen.call("handle_back"), "back is handled by results")
	check(router.routes.size() == 1 and router.routes[0][0] == &"battle" and router.routes[0][1].config == f.cfg, "custom back returns complete battle config")
	await close_screen(screen)
	screen = await open_screen(fixture(2))
	router = screen.get("_app")
	screen.call("_on_return")
	check(router.routes[0][0] == &"select" and router.routes[0][1].settings.players.size() == 2, "ordinary change fighters preserves settings")
	await close_screen(screen)
	screen = await open_screen({})
	check(screen.get("_rematch").disabled and screen.call("first_focus") == screen.get("_return"), "empty results open safely with available first focus")
	await close_screen(screen)
	check(snapshot == root.get_node("Save").get("profile"), "browsing and rematch actions never change save or coins")


func network_for(f: Dictionary) -> NetworkDouble:
	var net := NetworkDouble.new()
	net.lobby = {"players": f.cfg.players.duplicate(true), "settings": f.cfg.duplicate(true)}
	net.slot = 4
	net.host = false
	net.votes = [true, true, null, null, null, true]
	f.online = true
	f.result.mode = "online"
	f.result.local_slot = 4
	f.cfg.mode = "online"
	return net


func _network_actions() -> void:
	var f := fixture()
	var net := network_for(f)
	var screen := await open_screen(f, net)
	check(screen.get("_votes_label").text.begins_with("2/4 players ready"), "initial network snapshot counts humans and excludes CPU votes")
	screen.call("_on_rematch")
	check(net.submitted == [true] and screen.get("_votes_label").text.begins_with("3/4"), "canonical slot four can vote")
	screen.call("_on_rematch")
	check(net.submitted == [true, false] and screen.get("_rematch").text == "Rematch", "rematch vote can be cancelled")
	net.rematch_changed.emit([true, true, null, true, true, null])
	check(screen.get("_votes_label").text.contains("4/4") and screen.get("_votes_label").text.contains("Starting"), "all human votes announce rematch")
	net.rematch_changed.emit([null, null, null, null, null, null])
	check(not screen.get("_voted") and screen.get("_rematch").text == "Rematch", "authoritative vote reset clears local state")
	screen.get("_rematch").grab_focus()
	net.lobby.players[1].connected = false
	net.lobby_changed.emit(net.lobby)
	check(screen.get("_rematch").disabled and root.gui_get_focus_owner() == screen.get("_return"), "disconnect disables stale vote and moves focus to lobby")
	net.lobby.players[1].connected = true
	net.lobby_changed.emit(net.lobby)
	check(not screen.get("_rematch").disabled, "restored roster enables rematch")
	var lobby_before := net.lobby.duplicate(true)
	screen.call("_on_return")
	check(net.returns == 1 and net.leaves == 0 and net.lobby == lobby_before, "return to lobby preserves room and complete roster")
	await close_screen(screen)
	check(net.rematch_changed.get_connections().is_empty() and net.peer_left.get_connections().is_empty() and net.lobby_changed.get_connections().is_empty(), "leaving results disconnects all subscriptions")
	net.queue_free()
	f = fixture()
	net = network_for(f)
	net.peer = false
	net.lobby.players[0].connected = false
	screen = await open_screen(f, net)
	check(screen.get("_return").text == "Play Online" and screen.get("_rematch").disabled, "lost host has a usable online return action")
	screen.call("_on_menu")
	check(net.leaves == 1 and screen.get("_app").routes[0][0] == &"menu", "main menu explicitly leaves online room")
	await close_screen(screen)
	net.queue_free()
	f = fixture()
	net = network_for(f)
	net.slot = 0
	net.host = true
	net.peer = false
	net.votes = [null, true, true, true, true, true] # the room marks every CPU ready
	f.result.local_slot = 0
	for i in range(1, 6):
		net.lobby.players[i].kind = "cpu"
		f.cfg.players[i].kind = "cpu"
		f.result.players[i].kind = "cpu"
	screen = await open_screen(f, net)
	check(not screen.get("_rematch").disabled, "host plus five CPUs can rematch without remote peer")
	screen.call("_on_rematch")
	check(screen.get("_votes_label").text.contains("1/1"), "host-only room waits on no CPU votes")
	await close_screen(screen)
	net.queue_free()


func _layouts_and_input() -> void:
	for count in range(2, 7):
		for dimensions in [Vector2(1920, 1080), Vector2(1280, 720)]:
			for text_scale in [1.0, 1.5]:
				root.get_node("Settings").call("set_value", "ui_text_scale", text_scale)
				var f := fixture(count)
				f.result.players[0].name = "A Very Long Player Name"
				var screen := await open_screen(f)
				screen.size = dimensions
				screen.call("_layout")
				await process_frame
				var table: Control = screen.get("_table")
				var award: Control = screen.get("_coin_box")
				check(table.get_rect().end.y <= award.position.y, "table above coins %d %s %.1f" % [count, dimensions, text_scale])
				var previous_end := 0.0
				for button: Button in screen.get("_buttons"):
					check(button.position.x >= previous_end and button.get_rect().end.x <= dimensions.x and button.get_rect().end.y < screen.get("_footer_line").position.y,
						"buttons fit and do not overlap %d %s %.1f" % [count, dimensions, text_scale])
					previous_end = button.get_rect().end.x
					check(button.get_node(button.focus_neighbor_right) is Button, "controller has explicit next action")
				check(table.call("banner_item", 0).id == "studio", "equipped banner loaded from centralized catalog")
				for i in count:
					var column: Rect2 = table.call("column_rect", i)
					check(column.size.x >= 100 and column.end.x <= table.size.x + 0.1, "fighter column readable and inside table")
				await close_screen(screen)
	root.get_node("Settings").call("set_value", "ui_text_scale", 1.0)
	var screen := await open_screen(fixture())
	screen.call("first_focus").grab_focus()
	await key(KEY_E)
	check(screen.get("_table").page == 1, "keyboard next-page input reaches expanded stats")
	await key(KEY_Q)
	check(screen.get("_table").page == 0, "keyboard previous-page input returns match stats")
	for down: bool in [true, false]:
		var pad := InputEventJoypadButton.new()
		pad.device = 42
		pad.button_index = JOY_BUTTON_RIGHT_SHOULDER
		pad.pressed = down
		Input.parse_input_event(pad)
	Input.flush_buffered_events()
	await process_frame
	check(screen.get("_table").page == 1, "simulated controller shoulder reaches expanded stats")
	await close_screen(screen)


func key(code: Key) -> void:
	for down: bool in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.keycode = code
		event.pressed = down
		Input.parse_input_event(event)
	Input.flush_buffered_events()
	await process_frame
