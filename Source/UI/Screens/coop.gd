extends "res://UI/widgets/screen.gd"
## Private team rooms. The host picks the rules and directs story scenes.
## The game only starts after each occupied human seat confirms its build.
const Rules := preload("res://Scripts/coop/coop_rules.gd")
const Progress := preload("res://Scripts/story/story_progress.gd")
const Setup := preload("res://Scripts/story/story_setup.gd")
const Card := preload("res://UI/widgets/lobby_card.gd")
const Editor := preload("res://UI/widgets/battle_slot_editor.gd")
const Cycler := preload("res://UI/widgets/cycler.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")
const TITLES := {"story": "Cooperative Campaign", "trials": "Grandmaster Trials", "endless": "Endless Dojo"}
const CREATE := {"story": "Create Cooperative Campaign", "trials": "Create Private Trial", "endless": "Create Private Run"}
const SUMMARY := {
	"trials": "Two students. Three stocks each. Defeat Master George before the eight-minute bell. Your first win unlocks Twin Crimson.",
	"story": "Play through the host’s campaign. You each keep your own fighters, choices and inventory. Clear missions unlocked on your profile to earn stars and coins.",
	"endless": "Survive wave after wave together. Choose your own upgrades between fights and build toward a new cooperative best."
}
const ENDLESS := "res://Scripts/coop/coop_endless.gd"
const ON_OFF := [[true, "On"], [false, "Off"]]
var keep_history := true
var mode := "trials"
var initial := {}
var result := {}
var area: Control
var first: Control
var _ping: Label
var _dirty := false
var _error := ""
var _closing := false
var _session: RefCounted
var _retry := 0.0
var _sent := {}
var _last_view := ""


func enter(args: Dictionary) -> void:
	mode = Net.lobby.get("coop", {}).get("mode", args.get("mode", "trials"))
	if mode not in Rules.MODES:
		mode = "trials"
	initial = args
	result = args.get("result", {})
	if Net.state == Net.S.RESULTS:
		_session = Net.create_session()
		if _session != null:
			_session.updated.connect(_refresh)
	AudioDirector.play_music(&"menu")
	var top := header(TITLES[mode])
	var title := top.get_child(0) as Label
	title.add_theme_font_size_override("font_size", Kit.fit_px(T.font(&"poster"), title.text, T.fs(&"title"), 1120))
	_ping = T.label("", &"small", T.GOLD)
	top.add_child(_ping)
	area = body(0, 164)
	footer([[&"nav", "Move"], [&"ui_accept", "Select"], [&"ui_cancel", "Back", App.back]])
	Net.lobby_changed.connect(_refresh)
	Net.state_changed.connect(_refresh)
	Net.room_created.connect(_refresh)
	Net.peer_left.connect(_refresh)
	Net.rematch_changed.connect(_refresh)
	Net.ping_changed.connect(_quality)
	Net.room_error.connect(_problem)
	Net.loadout_rejected.connect(_problem)
	_draw_room()


func first_focus() -> Control:
	return first


func _problem(_kind: String, text: String) -> void:
	_error = text
	_refresh()


func _refresh(_value: Variant = null) -> void:
	_dirty = true


func _quality(ms: int, q: int) -> void:
	if Net.lobby.has("coop"):
		_ping.text = "%s    %d ms" % [["Interrupted", "Weak", "Fair", "Good", "Excellent"][clampi(q, 0, 4)], ms]


func _process(delta: float) -> void:
	if not _sent.is_empty() and Net.state == Net.S.RESULTS:
		_retry -= delta
		if _retry <= 0:
			Net.send_coop(_sent)
			_retry = 1.0
	if _dirty and not _closing and not App.is_blocked() and Net.state != Net.S.IN_MATCH:
		if Net.lobby.has("coop") and Net.lobby.coop.mode != mode:
			_closing = true
			App.goto(&"coop", {"mode": Net.lobby.coop.mode})
			return
		_draw_room()


