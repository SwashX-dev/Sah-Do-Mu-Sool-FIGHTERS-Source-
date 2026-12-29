extends "res://UI/widgets/screen.gd"
## Campaign browser and pre-match conversations. Progress belongs to StoryProgress.

const StoryProgress := preload("res://Scripts/story/story_progress.gd")
const Stars := preload("res://UI/widgets/stars.gd")
const Cycler := preload("res://UI/widgets/cycler.gd")
const Catalog := preload("res://Scripts/match/arena_catalog.gd")
const Custom := preload("res://Scripts/story/custom_fighter.gd")
const Setup := preload("res://Scripts/story/story_setup.gd")
const PLATES := "res://Assets/Story/rivals.png"
const PLATE_SHEETS := [PLATES, "res://Assets/Story/road.png", "res://Assets/Story/legacy.png"]
const REEDBANK_PORTRAITS := "res://Assets/Story/reedbank.png"
const CUSTOM_PORTRAIT := "res://Scripts/match/custom_portrait.gd"
const MUSIC := {4: &"friendly_rivalry", 5: &"high_honor", 6: &"instructors_trial",
	7: &"evening_practice", 8: &"high_honor", 9: &"friendly_rivalry", 10: &"high_honor", 11: &"friendly_rivalry", 12: &"instructors_trial"}
const MISSION_TYPES := {
	"duel": "Duel", "sudden": "One-fall match", "hits": "Strike drill", "damage": "Damage target", "survive": "Survival",
	"combo": "Combo drill", "recovery": "Recovery", "weapon": "Weapons match", "unarmed": "Unarmed match", "armed": "Weapon training",
	"team": "Team battle", "ffa": "Free-for-all", "protect": "Protect your partner", "gauntlet": "Gauntlet",
	"traverse": "Agility course", "counter": "Counter drill", "aerial": "Aerial drill", "precision": "Precision drill",
	"launch": "Knockback trial", "technique": "Technique lesson", "evaluation": "Final evaluation",
	"bell": "Capture the Bell", "guard": "Protect the Instructor", "exchange": "Weapon Exchange",
	"rotation": "Rotating Opponents", "limited_jump": "Limited Jump Challenge", "landing": "Precision Landing",
	"demo": "Instructor Demonstration", "riposte": "Counterattack Trial", "team_survival": "Team Survival",
	"tournament": "Sudden Death Tournament", "no_ultimate": "No Ultimate Challenge", "mirror": "Opponent Moveset Challenge",
	"assist": "Partner drill", "squad": "Three against three", "championship": "Best of three",
}

static var _level := "normal"
static var _offered := false ## the fighter creator is suggested once per session
var _chapters: Array[Array] = []
var _books: Array = []
var _tabs: Array[Button] = []
var _rows: Array[Button] = []
var _chapter := 0
var _selected := -1
var _next := ""
var _mission: Dictionary = {}
var _heading: HBoxContainer
var _browser: VBoxContainer
var _list: VBoxContainer
var _scroll: ScrollContainer
var _resume: Button
var _online: Button
var _student_bust: Texture2D
var _chapter_portraits: Texture2D
var _art: Control
var _kind: Label
var _title: Label
var _venue: Label
var _objective: Label
var _bonus: Label
var _reward: Label
var _play: Button
var _read: Button
var _ending: Button
var _trial: Button
var _difficulty: Control
var _conversation: VBoxContainer
var _scene: Control
var _speaker: Label
var _speech: Label
var _counter: Label
var _previous: Button
var _advance: Button
var _line := 0
var _lines: Array = []
var _portrait := ""
var _scenery: Texture2D
var _arena_id := ""
var _epilogue := false
var _answered := false
var _choice_box: VBoxContainer
var _skip: Button
var _aside: Button
var _return_lines: Array = []
var _return_line := 0
var _caption: VBoxContainer
var _plate := -1
var _wipe := 0.0
var _ceremony := 0.0
var _transition: Tween


func _ready() -> void:
	bg = &"dim"


