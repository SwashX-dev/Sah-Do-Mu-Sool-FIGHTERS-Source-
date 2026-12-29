extends Control
## Plays an Endless Dojo run on this machine: a real MatchView for each wave, and the choice of an upgrade after it.
## It never goes through App.start_match, so no ordinary match reward, experience or history is recorded.
## App calls enter(args) and leave(). args = {run: a run from EndlessRun, devices: [one per person, for two players]}.
@warning_ignore_start("integer_division")

const T := preload("res://UI/theme/ui_theme.gd")
const Btn := preload("res://UI/widgets/button.gd")
const C := preload("res://Scripts/sim/sim_const.gd")
const Run := preload("res://Scripts/endless/endless_run.gd")
const Records := preload("res://Scripts/endless/endless_records.gd")
const Upgrades := preload("res://Scripts/endless/endless_upgrades.gd")
const Session := preload("res://Scripts/endless/endless_session.gd")
const Fx := preload("res://Scripts/endless/endless_fx.gd")
const RunMods := preload("res://Scripts/sim/run_mods.gd")
const Achievements := preload("res://Scripts/meta/achievements.gd")
const Cards := preload("res://UI/widgets/endless_cards.gd")
const Build := preload("res://UI/widgets/endless_build.gd")
const Summary := preload("res://UI/widgets/endless_summary.gd")
const Coins := preload("res://UI/widgets/coin_counter.gd")
const Prompts := preload("res://UI/widgets/prompt_bar.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")
const MATCH := preload("res://Scripts/match/match_view.tscn")

enum Mode { IDLE, STARTING, PLAYING, PAUSED, PICK, STALLED, OVER }

var bg: StringName = &"none"
var keep_history := true
var run: Dictionary = {}
var view: Node2D
var session: Session

var _mode := Mode.IDLE
var _devices: Array = []
var _seat := 0 ## who is choosing an upgrade
var _coins := 0
var _records: Array = []
var _news: Array[String] = []
var _unsaved: Dictionary = {} ## the report whose save has failed
var _assisted := false ## inputs came from a script, so nothing is recorded
var _resumed_at := 0
var _tick_ui := 0.0
var _banner_left := 0.0

var _viewport: SubViewport
var _play_focus: Control
var _hud_box: Control
var _hud_title: Label
var _hud_line: Label
var _hud_state: Label
var _banner: Control
var _banner_wave: Label
var _banner_title: Label
var _banner_rules: Label
var _shade: ColorRect
var _pause_box: Control
var _pause_title: Label
var _pause_text: Label
var _pause_note: Label
var _pause_build: Build
var _resume: Button
var _pause_leave: Button
var _pick_box: Control
var _pick_title: Label
var _pick_news: Label
var _pick_who: Label
var _cards: Cards
var _build: Build
var _state_text: Label
var _next_text: Label
var _pick_leave: Button
var _save_retry: Button
var _over_box: Control
var _over_title: Label
var _over_text: Label
var _summary: Summary
var _again: Button
var _over_leave: Button


func _ready() -> void:
	T.full(self)
	_play_focus = Control.new()
	_play_focus.name = "PlayFocus"
	_play_focus.focus_mode = Control.FOCUS_ALL
	_play_focus.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(T.full(_play_focus))
	var box := SubViewportContainer.new()
	box.stretch = true
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_play_focus.add_child(T.full(box))
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(1920, 1080)
	_viewport.world_2d = World2D.new()
	_viewport.disable_3d = true
	_viewport.gui_disable_input = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	box.add_child(_viewport)
	_build_hud()
	_shade = ColorRect.new()
	_shade.color = Color(T.INK, 0.84)
	_shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(T.full(_shade))
	_build_pause()
	_build_pick()
	_build_over()
	_show(null)
	Controls.pause_pressed.connect(_on_pause_pressed)
	Controls.device_lost.connect(_on_device_lost)


