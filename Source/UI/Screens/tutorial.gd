extends "res://UI/widgets/screen.gd"
## Replayable lessons in a real MatchView. Navigation and combat never share input focus.

const Book := preload("res://Scripts/tutorial/curriculum.gd")
const Lesson := preload("res://Scripts/tutorial/tutorial_session.gd")
const Ledger := preload("res://Scripts/tutorial/progress.gd")
const Markers := preload("res://Scripts/tutorial/lesson_markers.gd")
const C := preload("res://Scripts/sim/sim_const.gd")
const MATCH := preload("res://Scripts/match/match_view.tscn")
const ACTION_BITS := {"left": C.IN_LEFT, "right": C.IN_RIGHT, "up": C.IN_UP, "down": C.IN_DOWN,
	"jump": C.IN_JUMP, "light": C.IN_LIGHT, "heavy": C.IN_HEAVY, "special": C.IN_SPECIAL,
	"block": C.IN_BLOCK, "grab": C.IN_GRAB, "dodge": C.IN_DODGE, "weapon": C.IN_WEAPON,
	"ultimate": C.IN_ULTIMATE, "sprint": C.IN_SPRINT}

var keep_history := false
var lesson: RefCounted
var view: Node2D
var chapter := 0
var _ledger := Ledger.new()
var _active := false
var _pending: Dictionary = {}
var _viewport: SubViewport
var _play_focus: Control
var _chapter_buttons: Array[Button] = []
var _buttons: Array[Button] = []
var _title: Label
var _progress: Label
var _objective: Label
var _tip: Label
var _checks: Label
var _feedback: Label
var _state: Label
var _metrics: Label
var _device: Label
var _stats: Label
var _chips: HFlowContainer
var _chip_nodes: Dictionary = {}
var _primary: Button
var _retry: Button
var _watch: Button
var _save_retry: Button
var _reward_note := ""
var _tick_ui := 0.0
var _menu_only: Array[Control] = []
var _mobile_footer: MarginContainer


func _ready() -> void:
	bg = &"dim"
	var margin := MarginContainer.new()
	T.full(margin)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 44 if side in ["left", "right"] else 28)
	add_child(margin)
	var root := T.vbox(16)
	margin.add_child(root)
	var heading := T.hbox(24)
	heading.add_child(T.label("TUTORIAL", &"h2"))
	heading.add_child(T.grow())
	_progress = T.label("", &"small")
	heading.add_child(_progress)
	root.add_child(heading)
	var content := T.hbox(24)
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(content)
	var nav := T.vbox(10)
	nav.custom_minimum_size.x = 350
	content.add_child(nav)
	nav.add_child(T.label("CHAPTER SELECT", &"small", T.PAPER_MUTE))
	var chapter_list := T.vbox(4)
	nav.add_child(T.scroll(chapter_list))
	for i in Book.chapters().size():
		var b := Button.new()
		b.name = "Chapter%02d" % i
		b.text = "%02d  %s" % [i + 1, Book.chapter(i).title]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(350, 44)
		b.add_theme_font_override(&"font", T.font(&"strong"))
		b.add_theme_font_size_override(&"font_size", T.scaled(20))
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.tooltip_text = str(Book.chapter(i).title)
		b.pressed.connect(_select_chapter.bind(i))
		chapter_list.add_child(b)
		_chapter_buttons.append(b)
		_buttons.append(b)
	var exit_button := _button("Skip / exit tutorial", _exit)
	nav.add_child(exit_button)
	var right := T.vbox(12)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(right)
	var title_row := T.hbox(16)
	_title = T.label("", &"h3")
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_row.add_child(_title)
	_state = T.label("", &"small", T.PAPER_DIM)
	title_row.add_child(_state)
	right.add_child(title_row)
	var stage := PanelContainer.new()
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.custom_minimum_size.y = 280
	stage.add_theme_stylebox_override(&"panel", T.outlined(T.INK, T.LINE, 2))
	right.add_child(stage)
	_play_focus = Control.new()
	_play_focus.name = "PlayFocus"
	_play_focus.focus_mode = Control.FOCUS_ALL
	_play_focus.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(_play_focus)
	var viewport_box := SubViewportContainer.new()
	T.full(viewport_box)
	viewport_box.stretch = true
	viewport_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_play_focus.add_child(viewport_box)
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(1280, 540)
	_viewport.world_2d = World2D.new()
	_viewport.disable_3d = true
	_viewport.gui_disable_input = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport_box.add_child(_viewport)
	if Controls.touch != null:
		_mobile_footer = MarginContainer.new()
		right.add_child(_mobile_footer)
		var notes := T.vbox(10)
		_mobile_footer.add_child(notes)
		right = notes
	_metrics = T.label("", &"small", T.PAPER_DIM)
	_metrics.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(_metrics)
	var teaching := T.vbox(8)
	var teach_panel := PanelContainer.new()
	teach_panel.add_theme_stylebox_override(&"panel", T.flat(T.INK_2, 20, 14))
	teach_panel.add_child(teaching)
	right.add_child(teach_panel)
	_objective = T.label("", &"label")
	_objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	teaching.add_child(_objective)
	_tip = T.label("", &"small", T.PAPER_DIM)
	_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	teaching.add_child(_tip)
	_checks = T.label("", &"small", T.PAPER_MUTE)
	_checks.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	teaching.add_child(_checks)
	_stats = T.label("", &"small", T.PAPER_DIM)
	_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	teaching.add_child(_stats)
	_chips = HFlowContainer.new()
	_chips.add_theme_constant_override(&"h_separation", 12)
	_chips.add_theme_constant_override(&"v_separation", 6)
	teaching.add_child(_chips)
	_feedback = T.label("", &"small")
	_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(_feedback)
	var actions := HFlowContainer.new()
	actions.add_theme_constant_override(&"h_separation", 12)
	actions.add_theme_constant_override(&"v_separation", 6)
	right.add_child(actions)
	_primary = _button("Start chapter", _primary_action, true)
	actions.add_child(_primary)
	_retry = _button("Retry chapter", _retry_chapter)
	actions.add_child(_retry)
	_watch = _button("Watch demonstration", _watch_demo)
	actions.add_child(_watch)
	_save_retry = _button("Retry save", _save_pending)
	_save_retry.visible = false
	actions.add_child(_save_retry)
	_device = T.label("", &"small", T.PAPER_MUTE)
	_device.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_device)
	if Controls.touch != null:
		_menu_only = [heading, nav, actions, _device, _state, _chips]
	Controls.input_kind_changed.connect(_input_kind_changed)
	Controls.bindings_changed.connect(_refresh_prompts)
	Controls.device_changed.connect(_device_changed)
	Controls.pause_pressed.connect(_pause_pressed)
	Controls.device_lost.connect(_device_lost)


