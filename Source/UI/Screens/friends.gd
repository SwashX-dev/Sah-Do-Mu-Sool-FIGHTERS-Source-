extends "res://UI/widgets/screen.gd"
## Shared menu and in-room overlay. The tab bar, entry field and current
## focus survive presence refreshes. No countdown causes a list rebuild.
const Field := preload("res://UI/widgets/text_field.gd")
const Modal := preload("res://UI/widgets/modal.gd")
const Wire := preload("res://Scripts/social/friend_wire.gd")
const Policy := preload("res://Scripts/social/chat_policy.gd")
const Store := preload("res://Scripts/social/friend_store.gd")
const TABS := {"friends":"Friends", "requests":"Requests", "invites":"Invitations",
	"party":"Current party", "recent":"Recent players", "privacy":"Privacy & controls"}
const SETTINGS := {
	"status":["Presence", "Invisible appears offline. Do Not Disturb silences requests and declines new invitations."],
	"activity":["Share activity", "Show friends what you’re playing."],
	"join":["Joinable rooms", "Let friends join your open rooms without an invitation when sharing activity. Off keeps rooms private."],
	"requests":["Friend requests", "Receive new requests from players who have your code."],
	"invites":["Room invitations", "Allow invitations from accepted friends."],
	"alerts":["Notifications", "Show request alerts and invitation cards over menus."],
	"room":["Room profiles", "Share your code with people in rooms you join. Changes apply from your next room."],
	"global":["Global chat profile", "Offer your code to direct chat peers. They may remember it. Chat itself is opt-in."],
	"remember":["Recent players", "Save the last 32 room contacts here. Turning this off clears the list."],
	"keyboard":["Keyboard shortcut", "Choose another shortcut if Shift + Tab opens a platform overlay."],
	"pad":["Controller shortcut", "Open Friends from compatible menus."],
}

var overlay := false
var _tab := ""
var _buttons := {}
var _items := {}
var _timers := {}
var _code: Label
var _copy: Button
var _status: Label
var _online: Button
var _hint: Label
var _main: Label
var _sub: Label
var _input_row: HBoxContainer
var _field: LineEdit
var _scroll: ScrollContainer
var _rows: VBoxContainer
var _scheduled := false
var _refresh_at := 0


func _button(caption: String, kind: StringName, fn: Callable) -> Button:
	var btn := Btn.make(caption, kind, fn)
	btn.size_flags_vertical = SIZE_SHRINK_CENTER
	btn.add_theme_font_size_override(&"font_size", mini(32, T.fs(&"button")))
	return btn


func _label(value: String, style: StringName, tint: Color, cap: int) -> Label:
	var label := T.label(value, style, tint)
	label.add_theme_font_size_override(&"font_size", mini(cap, T.fs(style)))
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return label


