extends "res://UI/widgets/screen.gd"
## Same view as a main-menu screen or a modal over a live room.
const Field := preload("res://UI/widgets/text_field.gd")
const Dialogs := preload("res://UI/Screens/social_dialogs.gd")
const Policy := preload("res://Scripts/social/chat_policy.gd")
const Proto := preload("res://Networking/protocol.gd")
const ERRORS := {
	"offline": "No other players are connected.",
	"rate": "Slow down a moment before sending again.",
	"long": "Use 240 characters or fewer.",
	"empty": "Type a message first.",
	"private": "Keep addresses, links and passwords out of chat.",
	"changed": "Your team changed again. Message not sent.",
	"no_team": "No teammates are connected. Select Room to chat with everyone.",
	"quick": "Only preset phrases are allowed.",
}

var overlay := false
var _social: Node
var _channel := ""
var _tabs := {}
var _privacy: Button
var _status: Label
var _leave: Button
var _latest: Button
var _empty: VBoxContainer
var _intro: Label
var _detail: Label
var _safety: Label
var _action: Button
var _scroll: ScrollContainer
var _history: VBoxContainer
var _rows := {}
var _people: VBoxContainer
var _people_title: Label
var _people_hint: Label
var _roster := ""
var _composer: VBoxContainer
var _field: LineEdit
var _team: Button
var _quick: Button
var _send: Button
var _count: Label
var _hint: Label
var _team_only := false
var _draft_audience := ""
var _pending := false
var _following := false


func _ready() -> void:
	bg = &"dim"
	_social = get_node(^"/root/Social")
	if overlay:
		var shade := ColorRect.new()
		shade.color = Color(T.INK, 0.96)
		shade.mouse_filter = Control.MOUSE_FILTER_STOP
		add_child(T.full(shade))
	var top := header("Text chat")
	for key: String in ["global", "room"]:
		var tab := Btn.make(key.capitalize(), &"secondary", _select.bind(key))
		tab.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_tabs[key] = tab
		top.add_child(tab)
	_privacy = Btn.make("Privacy", &"ghost", _settings)
	_privacy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_privacy)
	var row := T.hbox(28)
	body(0, 174).add_child(row)
	_build_chat(row)
	_build_roster(row)
	footer([[&"nav", "Move"], [&"ui_accept", "Choose"], [&"ui_cancel", "Back", App.back]])
	_social.connect(&"changed", _schedule_refresh)
	visibility_changed.connect(_watch)


func _build_chat(row: HBoxContainer) -> void:
	var col := T.vbox(16)
	var panel := Panel2.make(col, &"top", Vector2(36, 30))
	panel.set("accent", T.RED)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(panel)
	var bar := T.hbox(16)
	_status = T.label("", &"label", T.GOLD)
	_status.clip_text = true
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	bar.add_child(_status)
	_latest = Btn.make("Latest", &"ghost", _bottom)
	bar.add_child(_latest)
	_leave = Btn.make("Leave chat", &"secondary", _disconnect_chat)
	bar.add_child(_leave)
	col.add_child(bar)
	col.add_child(Belt.make(0))
	_empty = T.vbox(20)
	_empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty.alignment = BoxContainer.ALIGNMENT_CENTER
	_intro = T.paragraph("", 0, &"h1", T.PAPER)
	_empty.add_child(_intro)
	_detail = T.paragraph("", 0, &"body")
	_empty.add_child(_detail)
	_safety = T.paragraph("", 0, &"small", T.PAPER_DIM)
	_empty.add_child(_safety)
	_action = Btn.make("", &"primary", _activate)
	_action.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_empty.add_child(_action)
	col.add_child(_empty)
	_history = T.vbox(12)
	_scroll = T.scroll(_history)
	_scroll.get_v_scroll_bar().value_changed.connect(_scroll_changed)
	col.add_child(_scroll)
	_composer = T.vbox(10)
	var info := T.hbox(10)
	_hint = T.label("", &"small", T.PAPER_DIM)
	_hint.clip_text = true
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(_hint)
	_count = T.label("", &"small", T.PAPER_MUTE)
	info.add_child(_count)
	_composer.add_child(info)
	var compose := T.hbox(12)
	_team = Btn.make("Room", &"secondary", _toggle_team)
	compose.add_child(_team)
	_field = Field.make("Write a message", Proto.TEXT_MAX)
	_field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_field.text_submitted.connect(_submit)
	_field.text_changed.connect(_count_text)
	_field.keep_editing_on_text_submit = true
	compose.add_child(_field)
	_quick = Btn.make("Phrases", &"secondary", _phrases)
	compose.add_child(_quick)
	_send = Btn.make("Send", &"primary", _send_field)
	compose.add_child(_send)
	_composer.add_child(compose)
	col.add_child(_composer)


