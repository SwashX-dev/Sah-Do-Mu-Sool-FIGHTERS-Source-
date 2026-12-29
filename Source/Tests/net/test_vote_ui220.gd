extends "res://Tests/net/test_recovery112.gd"
## The arena vote on the real screens. The autoload Net is one member of the room, over in-memory links.
## Needs every autoload and a temporary profile. Options: only=<name,name> runs those parts.

const Book := preload("res://Scripts/meta/arena_book.gd")
const Catalog := preload("res://Scripts/match/arena_catalog.gd")
const VOTE_PARTS := ["grid", "form", "picker", "book", "vote", "keys", "stop", "reveal", "guest", "select", "lobby_screen", "layout"]

var app: Node
var net: Node
var save: Node
var settings: Node
var content: Node


func _initialize() -> void:
	await process_frame
	app = root.get_node("App")
	net = root.get_node("Net")
	save = root.get_node("Save")
	settings = root.get_node("Settings")
	content = root.get_node("Content")
	if not load("res://Scripts/meta/user_files.gd").is_temporary():
		quit(1)
		return
	settings._values.reduce_motion = true
	app.set_meta(&"hold_boot", true)
	app._ensure()
	# This test checks the vote. The match itself has its own tests.
	net.match_starting.disconnect(app._on_match_starting)
	net.config.signaling_url = ""
	net.config.mqtt_brokers = []
	var parts := VOTE_PARTS
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("only="):
			parts = Array(arg.trim_prefix("only=").split(","))
	for part: String in parts:
		await call("t_" + part)
		await leave_all()
	app._close_screen()
	app._set_backdrop(&"none")
	root.get_node("AudioDirector").stop_music(0.01)
	await create_timer(0.3).timeout
	print("RESULT %s" % ("PASS" if fails == 0 else "FAIL"))
	quit(0 if fails == 0 else 1)


func idle(frames: int = 3) -> void:
	for i in frames:
		await process_frame
	if not await until(func() -> bool: return not app._busy and not app._wipe.visible, 45.0):
		check(false, "transition on %s ends" % app.current)


func press(action: StringName) -> void:
	for down: bool in [true, false]:
		var e := InputEventAction.new()
		e.action = action
		e.pressed = down
		Input.parse_input_event(e)
		await process_frame
	await idle(2)


func focused() -> Control:
	return root.gui_get_focus_owner()


func leave_all() -> void:
	app._close_room_dialogs()
	net.leave_room()
	await close_all()
	app.clear_history()
	await idle()


## The autoload hosts, the others are nodes of their own.
func hosted(guests: int, rules: Dictionary = {}, cpus: int = 0) -> Array:
	net.player_name = "Hana"
	net._host = true
	net._room = {"code": "ABC234", "master": "test".sha256_buffer(), "topic": "ab".repeat(16)}
	net._settings = Proto.clean_settings({"arena_mode": "vote"}.merged(rules, true), Proto.DEFAULT_SETTINGS, content.arena_ids())
	net._load_identity({})
	net._open_room()
	var group := [net]
	for i in guests:
		var guest := make("Guest%d" % (i + 1))
		group.append(guest)
		join(net, guest)
		await until(func() -> bool: return guest.state == guest.S.LOBBY)
	for i in cpus:
		net.add_cpu("noel", "hard", 0)
	await settle(group)
	await app.goto(&"lobby")
	await idle()
	return group


func voting(group: Array) -> bool:
	for member: Node in group:
		member.set_ready(true)
	var ok: bool = await until(func() -> bool: return app.current == &"map_vote" and not app._busy, 30.0)
	await idle()
	return ok and app.screen._grid != null


