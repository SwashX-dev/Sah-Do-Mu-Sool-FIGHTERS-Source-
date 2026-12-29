extends "res://Scripts/social/friend_network.gd"
## Application adapter. Nothing navigates to a room until a local, deliberate
## join action receives its matching response from the host.
const Btn := preload("res://UI/widgets/button.gd")
const T := preload("res://UI/theme/ui_theme.gd")
const Panel2 := preload("res://UI/widgets/panel.gd")
const UNSAFE := [&"", &"boot", &"title", &"creator", &"story_match", &"endless_run", &"map_vote", &"tutorial"]
var _overlay: Control
var _banner: CanvasLayer
var _banner_id := ""
var _countdown: Label
var _hide_at := 0
var _chat_session := ""
var _chat_card := {}


func chat_card(session: String) -> Dictionary:
	if identity() == "" or not option("enabled") or not option("global") or option("status") == "invisible":
		return {}
	if session != _chat_session:
		_chat_session = session
		_chat_card = Wire.sign_card(_store.key, "global/" + session)
	return _chat_card


func _ready() -> void:
	notice.connect(_toast)
	invitation.connect(_show_banner)
	join_confirmed.connect(_join_room)
	var config: Dictionary = Net.config
	if OS.get_cmdline_user_args().has("--smoke-test"):
		config = {}
	elif DisplayServer.get_name() == "headless" or OS.get_cmdline_args().has("-s") or OS.get_cmdline_args().has("--script"):
		# Test clients only ever contact a deliberately configured loopback relay.
		if not str(config.get("signaling_url", "")).begins_with("ws://127.0.0.1:") or not config.get("mqtt_brokers", []).is_empty():
			config = {}
	start(Save.dir, config)


func _process(delta: float) -> void:
	super(delta)
	# Minigames can switch to active play in the same scene. They do not
	# pass through App's normal match transition that dismisses room dialogs.
	if is_instance_valid(_overlay) and _overlay.is_visible_in_tree() and not _safe():
		_overlay.cancel()
	if _banner:
		if App.is_blocked() or not _safe() or Time.get_ticks_msec() >= _hide_at or remaining(_banner_id) <= 0:
			_hide_banner()
		else:
			_countdown.text = invitation_info(_banner_id)


func _safe() -> bool:
	if App.current == &"minigames" and App.screen != null and App.screen.get("page") == "play":
		return false
	return App.match_view == null and App.current not in UNSAFE and not Net.minigame_playing


func _toast(message: String, error: bool = false) -> void:
	if App.screen != null and (_safe() or error):
		App.toast(message, &"error" if error else &"info")


func _input(e: InputEvent) -> void:
	handle_shortcut(e)


func handle_shortcut(e: InputEvent) -> bool:
	if not _safe() or e.is_echo() or not e.is_pressed():
		return false
	if e is InputEventKey:
		if e.ctrl_pressed or e.meta_pressed or e.alt_pressed or get_viewport().gui_get_focus_owner() is LineEdit:
			return false
		var combo: String = option("keyboard")
		if combo == "Off" or e.shift_pressed != combo.begins_with("Shift"):
			return false
		if e.keycode != (KEY_TAB if combo.ends_with("Tab") else KEY_F6):
			return false
	elif e is InputEventJoypadButton:
		for action in [&"ui_cancel", &"ui_accept", &"ui_up", &"ui_down", &"ui_left", &"ui_right"]:
			if e.is_action_pressed(action):
				return false
		var bindings := {"Right stick":JOY_BUTTON_RIGHT_STICK, "Left stick":JOY_BUTTON_LEFT_STICK, "Back / Select":JOY_BUTTON_BACK}
		if bindings.get(option("pad"), -1) != e.button_index:
			return false
	else:
		return false
	if is_instance_valid(_overlay) and _overlay.is_visible_in_tree():
		_overlay.cancel()
	elif App.is_blocked():
		return false
	elif App.current == &"friends":
		App.back()
	else:
		open_overlay("invites" if invite_count() else "friends")
	get_viewport().set_input_as_handled()
	return true