func _draw_room() -> void:
	_dirty = false
	first = null
	var saved := ""
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null and is_ancestor_of(focus):
		saved = focus.name
	var old_scroll := area.get_node_or_null("Columns/Scroll") as ScrollContainer
	var y := old_scroll.scroll_vertical if old_scroll else 0
	for old in area.get_children():
		area.remove_child(old)
		old.queue_free()
	var columns := T.hbox(38)
	columns.name = "Columns"
	area.add_child(columns)
	var controls := T.vbox(10)
	var scroll := T.scroll(controls)
	scroll.name = "Scroll"
	scroll.custom_minimum_size.x = 675
	scroll.size_flags_horizontal = Control.SIZE_FILL
	columns.add_child(scroll)
	var right := T.vbox(14)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	columns.add_child(right)
	var screen := "start"
	if not _error.is_empty():
		controls.add_child(T.paragraph(_error, 0, &"small", T.RED_HOT))
	if Net.state == Net.S.RESULTS and _session != null:
		screen = "results"
		_results(controls, right)
	elif Net.lobby.has("coop") and Net.state in [Net.S.LOBBY, Net.S.WAITING]:
		var opt: Dictionary = Net.lobby.coop
		if opt.get("page", -1) >= 0 and Net.lobby.players.size() == 2:
			screen = "intro"
			_briefing(controls, right, opt)
		else:
			screen = "room"
			_lobby(controls, right, opt)
	elif Net.state in [Net.S.CREATING, Net.S.CONNECTING]:
		controls.add_child(T.label("Opening the room…", &"h3"))
		_action(controls, "Cancel", _leave)
	else:
		_ping.text = "ONLINE    /    2 PLAYERS"
		_action(controls, CREATE[mode], _create.bind(false), true)
		if mode == "story":
			_action(controls, "Continue Cooperative Campaign", _create.bind(true))
		_action(controls, "Join With Room Code", func() -> void: App.goto(&"online", {"pane": "join", "code": ""}))
		_action(controls, "Back", App.back)
		_feature(right, "mastergeorge" if mode == "trials" else ("owen" if mode == "story" else "kyle"), "PLAY TOGETHER", SUMMARY[mode])
	if screen == _last_view and not saved.is_empty():
		var c := area.find_child(saved, true, false) as Control
		if c != null and c.focus_mode != FOCUS_NONE and not c.get("disabled"):
			first = c
			scroll.set_deferred("scroll_vertical", y)
	_last_view = screen
	if first != null and not App.is_blocked():
		first.grab_focus.call_deferred()


func _action(parent: Node, caption: String, press: Callable, primary := false, disabled := false) -> Button:
	var b := Btn.make(caption, &"primary" if primary else &"secondary", press)
	b.add_theme_font_size_override("font_size", Kit.fit_px(T.style_font(&"button"), caption, mini(T.fs(&"button"), 36), 580))
	b.disabled = disabled
	b.name = "Action%d" % parent.get_child_count()
	if first == null and not disabled:
		first = b
	parent.add_child(b)
	return b


func _feature(parent: Control, fighter: String, speaker: String, text: String, after := false, plate := -1) -> void:
	var art := TextureRect.new()
	if plate >= 0:
		var sheet := T.art("res://Assets/Story/%s.png" % ["rivals", "road", "legacy"][floori(plate / 4.0)])
		if sheet != null:
			var frame := AtlasTexture.new()
			frame.atlas = sheet
			var cell := sheet.get_size() * 0.5
			frame.region = Rect2(cell * Vector2(plate % 2, int(plate % 4 >= 2)), cell).grow(-2)
			art.texture = frame
	elif fighter in ["tae", "mira", "sol"]:
		var sheet := T.art("res://Assets/Story/reedbank.png")
		if sheet != null:
			var bust := AtlasTexture.new()
			bust.atlas = sheet
			var cell := sheet.get_size() / Vector2(3, 2)
			bust.region = Rect2(cell * Vector2(["tae", "mira", "sol"].find(fighter), int(after)), cell).grow(-3)
			art.texture = bust
	else:
		art.texture = Kit.portrait(fighter)
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(art)
	if not T.reduced_motion():
		art.modulate.a = 0.25
		art.create_tween().tween_property(art, "modulate:a", 1.0, 0.24)
	var stack := T.vbox(10)
	stack.add_child(T.paragraph(speaker, 0, &"h3", T.GOLD))
	stack.add_child(T.paragraph(text, 0, &"body", T.PAPER))
	parent.add_child(Panel2.make(stack))


