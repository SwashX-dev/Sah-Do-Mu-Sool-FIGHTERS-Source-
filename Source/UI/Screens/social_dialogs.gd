extends RefCounted
## Chat actions use the game's modal stack so back/cancel also works on a controller.
const T := preload("res://UI/theme/ui_theme.gd")
const Btn := preload("res://UI/widgets/button.gd")
const Modal := preload("res://UI/widgets/modal.gd")
const Toggle := preload("res://UI/widgets/toggle.gd")
const Cycler := preload("res://UI/widgets/cycler.gd")
const Policy := preload("res://Scripts/social/chat_policy.gd")
const OPTIONS := {
	"rooms_only": "Lock global chat",
	"quick_only": "Preset phrases only",
	"filter": "Filter strong language",
	"visible": "Show messages",
	"badges": "Unread badges",
	"sounds": "Message sounds",
}


static func privacy(social: Node) -> void:
	var modal := Modal.new()
	modal.setup("Chat privacy", "", [["Done", true, &"primary"], ["Muted & blocked", "names"], ["Local reports", "reports"]], 1000)
	var col := T.vbox(4)
	var scroll := T.scroll(col)
	scroll.custom_minimum_size.y = 500
	modal.content.add_child(scroll)
	for key: String in OPTIONS:
		var row := Toggle.make(OPTIONS[key], social.option(key), _set_option.bind(social, key))
		row.set("value_width", 180)
		col.add_child(row)
	col.add_child(T.paragraph("Preset mode limits both incoming and outgoing messages to eight phrases. The English word filter can miss words. For children, lock global chat and use preset phrases in trusted rooms.", 0, &"small"))
	App.push_modal(modal)
	var result: Variant = await modal.answered
	App.close_modal(modal)
	if result is String:
		if result == "names":
			await _names(social)
		elif result == "reports":
			await _reports(social)


static func _set_option(value: bool, social: Node, key: String) -> void:
	social.set_option(key, value)


static func _names(social: Node) -> void:
	var modal := Modal.new()
	modal.setup("Muted & blocked", "Choices follow display names across visits. Different players can use the same name. A new name can bypass a previous block.", [["Done", true, &"primary"]], 960)
	var col := T.vbox(12)
	var scroll := T.scroll(col)
	scroll.custom_minimum_size.y = 380
	modal.content.add_child(scroll)
	for kind: String in ["muted", "blocked"]:
		var names: Dictionary = social.names(kind)
		for value: Variant in names:
			if not value is String or names[value] != true:
				continue
			var row := T.hbox(16)
			var label := T.label(Policy.display(Policy.safe_name(value), social.option("filter")), &"label")
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			label.clip_text = true
			label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			row.add_child(label)
			var button := Btn.make("Unmute" if kind == "muted" else "Unblock")
			button.pressed.connect(_remove.bind(social, kind, value, row, modal))
			row.add_child(button)
			col.add_child(row)
	if col.get_child_count() == 0:
		col.add_child(T.label("No saved names.", &"body", T.PAPER_DIM))
	App.push_modal(modal)
	await modal.answered
	App.close_modal(modal)


static func _remove(social: Node, kind: String, value: String, row: Control, modal: Control) -> void:
	social.moderate(kind, {"id": "", "name": value}, false)
	row.queue_free()
	modal.first_focus().grab_focus()


static func quick(destination: String) -> String:
	var modal := Modal.new()
	modal.setup("Send to %s" % destination, "Select a phrase to send it now.", [["Cancel", false]], 840)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override(&"h_separation", 12)
	grid.add_theme_constant_override(&"v_separation", 12)
	modal.content.add_child(grid)
	for words: String in Policy.PHRASES:
		var b := Btn.make(words, &"secondary", modal._answer.bind(words))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(b)
	App.push_modal(modal)
	grid.get_child(0).grab_focus.call_deferred()
	var value: Variant = await modal.answered
	App.close_modal(modal)
	return value if value is String else ""