func open_overlay(tab: String = "friends") -> void:
	if not _safe() or App.is_blocked() or App.current == &"friends":
		return
	_hide_banner()
	_overlay = load("res://UI/Screens/friends.tscn").instantiate()
	_overlay.set("overlay", true)
	App.push_modal(_overlay)
	_overlay.call("enter", {"tab":tab})


func _join_room(code: String) -> void:
	if not _safe() or (App.is_blocked() and not (is_instance_valid(_overlay) and _overlay.is_visible_in_tree())):
		_toast("Return to the menu to join.", true)
		return
	if is_instance_valid(_overlay):
		App.close_modal(_overlay)
	_hide_banner()
	if Net.state != Net.S.OFFLINE:
		Net.leave_room()
	App.clear_history()
	# Online owns the version gate, progress, cancellation and loadout.
	# App strips this single-use argument from navigation history.
	App.goto(&"online", {"join":code})


func choose_join(id: String, public_room: bool = false) -> void:
	if joining() or not _safe():
		return
	_hide_banner()
	# Table exits must settle any committed stakes using the lounge service.
	if App.current == &"lounge":
		_toast("Leave the lounge first, then accept from Invitations.", true)
		return
	if Net.state != Net.S.OFFLINE:
		if not await App.confirm("Switch rooms?", "Leave your current room to join this friend?", "Leave & join", "Stay"):
			return
	var result := join(id, public_room)
	if result != "":
		_toast(result, true)
	else:
		_toast("Checking the room with the host…")


func invitation_info(id: String) -> String:
	if not invites.has(id):
		return ""
	var m: Dictionary = invites[id]
	return "%s    /    %d open    /    %ds" % [MODES[m.mode], m.slots, remaining(id)]


static func portrait(fighter: String, side: float) -> TextureRect:
	var image := TextureRect.new()
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.custom_minimum_size = Vector2(side, side)
	image.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var dir := Content.character_dir(fighter) if Content.character_ids().has(fighter) else Content.character_dir("noel")
	image.texture = T.art(dir.path_join("portraits/icon.webp"))
	return image


func _hide_banner() -> void:
	if _banner:
		_banner.queue_free()
		_banner = null
		_banner_id = ""


func _show_banner(id: String) -> void:
	if not _safe() or App.screen == null or App.is_blocked() or App.current == &"friends":
		if _safe():
			_toast(Policy.display(profile(id).name, true) + " invited you to play.")
		return
	_hide_banner()
	_banner_id = id
	_hide_at = Time.get_ticks_msec() + 11000
	_banner = CanvasLayer.new()
	_banner.layer = 85
	add_child(_banner)
	var col := T.vbox(12)
	var panel := Panel2.make(col, &"full", Vector2(30, 24))
	panel.set("accent", T.GOLD)
	panel.theme = T.theme()
	_banner.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.offset_right = -48
	panel.offset_top = 130
	var row := T.hbox()
	var p := profile(id)
	row.add_child(portrait(p.char, 94))
	var details := T.vbox(4)
	details.add_child(T.label(Policy.display(p.name, true) + " invited you to play", &"h3"))
	_countdown = T.label(invitation_info(id), &"small", T.GOLD)
	details.add_child(_countdown)
	row.add_child(details)
	col.add_child(row)
	var actions := T.hbox(12)
	for b: Button in [Btn.make("Accept", &"primary", choose_join.bind(id)),
			Btn.make("Decline", &"secondary", decline.bind(id)), Btn.make("Later", &"ghost", _hide_banner)]:
		# Never take keyboard focus from the active menu on arrival.
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		actions.add_child(b)
	col.add_child(actions)
	var shortcuts := PackedStringArray()
	for k in ["keyboard", "pad"]:
		if option(k) != "Off":
			shortcuts.append(option(k))
	if not shortcuts.is_empty():
		col.add_child(T.label("   /   ".join(shortcuts) + "    ·    Invitations", &"small", T.PAPER_DIM))
	AudioDirector.play_ui(&"room_joined")
