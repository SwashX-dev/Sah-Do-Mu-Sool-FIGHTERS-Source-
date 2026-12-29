extends "res://UI/widgets/screen.gd"
## The Velvet Lounge. This screen submits intent; the service owns rules, authority and every wallet change.

const L := preload("res://UI/Screens/lounge_style.gd")
const Table := preload("res://UI/Screens/lounge_table.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")
const Code := preload("res://UI/widgets/code_entry.gd")
const UpdatePrompt := preload("res://UI/widgets/update_prompt.gd")
const SERVICE := "res://Scripts/lounge/lounge_service.gd"
const Wallet := preload("res://Scripts/lounge/table_wallet.gd")
const NOTICE_MS := 7000
const GAMES := ["blackjack", "roulette", "high_card"]
const TITLES := {"blackjack": "Blackjack", "roulette": "Roulette", "high_card": "High Card"}
const INTRO := {
	"blackjack": "A seat for you. Five for friends.\nPlay your hand against the dealer at our signature six-seat table.",
	"roulette": "One wheel. Thirty-seven possibilities.\nChoose a number or an outside bet and share the same spin with friends.",
	"high_card": "A quick draw around the table.\nAce is high. The highest card wins; matching high cards push.",
}
const RULES := {
	"blackjack": "SIX DECKS · DEALER STANDS ON SOFT 17\n\nGet closer to 21 than the dealer without going over. Aces count as 1 or 11; face cards count as 10. A natural blackjack pays 3:2. Ordinary wins pay 1:1; a push returns the stake.\n\nHit takes a card. Stand ends the hand. Double commits one additional hand stake and takes exactly one card. Split identical ranks into separate hands, up to four. Split aces receive one card each and stand. Split 21 pays 1:1. Double after a non-ace split is allowed. No insurance or surrender.\n\nEach hand has 45 seconds. When the time runs out, it stands.\n\nUse even stakes for exact 3:2 payouts. Hidden hands stay face down until the round ends. Each round requires a new, explicit Ready. There is no automatic wagering.",
	"roulette": "EUROPEAN WHEEL · SINGLE ZERO\n\nAll 37 pockets (0–36) are equally likely. Red/black, odd/even and 1–18/19–36 win on 18 of 37 outcomes (48.65%) and pay 1:1. Zero loses on every outside even-money bet.\n\nDozens and columns win on 12 of 37 outcomes (32.43%) and pay 2:1. A straight number wins on 1 of 37 outcomes (2.70%) and pays 35:1. Payout ratios describe profit; your original stake is also returned on a win.\n\nChoose one betting area, confirm your stake, then Ready. The host spins for ready players. Every new spin needs a fresh commitment. The wheel animation displays the shared result.",
	"high_card": "SHARED 52-CARD DECK · ACE HIGH\n\nEach ready player draws one card. Ranks rise from 2 to 10, Jack, Queen, King, Ace. Suits have no priority. The highest eligible card wins 1:1 from the house. Players tied for highest push; lower cards lose.\n\nWhen playing alone, your card is compared with the dealer's card. In multiplayer there is no pooled pot and no transfer between players. Cards stay hidden until the reveal.\n\nChoose a stake and Ready. The host draws when the table is ready. Every round needs a fresh commitment.",
}

var _service: Node
var _view: Dictionary = {}
var _setup: Control
var _play: Control
var _table: Table
var _setup_game := "blackjack"
var _networked := false
var _connecting := false
var _closing := false
var _confirmation := false
var _options: Dictionary = {}
var _choice: Variant = "red"
var _setup_title: Label
var _setup_intro: Label
var _setup_rules: Label
var _free_button: Button
var _limit: SpinBox
var _room_button: Button
var _friends_button: Button
var _balance: Label
var _status: Label
var _notice: Label
var _rail_status: Label
var _stake: SpinBox
var _selection: Label
var _roulette: Control
var _join_box: Control
var _code: Control
var _join_button: Button
var _first: Control
var _start_buttons: Array[Button] = []
var _game_buttons: Dictionary = {}
var _play_tabs: Dictionary = {}
var _actions: Dictionary = {}
var _overlay: Control
var _overlay_text: Label
var _overlay_title: Label
var _overlay_close: Button
var _overlay_scroll: ScrollContainer
var _overlay_restore: Control
var _practice: Button
var _history: Button
var _notice_until := 0
var _closing_note := ""
var _focus_parked := false
var _seen_session := ""
var _turn_shown := -1