func t_grid() -> void:
	var Grid: GDScript = load("res://UI/widgets/arena_grid.gd")
	save.profile.erase("arenas")
	var all := Array(content.arena_ids())
	var grid: Control = Grid.new()
	grid.setup(all, 4)
	grid.recent = [all[3], all[7]]
	grid.size = Vector2(1100, 760)
	root.add_child(grid)
	await process_frame
	check(grid.shown() == all and all.size() >= 40, "%d arenas in menu order" % all.size())
	var right := true
	var used := 0
	for f: Array in Grid.FILTERS.slice(1):
		var total := 0
		for o: Array in f[2].slice(1):
			grid.set_filter(f[0], o[0])
			var want := all.filter(func(id: String) -> bool: return Catalog.info(content.arena(id))[f[0]] == o[0])
			right = right and grid.shown() == want
			total += want.size()
			used += int(not want.is_empty())
		grid.set_filter(f[0], f[2][0][0])
		if total != all.size():
			print("INFO %s covers %d of %d arenas" % [f[0], total, all.size()])
			right = false
	check(right and used >= 14, "size, setting, players and platforms each sort every arena into one group")
	var competitive := all.filter(func(id: String) -> bool: return Catalog.info(content.arena(id)).competitive)
	grid.set_filter("show", "competitive")
	var ok: bool = grid.shown() == competitive
	grid.set_filter("show", "new")
	ok = ok and grid.shown().size() == Catalog.NEW.size()
	grid.set_filter("show", "recent")
	ok = ok and grid.shown() == [all[3], all[7]]
	grid.set_filter("show", "fresh")
	ok = ok and grid.shown().size() == all.size() - 2
	check(ok, "competitive, new, played recently and not played recently")
	grid.set_filter("show", "favorites")
	check(grid.shown().is_empty() and grid._empty.visible and grid.first_focus() == grid._buttons.show, "without favorites the grid says so and the filter keeps the focus")
	grid.toggle_favorite(all[5])
	grid.set_filter("show", "favorites")
	check(grid.shown() == [all[5]] and Book.favorites(save) == [all[5]] and grid.tile(all[5]).favorite, "a favorite is saved and can be filtered")
	grid.set_filter("show", "all")
	var tile: Control = grid.tile(all[0])
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = tile.star_rect().get_center()
	var chosen := []
	grid.picked.connect(func(id: String) -> void: chosen.append(id))
	tile._gui_input(click)
	check(all[0] in Book.favorites(save) and chosen.is_empty(), "a click on the star marks the favorite without choosing the arena")
	await until(func() -> bool: return not grid.is_processing(), 30.0)
	check(all.all(func(id: String) -> bool: return grid.tile(id).picture != null), "every arena has a picture")
	check(all.all(func(id: String) -> bool: return Grid.facts(id).count("/") >= 3), "every arena is described: %s" % Grid.facts("seoul"))
	grid.queue_free()
	save.profile.erase("arenas")


func t_form() -> void:
	save.profile.erase("arenas")
	var Form: GDScript = load("res://UI/Screens/lobby.gd").RoomRules
	var form: Control = Form.new()
	root.add_child(form)
	form.load_rules({"arena_mode": "vote"}, true)
	var rows: Dictionary = form._rows
	var wanted: Array = Proto.DEFAULT_SETTINGS.keys().filter(func(k: String) -> bool: return k != "arena_list") + ["preset"]
	check(rows.size() == wanted.size() and rows.has_all(wanted), "a room form has a row for every setting")
	var off := func(keys: Array) -> Array: return keys.map(func(k: String) -> bool: return rows[k].disabled)
	var keys := ["arena", "arena_pool", "arena_fresh", "arena_count", "vote_time"]
	check(off.call(keys) == [true, false, false, false, false], "voting uses the pool, not one arena")
	form.load_rules({"arena_mode": "random"}, true)
	check(off.call(keys) == [true, false, false, true, true], "random draws from the pool")
	form.load_rules({"arena_mode": "host"}, true)
	check(off.call(keys) == [false, true, true, true, true], "the host names one arena")
	Book.toggle_favorite(save, "temple")
	var sent := []
	form.rules_changed.connect(func(rules: Dictionary) -> void: sent.append(rules))
	form.load_rules({"arena_mode": "vote"}, true)
	rows.arena_pool.value_changed.emit("favorites")
	check(sent[-1].arena_pool == "favorites" and sent[-1].arena_list == ["temple"], "the favorites pool sends the host's favorites")
	form.load_rules({"arena_mode": "vote", "arena_pool": "custom", "arena_list": ["dojo", "temple"]}, true)
	check(form._maps.visible and form._maps.text == "Choose maps (2)" and not form._maps.disabled, "a custom pool can be edited")
	form.load_rules({"arena_mode": "vote", "arena_pool": "custom"}, false)
	check(rows.values().all(func(c: Control) -> bool: return c.disabled) and form._maps.disabled, "guests only read")
	form.load_rules({"arena_mode": "vote", "arena_count": 3, "arena_pool": "competitive", "stocks": 5}, true)
	form._apply_preset("standard")
	check(form.rules.stocks == 3 and form.rules.arena_mode == "vote" and form.rules.arena_count == 3, "a ruleset leaves the arena choice of the room alone")
	check(Form.room_summary({"arena_mode": "vote", "arena_count": 3, "arena_pool": "competitive"}).contains("Arena vote on three maps, competitive maps")
		and Form.room_summary({"arena_mode": "random"}).contains("Random arena") and Form.room_summary({"arena": "temple"}).contains(content.arena("temple").name), "the summary names the way the arena is found")
	form.queue_free()


