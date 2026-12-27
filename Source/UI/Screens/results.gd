extends "res://UI/widgets/screen.gd"
## Match results. enter({"result", "award", "cfg", "online"}). The award was already paid and saved by Economy.

const Kit = preload("res://UI/Screens/select_kit.gd")
const Portrait = preload("res://UI/Screens/select_portrait.gd")
const Coin = preload("res://UI/widgets/coin_counter.gd")

const ROWS: Array = [["kos", "KOs"], ["falls", "Falls"], ["damage", "Damage dealt"], ["hits", "Hits"], ["max_combo", "Longest combo"], ["stocks", "Stocks left"]]
const REASONS := {"time": "Time limit", "disconnect": "Opponent disconnected", "forfeit": "Match forfeited", "no_contest": "The two games no longer matched"}
const UNPAID := {"forfeit": "No coins for a forfeited match", "short": "No coins for a very short match", "left": "No coins for leaving the match", "no_contest": "This match does not count"}

var keep_history := true
var result: Dictionary = {}
var award: Dictionary = {}
var cfg: Dictionary = {}
var online := false

var _portrait: Portrait
var _title: Label
var _sub: Label
var _table: Control
var _coin_box: Control
var _coin: Coin
var _coin_lines: Label
var _buttons: Array[Button] = []
var _rematch: Button
var _votes_label: Label
var _voted := false
var _t := 0.0


func _init() -> void:
	bg = &"dim"


func enter(args: Dictionary) -> void:
	Kit.node("AudioDirector").call("play_music", &"results")
	result = args.get("result", {})
	award = args.get("award", {})
	cfg = args.get("cfg", {})
	online = bool(args.get("online", str(result.get("mode", "")) == "online"))
	var players: Array = result.get("players", [])
	var winner := int(result.get("winner", -1))
	var me := int(result.get("local_slot", 0))
	var local := str(result.get("mode", "")) in ["local", "training"]
	var star: Dictionary = players[winner] if winner >= 0 and winner < players.size() else (players[clampi(me, 0, players.size() - 1)] if not players.is_empty() else {})
	_portrait = Portrait.new()
	_portrait.contain = true
	add_child(_portrait)
	var slab := Control.new()
	T.full(slab)
	slab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(slab)
	var head := "NO CONTEST" if str(result.get("reason", "")) == "no_contest" else "DRAW"
	if winner >= 0:
		head = "%s WINS" % str(star.get("name", "Player")).to_upper() if local else ("VICTORY" if winner == me else "DEFEAT")
	_title = T.label(head, &"hero")
	add_child(_title)
	var bits := PackedStringArray()
	if winner >= 0:
		bits.append("%s with %s" % [star.get("name", ""), Kit.char_name(str(star.get("char", "")))])
	bits.append(Kit.clock(int(result.get("duration_ticks", 0)) / 60))
	if REASONS.has(str(result.get("reason", ""))):
		bits.append(REASONS[str(result["reason"])])
	_sub = T.label("   ".join(bits), &"label", T.PAPER_DIM)
	add_child(_sub)
	_table = Control.new()
	_table.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_table.draw.connect(_draw_table)
	add_child(_table)
	_build_award()
	_rematch = Btn.make("Rematch", &"primary", _on_rematch)
	_buttons.append(_rematch)
	if online:
		_buttons.append(Btn.make("Back to lobby", &"secondary", func() -> void: Kit.node("Net").call("return_to_lobby")))
		Kit.node("Net").connect("rematch_changed", _on_votes)
		Kit.node("Net").connect("peer_left", _on_peer_left)
		if str(result.get("reason", "")) in ["disconnect", "forfeit", "no_contest"]:
			_rematch.disabled = true
	else:
		_buttons.append(Btn.make("Change fighters", &"secondary", func() -> void: App.goto(&"select", {"mode": cfg.get("mode", "solo"), "slots": players.size(), "difficulty": cfg.get("difficulty", "normal"), "settings": cfg})))
	_buttons.append(Btn.make("Main menu", &"secondary", _on_menu))
	for b in _buttons:
		add_child(b)
	_votes_label = T.label("", &"label", T.PAPER_DIM)
	add_child(_votes_label)
	# The peer can leave during the transition, before this screen receives signals.
	if online and not Kit.node("Net").call("has_peer"):
		_on_peer_left("left")
	footer([[&"nav_h", "Choose"], [&"ui_accept", "Select"]])
	resized.connect(_layout)
	_layout()
	_portrait.show_character(str(star.get("char", "")))
	if winner >= 0 and winner == me and not local:
		Kit.ui_sound(&"ready")