func _ready() -> void:
	bg = &"dim"
	if overlay:
		var shade := ColorRect.new()
		shade.color = Color(T.INK, 0.95)
		shade.mouse_filter = Control.MOUSE_FILTER_STOP
		add_child(T.full(shade))
	var bar := header("Friends")
	(bar.get_child(0) as Label).add_theme_font_size_override(&"font_size", mini(T.fs(&"title"), 84))
	var codes := T.vbox(0)
	codes.size_flags_vertical = SIZE_SHRINK_CENTER
	codes.custom_minimum_size.x = 495
	codes.add_child(_label("YOUR FRIEND CODE", &"small", T.GOLD, 22))
	_code = _label("", &"num", T.PAPER, 34)
	codes.add_child(_code)
	bar.add_child(codes)
	_copy = _button("Copy code", &"secondary", _copy_code)
	bar.add_child(_copy)
	bar.add_child(_button("Close" if overlay else "Back", &"ghost", App.back))

	var layout := T.hbox(32)
	body(0, 166).add_child(layout)
	var rail := T.vbox(9)
	var left := Panel2.make(rail, &"top", Vector2(22, 24))
	left.set("accent", T.RED)
	left.custom_minimum_size.x = 410
	layout.add_child(left)
	var self_box := T.hbox(16)
	self_box.add_child(Friends.portrait(str(Save.equipped().get("char", "noel")), 80))
	var details := T.vbox(2)
	details.size_flags_horizontal = SIZE_EXPAND_FILL
	details.size_flags_vertical = SIZE_SHRINK_CENTER
	details.add_child(_label(Policy.safe_name(Save.username()), &"h3", T.PAPER, 36))
	_status = _label("", &"small", T.GOLD, 24)
	details.add_child(_status)
	self_box.add_child(details)
	rail.add_child(self_box)
	rail.add_child(Belt.make(0))
	for key: String in TABS:
		var btn := _button(TABS[key], &"ghost", _select.bind(key))
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.clip_text = true
		_buttons[key] = btn
		rail.add_child(btn)
	rail.add_child(T.grow())
	_online = _button("", &"secondary", _toggle_online)
	rail.add_child(_online)

	var col := T.vbox(16)
	var panel := Panel2.make(col, &"top", Vector2(34, 26))
	panel.size_flags_horizontal = SIZE_EXPAND_FILL
	layout.add_child(panel)
	_main = _label("", &"h2", T.PAPER, 50)
	col.add_child(_main)
	_sub = T.paragraph("", 0, &"body", T.PAPER_DIM)
	_sub.add_theme_font_size_override(&"font_size", mini(29, T.fs(&"body")))
	col.add_child(_sub)
	_input_row = T.hbox(16)
	_field = Field.make("Enter a friend code", 48)
	_field.size_flags_horizontal = SIZE_EXPAND_FILL
	_field.connect("submitted", func(_value: String) -> void: _add())
	_input_row.add_child(_field)
	_input_row.add_child(_button("Send request", &"primary", _add))
	col.add_child(_input_row)
	col.add_child(Belt.make(0))
	_rows = T.vbox(14)
	_scroll = T.scroll(_rows)
	col.add_child(_scroll)
	_hint = _label("", &"small", T.GOLD, 26)
	col.add_child(_hint)
	footer([[&"nav", "Move"], [&"ui_accept", "Choose"], [&"ui_cancel", "Back", App.back]])
	Friends.changed.connect(_schedule)


func enter(args: Dictionary) -> void:
	if not overlay:
		AudioDirector.play_music(&"menu")
	var k := str(args.get("tab", "friends"))
	_select(k if TABS.has(k) else "friends")


func first_focus() -> Control:
	if not Friends.option("enabled") and not _online.disabled and _tab != "privacy":
		return _online
	return _buttons.get(_tab, _copy)


func cancel() -> void:
	Friends.cancel_join()
	if overlay:
		App.close_modal(self)


func leave() -> void:
	Friends.cancel_join()


func _copy_code() -> void:
	if Friends.friend_code() == "":
		return
	if DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		DisplayServer.clipboard_set(Friends.friend_code())
		App.toast("Friend code copied.")
	else:
		App.toast("Clipboard unavailable on this device.", &"error")


func _toggle_online() -> void:
	var enable: bool = not Friends.option("enabled")
	if enable and not await App.confirm("Go online?", "Connect to the game’s discovery services on launch. Friends will see your nickname, fighter, title and activity. Room players can use your friend code. You can change sharing in Privacy.", "Go online", "Cancel"):
		return
	Friends.set_option("enabled", enable)


func _add() -> void:
	var id := Wire.parse(_field.text)
	var result := Friends.request(id)
	if result == "":
		_field.text = ""
		_select("requests")
		_buttons.requests.grab_focus()
	_feedback(result, "Request queued. Both players must be online for delivery.")


func _feedback(error: String, success: String) -> void:
	if error != "":
		App.toast(error, &"error")
	elif success != "":
		App.toast(success)


func _select(key: String) -> void:
	_tab = key
	_scroll.scroll_vertical = 0
	_refresh()


func _schedule() -> void:
	if not _scheduled and is_inside_tree():
		_scheduled = true
		_refresh.call_deferred()


