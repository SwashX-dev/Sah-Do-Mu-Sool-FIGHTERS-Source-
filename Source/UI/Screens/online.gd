extends "res://UI/widgets/screen.gd"
## Online play: create a room, join with a code, or set the rules first and then open the room.

const CodeEntry := preload("res://UI/widgets/code_entry.gd")
const RoomRules := preload("res://UI/Screens/lobby.gd").RoomRules
const Model := preload("res://Scripts/meta/match_rules.gd")
const Cycler := preload("res://UI/widgets/cycler.gd")
const Bar := preload("res://UI/widgets/progress_bar.gd")
const UpdatePrompt := preload("res://UI/widgets/update_prompt.gd")
const Book := preload("res://Scripts/meta/arena_book.gd")

enum Pane { CREATE, JOIN, PRIVATE, BUSY }
const RULES_HEIGHT := 300.0

var _list: VBoxContainer
var _panes: Array[Control] = []
var _pane := Pane.CREATE
var _before_busy := Pane.CREATE
var _code: CodeEntry
var _rules: RoomRules
var _quick: Dictionary = {} ## changes to the default rules for Create Room
var _error: Label
var _busy_text: Label
var _join_btn: Button
var _update_btn: Button
var _return_focus: Control = null


func _ready() -> void:
	bg = &"menu"
	_quick = Book.room_rules(Save)
	header("Play Online")
	var row := T.hbox(72)
	body().add_child(row)
	var left := T.vbox(0)
	left.custom_minimum_size.x = 520
	row.add_child(left)
	_list = T.vbox(0)
	left.add_child(_list)
	_entry("Create Room", Pane.CREATE, func() -> void: _create(_quick))
	_entry("Join Room", Pane.JOIN, func() -> void: _code.grab_focus())
	_entry("Private Match", Pane.PRIVATE, func() -> void: (_rules.get_child(0) as Control).grab_focus())
	_entry("Local Multiplayer", -1, func() -> void: App.goto(&"select", {"mode": "local", "slots": 2}))

	var panel: PanelContainer = Panel2.make(null, &"top", Vector2(52, 48) if T.text_scale() < 1.2 else Vector2(40, 24))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	panel.custom_minimum_size = Vector2(0, 480)
	row.add_child(panel)
	var stack := T.vbox(0)
	panel.add_child(stack)
	_panes = [_build_create(), _build_join(), _build_private(), _build_busy()]
	for p in _panes:
		stack.add_child(p)
	_error = T.paragraph("", 640, &"body", T.PAPER)
	_error.visible = false
	var err_bar := MarginContainer.new()
	err_bar.add_theme_constant_override(&"margin_top", 24)
	err_bar.add_child(_error)
	stack.add_child(err_bar)
	if OS.has_feature("web"):
		_update_btn = Btn.make("Reload and check for updates", &"secondary", func() -> void:
			JavaScriptBridge.eval("location.reload()", true))
	else:
		_update_btn = Btn.make("Check for updates", &"secondary", func() -> void: App.goto(&"settings", {"tab": "game"}))
	_update_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_update_btn.visible = false
	stack.add_child(_update_btn)
	_show(Pane.CREATE)
	footer([[&"nav", "Move"], [&"ui_accept", "Select"], [&"ui_cancel", "Back", App.back]])
	Net.state_changed.connect(_on_state)
	Net.room_error.connect(_on_error)


func _entry(text: String, pane: int, action: Callable) -> void:
	# A tap selects a pane. Only its explicit confirmation button should
	# open a room. Keep immediate activation for controllers.
	var activate := func() -> void:
		if T.mobile and pane >= 0 and not App.using_gamepad():
			_show(pane)
		else:
			action.call()
	var m := MenuItem.make(text, "", activate)
	m.custom_minimum_size.y = 104 if T.mobile else 80
	if pane >= 0:
		m.focus_entered.connect(func() -> void: _show(pane))
	_list.add_child(m)