func _create(resume: bool) -> void:
	var opt := {"mode": mode}
	if mode == "story":
		var id := Progress.next_id() if resume else str(initial.get("mission", initial.get("id", "c1m01")))
		if not Progress.unlocked(id):
			id = "c1m01"
		opt.merge({"id": id, "difficulty": initial.get("difficulty", "normal"), "revive": true, "page": 0, "choices": Progress.choices()})
	var settings := {"arena": "bridge" if mode == "trials" else "dojo", "arena_mode": "host", "weapons": true,
		"custom_fighters": true, "no_george": 1 if mode == "trials" else 0, "bonuses": true, "balanced": false}
	_error = ""
	if not Net.host_coop(opt, {"settings": settings}):
		_problem("", "Room settings could not be applied.")


func _lobby(left: VBoxContainer, right: VBoxContainer, opt: Dictionary) -> void:
	var me: Dictionary = Net.lobby.players[Net.local_slot()]
	var settings: Dictionary = Net.lobby.settings
	var host := Net.is_host()
	var n: int = Net.lobby.players.size()
	var code: String = Net.lobby.code
	var bar := T.hbox(14)
	bar.add_child(T.label("ROOM    " + code, &"h3", T.GOLD))
	bar.add_child(T.grow())
	var copy := Btn.make("Copy", &"secondary", func() -> void:
		DisplayServer.clipboard_set(code)
		App.toast("Room code copied."))
	bar.add_child(copy)
	left.add_child(bar)
	var wait: bool = n < 2 or not Net.lobby.players[1].connected
	_action(left, "Waiting for partner" if wait else ("Cancel Ready" if me.ready else "Ready"), Net.set_ready.bind(not me.ready), true, wait)
	_action(left, "Change Fighter", _fighter)
	if host and n < 2:
		_action(left, "Invite Friend", _invite)
	if mode == "story":
		_campaign_rows(left, opt)
	if mode != "endless":
		var levels := []
		for id: String in Setup.LEVELS:
			levels.append([id, Setup.LEVEL_NAMES[id]])
		_row(left, "Difficulty", levels, opt.difficulty, "difficulty")
	if mode == "trials":
		var arenas := [["random", "Random"]]
		for id in Content.arena_ids():
			arenas.append([id, Content.arena(id).get("name", id.capitalize())])
		_row(left, "Arena", arenas, settings.arena, "arena")
		_row(left, "Weapons", ON_OFF, settings.weapons, "weapons")
		_row(left, "Custom Fighters", ON_OFF, settings.custom_fighters, "custom_fighters")
		_row(left, "Rarity Modifiers", [[false, "On"], [true, "Balanced"]], settings.balanced, "balanced")
		_row(left, "Gear Bonuses", ON_OFF, settings.bonuses, "bonuses")
	_action(left, "Leave Room", _ask_leave)
	var cards := T.hbox(14)
	cards.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(cards)
	for i in 2:
		var column := T.vbox(6)
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cards.add_child(column)
		var p: Dictionary = Net.lobby.players[i].duplicate(true) if i < n else {}
		var card := Card.new()
		card.slot = i
		card.empty_hint = "Invite a friend" if host else "Waiting for partner"
		column.add_child(card)
		card.disabled = i != Net.local_slot() and not p.is_empty()
		card.pressed.connect(_invite if p.is_empty() else _fighter)
		if not p.is_empty():
			p.team = 1
			var gear: Dictionary = p.get("custom", {}).get("gear", p.get("gear", {}))
			var weapon: String = Content.character(p.char).get("weapon", "Default weapon")
			var look := "%s  •  %s" % [str(gear.get("outfit", "Dojo uniform")).capitalize(),
				str(gear.get("weapon", weapon)).capitalize() if settings.weapons else "Unarmed"]
			column.add_child(T.paragraph(look, 0, &"small"))
		card.show_player(p, i == Net.local_slot(), i == 0)
		if p.has("custom"):
			var bust: Texture2D = load("res://Scripts/match/custom_portrait.gd").texture(p.custom)
			if bust != null:
				var face := TextureRect.new()
				face.texture = bust
				face.mouse_filter = Control.MOUSE_FILTER_IGNORE
				face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
				T.full(face)
				face.offset_top = 68
				face.offset_bottom = -135
				card._art.hide()
				card.add_child(face)
				card.move_child(face, card._front.get_index())
	if n < 2:
		_ping.text = "1 / 2    •    PRIVATE ROOM"
	else:
		_quality(Net.ping_ms(), Net._quality)
	var details := T.hbox(22)
	if mode == "trials":
		var pic := TextureRect.new()
		pic.texture = Kit.portrait("mastergeorge")
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.custom_minimum_size = Vector2(164, 164)
		details.add_child(pic)
	var description: String = SUMMARY[mode]
	if mode == "story":
		var m := Rules.mission(opt)
		description = "%s    •    %s\n%s" % [str(m.id).to_upper(), m.title, m.objective]
		if not Progress.unlocked(opt.id):
			description += "\nPartner assist only. This mission is locked on your profile."
	var desc := T.paragraph(description, 0, &"small", T.PAPER)
	desc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	desc.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	details.add_child(desc)
	right.add_child(Panel2.make(details, &"top", Vector2(24, 14)))