func enter(args: Dictionary) -> void:
	_next = StoryProgress.next_id()
	if ResourceLoader.exists(CUSTOM_PORTRAIT) and not Custom.active().is_empty():
		_student_bust = load(CUSTOM_PORTRAIT).texture(Custom.active())
	var target := str(args.get("id", _next))
	var missions := StoryProgress.missions()
	_books = StoryProgress.chapters()
	if target.is_empty() and not missions.is_empty():
		target = missions[-1].id
	for i in _books.size():
		_chapters.append([])
	var cleared := 0
	var earned := 0
	for m: Dictionary in missions:
		_chapters[int(m.chapter) - 1].append(m)
		var score := StoryProgress.stars(m.id)
		cleared += int(score > 0)
		earned += score
	_heading = header("Story Mode")
	_heading.add_child(T.label("%d / %d cleared" % [cleared, missions.size()], &"small", T.PAPER_DIM))
	_heading.add_child(T.label("%d / %d stars" % [earned, missions.size() * 3], &"label", T.GOLD))
	var creator := Btn.make("My Fighter", &"secondary", func() -> void: App.goto(&"creator"))
	var hub := Btn.make("Dojo Hub", &"secondary", func() -> void: App.goto(&"dojo_hub"))
	for button: Button in [creator, hub]:
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_heading.add_child(button)
	var content := body(0, 166)
	_browser = T.vbox(12)
	content.add_child(_browser)
	_browser_prompts()
	if _chapters.is_empty():
		_browser.add_child(T.label("No story missions available.", &"h3"))
		return
	var chapters := GridContainer.new()
	chapters.columns = 4
	chapters.add_theme_constant_override(&"h_separation", 10)
	chapters.add_theme_constant_override(&"v_separation", 6)
	_browser.add_child(chapters)
	for i in _chapters.size():
		var group := _chapters[i]
		var count := 0
		for m: Dictionary in group:
			count += int(StoryProgress.stars(m.id) > 0)
		var chapter_title := str(_books[i].title)
		var tab := _choice("%02d   %s" % [i + 1, chapter_title.to_upper()], 26, 13, 113)
		tab.resized.connect(_fit_tab.bind(tab))
		tab.name = "Chapter%d" % (i + 1)
		tab.custom_minimum_size.y = 68 if T.mobile else 45
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# The last encounter may depend on a choice. Resolve it before
		# asking for a portrait, just as we do for the fight itself.
		tab.draw.connect(_draw_badge.bind(tab, count, group.size(), i))
		tab.pressed.connect(_open_chapter.bind(i))
		chapters.add_child(tab)
		_tabs.append(tab)
	var columns := T.hbox(26)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_browser.add_child(columns)
	var nav := T.vbox(14)
	nav.custom_minimum_size.x = 610
	columns.add_child(nav)
	_list = T.vbox(3)
	_scroll = T.scroll(_list)
	nav.add_child(_scroll)
	var rating := T.label("3 STARS    /    Clear  •  No stocks lost  •  Bonus", &"small", T.PAPER_DIM)
	rating.add_theme_font_size_override(&"font_size", mini(26, T.scaled(22)))
	nav.add_child(rating)
	var shortcuts := T.hbox(12)
	nav.add_child(shortcuts)
	_resume = Btn.make("Continue Story", &"secondary", _continue_story)
	_resume.visible = not _next.is_empty() and cleared < missions.size()
	_online = Btn.make("Online Co-op", &"secondary", _cooperative)
	for shortcut: Button in [_resume, _online]:
		shortcut.add_theme_font_size_override(&"font_size", mini(30, T.scaled(28)))
		shortcut.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		shortcuts.add_child(shortcut)
	_build_brief(columns)
	_build_conversation()
	if not _find_mission(target) and not _find_mission(_next):
		_open_chapter(0, 0, false)
	if args.get("after") == true and not _mission.is_empty():
		_begin_epilogue(args.get("secret") == true)


func _cooperative() -> void:
	var id := str(_mission.id) if StoryProgress.unlocked(_mission.id) else _next
	App.goto(&"coop", {"mode": "story", "mission": id, "id": id, "difficulty": _level})


