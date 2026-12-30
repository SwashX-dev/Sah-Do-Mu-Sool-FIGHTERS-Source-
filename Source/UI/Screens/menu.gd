extends "res://UI/widgets/screen.gd"
## Primary categories preview their choices on focus. Confirm or move right to enter a list.

const Lockup := preload("res://UI/widgets/title_lockup.gd")
const Art := preload("res://UI/widgets/character_art.gd")
const UpdatePrompt := preload("res://UI/widgets/update_prompt.gd")
const Daily := preload("res://Scripts/story/daily.gd")
const Story := preload("res://Scripts/story/story_progress.gd")
const Rules := preload("res://Scripts/meta/match_rules.gd")
const Profile := preload("res://UI/widgets/menu_profile.gd")
const Choice := preload("res://UI/widgets/menu_choice.gd")
const Dialogs := preload("res://UI/widgets/menu_dialogs.gd")
const Community := preload("res://UI/widgets/community_link.gd")

# Each entry has a caption, a description and a route with optional screen arguments.
const SECTIONS := ["Play", "Story", "Fighters", "Competition", "Shop", "Social", "Settings"]
const DESCRIPTIONS := [
	"Jump into a fight, set up a room or sharpen your skills.",
	"Follow your fighter through the campaign, alone or with a friend.",
	"Choose a fighter, build a new one or fine-tune your equipment.",
	"Test yourself against the Grandmaster or survive endless waves.",
	"Preview equipment, spend golden coins and open character crates.",
	"Find friends, check invitations and meet other players.",
	"Adjust the game, manage your profile and read release notes.",
]
const ROUTES := [
	[
		["Quick Play", "Fight a CPU with your equipped fighter in the O'Fallon dojo.", &"quick"],
		["Online Multiplayer", "Play in a private room with up to six players.", &"online"],
		["Create Room", "Host an online match and share a room code.", &"online", {"pane":"create"}],
		["Join Room", "Enter a friend's six-character room code.", &"online", {"pane":"join"}],
		["Local Multiplayer", "Play against someone on this computer.", &"select", {"mode":"local", "slots":2}],
		["Single Player", "Choose your fighter, CPU opponent, difficulty and arena.", &"select", {"mode":"solo", "slots":1}],
		["Custom Match", "Set teams, CPUs and rules for up to six fighters.", &"battle", {"mode":"local"}],
		["Training", "Practice against a dummy with your own rules.", &"training"],
		["Tutorial", "Learn the controls through playable lessons.", &"tutorial"],
		["Minigames", "Play four arena games locally or in a private room.", &"minigames"],
	],
	[
		["Continue Story", "Return to your next mission or replay a favorite.", &"story"],
		["Chapter Selection", "Browse the chapters and choose a mission.", &"chapters"],
		["Cooperative Story", "Tackle missions with an online partner.", &"story_coop"],
		["Dojo Hub", "Meet a training partner or take on a side challenge.", &"dojo_hub"],
		["Story Rewards", "Inspect chapter rewards and their unlock conditions.", &"achievements", {"id":"chapter_7"}],
		["Story Recap", "Revisit conversations from missions you have cleared.", &"recap"],
	],
	[
		["Character Collection", "View and equip the fighters and rarities you own.", &"collection"],
		["Custom Characters", "Open your saved fighters and edit their builds.", &"creator"],
		["Create Character", "Start a new fighter with a custom or existing base.", &"creator", {"create":true}],
		["Outfits", "Try on uniforms and equip the ones you own.", &"shop", {"category":"outfit", "filter":"owned"}],
		["Weapons", "Choose a weapon from your collection.", &"shop", {"category":"weapon", "filter":"owned"}],
		["Loadouts", "Save or apply three equipment sets per fighter.", &"shop", {"loadouts":true}],
		["Mastery", "Follow fighter milestones and unlock rewards.", &"mastery"],
		["Statistics", "Compare your results across fighters and modes.", &"stats"],
	],
	[
		["Grandmaster Trials", "Face Master George alone or with a partner.", &"boss"],
		["Endless Dojo", "Survive waves of opponents and build up temporary upgrades.", &"endless"],
		["Competitive Match", "Balanced fighters with no weapons or stat bonuses.", &"competitive"],
		["Tournament Rules", "Three stocks, eight minutes and no ultimates.", &"tournament"],
		["Challenge Records", "Check your best Grandmaster Trials and Endless Dojo runs.", &"records"],
		["Achievements", "Track milestones and preview exclusive rewards.", &"achievements"],
	],
	[
		["Featured Items", "See a selection of outfits, weapons and accessories.", &"featured"],
		["Outfits", "Preview uniforms on your fighters.", &"shop", {"category":"outfit"}],
		["Weapons", "Browse weapons and compare their reach and durability.", &"shop", {"category":"weapon"}],
		["Weapon Skins", "Find a new finish for your weapon.", &"shop", {"category":"skin"}],
		["Character Crates", "Spend golden coins on characters and rarities.", &"crates"],
		["Tokens", "Browse the token catalog.", &"shop", {"category":"token"}],
		["Accessories", "Browse accessories for your fighters.", &"shop", {"category":"accessory"}],
		["Promotional Codes", "Enter a code to claim a reward.", &"redeem"],
		["The Velvet Lounge", "Play blackjack, roulette or high card alone or with friends.", &"lounge"],
	],
	[
		["Friends", "Find friends by code or check who is online.", &"friends", {"tab":"friends"}],
		["Friend Requests", "Review requests you have received or sent.", &"friends", {"tab":"requests"}],
		["Recent Players", "Find people you recently played with.", &"friends", {"tab":"recent"}],
		["Invitations", "Review invitations before joining a room.", &"friends", {"tab":"invites"}],
		["Global Chat & Online Players", "Join global chat to see connected players or talk to your room.", &"social", {"channel":"global"}],
		["Voice Chat", "Set up optional voice chat for private rooms.", &"voice"],
		["Gift Gold", "Send golden coins or view your gift history.", &"gifts"],
		["Player Profile", "Showcase your fighter, badges and records.", &"profile"],
		["Official Discord", "Open the official community invitation in your browser.", &"discord"],
	],
	[
		["Gameplay", "Adjust movement, sprinting, jumping and vibration.", &"settings", {"tab":"controls", "gameplay":true}],
		["Graphics", "Choose your display mode, resolution and visual effects.", &"settings", {"tab":"video"}],
		["Audio", "Balance music, sound effects and overall volume.", &"settings", {"tab":"audio"}],
		["Controls", "Remap keyboard and controller buttons.", &"settings", {"tab":"buttons"}],
		["Controller Configuration", "Test a controller and manage its saved profile.", &"settings", {"tab":"controls"}],
		["Accessibility", "Adjust text size, colors, motion and input assists.", &"settings", {"tab":"accessibility"}],
		["Networking", "Configure input delay for online matches.", &"settings", {"tab":"online"}],
		["Privacy", "Choose what friends see and manage social preferences.", &"friends", {"tab":"privacy"}],
		["Account & Updates", "Change your username, check for updates or read the credits.", &"settings", {"tab":"game"}],
		["Patch Notes", "Read the changes in each release.", &"patch_notes"],
		["Exit Game", "Close the game.", &"exit"],
	],
]
const SHORTCUTS := [
	["Friends", "See who is online and invite friends.", &"friends", {"tab":"friends"}],
	["Invitations", "Review pending invitations.", &"friends", {"tab":"invites"}],
	["Daily Reward", "Collect 1,000 golden coins once per day. Resets at midnight UTC.", &"daily"],
	["Settings", "Open settings for video, audio, controls and more.", &"settings", {"tab":"video"}],
	["Main Menu", "Return to the Play category.", &"home"],
]