func _ready() -> void:
	bg = &"none"
	var background := ColorRect.new()
	background.color = L.INK
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(T.full(background))
	var margin := MarginContainer.new()
	T.full(margin)
	margin.add_theme_constant_override(&"margin_left", 56)
	margin.add_theme_constant_override(&"margin_right", 56)
	margin.add_theme_constant_override(&"margin_top", 28)
	margin.add_theme_constant_override(&"margin_bottom", 28)
	add_child(margin)
	var root := T.vbox(16)
	margin.add_child(root)
	_build_header(root)
	_status = L.label("YOUR EVENING. YOUR TABLE.", 19, L.GOLD)
	root.add_child(_status)
	_setup = _build_setup()
	_setup.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_setup)
	_play = _build_table()
	_play.visible = false
	_play.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_play)
	_notice = L.paragraph("Fictional gameplay currency only. Coin-free practice is always available.", 20)
	root.add_child(_notice)
	var foot := T.hbox(14)
	var keys := Prompts.new()
	keys.set_prompts([[&"nav", "Move"], [&"ui_accept", "Select"], [&"ui_cancel", "Back", func() -> void: App.back()]])
	foot.add_child(keys)
	root.add_child(foot)
	_build_overlay()
	Net.state_changed.connect(_on_network_state)
	Net.room_error.connect(_on_network_error)
	Net.lobby_changed.connect(func(_lobby: Dictionary) -> void:
		_refresh_room()
		if _connecting:
			_on_network_state(Net.state))
	Net.room_created.connect(func(_code_value: String) -> void: _refresh_room())
	Save.profile_changed.connect(_refresh_balance)
	_select_setup_game("blackjack")
	_refresh_balance()


func _build_header(root: VBoxContainer) -> void:
	var row := T.hbox(20)
	var title := L.label("THE VELVET LOUNGE", 56, L.PAPER, &"display")
	row.add_child(title)
	row.add_child(T.grow())
	_balance = L.label("", 24, L.GOLD, &"strong")
	_balance.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_balance)
	_room_button = L.button("Copy invite", _copy_code)
	_room_button.visible = false
	row.add_child(_room_button)
	_friends_button = L.button("Friends", Friends.open_overlay)
	_friends_button.visible = false
	row.add_child(_friends_button)
	row.add_child(L.button("Rules", _show_rules))
	row.add_child(L.button("Leave", _back))
	root.add_child(row)


func _build_setup() -> Control:
	var row := T.hbox(28)
	var left := T.vbox(20)
	left.custom_minimum_size.x = 700
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(left)
	_setup_title = L.label("A place at the table.", 64, L.PAPER, &"display")
	left.add_child(_setup_title)
	_setup_intro = L.paragraph("", 25)
	left.add_child(_setup_intro)
	var hero := TextureRect.new()
	hero.texture = T.art("res://Assets/Lounge/velvet_table.webp")
	hero.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	hero.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	hero.custom_minimum_size.y = 130
	hero.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hero.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.add_child(hero)
	for game: String in GAMES:
		var b := L.button("%s   ·   %s" % [TITLES[game], {"blackjack": "The signature table", "roulette": "A shared spin", "high_card": "A quick draw"}[game]], func() -> void: _select_setup_game(game))
		b.custom_minimum_size.y = 64
		_game_buttons[game] = b
		left.add_child(b)
		if _first == null:
			_first = b
	var right := T.vbox(16)
	right.custom_minimum_size.x = 800
	var panel := L.panel(T.scroll(right), 28)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(panel)
	right.add_child(L.label("SET YOUR TABLE", 29, L.GOLD, &"display"))
	_free_button = L.button("✓  Coin-free practice", _toggle_setup_mode, true)
	right.add_child(_free_button)
	right.add_child(L.paragraph("Practice chips never change your earned golden coins. Select to switch modes before opening a table.", 22))
	var limits := T.hbox(18)
	limits.add_child(L.label("Session spending limit", 22))
	_limit = L.number_input(5000, 100, 50000, 100)
	limits.add_child(_limit)
	right.add_child(limits)
	right.add_child(L.paragraph("A cap on all committed stakes, including doubles and splits. You can start a new practice table at any time between rounds.", 20))
	_setup_rules = L.paragraph("", 22, L.PAPER)
	right.add_child(_setup_rules)
	var starts := T.hbox(12)
	for option: Dictionary in [{"name": "Play solo", "action": _start_solo}, {"name": "Private room", "action": _host_room}, {"name": "Join friends", "action": _show_join}]:
		var b := L.button(option.name, option.action, option.name == "Play solo")
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_start_buttons.append(b)
		starts.add_child(b)
	right.add_child(starts)
	_join_box = T.vbox(14)
	_join_box.visible = false
	_join_box.add_child(L.label("Enter your friend's room code", 25, L.PAPER, &"strong"))
	_code = Code.new()
	_code.completed.connect(_join_room)
	_code.code_changed.connect(func(_value: String) -> void: _join_button.disabled = not _code.is_complete())
	_join_box.add_child(_code)
	var join_actions := T.hbox(12)
	_join_button = L.button("Join lounge", func() -> void: _join_room(_code.code()), true)
	_join_button.disabled = true
	join_actions.add_child(_join_button)
	join_actions.add_child(L.button("Paste code", func() -> void:
		_code.set_code(DisplayServer.clipboard_get())
		_code.grab_focus()))
	join_actions.add_child(L.button("Cancel", _cancel_join))
	_join_box.add_child(join_actions)
	right.add_child(_join_box)
	return row