# ---------------------------------------------------------------- building
func _build_hud() -> void:
	var panel := PanelContainer.new()
	panel.position = Vector2(28, 64)
	panel.custom_minimum_size.x = 430
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override(&"panel", T.flat(Color(T.INK_2, 0.82), 18, 10))
	add_child(panel)
	_hud_box = panel
	var rows := T.vbox(2)
	panel.add_child(rows)
	_hud_title = T.paragraph("", 400, &"h3", T.PAPER)
	_hud_title.add_theme_font_size_override(&"font_size", mini(32, T.fs(&"h3")))
	rows.add_child(_hud_title)
	_hud_line = T.paragraph("", 400, &"small", T.PAPER_DIM)
	rows.add_child(_hud_line)
	_hud_state = T.paragraph("", 400, &"small", T.GOLD)
	rows.add_child(_hud_state)
	# The name of the wave, across the upper part of the picture while the countdown runs.
	_banner = Control.new()
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	# Above the fighters and clear of the timer and the countdown digits.
	_banner.offset_top = 70
	_banner.offset_bottom = 266
	_banner.draw.connect(_draw_banner)
	add_child(_banner)
	var column := T.vbox(0)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	_banner.add_child(T.full(column))
	_banner_wave = T.label("", &"h3", T.GOLD)
	_banner_title = T.label("", &"title", T.PAPER)
	_banner_rules = T.label("", &"body", T.PAPER_DIM)
	_banner_rules.add_theme_font_size_override(&"font_size", mini(28, T.fs(&"body")))
	_banner_wave.add_theme_font_size_override(&"font_size", mini(34, T.fs(&"h3")))
	for l: Label in [_banner_wave, _banner_title, _banner_rules]:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(l)


func _draw_banner() -> void:
	var middle := _banner.size.x * 0.5
	var ink := Color(T.INK, 0.86)
	var none := Color(T.INK, 0.0)
	for side: float in [-1.0, 1.0]:
		_banner.draw_polygon(PackedVector2Array([Vector2(middle, 0), Vector2(middle + side * middle * 0.9, 0), Vector2(middle + side * middle * 0.9, _banner.size.y), Vector2(middle, _banner.size.y)]),
			PackedColorArray([ink, none, none, ink]))
	var line := minf(620.0, middle * 0.8)
	T.draw_double(_banner, Vector2(middle - line, 4), Vector2(middle + line, 4), Color(T.GOLD, 0.7), -6.0)
	T.draw_double(_banner, Vector2(middle - line, _banner.size.y - 4), Vector2(middle + line, _banner.size.y - 4), Color(T.GOLD, 0.7), 6.0)


func _panel(width: float) -> Array:
	var center := CenterContainer.new()
	add_child(T.full(center))
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", T.panel_box())
	center.add_child(panel)
	var rows := T.vbox(16)
	rows.custom_minimum_size.x = width
	panel.add_child(rows)
	return [center, rows]


func _build_pause() -> void:
	var made := _panel(860)
	_pause_box = made[0]
	var rows: VBoxContainer = made[1]
	_pause_title = T.label("", &"h1")
	rows.add_child(_pause_title)
	_pause_text = T.paragraph("", 860, &"body")
	rows.add_child(_pause_text)
	_pause_note = T.paragraph("", 860, &"small", T.GOLD)
	rows.add_child(_pause_note)
	_pause_build = Build.new()
	rows.add_child(_pause_build)
	_resume = Btn.make("Resume", &"primary", _on_resume)
	_resume.name = "Resume"
	rows.add_child(_resume)
	_pause_leave = Btn.make("Leave Run", &"secondary", _ask_leave)
	_pause_leave.name = "LeaveRun"
	rows.add_child(_pause_leave)