static var _page := 0
static var _selected := [0, 0, 0, 0, 0, 0, 0]
static var _in_list := false
var _categories: Array[Choice] = []
var _panels: Array[Control] = []
var _groups: Array[Array] = []
var _shortcuts: Array[Choice] = []
var _top: Array[Button] = []
var _links: Array[Button] = []
var _hint: Label
var _swipe: Label
var _profile: Profile
var _stage: Control
var _art: Art
var _update: Button
var _transition: Tween
var _day := -1
var _friends: Node
var _return: Choice
var _nav: Control
var _quick: HBoxContainer
var _footer: HBoxContainer
var _sub_x := 0.0
var _prompt_mode := ""


func _ready() -> void:
	bg = &"menu"
	_stage = Control.new()
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage.offset_right = -44
	_stage.offset_top = 142
	_stage.offset_bottom = -210
	add_child(_stage)
	_art = Art.new()
	T.full(_art)
	_stage.add_child(_art)
	_build_top()
	_build_navigation()
	_build_shortcuts()
	_build_footer()
	_friends = get_node_or_null("/root/Friends")
	if _friends:
		_friends.connect(&"changed", _refresh_social)
	Save.profile_changed.connect(_refresh)
	Updater.state_changed.connect(_refresh_update)
	resized.connect(_layout)
	_layout()
	_show_page(_page, false)
	_return = _groups[_page][_selected[_page]] if _in_list else _categories[_page]