func _process(_delta: float) -> void:
	if Time.get_ticks_msec() < _refresh_at or not is_visible_in_tree():
		return
	_refresh_at = Time.get_ticks_msec() + 250
	for id: String in _timers:
		_timers[id].text = Friends.invitation_info(id)


func _refresh() -> void:
	_scheduled = false
	if not is_inside_tree() or _tab == "":
		return
	var focus := get_viewport().gui_get_focus_owner()
	var current: Variant = _items.find_key(focus) if focus else null
	_code.text = Friends.friend_code()
	_copy.disabled = _code.text == ""
	_status.text = Friends.status()
	_status.tooltip_text = _status.text
	_online.disabled = _copy.disabled
	var enabled: bool = Friends.option("enabled")
	_online.text = "Go offline" if enabled else "Go online"
	_online.set_kind(&"secondary" if enabled else &"primary")
	var counts := {"friends":Friends.online_count(), "requests":Friends.request_count(), "invites":Friends.invite_count()}
	for k: String in _buttons:
		var btn: Button = _buttons[k]
		btn.set_kind(&"primary" if _tab == k else &"ghost")
		btn.text = TABS[k] + ("   ·   %d" % counts[k] if counts.get(k, 0) > 0 else "")
	_main.text = TABS[_tab].to_upper()
	_input_row.visible = _tab in ["friends", "requests"]
	_field.editable = enabled
	_input_row.get_child(1).disabled = not enabled
	_items.clear()
	_timers.clear()
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	_hint.text = "Quick access    /    %s    ·    %s" % [Friends.option("keyboard"), Friends.option("pad")]
	if Friends.joining():
		_hint.text = "Checking room availability…"
	if not enabled:
		_hint.text = "Go online to send or receive friend requests and invitations."
	if _copy.disabled or Friends._store.error != "":
		_hint.text = Friends.status()
	match _tab:
		"friends":
			_main.text += "    /    %d ONLINE" % Friends.online_count()
			_sub.text = "Host a room to invite friends. A Join button appears when a friend opens a room to you."
			if Friends.can_offer():
				_sub.text = "Hosting %s    /    %d open seats" % [Friends.MODES[Friends._room.mode], Friends._room.slots]
			_list("friends", Friends.entries("friends"))
		"requests":
			_sub.text = "Both players need to be online for delivery. Pending requests retry for seven days."
			_list("incoming", Friends.entries("incoming"))
			_list("outgoing", Friends.entries("outgoing"))
		"invites":
			_sub.text = "Accept to join without entering a room code. Each invitation lasts 90 seconds."
			_list("invites", Friends.invites)
			_list("sent", Friends._offers)
		"recent":
			_sub.text = "Room contacts on this device. Check the friend code on a player’s profile before sending a request."
			_list("recent", Friends.entries("recent"))
		"party":
			_sub.text = "Players in your room. A player can choose to keep their friend code private."
			_party()
		"privacy":
			_sub.text = "Control who can reach you. Your friend code stays the same when you go offline."
			_privacy()
	if _rows.get_child_count() == 0:
		_empty()
	if current != null and is_visible_in_tree():
		var target: Button = _items.get(current, _buttons[_tab])
		if target.disabled:
			target = _buttons[_tab]
		target.grab_focus()


func _empty() -> void:
	var prompts := {
		"friends":["Find your first sparring partner", "Copy your code above, or enter a friend’s code. Once they accept, you can invite each other from any compatible lobby."],
		"requests":["No pending requests", "New requests and requests you send will appear here."],
		"invites":["No invitations yet", "You can keep browsing the menus. New invitations will appear here."],
		"recent":["No recent players", "Players who share their code in a room will appear here."],
		"party":["No active party", "Create or join a room to see the people playing with you."],
	}
	var row := T.hbox(30)
	row.add_child(Friends.portrait(str(Save.equipped().get("char", "noel")), 144))
	var col := T.vbox(10)
	col.size_flags_horizontal = SIZE_EXPAND_FILL
	col.size_flags_vertical = SIZE_SHRINK_CENTER
	col.add_child(_label(prompts[_tab][0], &"h3", T.PAPER, 40))
	col.add_child(T.paragraph(prompts[_tab][1], 0, &"body", T.PAPER_DIM))
	row.add_child(col)
	_rows.add_child(Panel2.make(row, &"none", Vector2(16, 24)))