func _build_create() -> Control:
	var v := T.vbox(20)
	v.add_child(T.label("Create a room", &"h1"))
	var devices := "Android, Windows, Mac or Linux" if T.mobile else "Windows, Mac or Linux"
	v.add_child(T.paragraph("Share your six-character code with up to five friends on %s. You can fill open slots with CPU fighters." % devices, 640))
	# The rules scroll when large text needs more room, so the button below them stays on the screen.
	var rules := T.vbox(12)
	var summary := T.paragraph(RoomRules.room_summary(Net.DEFAULT_SETTINGS.merged(_quick, true)), 640, &"body", T.PAPER_DIM)
	rules.add_child(Cycler.make("No George Mode", Model.GEORGE_MODES, int(Net.DEFAULT_SETTINGS.no_george), func(value: int) -> void:
		_quick.no_george = value
		summary.text = RoomRules.room_summary(Net.DEFAULT_SETTINGS.merged(_quick, true))))
	rules.add_child(summary)
	rules.add_child(T.paragraph("The host can change the rules in the room.", 640, &"small", T.PAPER_MUTE))
	var scroll := T.scroll(rules)
	rules.resized.connect(func() -> void: scroll.custom_minimum_size.y = minf(rules.size.y, RULES_HEIGHT))
	v.add_child(scroll)
	var b := Btn.make("Create room", &"primary", func() -> void: _create(_quick))
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(b)
	return v


func _build_join() -> Control:
	var v := T.vbox(20)
	v.add_child(T.label("Enter the room code", &"h1"))
	v.add_child(T.paragraph("Type the code your friend sent you, or paste it.", 640))
	v.add_child(T.spacer(0, 8))
	_code = CodeEntry.new()
	_code.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_code.completed.connect(_join)
	_code.code_changed.connect(func(_c: String) -> void:
		_join_btn.disabled = not _code.is_complete()
		_error.visible = false)
	v.add_child(_code)
	v.add_child(T.spacer(0, 8))
	var h := T.hbox(20)
	_join_btn = Btn.make("Join", &"primary", func() -> void: _join(_code.code()))
	_join_btn.custom_minimum_size.x = 220
	_join_btn.disabled = true
	h.add_child(_join_btn)
	h.add_child(Btn.make("Paste code", &"secondary", func() -> void:
		_code.set_code(DisplayServer.clipboard_get())
		if _code.is_complete():
			_join_btn.grab_focus()
		else:
			_code.grab_focus()))
	v.add_child(h)
	return v


func _build_private() -> Control:
	var v := T.vbox(12)
	v.add_child(T.label("Private match", &"h1"))
	v.add_child(T.paragraph("Set the rules first, then open the room for up to five friends.", 640))
	_rules = RoomRules.new()
	_rules.load_rules(Book.room_rules(Save))
	v.add_child(_rules)
	v.add_child(T.spacer(0, 8))
	var b := Btn.make("Open room", &"primary", func() -> void: _create(_rules.rules))
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(b)
	return v


func _build_busy() -> Control:
	var v := T.vbox(24)
	_busy_text = T.label("", &"h1")
	v.add_child(_busy_text)
	var bar := Bar.new()
	bar.value = -1.0
	v.add_child(bar)
	v.add_child(T.paragraph("Keep the game open while it connects. You can cancel at any time.", 640, &"small", T.PAPER_MUTE))
	var b := Btn.make("Cancel", &"secondary", _cancel)
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(b)
	return v


func enter(args: Dictionary) -> void:
	# Back must not reopen a room or fighter select after the host closed it.
	if Net.state == Net.S.OFFLINE:
		App.clear_history()
	if args.has("join") and Net.state == Net.S.OFFLINE:
		# The invitation has already been accepted. Use the same version,
		# error and cancellation path as manual room-code entry.
		_show(Pane.JOIN)
		_join(str(args.join))
		return
	if args.get("pane") == "private":
		_show(Pane.PRIVATE)
	elif args.get("pane") == "join":
		_show(Pane.JOIN)
	if args.has("code"):
		_show(Pane.JOIN)
		_code.set_code(String(args["code"]))
	if args.has("error"):
		_on_error(String(args.get("kind", "")), String(args["error"]))
	if Net.state in [Net.S.WAITING, Net.S.LOBBY]:
		App.goto.call_deferred(&"lobby")