func _button(text: String, callback: Callable, primary: bool = false) -> Button:
	var b := Btn.make(text, &"primary" if primary else &"secondary", callback)
	# Smaller than the main menu buttons, with real scalable text and ample hit area.
	b.add_theme_font_size_override(&"font_size", T.scaled(24))
	_buttons.append(b)
	return b


func enter(args: Dictionary) -> void:
	Controls.use_single_player_devices()
	Controls.release_all()
	var index := int(args.get("chapter", _ledger.resume_index(Save.profile)))
	_select_chapter(clampi(index, 0, 15))


func leave() -> void:
	_active = false
	Controls.release_all()
	_destroy_match()


func _exit_tree() -> void:
	Engine.time_scale = 1.0


func _destroy_match() -> void:
	if is_instance_valid(view):
		view.set_physics_process(false)
		view.set_process(false)
		view.get_parent().remove_child(view)
		view.queue_free()
	view = null
	lesson = null
	Engine.time_scale = 1.0


func _select_chapter(index: int) -> void:
	_active = false
	_destroy_match()
	chapter = index
	lesson = Lesson.new()
	lesson.chapter = index
	lesson.toggle_charge = bool(Settings.get_value("toggle_charge", false))
	lesson.toggle_block = bool(Settings.get_value("toggle_block", false))
	lesson.changed.connect(_refresh)
	lesson.lesson_completed.connect(func(i: int) -> void: _complete_lesson.call_deferred(i))
	lesson.demonstration_finished.connect(_refresh)
	view = MATCH.instantiate()
	view.setup(Book.match_config(index), lesson)
	view.input_override = _sample_input
	_viewport.add_child(view)
	# This compact embedded arena has its own HUD outside the viewport.
	if view.get("hud_slot") != null:
		view.hud_slot.visible = false
	if view.get("cam") != null and view.cam.has_method(&"set_hud_insets"):
		view.cam.call(&"set_hud_insets", 24, 24)
	view.set_training_options({"refill_ultimate": false, "infinite_health": false})
	var markers := Markers.new()
	markers.lesson = lesson
	markers.z_index = 95
	view.add_child(markers)
	lesson.paused = true
	view.set_paused(true)
	_reward_note = ""
	_refresh_prompts()
	_set_active(false)