func _action(row: HBoxContainer, id: String, caption: String, fn: Callable, main: bool = false) -> Button:
	var b := _button(caption, &"primary" if main else &"secondary", fn)
	b.add_theme_font_size_override(&"font_size", mini(28, T.fs(&"button")))
	_items[id + "/" + caption] = b
	row.add_child(b)
	return b


func _party() -> void:
	if not Net.in_room():
		return
	for p: Dictionary in Net.lobby.get("players", []):
		if p.get("kind") == "cpu":
			continue
		var own: bool = p.slot == Net.local_slot()
		var id := Friends.room_contact(str(p.id)) if not own else ""
		var role := "Host" if p.slot == 0 else "Guest"
		if not p.connected:
			role = "Reconnecting"
		elif own:
			role += "   ·   You"
		elif id == "":
			role += "   ·   Private profile"
		_person("party", id, Friends.clean(p), role)


func _list(bucket: String, contacts: Dictionary) -> void:
	var ids := contacts.keys()
	if bucket == "friends":
		ids.sort_custom(func(a: String, b: String) -> bool:
			if Friends.live.has(a) != Friends.live.has(b):
				return Friends.live.has(a)
			return str(contacts[a].name).naturalnocasecmp_to(contacts[b].name) < 0)
	else:
		ids.reverse()
	for id: String in ids:
		var p := Friends.profile(id)
		var caption := ""
		match bucket:
			"incoming": caption = "Wants to be friends"
			"outgoing":
				caption = "Request pending"
				if p.name == "Player":
					p.name = Wire.display(id)
			"sent": caption = Friends.delivery_status(id) + "   ·   " + Friends.MODES[contacts[id].mode]
			"invites": caption = Friends.invitation_info(id)
			"blocked": caption = "Blocked   ·   " + Wire.display(id)
			"recent": caption = Wire.display(id)
			"friends":
				caption = "Offline"
				if Friends.live.has(id):
					var presence: Dictionary = Friends.live[id]
					caption = Friends.STATES.get(presence.state, "Online")
					if presence.room != "":
						caption += "   ·   Joinable"
				if Friends.invites.has(id):
					caption += "   ·   Invited you"
		_person(bucket, id, p, caption)


func _person(bucket: String, id: String, p: Dictionary, status: String) -> void:
	var row := T.hbox(10)
	row.add_child(Friends.portrait(p.char, 94))
	var col := T.vbox(1)
	col.size_flags_horizontal = SIZE_EXPAND_FILL
	col.size_flags_vertical = SIZE_SHRINK_CENTER
	var who := _label(Policy.display(p.name, true), &"h3", T.PAPER, 36)
	who.tooltip_text = who.text
	col.add_child(who)
	if p.title != "":
		col.add_child(_label(p.title, &"small", T.PAPER_DIM, 23))
	var info := _label(status, &"small", T.PAPER_DIM if status == "Offline" else T.GOLD, 24)
	info.tooltip_text = status
	col.add_child(info)
	row.add_child(col)
	var frame := Panel2.make(row, &"top", Vector2(12, 12))
	frame.set("accent", T.RED if Friends.live.has(id) else T.LINE)
	_rows.add_child(frame)
	if id == "":
		return
	if bucket == "blocked" or Friends.blocked(id):
		_action(row, id, "Unblock", func() -> void: _feedback(Friends.unblock(id), "Player unblocked."))
		return
	if bucket == "invites":
		_timers[id] = info
		_action(row, id, "Accept", Friends.choose_join.bind(id), true)
		_action(row, id, "Decline", Friends.decline.bind(id))
		return
	if bucket == "incoming":
		_action(row, id, "Accept", func() -> void: _feedback(Friends.accept(id), "Friend request accepted."), true)
		_action(row, id, "Decline", func() -> void: _feedback(Friends.end(id), "Request declined."))
	elif bucket == "outgoing":
		_action(row, id, "Cancel request", func() -> void: _feedback(Friends.end(id), "Request cancelled."))
	elif Friends.invites.has(id):
		_action(row, id, "View invite", _select.bind("invites"), true)
	elif Friends.entries("friends").has(id):
		if Friends.live.has(id) and not Friends.party.has(id):
			if Friends.can_offer() and Friends.live[id].state != "dnd":
				var sent := Friends.offered(id)
				_action(row, id, Friends.delivery_status(id) if sent else "Invite", func() -> void:
					_feedback(Friends.invite(id), "Sending invitation…"), true).disabled = sent
			if Friends.live[id].room != "":
				_action(row, id, "Join", Friends.choose_join.bind(id, true), true)
	elif Friends.entries("incoming").has(id) or Friends.entries("outgoing").has(id):
		_action(row, id, "Requests", _select.bind("requests"))
	else:
		_action(row, id, "Add friend", func() -> void: _feedback(Friends.request(id, p), "Friend request queued."), true)
	_action(row, id, "Profile", _details.bind(id, p))