func _build_table() -> Control:
	var row := T.hbox(20)
	var left := T.vbox(12)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(left)
	var tabs := T.hbox(10)
	for game: String in GAMES:
		var b := L.button(TITLES[game], func() -> void: _change_game(game))
		_play_tabs[game] = b
		tabs.add_child(b)
	tabs.add_child(T.grow())
	_history = L.button("Round history", _show_history)
	tabs.add_child(_history)
	left.add_child(tabs)
	_table = Table.new()
	_table.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_table.custom_minimum_size = Vector2(900, 550)
	_table.choice_selected.connect(_choose)
	_table.motion_finished.connect(func() -> void:
		_refresh_actions()
		_refresh_balance()
		if str(_view.get("phase", "")) == "settled":
			_rail_status.text = _settled_text())
	left.add_child(_table)
	var rail := T.vbox(14)
	rail.custom_minimum_size.x = 344
	var panel := L.panel(T.scroll(rail), 22)
	panel.custom_minimum_size.x = 394
	row.add_child(panel)
	_rail_status = L.paragraph("Choose a stake to begin.", 26, L.PAPER)
	rail.add_child(_rail_status)
	rail.add_child(L.label("YOUR STAKE", 19, L.GOLD, &"strong"))
	_stake = L.number_input(100, 10, 1000, 2)
	rail.add_child(_stake)
	var chips := T.hbox(6)
	for amount in [10, 50, 100, 500]:
		var b := L.button(str(amount), func() -> void: _stake.value = amount)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override(&"font_size", 20)
		chips.add_child(b)
	rail.add_child(chips)
	_roulette = T.vbox(10)
	_selection = L.paragraph("Red · pays 1:1 · 18/37", 20, L.GOLD)
	_roulette.add_child(_selection)
	var choices := GridContainer.new()
	# Three columns keep the deal button on screen. Large text needs the wider cells.
	choices.columns = 3 if T.text_scale() < 1.2 else 2
	choices.add_theme_constant_override(&"h_separation", 6)
	choices.add_theme_constant_override(&"v_separation", 6)
	for option: Array in [["Red", "red"], ["Black", "black"], ["1 – 18", "low"], ["Even", "even"], ["Odd", "odd"], ["19 – 36", "high"], ["1st dozen", "dozen1"], ["2nd dozen", "dozen2"], ["3rd dozen", "dozen3"], ["Column 1", "column1"], ["Column 2", "column2"], ["Column 3", "column3"]]:
		var b := L.button(option[0], func() -> void: _choose(option[1]))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override(&"font_size", 20)
		choices.add_child(b)
	_roulette.add_child(choices)
	rail.add_child(_roulette)
	_add_action(rail, "ready", "Ready · confirm stake", _ready_wager, true)
	_add_action(rail, "cancel", "Withdraw ready stake", func() -> void: _send({"action": "cancel"}))
	_add_action(rail, "deal", "Deal ready players", func() -> void: _send({"action": "deal"}), true)
	var plays := GridContainer.new()
	plays.columns = 2
	plays.add_theme_constant_override(&"h_separation", 8)
	plays.add_theme_constant_override(&"v_separation", 8)
	rail.add_child(plays)
	_add_action(plays, "hit", "Hit", func() -> void: _send({"action": "hit"}), true)
	_add_action(plays, "stand", "Stand", func() -> void: _send({"action": "stand"}))
	_add_action(plays, "double", "Double", func() -> void: _extra_commit("double"))
	_add_action(plays, "split", "Split", func() -> void: _extra_commit("split"))
	_add_action(rail, "next", "Next round", func() -> void: _send({"action": "next"}), true)
	_practice = L.button("Switch to practice", _switch_practice)
	rail.add_child(_practice)
	rail.add_child(L.paragraph("Every round needs your Ready. Stakes and extra commitments are confirmed before they are locked.", 19))
	return row


func _add_action(parent: Control, id: String, text: String, callback: Callable, primary: bool = false) -> void:
	var b := L.button(text, callback, primary)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_actions[id] = b
	parent.add_child(b)


func _build_overlay() -> void:
	_overlay = Control.new()
	T.full(_overlay)
	_overlay.visible = false
	_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_overlay)
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.82)
	_overlay.add_child(T.full(shade))
	var margin := MarginContainer.new()
	T.full(margin)
	margin.add_theme_constant_override(&"margin_left", 260)
	margin.add_theme_constant_override(&"margin_right", 260)
	margin.add_theme_constant_override(&"margin_top", 95)
	margin.add_theme_constant_override(&"margin_bottom", 95)
	_overlay.add_child(margin)
	var v := T.vbox(22)
	margin.add_child(L.panel(v, 36))
	_overlay_title = L.label("Table rules", 48, L.GOLD, &"display")
	v.add_child(_overlay_title)
	_overlay_text = L.paragraph("", 27, L.PAPER)
	_overlay_scroll = T.scroll(_overlay_text)
	v.add_child(_overlay_scroll)
	_overlay_close = L.button("Return to the lounge", _close_overlay, true)
	v.add_child(_overlay_close)
	_overlay_close.focus_next = _overlay_close.get_path()
	_overlay_close.focus_previous = _overlay_close.get_path()
	_overlay_close.gui_input.connect(func(event: InputEvent) -> void:
		if event.is_action_pressed(&"ui_down", true) or event.is_action_pressed(&"ui_up", true):
			_overlay_scroll.scroll_vertical += 90 if event.is_action_pressed(&"ui_down", true) else -90
			_overlay_close.accept_event())