func _build_pick() -> void:
	_pick_box = MarginContainer.new()
	add_child(T.full(_pick_box))
	for side: Array in [[&"margin_left", T.MARGIN_X], [&"margin_right", T.MARGIN_X], [&"margin_top", 34], [&"margin_bottom", 78]]:
		_pick_box.add_theme_constant_override(side[0], side[1])
	var rows := T.vbox(12)
	_pick_box.add_child(rows)
	_pick_title = T.label("", &"title")
	rows.add_child(_pick_title)
	_pick_news = T.paragraph("", 1690, &"body", T.GOLD)
	rows.add_child(_pick_news)
	_pick_who = T.label("", &"h3", T.PAPER)
	rows.add_child(_pick_who)
	_cards = Cards.new()
	_cards.picked.connect(_on_picked)
	_cards.rerolled.connect(_on_rerolled)
	rows.add_child(_cards)
	var lower := T.hbox(40)
	lower.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(lower)
	var left := T.vbox(8)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.7
	lower.add_child(left)
	_state_text = T.paragraph("", 0, &"small", T.PAPER)
	left.add_child(_state_text)
	_build = Build.new()
	left.add_child(T.scroll(_build))
	var right := T.vbox(10)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lower.add_child(right)
	_save_retry = Btn.make("Retry Save", &"primary", _commit_again)
	_save_retry.name = "RetrySave"
	right.add_child(_save_retry)
	_pick_leave = Btn.make("", &"secondary", _ask_leave)
	_pick_leave.name = "SaveAndLeave"
	right.add_child(_pick_leave)
	_next_text = T.paragraph("", 0, &"small", T.PAPER_DIM)
	_next_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_child(T.scroll(_next_text))
	var p := Prompts.new()
	p.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	p.offset_left = T.MARGIN_X
	p.offset_top = -82 if T.mobile else -62
	p.offset_bottom = -22
	add_child(p)
	p.set_prompts([[&"nav", "Move"], [&"ui_accept", "Choose"], [&"ui_cancel", "Leave", _ask_leave]])
	_pick_box.visibility_changed.connect(func() -> void: p.visible = _pick_box.visible)


func _build_over() -> void:
	var made := _panel(980)
	_over_box = made[0]
	var rows: VBoxContainer = made[1]
	_over_title = T.label("", &"h1")
	rows.add_child(_over_title)
	_over_text = T.paragraph("", 980, &"body")
	rows.add_child(_over_text)
	_summary = Summary.new()
	rows.add_child(_summary)
	_again = Btn.make("New Run", &"primary", _on_again)
	_again.name = "Again"
	var line := T.hbox(16)
	rows.add_child(line)
	line.add_child(_again)
	_over_leave = Btn.make("Leave", &"secondary", _ask_leave)
	_over_leave.name = "LeaveOver"
	line.add_child(_over_leave)
	for b: Button in [_again, _over_leave]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _show(box: Control) -> void:
	_shade.visible = box != null
	# The playing field lies behind every panel. While one is open, the arrow keys must not find it.
	_play_focus.focus_mode = Control.FOCUS_ALL if box == null else Control.FOCUS_NONE
	if is_instance_valid(view) and view.hud_slot != null:
		view.hud_slot.visible = box == null or box == _pause_box
	for each: Control in [_pause_box, _pick_box, _over_box]:
		each.visible = each == box


# ---------------------------------------------------------------- App lifecycle
func enter(args: Dictionary) -> void:
	run = Run.clean(args.get("run"))
	_devices = args.get("devices", [])
	if run.is_empty() or run.mode == "online" or run.phase == "over":
		App.toast("This run is not available.", &"error")
		_to_hub.call_deferred()
		return
	Controls.use_single_player_devices()
	for i in _devices.size():
		Controls.assign(i, _devices[i])
	if run.phase == "pick":
		_news = []
		_show_pick()
		return
	var last_stock: bool = run.heroes[0].stocks == 1
	if Run.interrupted(run):
		_store()
		App.toast("The unfinished wave starts over. Leaving it cost %s." % ("60% damage" if last_stock else "one stock"))
	_start_wave()