func _build_top() -> void:
	var bar := T.hbox(24)
	bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	bar.offset_left = T.MARGIN_X
	bar.offset_right = -T.MARGIN_X
	bar.offset_top = 26
	bar.offset_bottom = 138
	add_child(bar)
	var lock := Lockup.make(100)
	lock.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_child(lock)
	bar.add_child(T.grow())
	var event := preload("res://UI/Screens/events_link.gd").make(true)
	_update = Btn.make("", &"primary", UpdatePrompt.open)
	_update.add_theme_font_size_override(&"font_size", 27)
	_update.hide()
	_profile = Profile.new()
	_top = [event, _update, _profile]
	for b: Control in [event, _update, Coins.make(), _profile]:
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.add_child(b)
	event.focus_entered.connect(_describe.bind("Check the OG Founders event and its rewards."))
	_update.focus_entered.connect(_describe.bind("Review the latest game update."))
	_profile.focus_entered.connect(_describe.bind("View your fighter, badges and records."))


func _build_navigation() -> void:
	_nav = Control.new()
	_nav.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	_nav.offset_left = T.MARGIN_X - 20
	_nav.offset_top = 174
	_nav.offset_bottom = -306
	_nav.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_nav)
	_nav.draw.connect(_draw_nav)
	var rail := T.vbox(2)
	rail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_nav.add_child(rail)
	for i in SECTIONS.size():
		var category := Choice.new()
		category.configure(SECTIONS[i], DESCRIPTIONS[i], Choice.Kind.CATEGORY, _open_page.bind(i))
		category.size_flags_vertical = Control.SIZE_EXPAND_FILL
		category.focus_entered.connect(_focus_category.bind(i))
		rail.add_child(category)
		_categories.append(category)
		var panel := T.vbox(0)
		var page: Control = T.scroll(panel) if T.mobile else panel
		_nav.add_child(page)
		_panels.append(page)
		_groups.append([])
		for j in ROUTES[i].size():
			var row := _choice(ROUTES[i][j], Choice.Kind.DESTINATION)
			row.focus_entered.connect(_focus_row.bind(i, j))
			_groups[i].append(row)
			panel.add_child(row)
	_hint = T.label("", &"label", T.PAPER)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_hint.offset_left = T.MARGIN_X + 22
	_hint.offset_top = -298
	_hint.offset_bottom = -208
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hint.add_theme_font_size_override(&"font_size", clampi(T.fs(&"body"), 24, 30))
	add_child(_hint)
	if T.mobile:
		_swipe = T.label("Swipe to browse", &"label", T.PAPER_DIM)
		_swipe.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
		_swipe.offset_top = -276
		_swipe.offset_bottom = -208
		_swipe.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_swipe.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_swipe.add_theme_font_size_override(&"font_size", 25)
		_swipe.add_theme_color_override(&"font_outline_color", T.INK)
		_swipe.add_theme_constant_override(&"outline_size", 6)
		add_child(_swipe)


func _build_shortcuts() -> void:
	var band := ColorRect.new()
	band.color = Color(T.INK_2, 0.95)
	band.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	band.offset_top = -202
	band.offset_bottom = -104
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	band.draw.connect(func() -> void:
		band.draw_line(Vector2.ZERO, Vector2(band.size.x, 0), T.LINE, 2)
		T.draw_stitch(band, Vector2(0, 7), Vector2(band.size.x, 7), T.LINE))
	add_child(band)
	_quick = T.hbox(0)
	T.full(_quick)
	_quick.offset_left = T.MARGIN_X
	_quick.offset_right = -T.MARGIN_X
	_quick.offset_top = 8
	_quick.offset_bottom = -8
	band.add_child(_quick)
	var label := T.label("QUICK ACCESS", &"button", T.PAPER_DIM)
	label.add_theme_font_size_override(&"font_size", mini(32, T.scaled(27)))
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.custom_minimum_size.x = 204
	_quick.add_child(label)
	for i in SHORTCUTS.size():
		var b := _choice(SHORTCUTS[i], Choice.Kind.SHORTCUT)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.size_flags_stretch_ratio = [1.0, 1.1, 1.2, 0.95, 1.05][i]
		b.focus_entered.connect(_describe.bind(b.hint))
		_quick.add_child(b)
		_shortcuts.append(b)