func enter(args: Dictionary) -> void:
	App.clear_history()
	_return_unstarted_stake()
	if args.has("game") and str(args.game) in GAMES:
		_select_setup_game(str(args.game))
	if Net.state in [Net.S.WAITING, Net.S.LOBBY] and bool(Net.lobby.get("lounge", false)):
		_networked = true
		_open_table(true)
	elif args.has("code"):
		_show_join()
		_code.set_code(str(args.code))
	if args.has("error"):
		_set_notice(str(args.error), true)


func leave() -> void:
	_closing = true
	if is_instance_valid(_service):
		_service.close()
	if _networked or _connecting:
		Net.leave_room()


func first_focus() -> Control:
	return _actions.get("ready", _first) if _play.visible else _first


func handle_back() -> bool:
	_back()
	return true


func _select_setup_game(game: String) -> void:
	_setup_game = game
	_setup_title.text = {"blackjack": "A place at the table.", "roulette": "Let the evening turn.", "high_card": "Make it a quick draw."}[game]
	_setup_intro.text = INTRO[game]
	_setup_rules.text = str(RULES[game]).split("\n\n")[0] + "\n\n" + str(RULES[game]).split("\n\n")[1] + "\n\nOpen Rules for the complete table rules before playing."
	for key: String in _game_buttons:
		_game_buttons[key].add_theme_stylebox_override(&"normal", L.box(L.VELVET, L.GOLD, 14, 8) if key == game else L.box(L.PANEL, Color("59424a"), 14, 8))


## A game that closed between Ready and the deal still holds that stake. A locked stake waits for
## the table, because a friend's room may still have the result.
func _return_unstarted_stake() -> void:
	var wallet := Wallet.new()
	wallet.bind(Save)
	var held := wallet.active()
	if held.is_empty() or held.get("locked", false):
		return
	var golden := not wallet.free_play()
	if bool(wallet.recover().ok) and golden:
		_set_notice("Your last round never started. Your stake of %d golden coins was returned." % int(held.get("stake", 0)))


func _set_setup_mode(free: bool) -> void:
	_options.free_play = free
	_free_button.text = "✓  Coin-free practice" if free else "Golden coins · earned in gameplay"


func _toggle_setup_mode() -> void:
	var free := not bool(_options.get("free_play", true))
	_set_setup_mode(free)
	_set_notice("Practice chips are separate from your earned balance." if free else "Each coin commitment requires confirmation. Your spending limit applies to all stakes, doubles and splits.")


func _start_solo() -> void:
	if _connecting:
		return
	_networked = false
	_open_table(false)


func _host_room() -> void:
	if _connecting or UpdatePrompt.required_for_online():
		if UpdatePrompt.required_for_online():
			UpdatePrompt.open()
		return
	_set_connecting(true, "Opening your private lounge…")
	_networked = true
	var eq := Save.equipped()
	Net.create_room({"lounge": true, "char": str(eq.get("char", "noel")), "rarity": str(eq.get("rarity", "standard"))})
	Net.set_loadout(str(eq.get("char", "noel")), str(eq.get("rarity", "standard")))


func _show_join() -> void:
	_join_box.visible = true
	_code.grab_focus()


func _join_room(code_value: String) -> void:
	if _connecting or code_value.length() != 6:
		return
	if UpdatePrompt.required_for_online():
		UpdatePrompt.open()
		return
	_set_connecting(true, "Joining your friend's lounge…")
	_networked = true
	Net.join_room(code_value)
	var eq := Save.equipped()
	Net.set_loadout(str(eq.get("char", "noel")), str(eq.get("rarity", "standard")))


func _cancel_join() -> void:
	if _connecting:
		_connecting = false
		Net.leave_room()
	_networked = false
	_set_connecting(false)
	_join_box.visible = false
	_first.grab_focus()


func _set_connecting(value: bool, message: String = "") -> void:
	_connecting = value
	for b in _start_buttons:
		b.disabled = value
	_join_button.disabled = value or not _code.is_complete()
	if not message.is_empty():
		_set_notice(message)


func _on_network_state(value: int) -> void:
	if _closing:
		return
	if _connecting and value in [Net.S.WAITING, Net.S.LOBBY]:
		if not bool(Net.lobby.get("lounge", false)):
			if value == Net.S.LOBBY:
				_connecting = false
				_networked = false
				Net.leave_room()
				_set_connecting(false)
				_set_notice("This code belongs to a fighting room. Join it from Play Online.", true)
			return
		_set_connecting(false)
		_open_table(true)
	elif value == Net.S.OFFLINE and _networked and not _connecting and str(_view.get("phase", "")) != "closed":
		_set_notice("The lounge connection closed. Finish reviewing the round, then return to setup.", true)
	_refresh_room()


