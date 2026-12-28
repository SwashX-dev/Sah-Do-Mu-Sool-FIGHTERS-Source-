extends "res://UI/widgets/screen.gd"
## Gifts attaches to the shared room. Back never leaves the room or cancels
## an already committed debit. The service owns retries and receipts.

const Modal := preload("res://UI/widgets/modal.gd")
const Service := preload("res://Scripts/gifts/gifts.gd")
const AMOUNTS := [100, 500, 1000, 5000, 10000]
const STATUS := {
	"pending": "Pending to", "delivered": "Delivered to", "received": "Received from",
	"returning": "Refund due from", "returned": "Refunded from", "declined": "Wallet full • Declined from",
}

var service: Service
var _picker := OptionButton.new()
var _identity: Label
var _own: Label
var _entry := LineEdit.new()
var _remaining: Label
var _message: Label
var _review: Button
var _back: Button
var _history: VBoxContainer
var _page := 0
var _index: Label
var _newer: Button
var _older: Button
var _members := []
var _target := ""
var _dialog: Modal
var _notice := ""
var _active := false


func _ready() -> void:
	bg = &"dim"
	if service == null:
		service = get_node("/root/Gifts")
	header("Gold gifts", true)
	footer([[&"nav", "Move"], [&"ui_accept", "Select"], [&"ui_cancel", "Back", App.back]])
	var row := T.hbox(36)
	body(0, 158).add_child(row)
	var left := T.vbox(12)
	# The focus stroke extends outside the button and the scroll clips its children.
	var inset := MarginContainer.new()
	inset.add_theme_constant_override(&"margin_left", 8)
	inset.add_theme_constant_override(&"margin_right", 8)
	inset.add_child(left)
	var form := Panel2.make(T.scroll(inset), &"top", Vector2(20, 24))
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.size_flags_stretch_ratio = 1.1
	row.add_child(form)
	_build_form(left)
	var right := T.vbox(12)
	var log_panel := Panel2.make(right, &"top", Vector2(28, 24))
	log_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(log_panel)
	_build_log(right)


func _build_form(col: VBoxContainer) -> void:
	col.add_child(T.label("ROOM RECIPIENT", &"h3"))
	_picker.custom_minimum_size.y = 64
	_picker.fit_to_longest_item = false
	_picker.clip_text = true
	_picker.add_theme_constant_override(&"arrow_margin", 18)
	_picker.add_theme_font_override(&"font", T.font(&"strong"))
	_picker.add_theme_font_size_override(&"font_size", T.fs(&"label"))
	_picker.add_theme_stylebox_override(&"focus", T.outlined(Color.TRANSPARENT, T.PAPER))
	_picker.get_popup().add_theme_font_size_override(&"font_size", T.fs(&"body"))
	_picker.item_selected.connect(_choose)
	col.add_child(_picker)
	_identity = T.paragraph("", 0, &"small")
	col.add_child(_identity)
	col.add_child(T.spacer(0, 4))
	col.add_child(T.label("GOLD AMOUNT", &"h3"))
	var shortcuts := T.hbox(12)
	col.add_child(shortcuts)
	for amount: int in AMOUNTS:
		var preset := Btn.make(Coins.grouped(amount), &"secondary", _preset.bind(amount))
		preset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		preset.add_theme_font_override(&"font", T.font(&"num"))
		preset.add_theme_font_size_override(&"font_size", T.fs(&"label"))
		shortcuts.add_child(preset)
		for state: StringName in [&"normal", &"hover", &"pressed"]:
			var box := preset.get_theme_stylebox(state).duplicate() as StyleBoxFlat
			box.content_margin_left = 8
			box.content_margin_right = 8
			preset.add_theme_stylebox_override(state, box)
	_entry.placeholder_text = "Custom amount"
	_entry.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_entry.add_theme_font_override(&"font", T.font(&"num"))
	_entry.add_theme_font_size_override(&"font_size", T.fs(&"num"))
	_entry.text_changed.connect(_edit)
	_entry.text_submitted.connect(func(_text: String) -> void:
		if not _review.disabled:
			_review.grab_focus())
	col.add_child(_entry)
	var balance := T.hbox()
	balance.add_child(T.label("After gift", &"label", T.PAPER_DIM))
	balance.add_child(T.grow())
	_remaining = T.label("", &"num", T.GOLD)
	balance.add_child(_remaining)
	col.add_child(balance)
	var actions := T.hbox()
	_review = Btn.make("Review gift", &"primary", _ask)
	_review.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(_review)
	_back = Btn.make("Back", &"secondary", App.back)
	actions.add_child(_back)
	col.add_child(actions)
	_message = T.paragraph("", 0, &"small", T.PAPER)
	col.add_child(_message)
	_own = T.paragraph("", 0, &"small")
	col.add_child(_own)
	col.add_child(T.paragraph("Game gold has no cash value. A verified key identifies a local profile. Players control their own saves and balances.", 0, &"small", T.PAPER_MUTE))