func first_focus() -> Control:
	match _pane:
		Pane.JOIN:
			return _code
		Pane.PRIVATE:
			return _list.get_child(2) as Control
		Pane.BUSY:
			return _panes[Pane.BUSY].get_child(-1) as Control
	return _list.get_child(0) as Control


func _show(p: int) -> void:
	_pane = p as Pane
	for i in _panes.size():
		_panes[i].visible = i == p


func _allowed() -> bool:
	if UpdatePrompt.required_for_online():
		UpdatePrompt.open()
		return false
	return true


func _create(settings: Dictionary) -> void:
	if not _allowed():
		return
	_start_busy("Opening a room")
	var eq := Save.equipped()
	Net.create_room({"settings": settings} if not settings.is_empty() else {})
	Net.set_loadout(String(eq.get("char", "")), String(eq.get("rarity", "standard")))


func _join(code: String) -> void:
	if not _allowed():
		return
	_start_busy("Joining room " + code)
	var eq := Save.equipped()
	Net.join_room(code)
	Net.set_loadout(String(eq.get("char", "")), String(eq.get("rarity", "standard")))


func _start_busy(text: String) -> void:
	_error.visible = false
	_update_btn.visible = false
	_busy_text.text = text
	if _pane != Pane.BUSY:
		_before_busy = _pane
		_return_focus = get_viewport().gui_get_focus_owner()
	_show(Pane.BUSY)
	for c: Button in _list.get_children():
		c.disabled = true
		c.focus_mode = Control.FOCUS_NONE
	(_panes[Pane.BUSY].get_child(-1) as Control).grab_focus()


func _end_busy() -> void:
	if _pane != Pane.BUSY:
		return
	for c: Button in _list.get_children():
		c.disabled = false
		c.focus_mode = Control.FOCUS_ALL
	var target := _before_busy
	_show(target)
	if _return_focus != null and is_instance_valid(_return_focus) and _return_focus.is_visible_in_tree():
		_return_focus.grab_focus()
	else:
		first_focus().grab_focus()
	_show(target)


func _cancel() -> void:
	Net.leave_room()
	_end_busy()


func handle_back() -> bool:
	if _pane == Pane.BUSY:
		AudioDirector.play_ui(&"back")
		_cancel()
		return true
	# From a form, back returns to the list first.
	var f := get_viewport().gui_get_focus_owner()
	if not T.mobile and f != null and not _list.is_ancestor_of(f):
		AudioDirector.play_ui(&"back")
		(_list.get_child(1 if _pane == Pane.JOIN else (2 if _pane == Pane.PRIVATE else 0)) as Control).grab_focus()
		return true
	return false


func _on_state(s: int) -> void:
	if s == Net.S.WAITING or s == Net.S.LOBBY:
		if s == Net.S.LOBBY:
			AudioDirector.play_ui(&"room_joined")
		if Net.lobby.get("minigames", false):
			App.goto(&"minigames", {"room": true})
			return
		if Net.lobby.get("lounge", false):
			App.goto(&"lounge", {"room": true})
			return
		if Net.is_host() and _before_busy == Pane.PRIVATE and _rules.get("requested_slots") == 6:
			for i in range(Net.lobby.players.size(), 6):
				Net.add_cpu(Model.random_character(false, Net.lobby.settings), "normal")
		App.goto(&"lobby")
	elif s == Net.S.OFFLINE:
		_end_busy()


func _on_error(kind: String, message: String) -> void:
	_end_busy()
	# Both players need the same version, so the way to an update is right here.
	_update_btn.visible = kind in ["version", "protocol", "content"]
	_error.text = message
	_error.visible = message != ""
	AudioDirector.play_ui(&"error")