func _fit_tab(tab: Button) -> void:
	var px := mini(T.scaled(25), 27)
	var font := tab.get_theme_font(&"font")
	while px > 16 and font.get_string_size(tab.text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > tab.size.x - (152 if T.mobile else 132):
		px -= 1
	tab.add_theme_font_size_override(&"font_size", px)


func _browser_prompts() -> void:
	footer([[&"nav", "Move"], [&"ui_accept", "Select"],
		[&"menu_tab_prev", "Previous chapter", _step_chapter.bind(-1)],
		[&"menu_tab_next", "Next chapter", _step_chapter.bind(1)],
		[&"ui_cancel", "Back", App.back]])


func _choice(caption: String, px: int, left: int, right: int) -> Button:
	var b := Button.new()
	b.text = caption
	b.tooltip_text = caption
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.add_theme_font_override(&"font", T.font(&"display" if px > 24 else &"strong"))
	b.add_theme_font_size_override(&"font_size", mini(T.scaled(px), px + 5))
	for state: StringName in [&"normal", &"hover", &"pressed", &"focus"]:
		var box := T.flat(T.INK_4 if state == &"hover" else T.INK_3, 0, 4)
		if state == &"pressed":
			box.bg_color = T.RED_DEEP
		elif state == &"focus":
			box = T.outlined(Color.TRANSPARENT, T.PAPER, 2)
		box.content_margin_left = left
		box.content_margin_right = right
		b.add_theme_stylebox_override(state, box)
	return b


func _paint_choice(b: Button, active: bool) -> void:
	for state: StringName in [&"normal", &"hover"]:
		var box := b.get_theme_stylebox(state) as StyleBoxFlat
		box.bg_color = T.RED_DEEP if active else (T.INK_3 if state == &"normal" else T.INK_4)
		box.border_color = T.RED_HOT
		box.border_width_left = 6 if active else 0
	b.queue_redraw()


func _draw_badge(b: Button, count: int, total: int, chapter: int) -> void:
	var trial: Dictionary = _chapters[chapter][-1]
	var names: Array = trial.get("opponents", [])
	if chapter == 11 and not trial.get("stages", []).is_empty():
		names = trial.stages[-1].opponents
	var boss := str(names[0]) if not names.is_empty() else ""
	if boss.begins_with("$"):
		boss = StoryProgress.flag(boss.substr(1))
	var full := count == total
	var color := T.GOLD if full else T.PAPER_DIM
	var side := b.size.y - 6
	if T.mobile:
		side = minf(side, 56)
		_draw_bust(b, boss, Rect2(b.size.x - 74 - side, (b.size.y - side) * 0.5, side, side))
	else:
		_draw_bust(b, boss, Rect2(b.size.x - 110, 3, side, side))
	var badge := Rect2(b.size.x - 70, b.size.y * 0.5 - 15, 65, 30)
	b.draw_rect(badge, Color(T.INK, 0.52))
	if full:
		b.draw_rect(badge, color, false, 1.5)
	var caption := "CLEAR" if full else "%d / %d" % [count, total]
	b.draw_string(T.font(&"num"), badge.position + Vector2(0, 22), caption, HORIZONTAL_ALIGNMENT_CENTER, 65, 18, color)
	b.draw_rect(Rect2(0, b.size.y - 4, b.size.x * count / float(total), 4), color)


func _find_mission(id: String) -> bool:
	for i in _chapters.size():
		for j in _chapters[i].size():
			if _chapters[i][j].id == id:
				_open_chapter(i, j, false)
				return true
	return false


func _open_chapter(index: int, row: int = -1, focus: bool = true) -> void:
	_chapter = index
	_selected = -1
	if MUSIC.has(index + 1):
		AudioDirector.play_music(MUSIC[index + 1])
	elif AudioDirector.has_method(&"play_chapter_music"):
		AudioDirector.call(&"play_chapter_music", index + 1)
	else:
		AudioDirector.play_music(&"menu")
	for i in _tabs.size():
		_paint_choice(_tabs[i], i == index)
		_tabs[i].focus_neighbor_bottom = NodePath()
	for old in _rows:
		_list.remove_child(old)
		old.queue_free()
	_rows.clear()
	_scroll.scroll_vertical = 0
	var group := _chapters[index]
	var preferred := 0
	for i in group.size():
		var m: Dictionary = group[i]
		var score := StoryProgress.stars(m.id)
		var available := StoryProgress.unlocked(m.id)
		if m.id == _next:
			preferred = i
		var b := _choice(str(m.title), 22, 64, 104)
		b.name = str(m.id)
		b.custom_minimum_size.y = 84 if T.mobile else 49
		if not available:
			b.add_theme_color_override(&"font_color", T.PAPER_MUTE)
		b.draw.connect(_draw_row.bind(b, i, score, available, StoryProgress.advanced(m.id)))
		b.focus_entered.connect(_select.bind(i))
		b.pressed.connect(_inspect.bind(i))
		_list.add_child(b)
		_rows.append(b)
	_select(preferred if row < 0 else row)
	for i in _rows.size():
		var b := _rows[i]
		b.focus_neighbor_top = b.get_path_to(_rows[i - 1] if i > 0 else _tabs[index])
		if i + 1 < _rows.size():
			b.focus_neighbor_bottom = b.get_path_to(_rows[i + 1])
		else:
			b.focus_neighbor_bottom = b.get_path_to(_resume if _resume.visible else _online)
		b.focus_neighbor_right = b.get_path_to(_difficulty)
	_online.focus_neighbor_top = _online.get_path_to(_rows[-1])
	if _resume.visible:
		_resume.focus_neighbor_top = _resume.get_path_to(_rows[-1])
	if focus:
		_rows[_selected].grab_focus()
	_reveal_selection.call_deferred()


func _reveal_selection() -> void:
	if is_inside_tree() and _browser.visible and _selected >= 0:
		_scroll.ensure_control_visible(_rows[_selected])


func _draw_row(b: Button, index: int, score: int, available: bool, advanced: bool) -> void:
	var center := b.size.y * 0.5
	var tint := T.PAPER if available else T.PAPER_MUTE
	b.draw_string(T.font(&"num"), Vector2(16, center + 8), "%02d" % (index + 1), HORIZONTAL_ALIGNMENT_CENTER, 34, 22, tint)
	if advanced:
		b.draw_polyline(PackedVector2Array([Vector2(41, center), Vector2(46, center + 5), Vector2(55, center - 6)]), T.GOLD, 3.0, true)
	if not available:
		var at := Vector2(b.size.x - 34, center)
		b.draw_arc(at - Vector2(0, 2), 6, PI, TAU, 14, tint, 2.5, true)
		b.draw_rect(Rect2(at - Vector2(9, 2), Vector2(18, 13)), tint)
		b.draw_circle(at + Vector2(0, 4), 2.2, T.INK_2)
		return
	for i in 3:
		Stars.star(b, Vector2(b.size.x - 76 + i * 25, center), 10, T.GOLD if score > i else Color(T.PAPER, 0.26))


func _inspect(index: int) -> void:
	_select(index)
	if not _play.disabled:
		_play.grab_focus()


func _select(index: int) -> void:
	if index == _selected:
		return
	if _selected >= 0:
		_paint_choice(_rows[_selected], false)
	_selected = index
	_paint_choice(_rows[index], true)
	_mission = StoryProgress.resolved(_chapters[_chapter][index])
	var available := StoryProgress.unlocked(_mission.id)
	var score := StoryProgress.stars(_mission.id)
	var arena := str(_mission.get("arena", "dojo"))
	var opponents := PackedStringArray()
	_portrait = ""
	for opponent in _mission.get("opponents", []):
		var id := str(opponent)
		if _portrait.is_empty():
			_portrait = id
		var fighter: Dictionary = Content.character(id)
		opponents.append(str(fighter.get("name", id.capitalize())))
	_title.text = str(_mission.title).to_upper()
	var kind := str(MISSION_TYPES.get(_mission.kind, str(_mission.kind).capitalize()))
	if index == _rows.size() - 1 and _mission.kind != "championship":
		kind = "Chapter trial"
	elif _mission.get("boss") == true:
		kind = "Boss match"
	_kind.text = "MISSION %02d    /    %s" % [index + 1, kind.to_upper()]
	_venue.text = str(Content.arena(arena).get("name", arena.capitalize()))
	if str(_mission.ally) != "" and Setup.ALLY_KINDS.has(_mission.kind):
		_venue.text += "    /    with " + str(Content.character(_mission.ally).get("name", str(_mission.ally).capitalize()))
		if _mission.has("ally2"):
			_venue.text += " & " + str(Content.character(_mission.ally2).get("name", str(_mission.ally2).capitalize()))
	if not opponents.is_empty():
		_venue.text += "    /    " + ", ".join(opponents)
	_objective.text = str(_mission.objective)
	_bonus.text = str(_mission.get("bonus", ""))
	var reward: Variant = _mission.get("reward", 0)
	var coins := int(reward.get("coins", 0)) if reward is Dictionary else int(reward)
	_reward.text = "%d coins  /  %s" % [coins, "Claimed" if score > 0 else "First clear"]
	if score > 0:
		_reward.text += "  /  Advanced " + ("cleared" if StoryProgress.advanced(_mission.id) else "pending")
	if index == _rows.size() - 1:
		var badge: Dictionary = _books[_chapter].badge
		_reward.text += "  /  Badge: %s" % badge.name
		if _mission.id == "c12m15" and not StoryProgress.beat_the_master(_mission.id):
			if score == 0:
				_reward.text += "  /  Unlocks Full Duel"
		elif StoryProgress.ENDINGS.has(_mission.id):
			_reward.text += "  /  " + ("You beat the master" if StoryProgress.beat_the_master(_mission.id) else "Secret: beat him outright")
	_read.visible = score > 0 and not _mission.get("dialogue", []).is_empty()
	_ending.visible = score > 0 and not _mission.secret_after.is_empty() and StoryProgress.beat_the_master(_mission.id)
	_trial.visible = score > 0 and _mission.id in ["c6m15", "c12m15"]
	_trial.text = "Full Duel" if _mission.id == "c12m15" else "%ds Trial" % Setup.SECRET_SECONDS
	_trial.tooltip_text = "Beat Master George with all abilities and no clock. Your exam rating stays intact." if _mission.id == "c12m15" else "Score three KOs in 150 seconds. Your exam rating stays intact."
	# The final exam has up to four actions in the same space as the usual two.
	for action: Button in [_read, _ending, _trial, _play]:
		if _trial.visible:
			action.add_theme_font_size_override(&"font_size", mini(27 if _ending.visible else 34, T.scaled(32)))
		else:
			action.remove_theme_font_size_override(&"font_size")
	if _trial.visible and not _ending.visible:
		_reward.text += "  /  Beat George in a 3-stock duel" if _mission.id == "c12m15" else "  /  %ds trial: 3 KOs" % Setup.SECRET_SECONDS
	_play.disabled = not available
	_play.text = "Replay Mission" if score > 0 else "Start Mission"
	if not available:
		_play.text = "Clear the previous mission to unlock"
	_play.focus_neighbor_left = _play.get_path_to(_trial if _trial.visible else (_read if _read.visible else _rows[index]))
	_read.focus_neighbor_left = _read.get_path_to(_rows[index])
	_difficulty.focus_neighbor_top = _difficulty.get_path_to(_rows[index])
	_difficulty.focus_neighbor_bottom = _difficulty.get_path_to(_play if available else _rows[index])
	for i in _tabs.size():
		var down: Button = _tabs[i + 4] if i + 4 < _tabs.size() else _rows[index]
		_tabs[i].focus_neighbor_bottom = _tabs[i].get_path_to(down)
	_load_scenery(arena)
	_art.queue_redraw()


func _step_chapter(direction: int) -> void:
	if _chapters.is_empty() or App.is_blocked():
		return
	AudioDirector.play_ui(&"move")
	_open_chapter(posmod(_chapter + direction, _chapters.size()))


func _unhandled_input(event: InputEvent) -> void:
	if App.is_blocked() or event.is_echo() or _browser == null:
		return
	if not _browser.visible:
		if event.is_action_pressed(&"menu_alt") and _skip.visible:
			get_viewport().set_input_as_handled()
			_leave_lines()
		return
	if event.is_action_pressed(&"menu_tab_prev") or event.is_action_pressed(&"menu_tab_next"):
		_step_chapter(-1 if event.is_action_pressed(&"menu_tab_prev") else 1)
		get_viewport().set_input_as_handled()


func first_focus() -> Control:
	if _rows.is_empty():
		return _heading.get_child(-1) as Control
	if _conversation.visible:
		return _choice_box.get_child(0) as Control if _choice_box.visible else _advance
	return _rows[_selected]


func _build_brief(columns: HBoxContainer) -> void:
	var detail := T.vbox(8)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(detail)
	_art = _illustration(false)
	detail.add_child(_art)
	var caption := T.vbox(8)
	caption.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	caption.anchor_right = 0.64
	caption.offset_left = 32
	caption.alignment = BoxContainer.ALIGNMENT_CENTER
	_art.add_child(caption)
	_kind = T.label("", &"small", T.PAPER_DIM)
	caption.add_child(_kind)
	_title = _wrapped(&"h2")
	_title.add_theme_font_size_override(&"font_size", mini(44, T.scaled(42)))
	caption.add_child(_title)
	_venue = _wrapped(&"small", T.PAPER_DIM)
	caption.add_child(_venue)
	var notes := T.vbox(8)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", T.flat(Color(T.INK_2, 0.96), 24, 16))
	panel.add_child(notes)
	detail.add_child(panel)
	_objective = _brief_line(notes, "OBJECTIVE", T.PAPER)
	_bonus = _brief_line(notes, "BONUS", T.PAPER_DIM)
	_reward = _brief_line(notes, "REWARD", T.GOLD)
	_difficulty = Cycler.make("Difficulty", Setup.LEVELS.map(func(id: String) -> Array: return [id, Setup.LEVEL_NAMES[id]]), _level, func(value: Variant) -> void: _level = str(value))
	detail.add_child(_difficulty)
	var actions := T.hbox(14)
	detail.add_child(actions)
	_read = Btn.make("Read Dialogue", &"secondary", _read_dialogue)
	actions.add_child(_read)
	_ending = Btn.make("Secret Ending", &"secondary", _begin_epilogue.bind(true))
	actions.add_child(_ending)
	_trial = Btn.make("%ds Trial" % Setup.SECRET_SECONDS, &"secondary", _launch.bind(true))
	actions.add_child(_trial)
	_play = Btn.make("Start Mission", &"primary", _start)
	_play.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(_play)


func _wrapped(style: StringName, color: Color = T.PAPER) -> Label:
	var label := T.label("", style, color)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _brief_line(notes: VBoxContainer, key: String, color: Color) -> Label:
	var row := T.hbox(14)
	notes.add_child(row)
	var tag := T.label(key, &"button", T.PAPER_MUTE)
	tag.add_theme_font_size_override(&"font_size", T.scaled(22))
	tag.custom_minimum_size.x = T.scaled(125)
	tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(tag)
	var value := _wrapped(&"body", color)
	value.add_theme_font_size_override(&"font_size", mini(29, T.scaled(25)))
	row.add_child(value)
	return value


func _illustration(dialogue: bool) -> Control:
	var canvas := Control.new()
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.clip_contents = true
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.custom_minimum_size.y = 174
	canvas.resized.connect(canvas.queue_redraw)
	canvas.draw.connect(_draw_art.bind(canvas, dialogue))
	return canvas


func _draw_bust(canvas: Control, id: String, rect: Rect2) -> bool:
	if id == "student" and _student_bust:
		canvas.draw_texture_rect(_student_bust, rect, false)
		return true
	if Setup.REEDBANK.has(id):
		var atlas := T.art(REEDBANK_PORTRAITS)
		if not atlas:
			return false
		# The dialogue atlas has no mipmaps. Filter once for the small
		# chapter buttons instead of sampling the full-size faces at 40 px.
		if T.mobile and canvas is Button:
			if not _chapter_portraits:
				var image := atlas.get_image()
				if image and not image.is_empty() and not image.is_compressed():
					image.resize(288, 192, Image.INTERPOLATE_TRILINEAR)
					_chapter_portraits = ImageTexture.create_from_image(image)
				else:
					_chapter_portraits = atlas
			atlas = _chapter_portraits
		var column := ["tae", "mira", "sol"].find(id)
		var smile := canvas == _scene and (_epilogue or _answered or not _return_lines.is_empty())
		var cell := atlas.get_size() / Vector2(3, 2)
		canvas.draw_texture_rect_region(atlas, rect, Rect2(cell * Vector2(column, int(smile)), cell).grow(-3))
		return true
	if id.is_empty():
		return false
	var folder := Content.character_dir(id)
	if folder.is_empty():
		return false
	var portrait := T.art(folder + "/portraits/bust.webp")
	if portrait:
		canvas.draw_texture_rect(portrait, rect, false)
		return true
	return false


func _load_scenery(arena: String) -> void:
	if _arena_id == arena:
		return
	_arena_id = arena
	_scenery = Catalog.thumbnail(Content, arena)
	if _scenery == null:
		_scenery = Catalog.thumbnail(Content, "dojo")


func _draw_art(canvas: Control, dialogue: bool) -> void:
	if _mission.is_empty() or canvas.size.x <= 0 or canvas.size.y <= 0:
		return
	var bounds := Rect2(Vector2.ZERO, canvas.size)
	canvas.draw_rect(bounds, T.INK_3)
	if _scenery:
		var image := _scenery
		var ratio := maxf(canvas.size.x / image.get_width(), canvas.size.y / image.get_height())
		var crop := canvas.size / ratio
		canvas.draw_texture_rect_region(image, bounds, Rect2((image.get_size() - crop) * 0.5, crop))
	# Ink at the caption edge leaves the other half open for the painted arena.
	var dark := Color(T.INK, 0.98)
	var light := Color(T.INK, 0.09)
	var mid := Color(T.INK, 0.79)
	var corner := canvas.size
	var seam := corner.x * (0.45 if dialogue else 0.54)
	canvas.draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(seam, 0),
		Vector2(seam, corner.y), Vector2(0, corner.y)]), PackedColorArray([dark, mid, mid, dark]))
	canvas.draw_polygon(PackedVector2Array([Vector2(seam, 0), Vector2(corner.x, 0),
		corner, Vector2(seam, corner.y)]), PackedColorArray([mid, light, light, mid]))
	if dialogue and _plate >= 0 and _draw_plate(canvas):
		return
	var id := _portrait
	if dialogue and not _lines.is_empty():
		id = "student" if str(_lines[_line].speaker) == "You" and _student_bust else _speaker_id(str(_lines[_line].speaker))
	if not dialogue and _chapter == 9 and _selected >= 12:
		_draw_bracket(canvas)
		return
	var width := minf(corner.x * 0.41, corner.y * (1.0 if Setup.REEDBANK.has(id) else 1.4))
	var pos := Vector2(corner.x - width, maxf(0, corner.y - width))
	if not _draw_bust(canvas, id, Rect2(pos, Vector2.ONE * width)):
		var logo := T.logo()
		if logo:
			var side := minf(corner.y * 0.75, corner.x * 0.3)
			canvas.draw_texture_rect(logo, Rect2(corner * Vector2(0.8, 0.5) - Vector2.ONE * side * 0.5, Vector2.ONE * side), false)
	canvas.draw_rect(Rect2(0, 0, 7, corner.y), T.RED)
	T.draw_double(canvas, Vector2(0, corner.y - 2), Vector2(corner.x, corner.y - 2), T.RED, -6)