func _build_roster(row: HBoxContainer) -> void:
	var col := T.vbox(16)
	var panel := Panel2.make(col, &"top", Vector2(30, 30))
	panel.custom_minimum_size.x = 486
	panel.set("accent", T.GOLD_DEEP)
	row.add_child(panel)
	_people_title = T.label("", &"h3")
	col.add_child(_people_title)
	_people = T.vbox(10)
	col.add_child(T.scroll(_people))
	col.add_child(Belt.make(0))
	_people_hint = T.paragraph("", 0, &"small", T.PAPER_DIM)
	col.add_child(_people_hint)
	if not overlay:
		col.add_child(Btn.make("Gift gold", &"secondary", func() -> void: App.goto(&"gifts")))
	col.add_child(preload("res://UI/widgets/community_link.gd").make())


func enter(args: Dictionary) -> void:
	if not overlay:
		AudioDirector.play_music(&"menu")
	_select("room" if args.get("channel") == "room" else "global")


func first_focus() -> Control:
	if _action.is_visible_in_tree():
		return _action
	if _field.is_visible_in_tree() and _field.editable:
		return _field
	if _quick.is_visible_in_tree() and not _quick.disabled:
		return _quick
	return _leave if _leave.is_visible_in_tree() else _privacy


func cancel() -> void:
	if overlay:
		App.close_modal(self)


func leave() -> void:
	_social.watch("")


func _exit_tree() -> void:
	if is_instance_valid(_social):
		_social.watch("")


func _watch() -> void:
	if _channel != "" and is_instance_valid(_social):
		_social.watch(_channel if is_visible_in_tree() else "")


func _select(channel: String) -> void:
	if _channel == channel:
		return
	var focus := _channel != ""
	_channel = channel
	_team_only = false
	_field.clear()
	_roster = ""
	_watch()
	_refresh()
	if focus:
		first_focus().grab_focus()


func _schedule_refresh() -> void:
	if not _pending and _channel != "":
		_pending = true
		_refresh.call_deferred()


func _refresh() -> void:
	_pending = false
	if not is_inside_tree():
		return
	var joined: bool = _social.joined(_channel)
	var visible_text: bool = _social.option("visible")
	var quick_only: bool = _social.option("quick_only")
	var active: bool = _social.can_send(_channel)
	for key: String in _tabs:
		var n: int = _social.unread(key)
		_tabs[key].text = key.capitalize() + ("  •  %d" % n if n > 0 else "")
		var kind := &"primary" if _channel == key else &"secondary"
		if _tabs[key].kind != kind:
			_tabs[key].set_kind(kind)
	_status.text = _social.status(_channel)
	_leave.visible = joined
	var messages: Array = _social.history(_channel)
	_scroll.visible = not messages.is_empty()
	_empty.visible = not _scroll.visible
	_latest.visible = _scroll.visible and not _at_bottom()
	_composer.visible = joined and visible_text
	_field.visible = not quick_only
	_field.editable = active
	_send.visible = not quick_only
	_send.disabled = not active
	_count.visible = not quick_only
	_team.visible = _channel == "room" and (_team_only or Net.can_team_talk())
	_team.text = "Team" if _team_only else "Room"
	_team.set_kind(&"primary" if _team_only else &"secondary")
	_quick.disabled = not active
	_quick.size_flags_horizontal = Control.SIZE_EXPAND_FILL if quick_only else Control.SIZE_FILL
	if quick_only or not joined or not visible_text:
		_field.clear()
	_count_text(_field.text)
	if _team_only:
		_hint.text = "Team only. The room host routes these messages."
	elif _team.visible:
		_hint.text = "Everyone in the room. Select Room to switch to your team."
	elif active:
		_hint.text = "Choose a phrase to send." if quick_only else "Press Enter to send. Keep personal details private."
	else:
		_hint.text = "Waiting for another player to connect."
	_show_intro(joined, visible_text, active)
	_render_messages(messages)
	_render_people(joined)