func _on_network_error(_kind: String, message: String) -> void:
	if not _networked and not _connecting:
		return
	_set_connecting(false)
	if not _play.visible:
		_networked = false
	elif not _closing_note.is_empty():
		message += " " + _closing_note
	_set_notice(message, true)


func _open_table(online: bool) -> void:
	if is_instance_valid(_service):
		return
	var script := load(SERVICE) as GDScript
	if script == null or not script.can_instantiate():
		_set_notice("The lounge service could not be loaded. Return to the menu and try again.", true)
		return
	_service = script.new()
	add_child(_service)
	_service.configure(Save, Net if online else null)
	_service.changed.connect(_on_view)
	_closing_note = ""
	_seen_session = ""
	_service.notice.connect(func(message: String) -> void:
		_closing_note = message
		_set_notice(message))
	_service.failed.connect(_service_failed)
	_options.merge({"game": _setup_game, "session_limit": int(_limit.value), "max_bet": mini(1000, int(_limit.value))}, true)
	if not _options.has("free_play"):
		_options.free_play = true
	var result: Dictionary = _service.open(_options.duplicate(true))
	if not bool(result.get("ok", false)):
		_service_failed(str(result.get("error", "Could not open the table.")))
		_service.queue_free()
		_service = null
		if online:
			# Without a table, the room behind it must not stay open.
			_closing = true
			Net.leave_room()
			_closing = false
			_networked = false
			_refresh_room()
		return
	_setup.visible = false
	_play.visible = true
	_on_view(_service.view())
	_refresh_room()
	_focus_action.call_deferred()


func _on_view(view: Dictionary) -> void:
	_view = view.duplicate(true)
	_table.set_view(_view)
	_refresh_actions()
	_refresh_balance()
	var phase := str(_view.get("phase", "betting"))
	var game := str(_view.get("game", "blackjack"))
	_setup_game = game
	_status.text = "%s  /  %s  /  ROUND %s" % [str(TITLES.get(game, game)).to_upper(), "COIN-FREE PRACTICE" if bool(_view.get("free_play", true)) else "GOLDEN COINS", str(_view.get("round_id", 1))]
	var me := _local_player()
	var spent := int(_view.get("spent", me.get("spent", 0)))
	var limit := int(_view.get("session_limit", 5000))
	var maximum := mini(int(_view.get("max_bet", 1000)), mini(int(_view.get("balance", 0)), maxi(0, limit - spent)))
	_stake.max_value = maxi(10, maximum - maximum % 2)
	_roulette.visible = game == "roulette"
	var turn: Dictionary = _view.get("turn", {})
	var turn_name := "another player"
	for p: Dictionary in _view.get("players", []):
		if int(p.get("slot", -1)) == int(turn.get("slot", -2)):
			turn_name = str(p.get("name", "Player"))
	match phase:
		"betting":
			_rail_status.text = "You're ready. Waiting for the host." if bool(me.get("ready", false)) else "Choose a stake. Take your seat."
			if _is_host() and bool(me.get("ready", false)):
				_rail_status.text = "Ready to deal. Invite friends or begin."
		"playing":
			_rail_status.text = _turn_text(turn_name)
		"settled":
			_rail_status.text = _settled_text()
		"closed":
			_rail_status.text = "Table closed. Return to setup to play again."
	if bool(_view.get("pending", false)):
		_rail_status.text = "Confirming with the table…"
	var session := str(_view.get("session_id", ""))
	if not session.is_empty() and session != _seen_session:
		_seen_session = session
		if not _is_host() and not bool(_view.get("free_play", true)) and bool(_options.get("free_play", true)):
			_set_notice("The host set this table to golden coins. Each stake asks for your confirmation, or you can switch to practice.")
	_show_session()
	if str(_view.get("session_id", "")).is_empty() and _networked:
		_rail_status.text = "Joining the table…\nWaiting for the host's rules."


## The running total. A message somebody still has to read stays in its place for a while.
func _show_session() -> void:
	if str(_view.get("phase", "")) == "closed" or Time.get_ticks_msec() < _notice_until:
		return
	_notice_until = 0
	var free := bool(_view.get("free_play", true))
	_notice.text = "Session committed: %d / %d %s. %s" % [int(_view.get("spent", _local_player().get("spent", 0))), int(_view.get("session_limit", 5000)), "practice chips" if free else "coins", "Earned coins are untouched." if free else "New stakes always require confirmation."]
	_notice.add_theme_color_override(&"font_color", L.MUTED)


func _process(_delta: float) -> void:
	if _play == null or not _play.visible or _view.is_empty():
		return
	if _notice_until > 0 and Time.get_ticks_msec() >= _notice_until:
		_show_session()
	if str(_view.get("phase", "")) != "playing" or bool(_view.get("pending", false)) or not is_instance_valid(_service):
		return
	var left := int(_service.turn_left())
	if left != _turn_shown:
		_turn_shown = left
		_rail_status.text = _turn_text()