func _build_footer() -> void:
	# The floor catches bright moonlight beneath the version and device prompts.
	var shade := ColorRect.new()
	shade.color = Color(T.INK, 0.82)
	shade.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	shade.offset_top = -104
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	_footer = T.hbox(16)
	_footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_footer.offset_left = T.MARGIN_X
	_footer.offset_right = -T.MARGIN_X
	_footer.offset_top = -96
	_footer.offset_bottom = -12
	add_child(_footer)
	prompts = Prompts.new()
	prompts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_footer.add_child(prompts)
	_footer.add_child(T.grow())
	var patch := Btn.make("v%s   /   Patch Notes" % Content.game_version(), &"ghost", App.goto.bind(&"patch_notes"))
	var community := Community.make(true)
	_links = [patch, community]
	for b: Button in _links:
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_footer.add_child(b)
		b.add_theme_font_size_override(&"font_size", mini(31, T.scaled(26)))
	patch.focus_entered.connect(_describe.bind("Read the changes in each release."))
	community.focus_entered.connect(_describe.bind("Open the official Discord invitation in your browser."))


func _choice(row: Array, kind: Choice.Kind) -> Choice:
	var b := Choice.new()
	if OS.has_feature("web") and row[2] == &"exit":
		b.configure("Title Screen", "Return to the title screen.", kind, App.goto.bind(&"title"))
		return b
	var description: String = row[1]
	if T.mobile and row[0] == "Local Multiplayer":
		description = "Play on one device with a second controller or keyboard."
	if T.mobile and row[0] == "Graphics":
		description = "Adjust frame rate, particles and other visual effects."
	b.configure(row[0], description, kind, _activate.bind(row))
	return b


func _layout() -> void:
	# The project's expand mode adds horizontal or vertical space to the 1920×1080 canvas.
	var width := clampf(size.x * 0.545, 1046, 1270)
	if T.mobile:
		width = clampf(size.x * 0.61, 1170, 1450)
		_nav.offset_top = 148
		_nav.offset_bottom = -278
		_hint.offset_top = -278
		_hint.offset_bottom = -202
	_nav.offset_right = _nav.offset_left + width
	_stage.offset_left = _nav.offset_right + 18
	var h := size.y - (426 if T.mobile else 480)
	_sub_x = floorf(width * 0.45)
	var rail := _categories[0].get_parent() as Control
	rail.size = Vector2(_sub_x - 34, h)
	for i in _panels.size():
		var panel := _panels[i]
		panel.position = Vector2(_sub_x, 0)
		if T.mobile:
			for entry: Choice in _groups[i]:
				entry.custom_minimum_size.y = floorf(h / maxf(6, floorf(h / 104.0)))
			panel.size = Vector2(width - _sub_x, h)
			continue
		var step := minf(h / _groups[i].size(), h / 7.0)
		for entry: Choice in _groups[i]:
			entry.custom_minimum_size.y = floorf(step)
		panel.size = Vector2(width - _sub_x, floorf(step) * _groups[i].size())
	_hint.offset_right = _nav.position.x + width
	if T.mobile:
		_swipe.offset_left = _hint.offset_right - 228
		_swipe.offset_right = _hint.offset_right
		_hint.offset_right -= 228.0
		_swipe.visible = _groups[_page].size() > maxf(6, floorf(h / 104.0))
	_nav.queue_redraw()


func _draw_nav() -> void:
	var box := Rect2(_sub_x - 10, 0, _nav.size.x - _sub_x + 24, _nav.size.y)
	_nav.draw_rect(box, Color(T.INK, 0.78))
	T.draw_double(_nav, box.position, box.position + Vector2(0, box.size.y), Color(T.PAPER_MUTE, 0.47), -7.0)
	# Keep the help line legible across bright floor reflections.
	var help := Rect2(0, _nav.size.y + (0 if T.mobile else 8), _nav.size.x + 14, 76 if T.mobile else 96)
	_nav.draw_rect(help, Color(T.INK, 0.84))
	_nav.draw_rect(Rect2(18, help.get_center().y - 16, 6, 32), T.RED_HOT)


func enter(_args: Dictionary) -> void:
	App.clear_history()
	if OS.has_feature("template") and DisplayServer.get_name() != "headless" and not OS.get_cmdline_user_args().has("--smoke-test"):
		preload("res://UI/Screens/patch_notes.gd").show_if_needed()
	AudioDirector.play_music(&"legacy")
	_refresh()
	_refresh_social()
	_refresh_update(Updater.state)
	_animate_panel()