func t_picker() -> void:
	await app.goto(&"online")
	await idle()
	var Picker: GDScript = load("res://UI/widgets/arena_picker.gd")
	var out := []
	var ask := func(start: Array) -> void: out.append(await Picker.choose(start))
	ask.call(["temple", "gone"])
	await idle()
	var grid: Control = app._modals[-1].content.get_child(1)
	check(grid.tile("temple").marked and not grid.tile("dojo").marked and focused() == grid.first_focus(), "the pool is marked and the first arena has the focus")
	await press(&"ui_accept")
	grid.tile("temple").pressed.emit()
	grid.tile("bridge").pressed.emit()
	app._modals[-1]._answer(true)
	await idle()
	check(out == [Array(content.arena_ids()).filter(func(id: String) -> bool: return id in [content.arena_ids()[0], "bridge"])], "chosen maps come back in menu order")
	ask.call([])
	await idle()
	app._modals[-1].content.get_child(0).get_child(3).pressed.emit()
	await press(&"ui_cancel")
	check(out.size() == 2 and out[1] == null and app._modals.is_empty(), "cancel changes nothing")
	ask.call([])
	await idle()
	app._modals[-1].content.get_child(0).get_child(3).pressed.emit()
	app._modals[-1]._answer(true)
	await idle()
	check(out[2].size() >= 3 and out[2].all(func(id: String) -> bool: return Catalog.info(content.arena(id)).competitive), "one press fills the pool with competitive maps")


func t_book() -> void:
	var Model: GDScript = load("res://Scripts/meta/match_rules.gd")
	save.profile.erase("arenas")
	check(Book.room_rules(save) == {"arena_mode": "vote"}, "a first room votes")
	check(Model.remember({"arena_mode": "random", "arena_pool": "custom", "arena_list": ["dojo", "temple"], "vote_time": 30}, true), "rules of a room are saved")
	var kept := Book.room_rules(save)
	check(kept.arena_mode == "random" and kept.arena_list == ["dojo", "temple"] and kept.vote_time == 30 and kept.size() == Proto.ARENA_KEYS.size(), "the next room starts with them")
	Model.remember({"stocks": 5})
	check(Book.room_rules(save) == kept, "offline matches do not change them")
	Book.toggle_favorite(save, "bridge")
	Book.note_played(save, "summit")
	check(Book.room_rules(save) == kept and Book.recent(save) == ["summit"], "favorites and history sit beside them")
	save.commit()
	save.load_profile()
	check(Book.room_rules(save) == kept and Book.favorites(save) == ["bridge"] and Book.recent(save) == ["summit"], "all of it survives a restart")
	Model.remember({"arena_mode": "vote", "arena_pool": "favorites", "arena_list": ["dojo"]}, true)
	Book.toggle_favorite(save, "falls")
	check(Book.room_rules(save).arena_list == ["bridge", "falls"], "a favorites pool follows the favorites")
	save.profile.arenas = {"room": {"arena_mode": 5, "arena_list": "x", "vote_time": 999}, "favorites": {}}
	check(Book.room_rules(save).arena_mode == "host" and Book.room_rules(save).vote_time == 15 and Book.favorites(save).is_empty(), "a damaged entry falls back to the defaults")
	save.profile.erase("arenas")
	save.commit()