func _invite() -> void:
	var friends := get_node_or_null("/root/Friends")
	if friends != null:
		friends.open_overlay()
	else:
		App.toast("Share the room code with your friend.")


func _fighter() -> void:
	if Net.state not in [Net.S.WAITING, Net.S.LOBBY]:
		return
	Net.set_ready(false)
	var editor := Editor.new()
	editor.setup_slot(Net.lobby.players[Net.local_slot()], Net.local_slot(), false, [], false, "normal", false, Net.lobby.settings)
	App.push_modal(editor)
	var answer: Variant = await editor.answered
	if answer is String and answer == "apply" and Net.state in [Net.S.WAITING, Net.S.LOBBY]:
		var chosen := editor.selection()
		Net.set_loadout(chosen.char, chosen.rarity, chosen.get("custom", {}))
	App.close_modal(editor)


func _row(left: Node, title: String, values: Array, current: Variant, key: String, locked := false) -> void:
	var row := Cycler.make(title, values, current, _change.bind(key))
	row.name = "Rule_" + key
	row.disabled = not Net.is_host() or locked
	left.add_child(row)


func _campaign_rows(left: Node, opt: Dictionary) -> void:
	var chapters := []
	var missions := []
	var chapter := int(Progress.mission(opt.id).chapter)
	for m: Dictionary in Progress.missions():
		if not Progress.unlocked(m.id) and m.id != opt.id:
			continue
		if int(m.chapter) == chapter:
			missions.append([m.id, str(m.id).to_upper()])
		if chapters.is_empty() or int(chapters[-1][0]) != int(m.chapter):
			chapters.append([int(m.chapter), str(int(m.chapter))])
	_row(left, "Chapter", chapters, chapter, "chapter")
	_row(left, "Mission", missions, opt.id, "id")
	_row(left, "Revival", ON_OFF, opt.revive, "revive", opt.difficulty == "nightmare")
	if Net.is_host():
		_action(left, "Replay Briefing", _change.bind(0, "page"))


func _change(value: Variant, key: String) -> void:
	if not Net.is_host():
		return
	if key not in ["chapter", "id", "difficulty", "revive", "page"]:
		Net.set_match_settings({key: value})
		return
	var opt: Dictionary = Net.lobby.coop.duplicate(true)
	if key == "chapter":
		key = "id"
		for m: Dictionary in Progress.missions():
			if m.chapter == value and Progress.unlocked(m.id):
				value = m.id
				break
	if key == "id":
		if not Progress.unlocked(value):
			return
		opt.page = 0
		opt.choices = Progress.choices()
	opt[key] = value
	Net.set_coop(opt)


func _briefing(left: Node, right: Control, opt: Dictionary) -> void:
	var m := Rules.mission(opt)
	_scene(left, right, m, m.dialogue, opt.page, false, opt.choices)