static func player_menu(social: Node, channel: String, player: Dictionary, excerpt: String = "") -> void:
	if player.get("self", false):
		return
	var muted: bool = social.is_muted(player.id)
	var blocked: bool = social.is_blocked(player.id)
	var title := Policy.display(Policy.safe_name(player.name), social.option("filter"))
	var modal := Modal.new()
	var blurb := "Mute hides their text and voice. Block also stops direct global messages to them. Other players can still pass public messages along."
	blurb += " Both choices apply to this display name on future visits."
	var actions := [["Unmute" if muted else "Mute", "muted"], ["Unblock" if blocked else "Block", "blocked"], ["Report", "report"], ["Back", false]]
	var friends := social.get_node_or_null("/root/Friends")
	var id := str(player.get("friend_code", ""))
	if friends != null and id != "":
		blurb += " Block also removes this friend and stops requests and invitations from their code."
		if not blocked and not friends.entries("friends").has(id):
			actions.push_front(["Add friend", "friend"])
	modal.setup("Player controls", "", actions, 1200)
	modal.content.add_child(T.paragraph(title, 0, &"h3", T.GOLD))
	if id != "":
		modal.content.add_child(T.label(load("res://Scripts/social/friend_wire.gd").display(id), &"num"))
	if not excerpt.is_empty():
		var line := T.paragraph(excerpt, 0)
		line.max_lines_visible = 3
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		modal.content.add_child(line)
	modal.content.add_child(T.paragraph(blurb, 0, &"body"))
	App.push_modal(modal)
	var action: Variant = await modal.answered
	App.close_modal(modal)
	if action is String:
		if action == "friend":
			var result: String = friends.request(id, player)
			App.toast(result if result != "" else "Friend request queued.", &"error" if result != "" else &"info")
		elif action == "report":
			await _report(social, channel, player, title, excerpt)
		elif not social.moderate(action, player, not (blocked if action == "blocked" else muted)):
			App.toast("List full. Remove a name in Chat privacy.", &"error")


static func _report(social: Node, channel: String, player: Dictionary, title: String, excerpt: String) -> void:
	var modal := Modal.new()
	modal.setup("Report player", "", [["Save report", true, &"primary"], ["Cancel", false]], 980)
	modal.content.add_child(T.paragraph(title, 0, &"h3", T.GOLD))
	var options := []
	for reason: String in Policy.REASONS:
		options.append([reason, reason])
	var category := Cycler.make("Reason", options, Policy.REASONS[0])
	modal.content.add_child(category)
	var includes := "name, reason, channel and time" if excerpt.is_empty() else "name, reason, channel, time and selected message"
	modal.content.add_child(T.paragraph("Save the %s on this device. The latest 20 reports are available in Privacy. There is no central moderator or automatic upload." % includes, 0))
	App.push_modal(modal)
	var save: Variant = await modal.answered
	var reason: String = category.value()
	App.close_modal(modal)
	if save == true:
		if social.report(channel, player, reason, excerpt):
			App.toast("Report saved on this device.")
		else:
			App.toast("Could not save this report.", &"error")


static func _reports(social: Node) -> void:
	var records: Array = social.reports()
	var modal := Modal.new()
	var actions := [["Done", true, &"primary"]]
	if not records.is_empty():
		actions.append(["Clear reports", "clear"])
	modal.setup("Local reports", "Only saved on this device. Times shown in UTC.", actions, 960)
	var col := T.vbox(18)
	var scroll := T.scroll(col)
	scroll.custom_minimum_size.y = 380
	modal.content.add_child(scroll)
	records.reverse()
	for item: Dictionary in records:
		var name := Policy.display(Policy.safe_name(item.get("player")), social.option("filter"))
		var time := Policy.display(str(item.get("at", "")).left(16), true).replace("T", " ")
		var entry := T.vbox(4)
		entry.add_child(T.paragraph("%s    %s    %s" % [time, str(item.channel).capitalize(), item.reason], 0, &"small", T.GOLD))
		entry.add_child(T.paragraph(name, 0, &"label", T.PAPER))
		if item.get("excerpt") is String and item.excerpt != "":
			entry.add_child(T.paragraph(Policy.display(item.excerpt, true), 0))
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", T.flat(T.INK_3, 20, 14))
		card.focus_mode = Control.FOCUS_ALL
		card.add_child(entry)
		col.add_child(card)
	if records.is_empty():
		col.add_child(T.label("No reports saved.", &"body", T.PAPER_DIM))
	App.push_modal(modal)
	var reply: Variant = await modal.answered
	App.close_modal(modal)
	if reply is String and reply == "clear" and await App.confirm("Clear all reports?", "This permanently removes the reports saved here.", "Clear", "Keep"):
		if not social.clear_reports():
			App.toast("Could not clear reports.", &"error")