func t_vote() -> void:
	var group := await hosted(2, {}, 1)
	check(await voting(group), "the vote opens on its own screen")
	var screen: Control = app.screen
	var grid: Control = screen._grid
	check(grid.shown().size() == content.arena_ids().size() and focused() == grid.first_focus() and screen._count.text == "0 of 3 confirmed", "all arenas, the focus on the first, CPUs not counted")
	check(int(screen._clock.text) in range(8, 16), "the clock shows the seconds: %s" % screen._clock.text)
	var first: String = grid.focused()
	await press(&"ui_right")
	var mine: String = grid.focused()
	check(mine != first and mine != "" and screen._name.text == str(content.arena(mine).name).to_upper() and screen._facts.text != "", "moving shows the arena: %s, %s" % [screen._name.text, screen._facts.text])
	await press(&"ui_accept")
	check(net.arena_vote().picks[0] == mine and not net.arena_vote().done[0] and grid.tile(mine).marked and grid.tile(mine).votes == [[0, net.lobby.players[0].char, false]], "one press votes")
	group[1].cast_arena_vote(mine, true)
	group[2].cast_arena_vote("temple", true)
	await idle()
	check(grid.tile(mine).votes.size() == 2 and grid.tile("temple").votes[0][0] == 2 and screen._count.text == "2 of 3 confirmed", "the votes of the others show at once")
	await press(&"ui_accept")
	check(net.arena_vote().result == mine and screen._reveal != null and screen._reveal.reason == "2 votes" and screen._reveal.title == content.arena(mine).name, "the second press confirms, and the winner is shown")
	check(screen._confirm.disabled and grid.tile(mine).disabled, "nothing can be changed any more")
	check(await until(func() -> bool: return net.state == net.S.IN_MATCH, 8.0) and group[1].get_meta("cfg").arena == mine and app.current == &"map_vote", "then the match starts there")
	check(app._history.all(func(h: Array) -> bool: return h[0] != &"map_vote"), "Back never returns to a vote")


func t_keys() -> void:
	var group := await hosted(1)
	check(await voting(group), "vote opens")
	var screen: Control = app.screen
	var grid: Control = screen._grid
	await press(&"menu_alt")
	var mine: String = grid.focused()
	check(net.arena_vote().picks[0] == mine and net.arena_vote().done[0] and screen._confirm.text == "Change my vote", "Confirm takes the arena under the focus")
	await press(&"menu_alt")
	check(net.arena_vote().picks[0] == mine and not net.arena_vote().done[0], "and can be taken back")
	await press(&"ui_right")
	await press(&"ui_accept")
	check(net.arena_vote().picks[0] == grid.focused() and grid.focused() != mine, "another arena replaces the vote")
	screen._pass.pressed.emit()
	await idle()
	check(net.arena_vote().picks[0] == "" and net.arena_vote().done[0], "No preference takes the vote back and is confirmed")
	await press(&"menu_extra")
	check(grid.focused() in Book.favorites(save) and grid.tile(grid.focused()).favorite, "a favorite can be marked while voting")
	await press(&"menu_tab_next")
	check(grid.shown() == Book.favorites(save) and grid.focused() == grid.shown()[0], "shoulder buttons filter, and the focus stays in the grid")
	await press(&"menu_tab_prev")
	check(grid.shown().size() == net.arena_vote().options.size(), "and back to all")
	Book.toggle_favorite(save, Book.favorites(save)[0])
	group[1].cast_arena_vote("", true)
	await idle()
	check(screen._reveal != null and screen._reveal.reason.begins_with("Nobody voted"), "without votes it says that chance decided")