func _details(id: String, p: Dictionary) -> void:
	var actions := []
	if Friends.entries("friends").has(id):
		actions.append(["Remove friend", "remove"])
	elif not Friends.entries("incoming").has(id) and not Friends.entries("outgoing").has(id):
		actions.append(["Send request", "request"])
	actions.append_array([["Block", "block"], ["Back", false]])
	var modal := Modal.new()
	modal.setup("Player profile", "", actions, 880)
	var row := T.hbox(24)
	row.add_child(Friends.portrait(p.char, 150))
	var col := T.vbox(8)
	col.size_flags_horizontal = SIZE_EXPAND_FILL
	col.add_child(_label(Policy.display(p.name, true), &"h2", T.PAPER, 46))
	col.add_child(_label(Wire.display(id), &"num", T.GOLD, 32))
	col.add_child(_label(p.title, &"body", T.PAPER_DIM, 28))
	row.add_child(col)
	modal.content.add_child(row)
	modal.content.add_child(T.paragraph("Anyone can use the same nickname. Check the code with your friend before accepting.", 0))
	App.push_modal(modal)
	var action: Variant = await modal.answered
	App.close_modal(modal)
	if action == "request":
		_feedback(Friends.request(id, p), "Request queued.")
	elif action == "remove" and await App.confirm("Remove friend?", "You will both need a new request to reconnect.", "Remove"):
		_feedback(Friends.end(id), "Friend removed.")
	elif action == "block" and await App.confirm("Block this player?", "This removes the friendship and prevents requests and invitations from this code.", "Block"):
		_feedback(Friends.end(id, true), "Player blocked.")


func _privacy() -> void:
	for k: String in SETTINGS:
		var row := T.hbox(20)
		var col := T.vbox(2)
		col.size_flags_horizontal = SIZE_EXPAND_FILL
		col.add_child(_label(SETTINGS[k][0], &"h3", T.PAPER, 36))
		col.add_child(T.paragraph(SETTINGS[k][1], 0, &"small"))
		row.add_child(col)
		var v: Variant = Friends.option(k)
		var caption := str(v)
		if v is bool:
			caption = "On" if v else "Off"
		elif k == "status":
			caption = Friends.STATES[v]
		var b := _action(row, k, caption, _cycle.bind(k))
		_items.erase(k + "/" + caption)
		_items[k] = b
		b.custom_minimum_size.x = 310
		_rows.add_child(row)
		_rows.add_child(Belt.make(0))
	if not Friends.entries("blocked").is_empty():
		_rows.add_child(_label("BLOCKED PLAYERS", &"h3", T.GOLD, 34))
		_list("blocked", Friends.entries("blocked"))


func _cycle(k: String) -> void:
	var values: Array = Store.OPTIONS[k]
	var v: Variant = values[(values.find(Friends.option(k)) + 1) % values.size()]
	Friends.set_option(k, v)