func leave() -> void:
	_mode = Mode.IDLE
	Controls.release_all()
	if not _devices.is_empty():
		Controls.use_single_player_devices()
	_destroy_view()


func exit() -> void:
	leave()


func _exit_tree() -> void:
	Engine.time_scale = 1.0


func first_focus() -> Control:
	match _mode:
		Mode.PAUSED, Mode.STALLED:
			return _resume
		Mode.PICK:
			return _save_retry if _save_retry.visible else _cards.first_focus()
		Mode.OVER:
			return _again
	return _play_focus


func handle_back() -> bool:
	match _mode:
		Mode.STARTING, Mode.PLAYING:
			_pause()
		Mode.PAUSED:
			_on_resume()
		Mode.IDLE:
			return false
		_:
			_ask_leave()
	return true


## How many upgrades a panel names. Large text leaves room for fewer.
static func _room(normal: int, large: int) -> int:
	return normal if T.text_scale() < 1.2 else large


func _people() -> int:
	return run.heroes.filter(func(h: Dictionary) -> bool: return h.kind == "human").size()


func _keeps() -> bool:
	return run.mode in ["solo", "partner"]


## Stores the run for later. Playing goes on when the disk refuses, but the player should know.
func _store() -> void:
	if _keeps() and not _assisted and not Records.suspend(run):
		App.toast("This run could not be stored. It continues until you leave.", &"error")


# ---------------------------------------------------------------- one wave
func _start_wave() -> void:
	_destroy_view()
	var w := Run.wave(run)
	var cfg := Run.config(run)
	session = Session.new()
	view = MATCH.instantiate() as Node2D
	view.call(&"setup", cfg, session)
	view.connect(&"finished", _on_finished.bind(view), CONNECT_DEFERRED)
	_viewport.add_child(view)
	Fx.attach(view)
	view.call(&"set_paused", true)
	_show(null)
	_hud_box.visible = false # follows the title
	_mode = Mode.STARTING
	_hud_title.text = "WAVE %d" % w.number
	var rules := PackedStringArray()
	for id: String in w.rules:
		rules.append(str(Run.rule(id).name))
	_hud_line.text = w.title + ("" if rules.is_empty() else "\n" + ",  ".join(rules))
	_banner_wave.text = "WAVE %d   ·   %s" % [w.number, w.tier]
	_banner_title.text = str(w.title).to_upper()
	_banner_title.add_theme_font_size_override(&"font_size", Kit.fit_px(T.font(&"poster"), _banner_title.text, 70, 1300))
	var lines := PackedStringArray()
	for id: String in w.rules:
		var rule := Run.rule(id)
		lines.append("%s:  %s" % [rule.name, rule.text])
	_banner_rules.text = "\n".join(lines) if not lines.is_empty() else _foes_text(w)
	_banner_left = 3.0
	_banner.visible = true
	_banner.modulate.a = 1.0
	_banner.queue_redraw()
	_play_focus.grab_focus()
	_refresh_hud()


static func _foes_text(w: Dictionary) -> String:
	var bosses: int = w.foes.filter(func(f: Dictionary) -> bool: return f.boss).size()
	var names := PackedStringArray()
	for f: Dictionary in w.foes:
		names.append((f.epithet + " " + str(Content.character(f.char).get("name", f.char))).strip_edges())
	var start: String = "Boss:  " if bosses == 1 and names.size() == 1 else ("Bosses:  " if bosses == names.size() else "")
	return start + ",  ".join(names)


func _destroy_view() -> void:
	if is_instance_valid(view):
		view.set_physics_process(false)
		view.set_process(false)
		if view.get_parent() != null:
			view.get_parent().remove_child(view)
		view.queue_free()
	view = null
	session = null
	Engine.time_scale = 1.0


func _begin() -> void:
	if run.live == 0:
		# From here on, leaving counts.
		run.live = 1
		_store()
	_mode = Mode.PLAYING
	_resumed_at = Time.get_ticks_msec()
	_show(null)
	Controls.release_all()
	session.hold_input(_people())
	view.call(&"set_paused", false)
	_play_focus.grab_focus()