func _process(_delta: float) -> void:
	if _day != Daily.today():
		_refresh_daily()


func _refresh() -> void:
	var eq := Save.equipped()
	var id := String(eq.get("char", ""))
	_profile.set_player(id, String(eq.get("rarity", "standard")))
	if _art.char_id != id and not _art.show_character(id):
		_art.show_character(id, "bust")
	_refresh_daily()


func _refresh_daily() -> void:
	_day = Daily.today()
	_shortcuts[2].set_note("+1,000" if Daily.available() else "Claimed", T.GOLD if Daily.available() else T.PAPER_DIM)


func _refresh_social() -> void:
	var live := _friends != null and bool(_friends.is_online())
	var online := int(_friends.online_count()) if live else 0
	var invites := int(_friends.invite_count()) if _friends else 0
	var requests := int(_friends.request_count()) if _friends else 0
	_profile.set_presence(live, str(_friends.status()) if _friends else "Offline")
	_shortcuts[0].set_note("%d online" % online if live else "Offline")
	_shortcuts[1].set_note(str(invites), T.GOLD if invites else T.PAPER_DIM)
	_groups[5][1].set_note(str(requests) if requests else "", T.GOLD)
	_groups[5][3].set_note(str(invites) if invites else "", T.GOLD)


func _refresh_update(state: int) -> void:
	var show_update := not OS.has_feature("web") and state in [Updater.S.AVAILABLE, Updater.S.DOWNLOADING, Updater.S.READY]
	if not show_update and _update.has_focus():
		_profile.grab_focus()
	_update.visible = show_update
	_update.text = {Updater.S.DOWNLOADING:"Downloading", Updater.S.READY:"Install update"}.get(state, "Update available")
	_wire_navigation()


func first_focus() -> Control:
	return _categories[_page]


func _focused_kind() -> int:
	var choice := get_viewport().gui_get_focus_owner() as Choice
	return int(choice.kind) if choice else -1


func handle_back() -> bool:
	var kind := _focused_kind()
	if kind == Choice.Kind.CATEGORY:
		return false
	AudioDirector.play_ui(&"back")
	if kind == Choice.Kind.DESTINATION or not _return.is_visible_in_tree():
		_categories[_page].grab_focus()
	else:
		_return.grab_focus()
	return true


func _describe(value: String) -> void:
	_hint.text = value
	var kind := _focused_kind()
	var back := "Title screen" if kind == Choice.Kind.CATEGORY else "Back"
	var quick := "Return" if kind == Choice.Kind.SHORTCUT else "Quick access"
	if _prompt_mode == back + quick:
		return
	_prompt_mode = back + quick
	if T.mobile:
		prompts.set_prompts([[&"ui_cancel", back, App.back]])
		return
	prompts.set_prompts([[&"nav", "Move"], [&"ui_accept", "Select"], [&"menu_tab_prev", "Prev"], [&"menu_tab_next", "Next"],
		[&"menu_extra", quick, _toggle_quick], [&"ui_cancel", back, App.back]])


func _focus_category(index: int) -> void:
	if index != _page:
		_show_page(index)
	_in_list = false
	_return = _categories[index]
	_describe(_return.hint)


func _focus_row(group: int, row: int) -> void:
	_in_list = true
	_selected[group] = row
	_return = _groups[group][row]
	_describe(_return.hint)
	var category := _categories[group]
	category.focus_neighbor_right = category.get_path_to(_return)
	for i in range(1, _shortcuts.size()):
		_shortcuts[i].focus_neighbor_top = _shortcuts[i].get_path_to(_return)


func _open_page(index: int) -> void:
	if index != _page:
		_show_page(index)
	_groups[index][_selected[index]].grab_focus()


func _show_page(index: int, animate := true) -> void:
	_page = index
	if T.mobile:
		_swipe.visible = _groups[index].size() > maxf(6, floorf(_nav.size.y / 104.0))
	for i in SECTIONS.size():
		_categories[i].mark(i == index)
		_panels[i].visible = i == index
	if animate:
		_animate_panel()
	_wire_navigation()


func _animate_panel() -> void:
	if _transition:
		_transition.kill()
	var panel := _panels[_page]
	panel.position.x = _sub_x
	panel.modulate.a = 1.0
	if T.reduced_motion():
		return
	_transition = create_tween().set_parallel().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	_transition.tween_property(panel, "position:x", _sub_x, 0.18).from(_sub_x + 12)
	_transition.tween_property(panel, "modulate:a", 1.0, 0.18).from(0.6)