## The singles path follows the bracket from the player's quarterfinal.
func _draw_bracket(canvas: Control) -> void:
	var at := Vector2(canvas.size.x - 356, (canvas.size.y - 160) * 0.5)
	var advanced := StoryProgress.stars("c10m14") > 0
	var finished := StoryProgress.stars("c10m15") > 0
	var right := at + Vector2(0, 18)
	var names := ["Natalie", "Owen", "Mira"]
	for i in 3:
		var passed := advanced if i < 2 else finished
		var ink := T.GOLD if passed else T.PAPER_DIM
		var rival := right + Vector2(0, 52 + 10 * i)
		var turn := (right + rival) * 0.5 + Vector2(98, 0)
		for pos: Vector2 in [right, rival]:
			var mine := pos == right
			var title: String = ("You" if i == 0 or advanced else "TBD") if mine else str(names[i])
			var rect := Rect2(pos - Vector2(0, 16), Vector2(86, 32))
			canvas.draw_rect(rect, Color(T.INK, 0.94))
			canvas.draw_rect(rect, T.GOLD if mine and title != "TBD" else ink, false, 1.0)
			canvas.draw_string(T.font(&"strong"), pos + Vector2(0, 7), title, HORIZONTAL_ALIGNMENT_CENTER, 86, 19, T.PAPER)
			canvas.draw_polyline(PackedVector2Array([pos + Vector2(86, 0), Vector2(turn.x, pos.y), turn]), ink, 2.0)
		right = turn + Vector2(13, 0)
		canvas.draw_line(turn, right, ink, 2.0)
	Stars.star(canvas, right, 11, T.GOLD if finished else T.PAPER_MUTE)