func _show_intro(joined: bool, visible_text: bool, active: bool) -> void:
	var public := _channel == "global"
	_action.visible = true
	_safety.text = "For younger players, use trusted rooms and turn on preset phrases in Privacy."
	if not visible_text:
		_intro.text = "Messages are hidden"
		_detail.text = "Show messages in Privacy to read and send chat."
		_action.text = "Open privacy"
	elif public and _social.option("rooms_only"):
		_intro.text = "Private rooms only"
		_detail.text = "Global chat is disabled. You can still chat with players in a private lobby."
		_action.text = "Open privacy"
	elif not joined and public:
		_intro.text = "Meet other fighters"
		_detail.text = "Public discovery finds players online now. You can connect directly to eight peers over encrypted links. Each can pass your messages on once. Some networks cannot connect."
		_action.text = "Join global chat"
	elif not joined:
		_intro.text = "Talk to your lobby"
		_detail.text = "Chat with the people in your private room or send a message to teammates. All room messages pass through the host."
		_action.text = "Enable room chat" if Net.in_room() else "Play online"
		_action.visible = Net.in_room() or not overlay
	elif active:
		_intro.text = "Start the conversation"
		_detail.text = "Messages appear here as they arrive. Leaving chat clears this history."
		_safety.text = ""
		_action.visible = false
	else:
		_intro.text = "No other players yet"
		_detail.text = "Only players reachable through discovery and peer connections appear here." if public else "Connected people in your room will appear here. They must enable chat to read messages."
		_safety.text = ""
		_action.visible = false
	_safety.visible = _safety.text != ""


func _render_people(joined: bool) -> void:
	var peers: Array = _social.players(_channel)
	var signature := str([_channel, joined, peers, _social.names("blocked"), _social.names("muted"), _social.option("filter")])
	if signature == _roster:
		return
	_roster = signature
	for child: Node in _people.get_children():
		_people.remove_child(child)
		child.queue_free()
	if not joined and peers.is_empty():
		_people_title.text = "YOUR PROFILE"
		var profile: Dictionary = _social.public_profile()
		_people.add_child(_portrait(profile.char, "bust", 292))
		var username := T.paragraph(_display_name(profile), 0, &"h3", T.GOLD)
		username.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_people.add_child(username)
		var fighter := T.paragraph(str(Content.character(profile.char).get("name", "")), 0, &"body")
		fighter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_people.add_child(fighter)
		_people_hint.text = "Other players see your display name and fighter when you join. Use a nickname."
		return
	_people_title.text = "YOUR PROFILE" if peers.size() == 1 and peers[0].self else "ONLINE   /   %02d" % peers.size()
	for p: Dictionary in peers:
		var row := T.hbox(12)
		row.add_child(_portrait(p.char, "icon", 66))
		var title := _display_name(p)
		var suffix := "You" if p.self else ("Via peer" if p.get("relayed", false) else "")
		if not p.self and _social.is_silenced(p.id):
			suffix = "Blocked" if _social.is_blocked(p.id) else "Muted"
		var b := Btn.make(title, &"ghost", _controls.bind(p))
		b.clip_text = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", T.fs(&"body"))
		b.disabled = p.self
		b.tooltip_text = title
		row.add_child(b)
		if suffix != "":
			var tag := T.label(suffix, &"small", T.GOLD if p.self else T.PAPER_DIM)
			tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			row.add_child(tag)
		_people.add_child(row)
	_people_hint.text = "Choose a name to mute, block or report. Players marked “Via peer” spoke recently through a shared connection." if _channel == "global" else "Choose a name to mute, block or report. F8 opens chat in the lobby."


func _display_name(p: Dictionary) -> String:
	return Policy.display(Policy.safe_name(p.name), _social.option("filter"))


func _portrait(id: String, kind: String, side: float) -> TextureRect:
	var image := TextureRect.new()
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	image.custom_minimum_size = Vector2(side, side)
	image.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var folder := Content.character_dir(id) if Content.character_ids().has(id) else Content.character_dir("noel")
	image.texture = T.art(folder.path_join("portraits/%s.webp" % kind))
	return image


# Keep existing rows in the tree so an update never moves focus or resets an
# older scroll position. A stacked modal can keep an independent message copy.
func _render_messages(messages: Array) -> void:
	var follow := _at_bottom() or _rows.is_empty()
	var keep := {}
	for entry: Dictionary in messages:
		keep[entry.mid] = true
	for id: String in _rows.keys():
		if not keep.has(id):
			var row: Control = _rows[id]
			_history.remove_child(row)
			row.queue_free()
			_rows.erase(id)
	var appended := false
	for entry: Dictionary in messages:
		if not _rows.has(entry.mid):
			var row := _message(entry)
			_rows[entry.mid] = row
			_history.add_child(row)
			appended = true
		else:
			_rows[entry.mid].get_node("Message").text = entry.text
			_rows[entry.mid].get_node("Header/Author").text = _display_name(entry.player)
	if appended and (follow or messages.back().player.self):
		_follow_tail()