func _turn_text(turn_name: String = "") -> String:
	var turn: Dictionary = _view.get("turn", {})
	var local := int(turn.get("slot", -1)) == int(_view.get("local_slot", 0))
	if turn_name.is_empty():
		turn_name = "another player"
		for p: Dictionary in _view.get("players", []):
			if int(p.get("slot", -1)) == int(turn.get("slot", -2)):
				turn_name = str(p.get("name", "Player"))
	var text := "Your turn · hand %d" % (int(turn.get("hand", 0)) + 1) if local else "Waiting for %s…" % turn_name
	var left: int = _service.turn_left() if is_instance_valid(_service) else -1
	return text if left < 0 else text + "\n%d seconds left" % left


func _refresh_actions() -> void:
	if _view.is_empty():
		return
	var legal: Array = _view.get("legal_actions", [])
	var phase := str(_view.get("phase", "betting"))
	var locked: bool = bool(_view.get("pending", false)) or _confirmation or _table.motion_active()
	var focus := get_viewport().gui_get_focus_owner()
	for id: String in _actions:
		var b: Button = _actions[id]
		b.visible = (id in ["ready", "cancel", "deal"] and phase == "betting") or (id in ["hit", "stand", "double", "split"] and phase == "playing") or (id == "next" and phase == "settled" and _is_host())
		if id in ["cancel", "deal"] and not legal.has(id):
			b.visible = false
		b.disabled = locked or not legal.has(id)
	_actions.deal.text = "Spin for ready players" if str(_view.get("game", "")) == "roulette" else ("Draw ready players" if str(_view.get("game", "")) == "high_card" else "Deal ready players")
	_stake.editable = legal.has("ready") and not locked
	for game: String in _play_tabs:
		_play_tabs[game].disabled = locked or not _is_host() or not legal.has("settings") or game == str(_view.get("game", ""))
	_practice.visible = not bool(_view.get("free_play", true))
	_practice.disabled = locked or phase not in ["betting", "settled", "closed"]
	_history.disabled = _table.motion_active()
	if is_instance_valid(focus) and _actions.values().has(focus) and (not focus.visible or focus.disabled):
		_focus_action.call_deferred()
	elif _focus_parked and (focus == null or focus == _history) and _actions.values().any(func(b: Button) -> bool: return b.visible and not b.disabled):
		_focus_action.call_deferred()


func _focus_action() -> void:
	if _overlay.visible or _confirmation or not _play.visible:
		return
	_focus_parked = false
	for id: String in ["hit", "stand", "ready", "deal", "next", "cancel"]:
		var b: Button = _actions[id]
		if b.visible and not b.disabled:
			b.grab_focus()
			return
	# Nothing to press yet. The focus comes back as soon as there is.
	_focus_parked = true
	_history.grab_focus()


func _ready_wager() -> void:
	var amount := int(_stake.value)
	var choice: Variant = _choice.duplicate(true) if _choice is Dictionary else _choice
	var detail := "%d %s" % [amount, _currency()]
	if str(_view.get("game", "")) == "roulette":
		detail += " on " + _choice_text(choice)
	if await _confirm_commit("Confirm your stake", "Commit %s for this round?\n\nYou may withdraw before the deal. Once the round starts, the stake is locked." % detail, amount):
		_send({"action": "ready", "amount": amount, "choice": choice, "confirm": true})


func _extra_commit(action: String) -> void:
	var me := _local_player()
	var hands: Array = me.get("hands", [])
	var index := int((_view.get("turn", {}) as Dictionary).get("hand", -1))
	if index < 0 or index >= hands.size():
		return
	var amount := int((hands[index] as Dictionary).get("bet", 0))
	if await _confirm_commit("%s your hand?" % action.capitalize(), "Commit an additional %d %s?\n\n%s" % [amount, _currency(), "You receive exactly one more card and stand." if action == "double" else "Your pair becomes two separate hands with an equal stake on each."], amount):
		_send({"action": action, "confirm": true})


func _confirm_commit(title: String, message: String, amount: int) -> bool:
	if _confirmation or amount <= 0 or bool(_view.get("pending", false)):
		return false
	var before := _commit_key()
	_confirmation = true
	_refresh_actions()
	var accepted := await App.confirm(title, message, "Commit %d" % amount, "Keep choosing")
	_confirmation = false
	_refresh_actions()
	if not is_instance_valid(_service) or _closing:
		return false
	if accepted and before != _commit_key():
		_set_notice("The table changed while you were confirming. Review your stake and confirm again.", true)
		return false
	return accepted


## What a confirmation depends on. Other seats getting ready must not cancel it.
func _commit_key() -> String:
	var phase := str(_view.get("phase", ""))
	var me := _local_player()
	return str([_view.get("session_id", ""), _view.get("round_key", _view.get("round_id", 0)), phase, _view.get("game", ""), _view.get("free_play", true), _view.get("max_bet", 0), me.get("ready", false), [_view.get("turn", {}), me.get("hands", [])] if phase == "playing" else []])


func _send(command: Dictionary) -> void:
	if not is_instance_valid(_service) or _confirmation:
		return
	var result: Dictionary = _service.submit(command)
	if not bool(result.get("ok", false)):
		_service_failed(str(result.get("error", "Action unavailable")))