func _build_log(col: VBoxContainer) -> void:
	var top := T.hbox()
	top.add_child(T.label("GIFT HISTORY", &"h3"))
	top.add_child(T.grow())
	_index = T.label("", &"label", T.PAPER_DIM)
	top.add_child(_index)
	col.add_child(top)
	_history = T.vbox(16)
	col.add_child(T.scroll(_history))
	var pager := T.hbox()
	_newer = Btn.make("Newer", &"secondary", _move_page.bind(-1))
	_older = Btn.make("Older", &"secondary", _move_page.bind(1))
	for button: Button in [_newer, _older]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pager.add_child(button)
	col.add_child(pager)


func enter(args: Dictionary) -> void:
	_active = true
	_target = str(args.get("recipient", ""))
	service.changed.connect(_refresh, CONNECT_DEFERRED)
	service.watch(true)
	_refresh()


func leave() -> void:
	_active = false
	service.watch(false)
	if service.changed.is_connected(_refresh):
		service.changed.disconnect(_refresh)
	if is_instance_valid(_dialog):
		App.close_modal(_dialog)
	_dialog = null


func first_focus() -> Control:
	return _back if _picker.disabled else _picker


func _choose(index: int) -> void:
	_target = _members[index].visit
	_notice = ""
	_update_form()


func _preset(amount: int) -> void:
	_entry.text = str(amount)
	_edit(_entry.text)


func _edit(_text: String) -> void:
	_notice = ""
	_update_form()


static func parse_amount(raw: String) -> int:
	if raw.is_empty() or raw.length() > 9:
		return 0
	for ch in raw:
		if ch not in "0123456789":
			return 0
	return raw.to_int()


func _refresh() -> void:
	if not _active:
		return
	_members = service.recipients()
	_picker.clear()
	_picker.disabled = _members.is_empty()
	_picker.add_item("No players connected" if _picker.disabled else "Choose a player")
	_picker.set_item_disabled(0, true)
	var selected := 0
	for member: Dictionary in _members:
		var suffix := _fingerprint(member.peer) if member.peer != "" else "Checking key…"
		_picker.add_item("%s   /   %s" % [member.name, suffix])
		if _target == member.visit:
			selected = _picker.item_count - 1
	_picker.select(selected)
	if selected == 0:
		_target = ""
	_own.text = "Your gift key is created when you meet another player." if _members.is_empty() else "Preparing your gift key…"
	if service.account_id() != "":
		_own.text = "Your gift key   •   " + _fingerprint(service.account_id())
	_update_form()
	_show_history()


func _update_form() -> void:
	var state := ""
	var message := "Choose a connected player in your private room."
	for member: Dictionary in _members:
		if member.visit == _target:
			state = member.state
			match state:
				"verified": message = "Verified profile key   •   " + _fingerprint(member.peer)
				"self": message = "This player uses your own profile key."
				"checking": message = "Waiting for this player to verify their key."
				"pending": message = "This player already has a pending gift or refund."
				"duplicate": message = "Two players share this key. Wait for one to leave."
	if _members.is_empty():
		message = "Join a private room with another player to send a gift."
	_identity.text = message
	var amount := parse_amount(_entry.text)
	var coins := service.balance()
	var valid := amount > 0 and amount <= coins
	_remaining.text = Coins.grouped(coins - amount) if valid else "—"
	_review.disabled = not valid or state != "verified" or _dialog != null or service.error != ""
	_review.focus_mode = Control.FOCUS_NONE if _review.disabled else Control.FOCUS_ALL
	if service.error != "" or coins < 0:
		_message.text = service.error if service.error != "" else "Check your saved balance."
	elif _notice != "":
		_message.text = _notice
	elif amount > coins:
		_message.text = "You do not have enough gold."
	elif amount == 0 and _entry.text != "":
		_message.text = "Enter a positive whole number up to 999,999,999."
	else:
		_message.text = "Ask your friend to check that the recipient key matches theirs."