func first_focus() -> Control:
	return _rematch if not _rematch.disabled else _buttons[1]


func handle_back() -> bool:
	_on_menu()
	return true


func _build_award() -> void:
	_coin_box = Control.new()
	_coin_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_coin_box)
	var total := int(award.get("coins", 0))
	_coin = Coin.make(false)
	_coin_box.add_child(_coin)
	_coin_lines = T.label("", &"small", T.PAPER_DIM)
	_coin_box.add_child(_coin_lines)
	_coin.visible = total > 0
	if total > 0:
		var parts := PackedStringArray(["%s %s" % [{"win": "Win", "loss": "Match played", "draw": "Draw"}.get(str(award.get("reason", "")), "Match"), Kit.comma(int(award.get("base", 0)))]])
		if int(award.get("daily_bonus", 0)) > 0:
			parts.append("First win today %s" % Kit.comma(int(award["daily_bonus"])))
		parts.append("Balance %s" % Kit.comma(int(award.get("balance", 0))))
		_coin_lines.text = "   ".join(parts)
		_coin.set_amount(0)
		get_tree().create_timer(0.7).timeout.connect(func() -> void:
			if is_inside_tree():
				_coin.count_to(total, 1.1))
	else:
		_coin_lines.text = UNPAID.get(str(award.get("reason", "")), "")


func _layout() -> void:
	if _votes_label == null:
		return
	var w := size.x
	var h := size.y
	var left := maxf(0.0, w * 0.5 - 1000.0)
	_portrait.position = Vector2(left, 0)
	_portrait.size = Vector2(minf(820.0, w * 0.43), h - T.MARGIN_BOTTOM - 12.0)
	var x := left + minf(820.0, w * 0.43) + 40.0
	var cw := minf(w - x - T.MARGIN_X, 960.0)
	var y := maxf(56.0, (h - 1010.0) * 0.4)
	Kit.fit(_title, _title.text, &"hero", cw)
	# The title band is 170 high at every text size.
	var tf := T.style_font(&"hero")
	var tpx := _title.get_theme_font_size(&"font_size")
	_title.add_theme_font_size_override(&"font_size", mini(tpx, floori(170.0 * float(tpx) / tf.get_height(tpx))))
	_title.position = Vector2(x, y)
	_title.size = Vector2(cw, 170)
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_sub.position = Vector2(x, y + 180.0)
	_table.position = Vector2(x, y + 236.0)
	_table.size = Vector2(cw, 72.0 + 52.0 * float(ROWS.size()))
	var cy := _table.position.y + _table.size.y + 26.0
	_coin_box.position = Vector2(x, cy)
	_coin.position = Vector2.ZERO
	_coin.scale = Vector2(1.5, 1.5)
	_coin_lines.position = Vector2(0, maxf(74.0, _coin.get_combined_minimum_size().y * 1.5 + 4.0) if _coin.visible else 10.0)
	var bx := x
	for b in _buttons:
		var bw := maxf(210.0, b.get_combined_minimum_size().x)
		b.size = Vector2(bw, 72)
		b.position = Vector2(bx, h - T.MARGIN_BOTTOM - 88.0)
		bx += bw + 18.0
	_votes_label.position = Vector2(x, h - T.MARGIN_BOTTOM - 138.0)