func _scene(left: Node, right: Control, m: Dictionary, lines: Array, page: int, after: bool, flags: Dictionary) -> void:
	left.add_child(T.paragraph(m.title, 0, &"h2", T.PAPER))
	var choice: Dictionary = m.get("choice", {})
	var has_choice: bool = choice.get("when") == ("after" if after else "before")
	var ask := has_choice and page == lines.size()
	var all := lines.duplicate()
	if has_choice:
		all.append({"speaker": "A choice for the host", "text": choice.ask})
		for option: Dictionary in choice.options:
			if option.value == flags.get(choice.flag):
				all.append_array(option.reply)
				break
	var entry: Dictionary = all[page] if page >= 0 and page < all.size() else {"speaker": "The dojo", "text": m.objective}
	var speaker := str(entry.speaker)
	var id := speaker.to_lower().replace(" ", "")
	if id not in ["tae", "mira", "sol"] and Content.character(id).is_empty():
		id = str(Net.lobby.players[0].char)
	_feature(right, id, speaker, entry.text, after, _plate(m.id, page, lines.size(), after))
	left.add_child(T.paragraph("Chapter %d    •    %s" % [m.chapter, "After the match" if after else "Briefing"], 0, &"small", T.GOLD))
	if not Net.is_host():
		left.add_child(T.paragraph("Your partner is leading the conversation.", 0))
	elif ask:
		for option: Dictionary in choice.options:
			if choice.flag != "honor" or Progress.honor_partners().has(option.value):
				_action(left, option.label, _decide.bind(choice.flag, option.value, page + 1, after))
	else:
		var next := page + 1 if page + 1 < all.size() else -1
		_action(left, "Continue" if next >= 0 else "Finish Scene", _page.bind(next, after), true)
		if next >= 0:
			_action(left, "Skip to Choice" if has_choice and page < lines.size() else "Skip Scene",
				_page.bind(lines.size() if has_choice and page < lines.size() else -1, after))
	_action(left, "Leave Room", _ask_leave)


func _plate(id: String, page: int, count: int, after: bool) -> int:
	if page >= count:
		return -1
	if after:
		match id:
			"c4m15": return 0 if page < 3 else 1
			"c5m15": return 2
			"c6m15", "c7m15": return 3 if page >= count - 2 else -1
			"c8m15": return 5
			"c9m15": return 6 if page < count - 1 else 7
			"c10m15": return 8
			"c11m15": return 9
			"c12m15": return 10
	elif id == "c7m02" and page < 3:
		return 4
	elif page == 0:
		return {"c8m01": 3, "c9m01": 6, "c10m01": 7, "c10m15": 7, "c12m02": 10}.get(id, -1)
	return -1


func _decide(flag: String, value: String, next: int, after: bool) -> void:
	if not Net.is_host() or not Progress.set_flag(flag, value):
		App.toast("Could not save this decision.", &"error")
		return
	_page(next, after)


func _page(next: int, after: bool) -> void:
	if not Net.is_host():
		return
	if after:
		_session.post_page = next
		_session.post_choices = Progress.choices()
		_send({"op": "scene", "page": next, "choices": _session.post_choices})
		_refresh()
	else:
		Net.set_coop(Net.lobby.coop.merged({"page": next, "choices": Progress.choices()}, true))


func _send(msg: Dictionary) -> void:
	_sent = msg.merged({"mid": _session.match_id})
	Net.send_coop(_sent)
	_retry = 1.0


func _results(left: Node, right: Control) -> void:
	_ping.text = "TEAM RESULT"
	var linked: bool = Net.coop_partner_present()
	var ok: bool = _session.verified and linked
	if ok and mode == "story" and result.get("won", false) and not result.get("more", false) and _session.post_page >= 0:
		var m: Dictionary = _session.mission
		if not result.get("lines", []).is_empty() or m.get("choice", {}).get("when") == "after":
			_scene(left, right, m, result.get("lines", []), _session.post_page, true, _session.post_choices)
			return
	var title := str(result.get("title", "VICTORY" if result.get("won") == true else "TRY AGAIN"))
	left.add_child(T.paragraph(title, 0, &"h2", T.GOLD))
	left.add_child(T.paragraph(str(result.get("note", "No result recorded.")), 0))
	if ok and mode == "endless" and _session.run.phase == "pick":
		_picks(left, right)
	else:
		var votes := Net.rematch_votes()
		var voted: bool = votes.size() == 2 and votes[Net.local_slot()] == true
		var caption := "Continue Together" if result.get("more", false) else "Rematch" if mode == "trials" else "Try Again"
		if mode == "endless" and _session.run.phase == "over":
			caption = "New Run"
		if ok:
			_action(left, "Cancel Ready" if voted else caption, Net.vote_rematch.bind(not voted), true)
			if mode == "story" and not voted and Net.is_host() and result.get("won", false) and not result.get("more", false):
				var id := _next_mission(_session.options.id)
				if id != "":
					_action(left, "Next Mission", _next.bind(id))
		var fighter := "mastergeorge" if mode == "trials" else str(Net.lobby.players[Net.local_slot()].char)
		var note := "Both players must confirm to start." if ok else "Return to the dojo to find another partner."
		if voted:
			note = "Waiting for your partner to confirm."
		var heading := "PARTY"
		if ok and mode == "endless":
			var run: Dictionary = _session.run
			heading = "%d WAVES CLEARED" % run.cleared if run.cleared != 1 else "1 WAVE CLEARED"
			note = "%d opponents defeated    •    %d bosses    •    Best combo %d\n%s" % [run.stats.kos, run.stats.bosses, run.stats.combo, note]
		_feature(right, fighter, heading, note)
	_action(left, "Return to Dojo Together" if linked else "Return to Dojo", Net.return_to_lobby)
	_action(left, "Leave Room", _ask_leave)