func _sample_input(_tick: int, _sim: RefCounted) -> PackedInt32Array:
	# A separate discard button only works when Controls knows whether the player holds a weapon.
	var armed: bool = lesson != null and lesson.value(0, C.F.WEAPON) != 0
	return PackedInt32Array([Controls.sample(0, armed) if _active and not App.is_blocked() else 0, 0])


func _set_active(on: bool) -> void:
	_active = on
	if _mobile_footer != null:
		for item in _menu_only:
			item.visible = not on
		_mobile_footer.add_theme_constant_override("margin_left", 420 if on else 0)
		_mobile_footer.add_theme_constant_override("margin_right", 560 if on else 0)
	if lesson != null:
		lesson.paused = not on
		lesson.release_input()
	if is_instance_valid(view):
		view.set_paused(not on)
	Controls.release_all()
	for b: Button in _buttons:
		b.focus_mode = Control.FOCUS_NONE if on else Control.FOCUS_ALL
	if on:
		_play_focus.grab_focus()
	else:
		_primary.grab_focus()
	_refresh()


func first_focus() -> Control:
	return _play_focus if _active else _primary


func handle_back() -> bool:
	if _active:
		_set_active(false)
	else:
		_exit()
	return true


func _input(event: InputEvent) -> void:
	if not _active or App.is_blocked():
		return
	if event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		# Controls sees window_input before this, so gameplay still receives every edge.
		# Prevent shared Jump/Confirm, Dodge/Back and d-pad/navigation from reaching GUI/App.
		if event.is_action_pressed(&"menu_pause") and not event.is_echo():
			_set_active(false)
		get_viewport().set_input_as_handled()


func _pause_pressed(slot: int) -> void:
	if slot == 0 and _active:
		_set_active(false)


func _device_lost(slot: int) -> void:
	if slot == 0 and _active:
		lesson.feedback = "Controller disconnected. Reconnect or use the keyboard, then Resume."
		_set_active(false)


func _input_kind_changed(_pad: bool) -> void:
	_refresh_prompts()


func _device_changed(_slot: int, _device_info: Dictionary) -> void:
	_refresh_prompts()


func _primary_action() -> void:
	if lesson == null:
		return
	if lesson.complete:
		if chapter < 15:
			_select_chapter(chapter + 1)
		else:
			_exit()
	elif lesson.needs_retry():
		_retry_chapter()
	else:
		_set_active(not _active)


func _retry_chapter() -> void:
	# Recreate the view too, so result cinematics and input/smoothing history reset.
	_select_chapter(chapter)
	_set_active(true)


func _watch_demo() -> void:
	_select_chapter(chapter)
	lesson.retry(true)
	_set_active(true)


func _complete_lesson(index: int) -> void:
	if lesson == null or index != chapter or not lesson.complete or lesson.demonstrating:
		return
	_pending[Book.chapter(index).id] = true
	_save_pending()
	_set_active(false)


func _save_pending() -> void:
	for id: String in _pending.keys():
		var receipt := _ledger.record(Save, id)
		if not receipt.ok:
			_reward_note = "Progress not saved. Retry save to keep this completion and reward."
			break
		_pending.erase(id)
		if int(receipt.get("reward", 0)) > 0:
			_reward_note = "Tutorial complete! +%d golden coins — one-time reward." % int(receipt.reward)
		elif _pending.is_empty():
			_reward_note = "Progress saved. Replay any chapter whenever you like."
	_refresh()


func _refresh_prompts() -> void:
	if not is_instance_valid(_chips):
		return
	for child in _chips.get_children():
		_chips.remove_child(child)
		child.queue_free()
	_chip_nodes.clear()
	var actions: Array = Book.chapter(chapter).actions.duplicate()
	if chapter == 11:
		actions.append("discard")
	for action: String in actions:
		var label := T.label("%s:  %s" % [action.capitalize(), Book.binding(Controls, action)], &"small")
		var panel := PanelContainer.new()
		panel.add_theme_stylebox_override(&"panel", T.outlined(T.INK_3, T.LINE, 1, 10, 5))
		panel.add_child(label)
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_chips.add_child(panel)
		_chip_nodes[action] = panel
	var assigned: Dictionary = Controls.assigned(0)
	if Controls.touch != null and not Controls.touch.pad_active:
		assigned.name = "Touch • Push the stick to its rim to sprint"
	_device.text = "%s  •  %s: Pause / chapters  •  Practice loan: Kyle (no unlock or equipment changes)" % [str(assigned.get("name", "Keyboard")), Book.binding(Controls, "pause")]
	_refresh()