func t_stop() -> void:
	var group := await hosted(2)
	check(await voting(group), "vote opens")
	await press(&"ui_cancel")
	check(app._modals.size() == 1 and app.current == &"map_vote", "Back asks first")
	await press(&"ui_cancel")
	check(app._modals.is_empty() and not net.arena_vote().is_empty() and app.current == &"map_vote", "Back again keeps voting")
	await press(&"ui_cancel")
	app._modals[-1]._answer("lobby")
	await until(func() -> bool: return app.current == &"lobby", 10.0)
	await idle()
	check(app.current == &"lobby" and group.all(func(n: Node) -> bool: return n.arena_vote().is_empty() and n.state == n.S.LOBBY), "back in the lobby, for everybody")
	check(await voting(group), "a second vote opens")
	group[2].leave_room()
	await until(func() -> bool: return app.current == &"lobby", 10.0)
	await idle()
	check(app.current == &"lobby" and net.lobby.players.size() == 2, "somebody leaving brings the others back to the lobby")
	group.remove_at(2)
	check(await voting(group), "a third one")
	await press(&"ui_cancel")
	app._modals[-1]._answer("leave")
	await until(func() -> bool: return app.current == &"online", 10.0)
	check(app.current == &"online" and net.state == net.S.OFFLINE, "a player can leave the room from here")


func t_reveal() -> void:
	settings._values.reduce_motion = false
	var Reveal: GDScript = load("res://UI/widgets/arena_reveal.gd")
	var all := Array(content.arena_ids())
	var good := true
	for id: String in all:
		var cards: Array = Reveal._sample(all, id)
		good = good and cards.size() == 5 and id in cards
	check(good and Reveal._sample(["a", "b"], "b") == ["a", "b"], "a draw shows at most five arenas, always with the winner")
	var reveal: Control = Reveal.new()
	reveal.setup("temple", ["dojo", "temple", "bridge"], 1)
	check(reveal._cards[reveal._path[-1]] == "temple" and reveal.reason == "3 arenas tied. Drawn at random.", "the frame stops on the winner")
	var drawn := [0]
	reveal.draw.connect(func() -> void: drawn[0] += 1)
	root.add_child(reveal)
	var at := Time.get_ticks_msec()
	check(await until(func() -> bool: return reveal.landed(), 3.0) and Time.get_ticks_msec() - at < net.REVEAL_MS - 700, "the winner stands long enough to read")
	await create_timer(0.7).timeout
	check(drawn[0] > 20, "it is drawn all the while (%d frames)" % drawn[0])
	reveal.queue_free()
	settings._values.reduce_motion = true
	reveal = Reveal.new()
	reveal.setup("temple", ["dojo", "temple"], 1)
	root.add_child(reveal)
	await process_frame
	await process_frame
	check(reveal._cards.is_empty() and reveal.landed(), "reduced motion goes straight to the winner")
	reveal.queue_free()


func t_guest() -> void:
	var host := make("Host")
	host._host = true
	host._room = {"code": "ABC234", "master": "test".sha256_buffer(), "topic": "ab".repeat(16)}
	host._settings = Proto.clean_settings({"arena_mode": "vote", "arena_count": 3}, Proto.DEFAULT_SETTINGS, content.arena_ids())
	host._load_identity({})
	host._open_room()
	net.player_name = "Hana"
	join(host, net)
	await until(func() -> bool: return net.state == net.S.LOBBY)
	await app.goto(&"lobby")
	await idle()
	check(app.screen._arena_mode.disabled and app.screen._arena_mode.value() == "vote" and app.screen._status.text.contains("votes on the arena"), "a guest reads in the lobby that the room votes")
	check(await voting([host, net]) and app.screen._grid.shown().size() == 3 and not app.screen._grid._filters.visible, "three maps, no filters needed")
	await press(&"ui_accept")
	await until(func() -> bool: return host.arena_vote().picks[1] != "", 3.0)
	check(host.arena_vote().picks[1] == app.screen._grid.focused(), "the vote of a guest reaches the host")
	await press(&"ui_cancel")
	app._modals[-1]._answer("lobby")
	await until(func() -> bool: return app.current == &"lobby", 10.0)
	await idle()
	check(host.arena_vote().is_empty() and not host.lobby.players[1].ready and app.current == &"lobby", "a guest going back stops it for the host too")
	check(await voting([host, net]), "again")
	host.leave_room()
	await until(func() -> bool: return app.current == &"online", 20.0)
	await idle()
	check(app.current == &"online" and net.state == net.S.OFFLINE and app.screen._error.visible, "when the host closes the room the online screen says why: %s" % app.screen._error.text)