func _message(entry: Dictionary) -> Control:
	var col := T.vbox(2)
	var head := T.hbox(12)
	head.name = "Header"
	head.add_child(_portrait(entry.player.char, "icon", 44))
	var author := Button.new()
	author.name = "Author"
	author.text = _display_name(entry.player)
	author.flat = true
	author.alignment = HORIZONTAL_ALIGNMENT_LEFT
	author.add_theme_font_size_override("font_size", T.fs(&"body"))
	author.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	author.add_theme_stylebox_override("hover", T.flat(T.INK_4))
	author.add_theme_stylebox_override("focus", T.outlined(T.INK_4, T.GOLD))
	author.add_theme_stylebox_override("pressed", T.flat(T.RED_DEEP))
	author.add_theme_color_override("font_color", T.GOLD)
	author.focus_mode = Control.FOCUS_NONE if entry.player.self else Control.FOCUS_ALL
	if not entry.player.self:
		author.pressed.connect(_message_controls.bind(entry))
		author.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	head.add_child(author)
	if entry.player.self:
		head.add_child(T.label("YOU", &"small", T.PAPER_DIM))
	if entry.team:
		head.add_child(T.label("TEAM", &"small", T.PLAYER[5]))
	head.add_child(T.grow())
	head.add_child(T.label(entry.at, &"small", T.PAPER_MUTE))
	col.add_child(head)
	var message := T.paragraph(entry.text, 0, &"body", T.PAPER)
	message.name = "Message"
	col.add_child(message)
	return col


func _at_bottom() -> bool:
	var bar := _scroll.get_v_scroll_bar()
	return bar.max_value - bar.page - bar.value < 16


func _scroll_changed(_pos: float) -> void:
	_latest.visible = _scroll.visible and not _at_bottom()


func _follow_tail() -> void:
	if _following:
		return
	_following = true
	await get_tree().process_frame
	await get_tree().process_frame
	_following = false
	_bottom()


func _bottom() -> void:
	_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)
	_latest.visible = false


func _activate() -> void:
	if not _social.option("visible") or (_channel == "global" and _social.option("rooms_only")):
		_settings()
		return
	if _channel == "room" and not Net.in_room():
		if not overlay:
			App.goto(&"online")
		return
	if _channel == "global":
		var notice := "Strangers can see your display name, fighter and public messages. Direct peer connections can reveal your network address to other players. Chat stays connected until you leave or quit."
		if not await App.confirm("Join global chat?", notice, "Join", "Cancel"):
			return
	if not _social.join(_channel):
		App.toast("Chat is unavailable.", &"error")
	_refresh()
	first_focus().grab_focus()


func _disconnect_chat() -> void:
	_social.leave(_channel)
	_team_only = false
	_refresh()
	first_focus().grab_focus()


func _toggle_team() -> void:
	# Never silently change the audience of a message already being written.
	_team_only = not _team_only
	_draft_audience = ""
	_refresh()


func _phrases() -> void:
	var destination := "team" if _team_only else _channel
	var audience := Net.team_audience() if _team_only else ""
	var phrase := await Dialogs.quick(destination)
	if not phrase.is_empty():
		_submit(phrase, false, audience)


func _count_text(words: String) -> void:
	if words.is_empty() or not _team_only:
		_draft_audience = ""
	elif _draft_audience.is_empty():
		_draft_audience = Net.team_audience()
	_count.text = "%d / %d" % [words.length(), Proto.TEXT_MAX]


func _send_field() -> void:
	_submit(_field.text)


func _submit(line: String, clear: bool = true, phrase_audience: String = "") -> void:
	var audience := _draft_audience if clear else phrase_audience
	var error: String = _social.send(_channel, line, _team_only, audience)
	if error == "changed":
		var current := Net.team_audience()
		if not await App.confirm("Team changed", "Send this message to your current teammates?", "Send", "Cancel"):
			return
		if not is_inside_tree() or not _team_only or (clear and line != _field.text):
			return
		error = _social.send(_channel, line, true, current)
	if error != "":
		App.toast(ERRORS.get(error, "Message could not be sent."), &"error")
		return
	if clear:
		_field.clear()
		_count_text("")
		_field.grab_focus()


func _settings() -> void:
	await Dialogs.privacy(_social)
	_refresh()


func _message_controls(entry: Dictionary) -> void:
	# Filtering can be enabled while this row is still visible.
	_controls(entry.player, entry.text)


func _controls(player: Dictionary, excerpt: String = "") -> void:
	await Dialogs.player_menu(_social, _channel, player, excerpt)
	_refresh()