func _change_game(game: String) -> void:
	if not _is_host() or not (_view.get("legal_actions", []) as Array).has("settings"):
		return
	_send({"action": "settings", "game": game, "free_play": bool(_view.get("free_play", true))})


func _switch_practice() -> void:
	if _is_host():
		if (_view.get("legal_actions", []) as Array).has("settings"):
			_send({"action": "settings", "free_play": true, "game": str(_view.get("game", "blackjack"))})
		else:
			_set_notice("Withdraw your ready stake or start the next round before changing the table mode.")
	else:
		if await App.confirm("Open a practice table?", "You will leave this private room and open a solo table with practice chips. Any unstarted stake is returned.", "Open practice", "Stay"):
			if _return_to_setup():
				_set_setup_mode(true)
				_start_solo()


func _choose(choice: Variant) -> void:
	if not (_view.get("legal_actions", []) as Array).has("ready") or bool(_view.get("pending", false)):
		return
	_choice = choice
	_table.set_choice(choice)
	_selection.text = _choice_text(choice)


func _choice_text(choice: Variant) -> String:
	if choice is Dictionary:
		return "%d · pays 35:1 · 1/37" % int(choice.get("number", 0))
	var key := str(choice)
	var label := str({"low": "1–18", "high": "19–36", "dozen1": "1st dozen", "dozen2": "2nd dozen", "dozen3": "3rd dozen", "column1": "Column 1", "column2": "Column 2", "column3": "Column 3"}.get(key, key.capitalize()))
	return label + (" · pays 2:1 · 12/37" if key.begins_with("dozen") or key.begins_with("column") else " · pays 1:1 · 18/37")


func _local_player() -> Dictionary:
	for p: Dictionary in _view.get("players", []):
		if int(p.get("slot", -1)) == int(_view.get("local_slot", 0)):
			return p
	return {}


func _is_host() -> bool:
	return int(_view.get("local_slot", 1 if _networked and not Net.is_host() else 0)) == 0


func _currency() -> String:
	return "practice chips" if bool(_view.get("free_play", true)) else "golden coins"


func _refresh_balance() -> void:
	if _play.visible and _table.motion_active():
		return # The new balance would tell the result before the ball does.
	if not _view.is_empty() and _play.visible:
		_balance.text = "%s  %s" % [Kit.comma(int(_view.get("balance", 0))), "PRACTICE CHIPS" if bool(_view.get("free_play", true)) else "GOLDEN COINS"]
	else:
		_balance.text = "%s  GOLDEN COINS" % Kit.comma(int(Save.profile.get("coins", 0)))


func _refresh_room() -> void:
	var code_value := str(Net.lobby.get("code", ""))
	_room_button.visible = _networked and not code_value.is_empty()
	_friends_button.visible = _room_button.visible
	_room_button.text = "INVITE  " + code_value
	_room_button.tooltip_text = "Copy this private room code and send it to friends."


func _copy_code() -> void:
	var code_value := str(Net.lobby.get("code", ""))
	if not code_value.is_empty():
		DisplayServer.clipboard_set(code_value)
		_set_notice("Room code copied. Friends can join from The Velvet Lounge → Join friends.")


func _settled_text() -> String:
	var text := _result_text()
	if _table.motion_active():
		return text
	if not _is_host():
		return text + "\nWaiting for the host to start the next round."
	if int(_view.get("round_id", 1)) >= int((_view.get("rules", {}) as Dictionary).get("max_rounds", 100)):
		return text + "\nThis table has reached its round limit. Leave and open a new one to keep playing."
	return text


func _result_text() -> String:
	var result: Dictionary = _view.get("result", {})
	var game := str(_view.get("game", "blackjack"))
	var local_result := _result_player(result)
	var labels := PackedStringArray()
	for outcome: Variant in local_result.get("outcomes", []):
		labels.append(str(outcome).replace("_", " ").capitalize())
	var net := int(local_result.get("net", 0))
	var summary := " · ".join(labels)
	if not local_result.is_empty():
		summary += "\n%s%d %s" % ["+" if net > 0 else "", net, _currency()]
	else:
		summary = "Round complete."
	if game == "roulette":
		var n := int(result.get("number", result.get("winning_number", -1)))
		return "The ball is settling…" if _table.motion_active() else ("Result: %d\n%s" % [n, summary] if n >= 0 else summary)
	return summary


func _result_player(result: Dictionary) -> Dictionary:
	for player: Dictionary in result.get("players", []):
		if int(player.get("slot", -1)) == int(_view.get("local_slot", 0)):
			return player
	return {}


func _show_rules() -> void:
	var game := str(_view.get("game", _setup_game))
	_open_overlay(str(TITLES.get(game, "Table")) + " · Rules", str(RULES.get(game, "")) + "\n\nSESSION CARE\nOnly fictional gameplay currency is used. Coin-free practice is available. No borrowing, negative balances, real-money features, or direct player transfers. Every commitment counts toward your session limit. Leave between rounds; disconnecting during a locked round may forfeit that stake.")