func t_select() -> void:
	var group := await hosted(1)
	await app.goto(&"select", {"mode": "online", "slots": 1})
	await idle()
	check(app.screen._setup.summary().begins_with("Arena vote"), "fighter select knows that the room votes")
	group[1].set_ready(true)
	net.set_ready(true)
	await until(func() -> bool: return app.current == &"map_vote" and not app._busy, 20.0)
	await idle(10)
	check(app.current == &"map_vote" and not net.arena_vote().is_empty() and not group[1].arena_vote().is_empty(), "leaving fighter select for the vote does not take ready back")
	net.cancel_arena_vote()
	await until(func() -> bool: return app.current == &"lobby", 10.0)
	await app.goto(&"select", {"mode": "online", "slots": 1})
	await idle()
	app.screen._setup.command("setup")
	app.screen._setup._v.arena = "temple"
	app.screen._on_settings_changed()
	check(net.lobby.settings.arena == "temple" and net.lobby.settings.arena_mode == "host", "choosing an arena there replaces the vote")


func t_lobby_screen() -> void:
	var group := await hosted(1, {"arena_pool": "favorites"})
	var screen: Control = app.screen
	check(screen._arena_mode.value() == "vote" and not screen._arena_mode.disabled and screen._invite.visible and not screen._invite.disabled, "the host sees the arena mode and can invite")
	screen._arena_mode.value_changed.emit("random")
	await settle(group)
	check(group[1].lobby.settings.arena_mode == "random", "and changes it from the lobby")
	Book.toggle_favorite(save, "bridge")
	await app.goto(&"lobby")
	await settle(group)
	check(group[1].lobby.settings.arena_list == ["bridge"], "new favorites reach the pool")
	for i in 4:
		net.add_cpu("noel", "easy", 0)
	await idle()
	check(app.screen._invite.disabled, "a full room cannot invite")
	Book.toggle_favorite(save, "bridge")


func t_layout() -> void:
	var before := root.size
	for scale: float in [0.8, 1.0, 1.5]:
		settings._values.ui_text_scale = scale
		app._host.theme = load("res://UI/theme/ui_theme.gd").theme()
		var group := await hosted(5, {"arena_count": 3 if scale == 1.0 else 0, "vote_time": 30})
		check(await voting(group), "six players vote at %d%% text" % roundi(scale * 100))
		var screen: Control = app.screen
		for shape: Vector2i in [Vector2i(1920, 1080), Vector2i(1920, 1440), Vector2i(2560, 1080)]:
			root.size = shape
			await idle(4)
			var view: Rect2 = screen.get_global_rect()
			var bottom: float = view.end.y - screen.T.MARGIN_BOTTOM
			var side: Rect2 = screen._side.get_global_rect()
			var grid: Rect2 = screen._grid.get_global_rect()
			var parts: Array = [screen._preview, screen._name, screen._facts, screen._voters, screen._confirm, screen._pass]
			var apart := true
			for i in range(1, 5):
				apart = apart and parts[i].get_global_rect().position.y >= parts[i - 1].get_global_rect().end.y - 0.5
			var tiles: Array = screen._grid.shown().map(func(id: String) -> Rect2: return screen._grid.tile(id).get_global_rect())
			var fits: bool = tiles.all(func(r: Rect2) -> bool: return r.position.x >= grid.position.x - 0.5 and r.end.x <= grid.end.x + 0.5 and r.size.x >= 180.0)
			if not check(view.encloses(side) and side.end.y <= bottom + 0.5 and grid.end.x <= side.position.x and grid.end.y <= bottom + 0.5 and apart and fits
					and screen._voters.size.y >= 6 * 38 and screen._preview.size.y >= 100.0, "%dx%d at %d%%: everything fits in %s" % [shape.x, shape.y, roundi(scale * 100), view.size]):
				print("INFO view %s side %s grid %s bottom %s preview %s tile %s" % [view, side, grid, bottom, screen._preview.size, tiles[0]])
		root.size = before
		await leave_all()
	settings._values.ui_text_scale = 1.0
	app._host.theme = load("res://UI/theme/ui_theme.gd").theme()