## The four panels are separated by hard cuts. Inset the source by two pixels
## to keep linear filtering from sampling a neighboring scene.
func _draw_plate(canvas: Control) -> bool:
	var sheet := T.art(PLATE_SHEETS[int(_plate / 4.0)])
	if not sheet:
		return false
	var cell := sheet.get_size() * 0.5
	var source := Rect2(cell * Vector2(_plate % 2, int(_plate % 4 >= 2)), cell).grow(-2)
	var width := minf(canvas.size.x * 0.55, canvas.size.y * 1.5)
	var area := Rect2(canvas.size.x - width, (canvas.size.y - width / 1.5) * 0.5, width, width / 1.5)
	canvas.draw_rect(Rect2(Vector2.ZERO, canvas.size), Color(T.INK, 0.72))
	canvas.draw_texture_rect_region(sheet, area, source)
	if _plate == 8 and _ceremony > 0.0 and _ceremony < 1.0:
		# Short, deterministic fall over the team photograph. Pause on the
		# unobstructed image when the ribbons settle.
		for i in 38:
			var fall := _ceremony * 1.65 - fmod(i * 0.17, 0.56)
			if fall <= 0.0 or fall >= 1.0:
				continue
			var x := area.position.x + 34 + fmod(i * 133.3, area.size.x - 68) + 21 * sin(i + 6.0 * fall)
			var y := area.position.y + area.size.y * fall
			var color: Color = [T.GOLD, T.RED_HOT, T.PAPER][i % 3]
			color.a = 0.85 * smoothstep(0.0, 0.1, fall) * (1.0 - smoothstep(0.85, 1.0, fall))
			var tilt := Vector2.from_angle(i * 0.88 + 5.0 * fall)
			canvas.draw_line(Vector2(x, y), Vector2(x, y) + tilt * 13.0, color, 2.0 + 4.0 * absf(sin(i + fall * 12)), true)
	if _wipe > 0.0:
		canvas.draw_rect(Rect2(area.end.x - width * _wipe, area.position.y, width * _wipe, area.size.y), T.INK_2)
	canvas.draw_rect(Rect2(area.position.x, area.position.y, 6, area.size.y), T.RED)
	T.draw_double(canvas, Vector2(0, canvas.size.y - 2), Vector2(canvas.size.x, canvas.size.y - 2), T.RED, -6)
	return true