func _show_history() -> void:
	var lines := PackedStringArray()
	var history: Array = _view.get("history", [])
	for i in range(history.size() - 1, -1, -1):
		var entry: Dictionary = history[i]
		var game := str(entry.get("game", _view.get("game", "blackjack")))
		var detail := str(entry.get("summary", entry.get("outcome", "Round settled")))
		var result: Dictionary = entry.get("result", entry)
		var local_result := _result_player(result)
		if not local_result.is_empty():
			var outcomes := PackedStringArray()
			for outcome: Variant in local_result.get("outcomes", []):
				outcomes.append(str(outcome).replace("_", " ").capitalize())
			var net := int(local_result.get("net", 0))
			detail = "%s · %s%d %s · stake %d" % [" / ".join(outcomes), "+" if net > 0 else "", net, _currency(), int(local_result.get("stake", 0))]
		if game == "roulette":
			detail = "Pocket %s · %s" % [str(result.get("number", "—")), detail]
		var round_id := str(entry.get("round_id", str(entry.get("round_key", str(i + 1))).get_slice(":", 1)))
		lines.append("ROUND %s  ·  %s\n%s" % [round_id, str(TITLES.get(game, game)), detail])
	_open_overlay("Round history", "\n\n".join(lines) if not lines.is_empty() else "Your completed rounds will appear here. Each new round starts only after a fresh Ready.")


func _open_overlay(title: String, text: String) -> void:
	_overlay_restore = get_viewport().gui_get_focus_owner()
	_overlay_title.text = title
	_overlay_text.text = text
	_overlay_scroll.scroll_vertical = 0
	_overlay.visible = true
	_overlay_close.grab_focus()


func _close_overlay() -> void:
	_overlay.visible = false
	if is_instance_valid(_overlay_restore) and _overlay_restore.is_visible_in_tree():
		_overlay_restore.grab_focus()
	else:
		first_focus().grab_focus()


func _set_notice(message: String, error: bool = false) -> void:
	_notice.text = message
	_notice_until = Time.get_ticks_msec() + NOTICE_MS
	_notice.add_theme_color_override(&"font_color", Color("f2b4ac") if error else L.MUTED)


func _service_failed(code_value: String) -> void:
	var friendly := {
		"coins": "Your balance is too low for that commitment. Lower your stake or switch to practice.",
		"limit": "This commitment exceeds your session limit. Lower the stake or switch to practice.",
		"turn": "Please wait for your turn.",
		"busy": "The table is confirming a previous action. Please wait a moment.",
		"save": "The table could not save this transaction. No new action was accepted; please try again.",
		"wager": "Choose a stake from 10 up to the table maximum.",
		"even_wager": "Blackjack stakes must be even so 3:2 payouts stay exact.",
		"round_active": "Finish this round before leaving the table.",
		"not_ready": "The table is still synchronizing with the host.",
		"stake": "Choose a stake from 10 up to the table maximum.",
		"choice": "Choose a number or an outside bet first.",
		"number": "Choose a number or an outside bet first.",
		"split": "Only two cards of the same rank can be split.",
		"round_limit": "This table has reached its round limit. Open a new table to keep playing.",
		"seat": "There is no free seat at this table.",
		"confirmation": "Please confirm your stake first.",
		"authorization": "Only the host can do that.",
		"locked": "Stakes are locked for this round.",
		"phase": "The table has moved on. Wait for the next round.",
		"round": "The table has moved on. Wait for the next round.",
		"timeout": "A player did not answer in time. Stakes that were not in play were returned.",
	}
	_set_notice(str(friendly.get(code_value, "That action is not available right now.")), true)


func _back() -> void:
	if _confirmation:
		return
	if _overlay.visible:
		_close_overlay()
		return
	if _connecting or (_join_box.visible and _setup.visible):
		_cancel_join()
		return
	if _play.visible:
		if is_instance_valid(_service) and not _service.can_close():
			_set_notice("Finish the current round before leaving. Stakes are locked until it ends.", true)
			return
		if _networked:
			_confirmation = true
			var accepted := await App.confirm("Leave this lounge?", "Unstarted stakes are returned. " + ("As host, leaving closes the private table for everyone." if _is_host() else "You can rejoin with the room code."), "Leave table", "Stay")
			_confirmation = false
			if not accepted:
				return
		_return_to_setup()
	else:
		App.goto(&"menu")


func _return_to_setup() -> bool:
	if is_instance_valid(_service):
		var result: Dictionary = _service.close()
		if not bool(result.get("ok", false)):
			_service_failed(str(result.get("error", "Unable to close table")))
			return false
		_service.queue_free()
		_service = null
	_closing = true
	if _networked:
		Net.leave_room()
	_closing = false
	_networked = false
	_view.clear()
	_play.visible = false
	_setup.visible = true
	_status.text = "YOUR EVENING. YOUR TABLE."
	_select_setup_game(_setup_game)
	_refresh_balance()
	_refresh_room()
	_set_notice("Your table is closed. Choose a game or open a new practice table.")
	_first.grab_focus()
	return true