func _pause(note: String = "") -> void:
	if _mode != Mode.PLAYING and _mode != Mode.STARTING:
		return
	_mode = Mode.PAUSED
	if is_instance_valid(view):
		view.call(&"set_paused", true)
	Controls.release_all()
	var w := Run.wave(run)
	_pause_title.text = "PAUSED"
	_pause_text.text = "Wave %d   ·   %s\n%s" % [w.number, w.title, _foes_text(w)]
	_pause_note.text = note
	_pause_note.visible = note != ""
	_pause_build.show_build(run.heroes[0].ups, _room(18, 6))
	_resume.text = "Resume"
	_banner.visible = false
	_show(_pause_box)
	_resume.grab_focus()


func _on_resume() -> void:
	if _mode == Mode.PAUSED and is_instance_valid(view):
		_begin()
	elif _mode == Mode.STALLED:
		_start_wave()


func _on_finished(_result: Dictionary, from: Node) -> void:
	if from != view or session == null or _mode not in [Mode.PLAYING, Mode.PAUSED, Mode.STARTING]:
		return
	_assisted = _assisted or view.input_override.is_valid()
	var report := Run.report(run, view.sim)
	if report.is_empty() or not Run.advance(run, report):
		App.toast("The result of this wave could not be read.", &"error")
		_to_hub()
		return
	Controls.release_all()
	_banner.visible = false
	_hud_box.visible = false
	_commit(report)
	match str(run.phase):
		"pick":
			_show_pick()
		"over":
			_show_over()
		_:
			_show_stalled()


func _commit(report: Dictionary) -> void:
	_news = []
	_unsaved = {}
	if _assisted:
		return
	var out := Records.commit(run, 0, report)
	if not out.saved:
		_unsaved = report
		return
	_coins += out.coins
	if out.coins > 0:
		_news.append("+%s coins" % Coins.grouped(out.coins))
	for id: String in out.records:
		if not _records.has(id):
			_records.append(id)
	if out.first and run.cleared > 1:
		_news.append("New personal best")
	for id: String in out.unlocked:
		var known: Array = Achievements._catalog.get(id, [id.capitalize()])
		_news.append("Reward unlocked: %s" % known[0])


func _commit_again() -> void:
	var report := _unsaved
	_commit(report)
	if _unsaved.is_empty():
		App.toast("Saved.")
	if _mode == Mode.OVER:
		_show_over()
	else:
		_show_pick()


# ---------------------------------------------------------------- between two waves
func _show_pick() -> void:
	_mode = Mode.PICK
	_seat = 0
	_pick_title.text = "WAVE %d CLEARED" % run.cleared
	_choose_for_partner()
	_show(_pick_box)
	_refresh_pick()


## The CPU partner picks for itself, at once.
func _choose_for_partner() -> void:
	for i: int in run.heroes.size():
		var hero: Dictionary = run.heroes[i]
		if hero.kind == "cpu" and hero.picked == "":
			var id := Run.auto_pick(run, i)
			if id != "":
				_news.append("%s chose %s" % [hero.name, Upgrades.find(id).name])


