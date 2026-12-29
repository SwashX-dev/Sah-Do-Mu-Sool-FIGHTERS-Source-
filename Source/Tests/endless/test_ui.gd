extends SceneTree
## The hub, a run with real match views, saving, resuming and leaving, through the real router with real input events.
## args: solo | pair | layout. Without arguments all of them.
const Harness := preload("res://Tests/meta/harness.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const C := preload("res://Scripts/sim/sim_const.gd")
const Run := preload("res://Scripts/endless/endless_run.gd")
const Records := preload("res://Scripts/endless/endless_records.gd")
const Upgrades := preload("res://Scripts/endless/endless_upgrades.gd")

const PAD := 61

var t := Harness.new()
var app: Node
var save: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	if not Files.is_temporary():
		t.check(false, "requires throwaway test data")
		t.finish(self)
		return
	app = root.get_node("App")
	save = root.get_node("Save")
	root.size = Vector2i(1920, 1080)
	root.get_node("Controls").add_pad(PAD, "Test Pad", "0300test")
	var args := OS.get_cmdline_user_args()
	for part: String in ["solo", "pair", "layout"]:
		if args.is_empty() or args.has(part):
			await call("part_" + part)
	await go("title")
	Files.cleanup()
	t.finish(self)


func go(id: String, args: Dictionary = {}) -> void:
	app.goto(StringName(id), args)
	await settle()


## Until the router is idle.
func settle(frames := 3) -> void:
	var since := Time.get_ticks_msec()
	while Time.get_ticks_msec() - since < 60000:
		await process_frame
		if not app._busy and app._queued.is_empty():
			break
	for k in frames:
		await process_frame


func key(code: Key) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		Input.parse_input_event(e)
		await process_frame
	await process_frame


func pad(button: JoyButton) -> void:
	for down: bool in [true, false]:
		var e := InputEventJoypadButton.new()
		e.device = PAD
		e.button_index = button
		e.pressed = down
		Input.parse_input_event(e)
		await process_frame
	await process_frame


func focus() -> Control:
	return root.gui_get_focus_owner()


func screen() -> Control:
	return app.screen


## Decides the running wave by emptying the stocks of one side, then lets the match end by itself.
func decide(win: bool) -> void:
	var s := screen()
	for k in 600:
		await process_frame
		if s._mode == s.Mode.PLAYING:
			break
	var sim: RefCounted = s.view.sim
	var S: PackedInt64Array = sim.S
	S[C.H.PHASE] = C.Ph.FIGHT
	S[C.H.TICK] = maxi(S[C.H.TICK], 400)
	var seats: int = s.run.heroes.size()
	for i: int in sim.n:
		if (i >= seats) == win:
			S[C.H.SIZE + i * C.F.SIZE + C.F.STOCKS] = 0
			S[C.H.SIZE + i * C.F.SIZE + C.F.STATE] = C.St.KO
	await finish()


func finish() -> void:
	var s := screen()
	var view: Node2D = s.view
	for k in 2000:
		if view._done:
			break
		view._physics_process(1.0 / 60.0)
	for k in 6:
		await process_frame


## Past the moment in which the cards ignore every press.
func wait_guard() -> void:
	await create_timer(0.5).timeout


func part_solo() -> void:
	await go("endless")
	var hub := screen()
	t.check(hub.size == Vector2(1920, 1080), "the test window has the size of the game: %s" % hub.size)
	t.check(app.current == &"endless" and hub._continue == null and focus() == hub._buttons[0], "the hub opens on Solo Run")
	await key(KEY_DOWN)
	t.check(focus() == hub._buttons[1] and hub._mate.visible and hub._skill_row.visible and not hub._device_row.visible, "moving to CPU Partner shows the partner's fighter and skill")
	await key(KEY_DOWN)
	t.check(focus() == hub._buttons[2] and hub._device_row.visible and not hub._skill_row.visible, "Local Co-op shows the second device")
	await key(KEY_DOWN)
	t.check(focus() == hub._online, "Online Co-op is reachable with the keyboard")
	await pad(JOY_BUTTON_DPAD_UP)
	t.check(focus() == hub._buttons[2], "and the controller moves back")
	await key(KEY_E)
	t.check(hub._tabs.current == 1 and focus() == hub._record_scroll and hub._pages[1].visible and not hub._pages[0].visible, "the next page shows the records")
	await key(KEY_ESCAPE)
	t.check(app.current == &"endless" and hub._tabs.current == 0, "Back returns to the first page")
	hub._buttons[0].grab_focus()
	await key(KEY_ENTER)
	t.check(focus() == hub._start, "choosing a mode moves on to Begin Run")
	await key(KEY_ENTER)
	await settle()
	var s := screen()
	t.check(app.current == &"endless_run" and s.run.mode == "solo" and s.run.wave == 1, "Begin Run starts wave 1")
	for k in 200:
		await process_frame
		if s._mode == s.Mode.PLAYING:
			break
	t.check(s._mode == s.Mode.PLAYING and not s.view.paused and s._banner.visible and focus() == s._play_focus, "the wave begins with its title over the picture")
	t.check(Records.suspended().live == 1 and Records.suspended().wave == 1, "the running wave is stored as unfinished")
	await key(KEY_ESCAPE)
	t.check(s._mode == s.Mode.PAUSED and s.view.paused and focus() == s._resume, "Escape pauses")
	await create_timer(0.3).timeout
	await key(KEY_ESCAPE)
	t.check(s._mode == s.Mode.PLAYING and not s.view.paused, "and resumes")
	await create_timer(0.3).timeout
	await pad(JOY_BUTTON_START)
	t.check(s._mode == s.Mode.PAUSED, "Start on a controller pauses too")
	s._on_resume()
	var coins: int = save.profile.coins
	await decide(true)
	t.check(s._mode == s.Mode.PICK and s.run.phase == "pick" and s._cards.row.get_child_count() == 3 and focus() == s._cards.row.get_child(0), "a cleared wave offers three upgrades")
	t.check(save.profile.coins == coins + 8 and s._pick_news.text.contains("+8 coins") and Records.best("solo").wave == 1, "it is recorded and paid")
	await key(KEY_ENTER)
	t.check(s._mode == s.Mode.PICK and s.run.heroes[0].picked == "", "a button still pressed from the fight chooses nothing")
	await wait_guard()
	await key(KEY_RIGHT)
	t.check(focus() == s._cards.row.get_child(1), "the cards follow the arrow keys")
	await key(KEY_DOWN)
	t.check(focus() == s._cards.reroll, "Reroll is below them")
	var before: Array = Run.offers(s.run, 0).map(func(c: Dictionary) -> String: return c.id)
	await key(KEY_ENTER)
	var after: Array = Run.offers(s.run, 0).map(func(c: Dictionary) -> String: return c.id)
	t.check(before != after and s.run.heroes[0].rerolls == 1 and Records.suspended().heroes[0].rerolls == 1 and focus() != null, "a reroll changes the cards and is stored")
	await key(KEY_ESCAPE)
	await settle()
	t.check(app.current == &"endless" and screen()._continue != null and focus() == screen()._continue, "Back between waves saves and returns to the hub, which offers to continue")
	await key(KEY_ENTER)
	await settle()
	s = screen()
	var again: Array = Run.offers(s.run, 0).map(func(c: Dictionary) -> String: return c.id)
	t.check(app.current == &"endless_run" and s._mode == s.Mode.PICK and again == after and s.run.heroes[0].stocks == 3, "the run resumes with the same cards and full stocks")
	await wait_guard()
	s._cards.row.get_child(2).grab_focus()
	await key(KEY_ENTER)
	for k in 200:
		await process_frame
		if s._mode == s.Mode.PLAYING:
			break
	t.check(s.run.wave == 2 and s.run.heroes[0].ups.has(after[2]) or Upgrades.FALLBACKS.has(after[2]), "choosing a card starts wave 2 with that upgrade")
	# Leaving in the middle of a fight costs a stock. The chosen card may have added one.
	var held: int = s.run.heroes[0].stocks
	await key(KEY_ESCAPE)
	s._ask_leave()
	await settle()
	t.check(not app._modals.is_empty(), "leaving a fight asks first")
	app._modals[-1]._answer(true)
	await settle()
	t.check(app.current == &"endless" and Records.suspended().live == 1, "the unfinished wave is kept")
	screen()._resume()
	await settle()
	s = screen()
	t.check(s.run.heroes[0].stocks == held - 1 and s.run.wave == 2, "coming back starts wave 2 over with one stock less")
	# A failed save is offered again and nothing is lost.
	for k in 200:
		await process_frame
		if s._mode == s.Mode.PLAYING:
			break
	save.set("_read_only", true)
	coins = save.profile.coins
	await decide(true)
	t.check(s._mode == s.Mode.PICK and s._save_retry.visible and save.profile.coins == coins, "a failed save says so")
	save.set("_read_only", false)
	s._commit_again()
	t.check(not s._save_retry.visible and save.profile.coins == coins + 8, "Retry Save pays once")
	s._commit_again()
	t.check(save.profile.coins == coins + 8, "and only once")
	# The safety clock.
	await wait_guard()
	s._cards.row.get_child(0).pressed.emit()
	for k in 200:
		await process_frame
		if s._mode == s.Mode.PLAYING:
			break
	held = s.run.heroes[0].stocks
	s.view.sim.S[C.H.PHASE] = C.Ph.FIGHT
	s.view.sim.S[C.H.TIME_LEFT] = 1
	await finish()
	t.check(s._mode == s.Mode.STALLED and s.run.wave == 3 and s.run.attempt == 1 and s.run.heroes[0].stocks == held - 1 and focus() == s._resume, "an undecided wave starts again and costs a stock")
	await key(KEY_ENTER)
	await decide(false)
	t.check(s._mode == s.Mode.OVER and s.run.phase == "over" and focus() == s._again and Records.suspended().is_empty(), "losing the last stock ends the run")
	t.check(Records.history().size() == 1 and Records.history()[0].wave == 2, "and it is remembered with two cleared waves")
	await key(KEY_ENTER)
	for k in 200:
		await process_frame
		if s._mode == s.Mode.PLAYING:
			break
	t.check(s.run.wave == 1 and s.run.heroes[0].ups.is_empty() and s.run.heroes[0].stocks == 3, "New Run starts clean")
	# Scripted input never counts.
	s.view.input_override = func(_tick: int, sim: RefCounted) -> PackedInt32Array:
		var none := PackedInt32Array()
		none.resize(sim.n)
		return none
	coins = save.profile.coins
	var best: Dictionary = Records.best("solo")
	await decide(true)
	t.check(s._mode == s.Mode.PICK and save.profile.coins == coins and Records.best("solo") == best, "scripted input earns no coins and no record")
	await go("endless", {"tab": "records"})
	t.check(screen()._tabs.current == 1 and screen()._pages[1].visible, "the records can be opened directly")
	Records.discard()


func part_pair() -> void:
	await go("endless", {"mode": "partner"})
	var hub := screen()
	t.check(hub._selected == 1, "a mode can be preselected")
	hub._begin()
	await settle()
	var s := screen()
	t.check(s.run.mode == "partner" and s.run.heroes[1].kind == "cpu" and s.view.cfg.players[1].kind == "cpu", "a CPU partner stands beside the player")
	await decide(true)
	t.check(s.run.heroes[1].picked != "" and s.run.heroes[0].picked == "" and s._pick_news.text.contains(" chose "), "the partner chooses for itself and says so")
	await wait_guard()
	s._cards.row.get_child(0).pressed.emit()
	await process_frame
	t.check(s.run.wave == 2 and Records.suspended().mode == "partner", "one choice of the player is enough")
	# A new run replaces the stored one only after a question.
	await go("endless", {"mode": "solo"})
	screen()._begin()
	await settle()
	t.check(not app._modals.is_empty() and app.current == &"endless", "starting over asks before the stored run ends")
	app._modals[-1]._answer(false)
	await settle()
	t.check(app.current == &"endless" and not Records.suspended().is_empty(), "Keep It keeps it")
	# Two people, one keyboard.
	await go("endless", {"mode": "local"})
	hub = screen()
	var args: Dictionary = hub.fight()
	t.check(args.devices.size() == 2 and args.devices[0].profile == "kb1" and args.devices[1].profile == "kb2" and args.run.heroes[1].kind == "human", "local co-op gives each player their own keys")
	hub._begin()
	await settle()
	s = screen()
	t.check(s.run.mode == "local" and Records.suspended().mode == "partner", "a local run leaves the stored run alone")
	t.check(root.get_node("Controls").assigned(1).get("profile") == "kb2", "the second player holds the second half of the keyboard")
	await decide(true)
	t.check(s._pick_who.text.begins_with("Player 1") and s._cards.row.get_child_count() == 3, "player 1 chooses first")
	await wait_guard()
	s._cards.row.get_child(1).pressed.emit()
	await process_frame
	t.check(s._mode == s.Mode.PICK and s._pick_who.text.begins_with("Player 2") and s.run.heroes[0].picked != "", "then player 2, from their own offers")
	s._cards.row.get_child(1).pressed.emit()
	t.check(s.run.heroes[1].picked == "", "who cannot be rushed by the same press")
	await wait_guard()
	s._cards.row.get_child(1).pressed.emit()
	await process_frame
	t.check(s.run.wave == 2 and s.run.phase == "fight", "and wave 2 begins")
	t.check(Records.best("coop").wave == 1 and Records.best("solo").wave == Records.best("solo").wave, "a cooperative record is separate")
	s._pause()
	s._ask_leave()
	await settle()
	app._modals[-1]._answer(true)
	await settle()
	t.check(app.current == &"endless" and Records.history()[0].kind == "coop" and root.get_node("Controls").assigned(1).is_empty(), "leaving ends the local run and gives the devices back")
	Records.discard()
	# A finished or broken run cannot be opened.
	await go("endless_run", {"run": {"v": 9}})
	await settle()
	t.check(app.current == &"endless", "a broken run leads back to the hub")


func part_layout() -> void:
	# Records, a stored run and a long build, so every page is full.
	var run := Run.create("partner", [{"char": "annemarie", "rarity": "standard", "gear": {}, "name": "A Rather Long Fighter Name", "kind": "human"}, {"char": "younggeorge", "rarity": "standard", "gear": {}, "name": "Young George", "kind": "cpu"}], 77, "layout")
	while run.wave < 60:
		run.phase = "pick"
		run.cleared = run.wave
		run.heroes[0].picked = ""
		run.heroes[1].picked = ""
		Run.auto_pick(run, 0)
		Run.auto_pick(run, 1)
		Run.next(run)
	run.phase = "pick"
	run.cleared = 60
	run.stats = {"ticks": 400000, "kos": 1234, "damage": 987654, "bosses": 12, "combo": 34}
	for h: Dictionary in run.heroes:
		h.picked = ""
	save.profile["endless"] = Records.clean({"solo": {"wave": 60, "ticks": 400000, "kos": 1234, "damage": 98765, "bosses": 12, "combo": 34, "runs": 40, "foes": 5000, "char": "annemarie", "ups": run.heroes[0].ups, "date": "2026-12-29"},
		"coop": {"wave": 123, "ticks": 900000, "kos": 2234, "damage": 198765, "bosses": 30, "combo": 34, "runs": 4, "foes": 7000, "char": "annemarie", "partner": "younggeorge", "ups": run.heroes[1].ups, "date": "2026-12-29"},
		"history": [{"kind": "coop", "char": "younggeorge", "wave": 123, "ticks": 900000, "kos": 9, "date": "2026-12-29"}], "saved": run})
	var settings := root.get_node("Settings")
	for scale: float in [1.0, 1.25, 1.5]:
		settings.set_value("ui_text_scale", scale)
		for tab: String in ["play", "records", "upgrades"]:
			await go("endless", {"tab": tab, "mode": "partner"})
			inside("%s at %d%% text" % [tab, scale * 100])
		screen()._resume()
		await settle()
		var s := screen()
		t.check(s._mode == s.Mode.PICK, "a stored choice opens as a choice")
		s._news.assign(["+1,234 coins", "New personal best", "Reward unlocked: Silver Survivor", "Young George chose Instructor's Blessing"])
		s._refresh_pick()
		for k in 3:
			await process_frame
		inside("the upgrade choice at %d%% text" % (scale * 100))
		s._records = ["wave", "kos"]
		s._coins = 12345
		s._show_over()
		for k in 3:
			await process_frame
		inside("the end of a run at %d%% text" % (scale * 100))
		s._mode = s.Mode.PLAYING
		s._pause("Controller disconnected. Reconnect it or use the keyboard, then resume.")
		for k in 3:
			await process_frame
		inside("the pause menu at %d%% text" % (scale * 100))
	settings.set_value("ui_text_scale", 1.0)


## Every visible control lies on the screen, unless a scroll container holds it.
func inside(what: String) -> void:
	var area := Rect2(Vector2.ZERO, screen().size).grow(1.0)
	var bad := PackedStringArray()
	var list: Array = [screen()]
	while not list.is_empty():
		var n: Node = list.pop_back()
		for c in n.get_children():
			if c is SubViewport or (c is Control and not (c as Control).is_visible_in_tree()):
				continue
			if c is Label or c is BaseButton or c.has_signal("value_changed"):
				var r := (c as Control).get_global_rect()
				if r.size.x > 0 and r.size.y > 0 and not area.encloses(r) and not (c is Label and (c as Label).text.strip_edges() == ""):
					bad.append("%s %s '%s'" % [c.name, r, str(c.get("text")).left(30)])
			if not c is ScrollContainer:
				list.append(c)
			else:
				t.check(area.encloses((c as Control).get_global_rect()), "%s: the scrolled page lies on the screen" % what)
	t.check(bad.is_empty(), "%s: nothing leaves the screen %s" % [what, bad.slice(0, 4)])