func _refresh() -> void:
	if lesson == null or not is_instance_valid(_title):
		return
	var done := _ledger.completed(Save.profile)
	var rewarded: bool = Save.profile.get("tutorial", {}).get("rewarded", false) == true
	_progress.text = "%d / 16 saved  •  %s" % [done.size(), "One-time reward collected" if rewarded else "Complete all chapters: +%d coins" % Book.reward()]
	for i in _chapter_buttons.size():
		var entry := Book.chapter(i)
		_chapter_buttons[i].text = "%02d  %s%s" % [i + 1, entry.title, "  ·  done" if done.has(str(entry.id)) else ""]
		_chapter_buttons[i].add_theme_color_override(&"font_color", T.PAPER if i == chapter else T.PAPER_DIM)
		_chapter_buttons[i].add_theme_stylebox_override(&"normal", T.flat(T.RED_DEEP if i == chapter else T.INK_2, 12, 6))
	_title.text = "%02d  %s" % [chapter + 1, Book.chapter(chapter).title]
	_state.text = "DEMONSTRATION" if lesson.demonstrating else ("COMPLETE" if lesson.complete else ("YOUR TURN" if _active else "PAUSED"))
	_objective.text = Book.prompt(lesson.objective(), Controls)
	_tip.text = str(Book.chapter(chapter).tip)
	var checks := PackedStringArray()
	var names: Array = Book.chapter(chapter).checks
	for i in names.size():
		checks.append("%d. %s%s" % [i + 1, names[i], " – done" if i < lesson.step else ""])
	_checks.text = "    ".join(checks)
	_stats.visible = chapter == 14
	if _stats.visible:
		var ratings: Dictionary = Content.character("kyle").get("stats", {})
		var items := PackedStringArray()
		for key: String in ["speed", "power", "jump", "agility", "weight", "defense", "attack_speed", "recovery", "knockback", "stamina", "reach"]:
			items.append("%s %d/6" % [key.replace("_", " ").capitalize(), int(ratings.get(key, 0))])
		_stats.text = "  •  ".join(items)
	_feedback.text = _reward_note if _reward_note != "" else lesson.feedback
	_feedback.add_theme_color_override(&"font_color", T.GOLD if _reward_note.begins_with("Tutorial complete!") else T.PAPER_DIM)
	_primary.text = ("Finish tutorial" if chapter == 15 else "Next chapter") if lesson.complete else ("Retry practice" if lesson.needs_retry() else ("Pause / chapters" if _active else ("Start chapter" if lesson.ticks == 0 else "Resume")))
	_save_retry.visible = not _pending.is_empty()


func _process(delta: float) -> void:
	if lesson == null or lesson.sim == null:
		return
	_tick_ui += delta
	if _tick_ui < 0.08:
		return
	_tick_ui = 0.0
	var parts := PackedStringArray(["YOU  %.1f%%  •  %d stock%s" % [lesson.value(0, C.F.DAMAGE) / 10.0, lesson.value(0, C.F.STOCKS), "" if lesson.value(0, C.F.STOCKS) == 1 else "s"],
		"DUMMY" if chapter != 15 else "CPU"])
	parts[1] += "  %.1f%%" % (lesson.value(1, C.F.DAMAGE) / 10.0)
	parts.append("Stamina %d%%" % roundi(lesson.value(0, C.F.STAMINA) / 10.0))
	if chapter in [11, 12, 15] and lesson.value(0, C.F.WEAPON) > 0:
		parts.append("Weapon %.1fs / %.0fs" % [lesson.value(0, C.F.DURABILITY) / 60.0, lesson.value(0, C.F.DURABILITY_MAX) / 60.0])
	if chapter in [13, 15]:
		parts.append("Ultimate %d%%" % roundi(lesson.value(0, C.F.ULT_METER) / 10.0))
	if chapter == 15:
		var phase: int = lesson.sim.S[C.H.PHASE]
		parts.append("%ds" % ceili(lesson.sim.S[C.H.TIME_LEFT] / 60.0) if phase == C.Ph.FIGHT else ("Ready..." if phase == C.Ph.COUNTDOWN else "Match finished"))
	_metrics.text = "    |    ".join(parts)
	for action: String in _chip_nodes:
		var pressed: bool = int(lesson.input_bits) & int(ACTION_BITS.get(action, C.IN_WEAPON if action == "discard" else 0)) != 0
		(_chip_nodes[action] as PanelContainer).add_theme_stylebox_override(&"panel", T.outlined(T.RED_DEEP if pressed else T.INK_3, T.PAPER_DIM if pressed else T.LINE, 1, 10, 5))


func _exit() -> void:
	_set_active(false)
	if not _pending.is_empty():
		if not await App.confirm("Progress is not saved", "Retry save keeps your completed lessons and reward. Leave anyway?", "Leave", "Stay"):
			return
	App.goto(&"menu")