func _next_mission(id: String) -> String:
	var prior := false
	for m: Dictionary in Progress.missions():
		if prior:
			return m.id if Progress.unlocked(m.id) else ""
		prior = m.id == id
	return ""


func _next(id: String) -> void:
	if Net.is_host() and Progress.unlocked(id):
		Net.set_coop(Net.lobby.coop.merged({"id": id, "choices": Progress.choices(), "page": 0}, true))
		Net.return_to_lobby()


func _picks(left: Node, right: Control) -> void:
	var adapter: GDScript = load(ENDLESS)
	var slot := Net.local_slot()
	var picks: Array = _session.picks
	var offers: Array = adapter.offers(_session, slot)
	left.add_child(T.paragraph("Choose an upgrade for your fighter.", 0, &"small", T.GOLD))
	for i in offers.size():
		var option: Dictionary = offers[i]
		var chosen: bool = picks[slot] == option.id
		_action(left, str(option.name), _pick.bind(option.id), chosen, picks[slot] != "")
		var text := T.vbox(4)
		text.add_child(T.paragraph("%s    /    %s" % [str(option.rarity).to_upper(), option.name], 0, &"label", T.GOLD if chosen else T.PAPER))
		var details: String = option.text
		if not option.synergy.is_empty():
			details += "\n%s   %s" % [option.synergy, option.synergy_text]
		text.add_child(T.paragraph(details, 0, &"small"))
		right.add_child(Panel2.make(text, &"top", Vector2(22, 14)))
	var available: int = _session.run.heroes[slot].rerolls
	if picks[slot] == "" and available > 0:
		_action(left, "Reroll    × %d" % available, _reroll)
	var partner := str(picks[1 - slot])
	left.add_child(T.paragraph("Waiting for your partner’s pick." if partner.is_empty() else "Partner chose " + partner.capitalize(), 0, &"small"))
	if not _session.following.is_empty():
		var votes := Net.rematch_votes()
		var voted: bool = votes.size() == 2 and votes[slot] == true
		_action(left, "Cancel Ready" if voted else "Next Wave", Net.vote_rematch.bind(not voted), true)


func _reroll() -> void:
	if load(ENDLESS).reroll(_session):
		_refresh()


func _pick(id: String) -> void:
	var rolls: int = _session.run.heroes[Net.local_slot()].rolls
	if load(ENDLESS).pick(_session, Net.local_slot(), id, rolls):
		_send({"op": "pick", "id": id, "rolls": rolls})
		_refresh()


func handle_back() -> bool:
	if Net.state == Net.S.OFFLINE:
		return false
	if Net.state == Net.S.RESULTS:
		Net.return_to_lobby()
	elif Net.state == Net.S.CREATING:
		_leave()
	else:
		_ask_leave()
	return true


func _ask_leave() -> void:
	if await App.confirm("Leave this room?", "Your partner will stay behind.", "Leave", "Stay"):
		_leave()


func _leave() -> void:
	_closing = true
	Net.leave_room()
	App.clear_history()
	App.goto(&"coop", {"mode": mode})