func _show_plate(index: int) -> void:
	if _plate == index:
		return
	_plate = index
	_caption.anchor_right = 0.425 if index >= 0 else 0.56
	if _transition:
		_transition.kill()
	_wipe = 0.0
	_ceremony = 0.0
	if index >= 0 and not T.reduced_motion():
		_transition = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_transition.tween_method(_reveal_plate, 1.0, 0.0, 0.48)
		if index == 8:
			_transition.tween_method(_celebrate, 0.0, 1.0, 4.5).set_trans(Tween.TRANS_LINEAR)


func _celebrate(amount: float) -> void:
	_ceremony = amount
	_scene.queue_redraw()


func _reveal_plate(remaining: float) -> void:
	_wipe = remaining
	_scene.queue_redraw()


func _panel_for_line() -> int:
	if _answered or not _return_lines.is_empty():
		return -1
	if not _epilogue:
		match str(_mission.id):
			"c7m02": return 4 if _line < 3 else -1
			"c8m01": return 3 if _line == 0 else -1
			"c9m01": return 6 if _line == 0 else -1
			"c10m01", "c10m15": return 7 if _line == 0 else -1
			"c12m02": return 10 if _line == 0 else -1
		return -1
	match str(_mission.id):
		"c4m15": return 0 if _line < 3 else 1
		"c5m15": return 2
		"c6m15": return 3 if _line >= _lines.size() - 3 else -1
		"c7m15": return 3 if _line >= _lines.size() - 2 else -1
		"c8m15": return 5
		"c9m15": return 6 if _line < _lines.size() - 1 else 7
		"c10m15": return 8
		"c11m15": return 9
		"c12m15": return 11 if _lines == _mission.secret_after and _line < _lines.size() - 2 else 10
	return -1


