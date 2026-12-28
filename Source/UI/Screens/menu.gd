extends "res://UI/widgets/screen.gd"
## Main menu: a left-weighted list over the living scene, the equipped character on the right.

const Lockup := preload("res://UI/widgets/title_lockup.gd")
const Badge := preload("res://UI/widgets/player_badge.gd")
const Art := preload("res://UI/widgets/character_art.gd")
const UpdatePrompt := preload("res://UI/widgets/update_prompt.gd")
const Daily := preload("res://Scripts/story/daily.gd")

const Tabs := preload("res://UI/widgets/tabs.gd")
const SECTIONS := ["Play", "Dojo", "Collection", "More"]

# Keep the last destination on each tab for the lifetime of this session.
static var _page := 0
static var _selected := [0, 0, 0, 0]
var _tabs: Tabs
var _groups: Array[Array] = [[], [], [], []]
var _list: VBoxContainer
var _hint: Label
var _badge: Badge
var _art: Art
var _update: Button
var _reward: Button


func _ready() -> void:
	bg = &"menu"
	_art = Art.new()
	_art.anchor_left = 0.5
	_art.anchor_right = 0.98
	_art.anchor_top = 0.04
	_art.anchor_bottom = 0.98
	add_child(_art)

	var lock: Control = Lockup.make(104)
	lock.position = Vector2(T.MARGIN_X, 44)
	add_child(lock)

	_tabs = Tabs.new()
	_tabs.position = Vector2(T.MARGIN_X, 194)
	add_child(_tabs)
	_tabs.setup(SECTIONS, _page)
	_tabs.tab_changed.connect(_show_page)
	_list = T.vbox(6)
	_list.custom_minimum_size.x = 730
	_entry(0, "Story Mode", "Create your fighter and enter the dojo championship.", func() -> void: App.goto(&"story"))
	_entry(0, "Play Online", "Fight with up to six players in a private room.", func() -> void: App.goto(&"online"))
	_entry(0, "Single Player", "Fight the computer on five difficulty levels.", func() -> void: App.goto(&"select", {"mode": "solo", "slots": 1}))
	_entry(0, "Local Multiplayer", "Two players on this computer.", func() -> void: App.goto(&"select", {"mode": "local", "slots": 2}))
	_entry(0, "Custom Match", "Set up teams, CPUs and rules for up to six fighters.", func() -> void: App.goto(&"battle", {"mode": "local"}))
	_entry(0, "Minigames", "Play four arena games locally or in a private room.", func() -> void: App.goto(&"minigames"))
	_entry(1, "Dojo Hall", "Visit the dojo, meet a training partner or practice a drill.", func() -> void: App.goto(&"dojo_hub"))
	_entry(1, "Grandmaster Trial", "Face Master George in a survival, damage or knockout challenge.", func() -> void: App.goto(&"boss"))
	_entry(1, "Mastery", "Follow fighter milestones and unlock rewards.", func() -> void: App.goto(&"mastery"))
	_entry(1, "Tutorial", "Learn the controls through sixteen playable lessons.", func() -> void: App.goto(&"tutorial"))
	_entry(1, "Training", "Practice against a dummy with your own rules.", func() -> void: App.goto(&"training"))
	_entry(1, "Statistics", "Your matches, wins and best results.", func() -> void: App.goto(&"stats"))
	_entry(2, "My Fighters", "View and equip the characters you own.", func() -> void: App.goto(&"collection"))
	_entry(2, "Create Fighter", "Choose an appearance, moveset, ultimate and stats.", func() -> void: App.goto(&"creator"))
	_entry(2, "Player Profile", "Showcase your fighter, badges and records.", func() -> void: App.goto(&"profile"))
	_entry(2, "Achievements", "Track milestones and preview exclusive rewards.", func() -> void: App.goto(&"achievements"))
	_entry(2, "Daily Reward", "Collect 1,000 coins once per day.", func() -> void: App.goto(&"daily"))
	_entry(2, "Open Crates", "Spend coins on characters and rarities.", func() -> void: App.goto(&"crates"))
	_entry(2, "Shop", "Try outfits, weapons and styles. Save three sets per fighter.", func() -> void: App.goto(&"shop"))
	_entry(3, "The Velvet Lounge", "Play blackjack, roulette or high card alone or with friends.", func() -> void: App.goto(&"lounge"))
	_entry(3, "Text Chat", "Join the global channel or talk to your room.", func() -> void: App.goto(&"social"))
	_entry(3, "Voice Chat", "Set up optional voice chat for private rooms.", func() -> void: App.goto(&"voice"))
	_entry(3, "Patch Notes", "Read the changes in each release.", func() -> void: App.goto(&"patch_notes"))
	_entry(3, "Settings", "Video, audio, controls and accessibility.", func() -> void: App.goto(&"settings"))
	_entry(3, "Exit Game", "Close the game.", _exit)
	var sc := T.scroll(_list)
	sc.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	# The brush stroke starts left of the text, so the scroll area does too.
	var pad := MarginContainer.new()
	pad.add_theme_constant_override(&"margin_left", 28)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sc.remove_child(_list)
	pad.add_child(_list)
	sc.add_child(pad)
	sc.offset_left = T.MARGIN_X - 28
	sc.offset_right = T.MARGIN_X + 760
	sc.offset_top = 306
	sc.offset_bottom = -(T.MARGIN_BOTTOM + (110 if T.text_scale() > 1.1 else 64))
	add_child(sc)
	_show_page(_page, false)

	_hint = T.label("", &"body", T.PAPER_DIM)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.offset_left = T.MARGIN_X
	_hint.offset_right = T.MARGIN_X + 1024
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.offset_bottom = -(T.MARGIN_BOTTOM + 10)
	add_child(_hint)

	var top := T.hbox(28)
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	top.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	top.offset_right = -T.MARGIN_X
	top.offset_top = 56
	_update = Btn.make("Update available", &"primary", func() -> void: UpdatePrompt.open())
	_update.visible = false
	top.add_child(preload("res://UI/Screens/events_link.gd").make())
	top.add_child(_update)
	_reward = Btn.make("Claim 1,000", &"secondary", func() -> void: App.goto(&"daily"))
	_reward.tooltip_text = "Daily reward available. Resets at midnight UTC."
	top.add_child(_reward)
	top.add_child(Coins.make())
	add_child(top)

	_badge = Badge.make()
	var plate: PanelContainer = Panel2.make(_badge, &"top", Vector2(16, 14))
	plate.add_theme_stylebox_override(&"panel", _plate_box())
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	plate.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	plate.grow_vertical = Control.GROW_DIRECTION_BEGIN
	plate.offset_right = -T.MARGIN_X
	plate.offset_bottom = -(T.MARGIN_BOTTOM + 14)
	add_child(plate)
	var community := preload("res://UI/widgets/community_link.gd").make()
	community.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	community.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	community.grow_vertical = Control.GROW_DIRECTION_BEGIN
	community.offset_right = -T.MARGIN_X
	community.offset_bottom = -14
	add_child(community)
	footer([[&"nav", "Move"], [&"ui_accept", "Select"], [&"ui_cancel", "Title screen", App.back]])
	Save.profile_changed.connect(_refresh)
	Updater.state_changed.connect(func(_s: int) -> void: _refresh_update())