func _refresh_pick() -> void:
	while _seat < run.heroes.size() and run.heroes[_seat].picked != "":
		_seat += 1
	if _seat >= run.heroes.size():
		return
	var hero: Dictionary = run.heroes[_seat]
	var failed := not _unsaved.is_empty()
	_save_retry.visible = failed
	_pick_news.text = "This wave is not saved yet. Retry before you leave." if failed else "     ".join(_news)
	_pick_who.text = "Choose one upgrade" if _people() == 1 else "Player %d, %s:  choose one upgrade" % [_seat + 1, hero.name]
	_pick_who.add_theme_color_override(&"font_color", T.PAPER if _people() == 1 else T.player_color(_seat))
	var cap := Run.stock_cap(hero)
	var facts := PackedStringArray(["Stocks  %d / %d" % [hero.stocks, maxi(cap, hero.stocks)], "Damage  %d%%" % (hero.damage / 10), "Ultimate  %d%%" % (hero.meter / 10)])
	if not hero.weapon.is_empty():
		facts.append("Weapon  %d s" % (int(hero.weapon[0]) / C.TICK_RATE))
	_state_text.text = "       ".join(facts)
	_build.show_build(hero.ups, _room(16, 6))
	var ids: Array = run.heroes.map(func(h: Dictionary) -> String: return h.char)
	var w := Run.plan(run.seed, run.wave + 1, ids)
	var text := "NEXT   ·   Wave %d   ·   %s\n%s" % [w.number, w.title, _foes_text(w)]
	for id: String in w.rules:
		text += "\n%s:  %s" % [Run.rule(id).name, Run.rule(id).text]
	_next_text.text = text
	_pick_leave.text = "Save and Leave" if _keeps() else "End Run"
	_cards.show_offers(Run.offers(run, _seat), hero.rerolls, not App.is_blocked())


func _on_picked(id: String) -> void:
	if _mode != Mode.PICK:
		return
	if not _unsaved.is_empty():
		# One more try, because this wave can not be saved any more once the next one begins.
		_commit(_unsaved)
	if App.is_blocked() or not Run.pick(run, _seat, id):
		_refresh_pick()
		return
	if Run.ready(run):
		Run.next(run)
		_store()
		_start_wave()
	else:
		_refresh_pick()


func _on_rerolled() -> void:
	if _mode == Mode.PICK and not App.is_blocked() and Run.reroll(run, _seat):
		_store()
		_refresh_pick()


func _show_stalled() -> void:
	_mode = Mode.STALLED
	_pause_title.text = "TIME EXPIRED"
	_pause_text.text = "Wave %d has no winner. It starts again and costs every fighter one stock.\nLaunches grow stronger after two and a half minutes, so the wave can always be decided." % run.wave
	_pause_note.visible = not _unsaved.is_empty()
	_pause_note.text = "This attempt could not be saved."
	_pause_build.show_build(run.heroes[0].ups, _room(18, 6))
	_resume.text = "Fight Again"
	_show(_pause_box)
	_resume.grab_focus()


func _show_over() -> void:
	_mode = Mode.OVER
	var failed := not _unsaved.is_empty()
	_over_title.text = "NEW PERSONAL BEST" if _records.has("wave") and run.cleared > 1 else "RUN OVER"
	_over_text.text = "This result is not saved yet." if failed else "Wave %d ended this run.   Best: wave %d" % [run.wave, Records.best(Records.kind_of(run)).get("wave", 0)]
	_summary.show_run(run, 0, _coins, _records)
	_again.text = "Retry Save" if failed else "New Run"
	_show(_over_box)
	AudioDirector.play_music(&"results")
	_again.grab_focus()


func _on_again() -> void:
	if _mode != Mode.OVER or App.is_blocked():
		return
	if not _unsaved.is_empty():
		_commit_again()
		return
	var fresh := Run.create(run.mode, run.heroes, randi() & 0x7fffffff)
	if fresh.is_empty():
		_to_hub()
		return
	run = fresh
	_coins = 0
	_records = []
	_assisted = false
	_store()
	_start_wave()