func _wire_navigation() -> void:
	# Explicit neighbors keep the shorter pages, optional updater and bottom bar connected.
	var top := _top.filter(func(b: Button) -> bool: return b.visible)
	var list := _groups[_page]
	var current: Choice = list[_selected[_page]]
	for i in _categories.size():
		var b := _categories[i]
		_neighbors(b, _categories[i - 1] if i else top[0], _categories[i + 1] if i + 1 < _categories.size() else _shortcuts[0],
			_shortcuts[0], _groups[i][_selected[i]])
	for i in list.size():
		_neighbors(list[i], list[i - 1] if i else top[0], list[i + 1] if i + 1 < list.size() else _shortcuts[0],
			_categories[_page], _shortcuts[0])
	for i in top.size():
		_neighbors(top[i], _links[-1], _categories[_page], top[i - 1], top[(i + 1) % top.size()])
	for i in _shortcuts.size():
		_neighbors(_shortcuts[i], _categories[_page] if i == 0 else current, _links[0], _shortcuts[i - 1], _shortcuts[(i + 1) % _shortcuts.size()])
	for i in _links.size():
		_neighbors(_links[i], _shortcuts[-1], top[0], _links[i - 1], _links[(i + 1) % _links.size()])


func _neighbors(b: Control, up: Control, down: Control, left: Control, right: Control) -> void:
	b.focus_neighbor_top = b.get_path_to(up)
	b.focus_neighbor_bottom = b.get_path_to(down)
	b.focus_neighbor_left = b.get_path_to(left)
	b.focus_neighbor_right = b.get_path_to(right)


func _toggle_quick() -> void:
	if _focused_kind() == Choice.Kind.SHORTCUT:
		_return.grab_focus()
	else:
		_shortcuts[0].grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if App.is_blocked() or event.is_echo() or event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"ui_accept"):
		return
	if event.is_action_pressed(&"menu_extra"):
		_toggle_quick()
	elif event.is_action_pressed(&"menu_tab_prev") or event.is_action_pressed(&"menu_tab_next"):
		var index := posmod(_page + (1 if event.is_action_pressed(&"menu_tab_next") else -1), SECTIONS.size())
		if _focused_kind() == Choice.Kind.DESTINATION:
			_open_page(index)
		else:
			_categories[index].grab_focus()
	else:
		return
	AudioDirector.play_ui(&"move")
	get_viewport().set_input_as_handled()


func _activate(row: Array) -> void:
	if App.is_blocked():
		return
	var route: StringName = row[2]
	match route:
		&"quick":
			App.start_match(_quick_match())
		&"story_coop":
			var mission := Story.next_id()
			if mission.is_empty():
				mission = "c1m01"
			App.goto(&"coop", {"mode":"story", "mission":mission, "id":mission})
		&"chapters": Dialogs.chapters()
		&"recap": Dialogs.recap()
		&"competitive", &"tournament":
			App.goto(&"battle", {"mode":"local", "settings":Rules.preset(route)})
		&"records": Dialogs.records()
		&"featured": Dialogs.featured()
		&"discord": Community._open()
		&"home": _categories[0].grab_focus()
		&"exit":
			if await App.confirm("Exit the game?", "Your progress is saved.", "Exit", "Stay"):
				App.quit_game()
		_: App.goto(route, row[3].duplicate() if row.size() > 3 else {})


func _quick_match() -> Dictionary:
	# The same loadout, difficulty and reward path as Single Player, without changing saved rules.
	var cfg := Rules.preset("standard")
	var difficulty := str(Save.profile.get("last_difficulty", "normal"))
	if difficulty not in Rules.LEVELS:
		difficulty = "normal"
	if Save.owned_characters().size() <= 1:
		difficulty = "easy"
	var eq := Save.equipped()
	var human := Rules.seat_fields(eq.char, eq.rarity, true)
	human.merge({"name":Save.username(), "kind":"human", "local_slot":0, "team":0})
	# Master George may be equipped by a player. Ordinary quick play keeps him out of the CPU pool.
	var cpu := Rules.seat_fields(Rules.random_character(false, cfg), "", false)
	cpu.merge({"name":"CPU", "kind":"cpu", "local_slot":-1, "team":0, "difficulty":difficulty})
	if eq.char == "mastergeorge":
		cfg.no_george = 0
	cfg.mode = "solo"
	cfg.difficulty = difficulty
	cfg.seed = randi() & 0x7fffffff
	cfg.arena = "dojo"
	cfg.players = [human, cpu]
	return cfg