func _speaker_id(speaker: String) -> String:
	if speaker.to_lower() == "you":
		return str(Custom.active().get("base", "kaden"))
	for id in Content.character_ids():
		if speaker.nocasecmp_to(id) == 0 or speaker.nocasecmp_to(str(Content.character(id).get("name", ""))) == 0:
			return id
	return speaker.to_lower().replace(" ", "")


func _build_conversation() -> void:
	_conversation = T.vbox(18)
	T.full(_conversation)
	_conversation.offset_left = T.MARGIN_X
	_conversation.offset_right = -T.MARGIN_X
	_conversation.offset_top = 54
	_conversation.offset_bottom = -T.MARGIN_BOTTOM - 24
	_conversation.hide()
	add_child(_conversation)
	_scene = _illustration(true)
	_conversation.add_child(_scene)
	var caption := T.vbox(14)
	_caption = caption
	T.full(caption)
	caption.anchor_right = 0.56
	caption.offset_left = 58
	caption.alignment = BoxContainer.ALIGNMENT_CENTER
	_scene.add_child(caption)
	_counter = _wrapped(&"small", T.PAPER_DIM)
	caption.add_child(_counter)
	_speaker = _wrapped(&"h1")
	caption.add_child(_speaker)
	_speech = _wrapped(&"body")
	_speech.add_theme_font_size_override(&"font_size", T.scaled(32))
	caption.add_child(_speech)
	_choice_box = T.vbox(12)
	_choice_box.hide()
	caption.add_child(_choice_box)
	var actions := T.hbox(20)
	_conversation.add_child(actions)
	actions.add_child(Btn.make("Mission List", &"ghost", App.back))
	_aside = Btn.make("Side Talk", &"secondary", _open_aside)
	actions.add_child(_aside)
	actions.add_child(T.grow())
	_previous = Btn.make("Previous", &"secondary", _show_previous)
	actions.add_child(_previous)
	_skip = Btn.make("Skip to Match", &"secondary", _leave_lines)
	actions.add_child(_skip)
	_advance = Btn.make("Next", &"primary", _show_next)
	_advance.custom_minimum_size.x = 300
	actions.add_child(_advance)


func _continue_story() -> void:
	if _find_mission(StoryProgress.next_id()):
		_start()


func _start() -> void:
	if StoryProgress.stars(_mission.id) > 0:
		_launch()
	else:
		_begin_conversation()


func _read_dialogue() -> void:
	var choice: Dictionary = _mission.get("choice", {})
	if choice.get("when") == "after" and not StoryProgress.answered(str(choice.flag)):
		_begin_epilogue()
	else:
		_begin_conversation()


func _begin_conversation() -> void:
	if not StoryProgress.unlocked(_mission.id):
		return
	_epilogue = false
	_open_lines(_mission.get("dialogue", []))


## What happens after the match, including any choice the mission offers.
func _begin_epilogue(secret := false) -> void:
	_epilogue = true
	_open_lines(_mission.secret_after if secret and not _mission.secret_after.is_empty() else _mission.after)


func _open_aside() -> void:
	_return_lines = _lines
	_return_line = _line
	_open_lines(_mission.aside)


func _return_from_aside() -> void:
	_lines = _return_lines
	_return_lines = []
	_line = _return_line
	_show_line()
	_advance.grab_focus()


func _open_lines(lines: Array) -> void:
	_lines = lines
	if _lines.is_empty():
		_leave_lines()
		return
	_heading.hide()
	_browser.hide()
	_conversation.show()
	_choice_box.hide()
	_speech.show()
	_line = 0
	_show_line()
	_advance.grab_focus()