# ---------------------------------------------------------------- leaving
func _ask_leave() -> void:
	if App.is_blocked():
		return
	var text := ""
	match _mode:
		Mode.PAUSED:
			text = "The run is kept. Wave %d starts over when you return, and that costs one stock." % run.wave if run.live == 1 else "The run is kept and continues at wave %d." % run.wave
			if not _keeps():
				text = "A local cooperative run ends when you leave. Its records are already saved."
		Mode.PICK, Mode.STALLED:
			if _keeps():
				# Nothing is lost between two waves, so there is nothing to ask.
				_store()
				if _unsaved.is_empty():
					_to_hub()
					return
				text = "The last wave could not be saved and will be lost."
			else:
				text = "A local cooperative run ends when you leave. Its records are already saved."
		Mode.OVER:
			if _unsaved.is_empty():
				_to_hub()
				return
			text = "This result could not be saved and will be lost."
	if await App.confirm("Leave this run?", text, "Leave", "Stay"):
		if not _keeps() and _mode != Mode.OVER and not _assisted:
			Records.retire(run)
		_to_hub()


func _to_hub() -> void:
	App.goto(&"endless", {"mode": run.get("mode", "solo")})


# ---------------------------------------------------------------- HUD and input
func _process(delta: float) -> void:
	if _mode == Mode.STARTING and not App.is_blocked():
		_begin()
	elif _mode == Mode.PLAYING and App.is_blocked():
		_pause()
	if _mode == Mode.PLAYING and _banner_left > 0.0:
		_banner_left -= delta
		_banner.modulate.a = clampf(_banner_left / 0.4, 0.0, 1.0)
		_banner.visible = _banner_left > 0.0
	if _mode == Mode.PLAYING:
		_hud_box.visible = not _banner.visible
	_tick_ui += delta
	if _tick_ui >= 0.1:
		_tick_ui = 0.0
		if _mode == Mode.PLAYING:
			_refresh_hud()


func _refresh_hud() -> void:
	if not is_instance_valid(view) or view.sim == null:
		return
	var sim: RefCounted = view.sim
	var left := 0
	for i in range(run.heroes.size(), sim.n):
		left += int(sim.S[C.H.SIZE + i * C.F.SIZE + C.F.STOCKS] > 0)
	_hud_title.text = "WAVE %d   ·   %d LEFT" % [run.wave, left]
	var parts := PackedStringArray()
	for i: int in run.heroes.size():
		if run.heroes[i].kind != "human":
			continue
		var state := RunMods.status(sim, i)
		var own := PackedStringArray()
		for row: Array in [["barrier", "Barrier %d%%", 10], ["divine", "Divine %d", 1], ["emergency", "Emergency %d", 1], ["reserve", "Second seal", 0], ["stacks", "Momentum %d", 1]]:
			var n := int(state.get(row[0], 0))
			if n > 0:
				own.append(row[1] % maxi(1, n / int(row[2])) if int(row[2]) > 0 else row[1])
		if int(state.get("surge", 0)) > 0:
			own.append("Second wind")
		if int(state.get("counter", 0)) > 0:
			own.append("Counter ready")
		if not own.is_empty():
			parts.append(("P%d   " % (i + 1) if _people() > 1 else "") + "   ".join(own))
	_hud_state.text = "\n".join(parts)
	_hud_state.visible = not parts.is_empty()


func _input(event: InputEvent) -> void:
	if App.is_blocked():
		return
	# Escape is also Back, which App sends to handle_back. Start on a controller is only Pause.
	if _mode == Mode.PAUSED and event.is_action_pressed(&"menu_pause") and not event.is_action(&"ui_cancel") and not event.is_echo():
		get_viewport().set_input_as_handled()
		_on_resume()
		return
	if _mode != Mode.PLAYING:
		return
	if event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		# Controls has already seen this event. Keep attack and dodge keys away from menu navigation.
		if event.is_action_pressed(&"menu_pause") and not event.is_echo():
			_pause()
		get_viewport().set_input_as_handled()


## Controls reports the press on the next tick, which can be after the same key resumed the match.
func _on_pause_pressed(slot: int) -> void:
	if slot < _people() and Time.get_ticks_msec() - _resumed_at > 250:
		_pause()


func _on_device_lost(slot: int) -> void:
	if slot < maxi(1, _devices.size()):
		_pause("Controller disconnected. Reconnect it or use the keyboard, then resume.")