func _show_page(index: int, focus: bool = true) -> void:
	_page = index
	for group in _groups.size():
		for item: Button in _groups[group]:
			item.visible = group == index
	if focus:
		first_focus().grab_focus()


func _entry(group: int, text: String, hint_text: String, action: Callable) -> void:
	var row := _groups[group].size()
	var big := row == 0
	var m := MenuItem.make(text, hint_text, action, big)
	_groups[group].append(m)
	m.focus_entered.connect(func() -> void:
		_selected[group] = row
		_hint.text = hint_text)
	m.gui_input.connect(func(event: InputEvent) -> void:
		if App.is_blocked() or event.is_echo():
			return
		if event.is_action_pressed(&"ui_left") or event.is_action_pressed(&"ui_right"):
			m.accept_event()
			_tabs.select(_page + (1 if event.is_action_pressed(&"ui_right") else -1)))
	m.set(&"compact", true)
	m.custom_minimum_size.y = 106 if big else 76
	_list.add_child(m)


func _plate_box() -> StyleBoxFlat:
	var s := T.flat(T.INK_2, 16, 14)
	s.content_margin_right = 36
	return s


func enter(_args: Dictionary) -> void:
	App.clear_history()
	if OS.has_feature("template") and DisplayServer.get_name() != "headless" and not OS.get_cmdline_user_args().has("--smoke-test"):
		preload("res://UI/Screens/patch_notes.gd").show_if_needed()
	AudioDirector.play_music(&"legacy")
	_refresh()
	_refresh_update()
	if not T.reduced_motion():
		# The entries settle one after another.
		for i in _groups[_page].size():
			var c := _groups[_page][i] as Control
			c.modulate.a = 0.0
			create_tween().tween_property(c, "modulate:a", 1.0, 0.25).set_delay(0.12 + i * 0.03)


func first_focus() -> Control:
	return _groups[_page][_selected[_page]] as Control


func _refresh() -> void:
	_reward.visible = Daily.available() and not _update.visible
	var eq := Save.equipped()
	var id := String(eq.get("char", ""))
	_badge.show_player(Save.username(), id, String(eq.get("rarity", "standard")))
	if _art.char_id != id:
		_art.show_character(id)


func _refresh_update() -> void:
	_update.visible = Updater.state in [Updater.S.AVAILABLE, Updater.S.DOWNLOADING, Updater.S.READY]
	_reward.visible = Daily.available() and not _update.visible
	_update.text = {Updater.S.DOWNLOADING: "Downloading update", Updater.S.READY: "Install update"}.get(Updater.state, "Update available")


func _exit() -> void:
	if await App.confirm("Exit the game?", "Your progress is saved.", "Exit", "Stay"):
		App.quit_game()