## The question still open in this conversation. It is asked after the last line and may be changed on a replay.
func _question() -> Dictionary:
	if not _return_lines.is_empty():
		return {}
	var choice: Dictionary = _mission.get("choice", {})
	var here := str(choice.get("when", "")) == ("after" if _epilogue else "before")
	return choice if here and not _answered else {}


func _show_line() -> void:
	var entry: Dictionary = _lines[_line]
	var last := _line == _lines.size() - 1
	var asks := not _question().is_empty()
	var chatting := not _return_lines.is_empty()
	_show_plate(_panel_for_line())
	_aside.visible = not chatting and not _epilogue and not _mission.aside.is_empty() and not asks
	_speaker.text = str(entry.speaker).to_upper()
	_speech.text = str(entry.text)
	_counter.text = "%s    /    %02d OF %02d" % [str(_mission.title).to_upper(), _line + 1, _lines.size()]
	_previous.disabled = _line == 0
	_advance.show()
	_advance.text = "Next"
	if last and not asks:
		_advance.text = "Return" if chatting else ("Continue" if _epilogue else "Start Mission")
	# A choice cannot be skipped by accident.
	_skip.visible = not asks
	_skip.text = "Return" if chatting else ("Skip" if _epilogue else "Skip to Match")
	var keys: Array = [[&"ui_accept", "Select"]]
	if _skip.visible:
		keys.append([&"menu_alt", _skip.text, _leave_lines])
	keys.append([&"ui_cancel", "Mission list", App.back])
	footer(keys)
	_scene.queue_redraw()
	if not T.reduced_motion():
		_speech.modulate.a = 0.35
		create_tween().tween_property(_speech, "modulate:a", 1.0, T.FAST)


func _ask(choice: Dictionary) -> void:
	_show_plate(-1)
	_scene.queue_redraw()
	_aside.hide()
	_speaker.text = str(choice.ask).to_upper()
	_speech.hide()
	_advance.hide()
	_previous.disabled = true
	for old in _choice_box.get_children():
		_choice_box.remove_child(old)
		old.queue_free()
	var picked := StoryProgress.flag(str(choice.flag)) if StoryProgress.answered(str(choice.flag)) else ""
	for option: Dictionary in choice.options:
		if choice.flag == "honor" and not StoryProgress.honor_partners().has(option.value):
			continue
		var b := Btn.make(str(option.label), &"primary" if option.value == picked else &"secondary", _answer.bind(choice, option))
		b.name = "Choice_" + str(option.value)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_choice_box.add_child(b)
	_choice_box.show()
	(_choice_box.get_child(0) as Control).grab_focus()


func _answer(choice: Dictionary, option: Dictionary) -> void:
	if not StoryProgress.set_flag(str(choice.flag), str(option.value)):
		App.toast("Your choice was not saved. Try again.", &"error")
		return
	# The answer can change the bonus and cast on this very mission.
	var current := _selected
	_selected = -1
	_select(current)
	_answered = true
	for tab in _tabs:
		tab.queue_redraw()
	for answer: Dictionary in _mission.choice.options:
		if answer.value == option.value:
			_open_lines(answer.reply)
			break


func _show_previous() -> void:
	_line = maxi(0, _line - 1)
	_show_line()
	if _line == 0:
		_advance.grab_focus()


func _show_next() -> void:
	if _line + 1 < _lines.size():
		_line += 1
		_show_line()
		return
	var choice := _question()
	if choice.is_empty():
		_leave_lines()
	else:
		_ask(choice)


## End of a conversation: into the match, or back to the list with the next mission ready.
func _leave_lines() -> void:
	if not _return_lines.is_empty():
		_return_from_aside()
		return
	if not _epilogue:
		_launch()
		return
	var done := _chapter
	_close_conversation()
	if _selected == _rows.size() - 1 and StoryProgress.chapter_cleared(done + 1):
		App.toast("Chapter complete. Badge earned: %s" % _books[done].badge.name, &"reward")
	if not _find_mission(StoryProgress.next_id()):
		_select(_selected)
	_play.grab_focus()


func _close_conversation() -> void:
	_answered = false
	_return_lines = []
	_show_plate(-1)
	_choice_box.hide()
	_conversation.hide()
	_heading.show()
	_browser.show()
	_browser_prompts()
	_reveal_selection.call_deferred()


func handle_back() -> bool:
	if _conversation == null or not _conversation.visible:
		return false
	if not _return_lines.is_empty():
		_return_from_aside()
		return true
	# A second Back can still return to the list if the profile cannot save.
	if _epilogue and not _choice_box.visible and not _question().is_empty():
		_ask(_question())
		return true
	_close_conversation()
	_play.grab_focus()
	AudioDirector.play_ui(&"back")
	return true


func _launch(secret_trial := false) -> void:
	if App.is_blocked() or not StoryProgress.unlocked(_mission.id):
		return
	# The custom fighter is the protagonist, so offer the creator before the first match without one.
	if not _offered and Custom.active().is_empty():
		_offered = true
		if await App.confirm("Create your student", "Your own fighter is the main character of this story. You can change their look and build at any time without losing progress.", "Create fighter", "Use a loaner uniform"):
			App.goto(&"creator")
			return
	App.goto(&"story_match", {"mission": _mission, "difficulty": _level, "hero": _speaker_id("You"), "secret_trial": secret_trial})