static func _fingerprint(id: String) -> String:
	return "%s %s %s %s" % [id.left(4), id.substr(4, 4), id.substr(8, 4), id.substr(12, 4)]


func _ask() -> void:
	if _review.disabled or _dialog != null:
		return
	var quote := service.review(_target, parse_amount(_entry.text))
	if quote.is_empty():
		_notice = "The balance or recipient changed. Review them again."
		_refresh()
		return
	var text := "Send %s gold to %s?\nVerified key   %s\n\nBalance after gift   %s\n\nGold is deducted now. If you disconnect, rejoin this player to finish delivery. A full wallet returns the gift automatically." % [
		Coins.grouped(quote.amount), quote.name, _fingerprint(quote.peer), Coins.grouped(quote.balance - quote.amount)]
	_dialog = Modal.new()
	_dialog.setup("Confirm gift", text, [["Cancel", false], ["Send gold", true, &"primary"]], 880)
	_dialog.answered.connect(_answer.bind(quote.token), CONNECT_ONE_SHOT)
	App.push_modal(_dialog)
	_update_form()


func _answer(answer: Variant, token: String) -> void:
	if not _active or _dialog == null:
		return
	App.close_modal(_dialog)
	_dialog = null
	if answer != true:
		service.cancel()
	else:
		match service.confirm(token):
			"pending":
				_entry.clear()
				_page = 0
				_notice = ""
			"save":
				_notice = "Could not save the gift. No gold was sent."
			_:
				_notice = "The balance or recipient changed. Review them again."
	_refresh()


func _move_page(delta: int) -> void:
	_page += delta
	_show_history()
	if _newer.disabled or _older.disabled:
		(_older if _newer.disabled else _newer).grab_focus()


func _show_history() -> void:
	for child in _history.get_children():
		_history.remove_child(child)
		child.queue_free()
	var rows := service.history()
	var page_size := 2 if T.text_scale() > 1.1 else 3
	var pages := ceili(float(rows.size()) / page_size)
	_page = clampi(_page, 0, maxi(0, pages - 1))
	_index.text = "%d / %d" % [_page + 1, pages] if pages > 1 else ""
	_newer.get_parent().visible = pages > 1
	_newer.disabled = _page == 0
	_older.disabled = _page + 1 >= pages
	if rows.is_empty():
		_history.add_child(T.spacer(0, 28))
		_history.add_child(T.label("No gifts yet", &"h2"))
		_history.add_child(T.paragraph("Gifts you send and receive appear here with their transaction IDs. Pending gifts retry automatically when you share a room again.", 0))
	for item: Dictionary in rows.slice(_page * page_size, (_page + 1) * page_size):
		if not STATUS.has(item.get("status")):
			continue
		var row := T.vbox(3)
		row.add_child(T.paragraph("%s %s" % [STATUS[item.status], item.name], 0, &"label", T.PAPER))
		var values := T.hbox()
		values.add_child(T.label(Coins.grouped(item.amount) + " gold", &"num", T.GOLD))
		values.add_child(T.grow())
		values.add_child(T.label(Time.get_date_string_from_unix_time(item.time), &"small", T.PAPER_DIM))
		row.add_child(values)
		row.add_child(T.paragraph("Key   " + _fingerprint(item.peer), 0, &"small"))
		row.add_child(T.paragraph("ID   " + item.tx, 0, &"small", T.PAPER_MUTE))
		if item.status == "pending":
			row.add_child(T.paragraph("Deducted. Rejoin this profile to retry automatically.", 0, &"small"))
		if item.status == "returning":
			row.add_child(T.paragraph("Wallet full. Spend gold to make room for the refund.", 0, &"small"))
		_history.add_child(Panel2.make(row, &"top", Vector2(12, 10)))