func _process(delta: float) -> void:
	_t += delta
	if _table != null and _t < 1.4:
		_table.queue_redraw()


func _draw_table() -> void:
	var players: Array = result.get("players", [])
	if players.is_empty():
		return
	var w := _table.size.x
	var lw := w * 0.34
	var col := (w - lw) / float(players.size())
	var f := T.font(&"display")
	var nf := T.font(&"num")
	var bf := T.style_font(&"label")
	for i in players.size():
		var p: Dictionary = players[i]
		var c := Vector2(lw + col * (float(i) + 0.5), 26)
		var win := i == int(result.get("winner", -1))
		if win:
			_table.draw_rect(Rect2(lw + col * float(i), 0, col, _table.size.y), Color(T.RED_DEEP, 0.45))
		_table.draw_rect(Rect2(lw + col * float(i), 0, col, 6), Kit.player_color(i))
		var text := str(p.get("name", "Player %d" % (i + 1)))
		Kit.text_c(_table, f, c + Vector2(0, 8), text, Kit.fit_px(f, text, 32, col - 20.0), T.PAPER)
	T.draw_double(_table, Vector2(0, 66), Vector2(w, 66), Color(T.PAPER_MUTE, 0.5), -6.0)
	for r in ROWS.size():
		var y := 72.0 + 52.0 * (float(r) + 0.5)
		var k := 1.0 if Kit.reduced_motion() else clampf((_t - 0.25 - 0.08 * float(r)) / 0.4, 0.0, 1.0)
		var px := T.fs(&"label")
		_table.draw_string(bf, Vector2(4, y + (bf.get_ascent(px) - bf.get_descent(px)) * 0.5), ROWS[r][1], HORIZONTAL_ALIGNMENT_LEFT, -1, Kit.fit_px(bf, ROWS[r][1], px, lw - 16.0), Color(T.PAPER_DIM, k))
		_table.draw_line(Vector2(0, y + 26), Vector2(w, y + 26), T.LINE_SOFT, 1.0)
		var best := -1.0
		for p: Dictionary in players:
			best = maxf(best, float(p.get(ROWS[r][0], 0)))
		for i in players.size():
			var v := float((players[i] as Dictionary).get(ROWS[r][0], 0))
			var text := "%d%%" % roundi(v * k) if ROWS[r][0] == "damage" else str(roundi(v * k))
			var lead: bool = v == best and ROWS[r][0] != "falls" and best > 0.0
			Kit.text_c(_table, nf, Vector2(lw + col * (float(i) + 0.5), y), text, 36, Color(T.PAPER if lead else T.PAPER_MUTE, k))


# ---- Actions ----

func _on_rematch() -> void:
	if online:
		_voted = not _voted
		Kit.node("Net").call("vote_rematch", _voted)
		_rematch.text = "Cancel rematch" if _voted else "Rematch"
		_layout()
		return
	var next := cfg.duplicate(true)
	next["seed"] = randi() & 0x7fffffff
	App.start_match(next)


func _on_votes(votes: Array) -> void:
	var me := int(Kit.node("Net").call("local_slot"))
	var other: Variant = votes[1 - me] if votes.size() > 1 else null
	if other is bool and other:
		_votes_label.text = "Your opponent wants a rematch"
	elif _voted:
		_votes_label.text = "Waiting for your opponent" if other == null else "Your opponent declined"
	else:
		_votes_label.text = ""


func _on_peer_left(_reason: String) -> void:
	_rematch.disabled = true
	_votes_label.text = "Your opponent left"
	if not Kit.node("Net").call("is_host"):
		_buttons[1].text = "Play Online"
		_layout()


func _on_menu() -> void:
	if online:
		Kit.node("Net").call("leave_room")
	App.clear_history()
	App.goto(&"menu")
