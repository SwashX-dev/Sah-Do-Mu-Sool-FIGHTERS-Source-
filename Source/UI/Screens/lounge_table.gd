extends Control
## Presentation of public table state. Card nodes are retained by hand identity for smooth updates.

signal choice_selected(choice: Variant)
signal motion_finished

const T := preload("res://UI/theme/ui_theme.gd")
const L := preload("res://UI/Screens/lounge_style.gd")
const Card := preload("res://UI/Screens/lounge_card.gd")
const Wheel := preload("res://UI/Screens/lounge_wheel.gd")
const Rules := preload("res://Scripts/lounge/table_rules.gd")
const SEATS := [Vector2(0.105, 0.45), Vector2(0.245, 0.70), Vector2(0.415, 0.80), Vector2(0.585, 0.80), Vector2(0.755, 0.70), Vector2(0.895, 0.45)]

var state: Dictionary = {}
var selected_choice: Variant = "red"
var _art: Texture2D
var _cards: Dictionary = {}
var _targets: Dictionary = {}
var _clock := 0.0
var _wheel: Wheel
var _grid: GridContainer
var _numbers: Array[Button] = []
var _round_key := ""
var _last_result := ""
var _intro := true
var _deal_tweens: Dictionary = {}


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	_art = T.art("res://Assets/Lounge/velvet_table.webp")
	_wheel = Wheel.new()
	_wheel.visible = false
	_wheel.finished.connect(func() -> void:
		_mark_numbers()
		motion_finished.emit())
	add_child(_wheel)
	_grid = GridContainer.new()
	_grid.columns = 13
	_grid.add_theme_constant_override(&"h_separation", 4)
	_grid.add_theme_constant_override(&"v_separation", 3)
	_grid.visible = false
	add_child(_grid)
	# 3/6/9 across the upper row, 2/5/8 in the middle, 1/4/7 below: standard European layout.
	_numbers.resize(37)
	for cell in 39:
		var row := cell / 13
		var column := cell % 13
		if column == 0 and row > 0:
			_grid.add_child(T.spacer())
			continue
		var n := 0 if column == 0 else column * 3 - row
		var b := L.button(str(n), func() -> void: choice_selected.emit({"type": "straight", "number": n}))
		b.custom_minimum_size = Vector2(48, 34)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.size_flags_vertical = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override(&"font_size", mini(T.scaled(19), 21)) # thirteen columns have to fit the felt
		var color := Color("27533f") if n == 0 else (Color("762536") if n in Wheel.RED else Color("201b22"))
		b.add_theme_stylebox_override(&"normal", L.box(color, Color("816144"), 4, 4))
		b.add_theme_stylebox_override(&"disabled", L.box(color.darkened(0.25), Color("5d4a38"), 4, 4))
		b.add_theme_color_override(&"font_disabled_color", L.MUTED)
		b.tooltip_text = "%d · 1 in 37 · pays 35:1" % n
		_numbers[n] = b
		_grid.add_child(b)
	resized.connect(_layout)
	_layout()


func set_view(view: Dictionary) -> void:
	var old_round := _round_key
	state = view.duplicate(true)
	_round_key = str(state.get("round_key", state.get("round_id", "")))
	if old_round != _round_key:
		_clear_cards()
	var roulette := str(state.get("game", "blackjack")) == "roulette"
	_wheel.visible = roulette
	_grid.visible = roulette
	for b in _numbers:
		b.disabled = not (state.get("legal_actions", []) as Array).has("ready")
	_sync_cards()
	if roulette and str(state.get("phase", "")) == "settled":
		var result: Dictionary = state.get("result", {})
		var number := int(result.get("number", result.get("winning_number", -1)))
		var key := _round_key + ":" + str(number)
		if key != _last_result and number >= 0:
			_last_result = key
			_wheel.show_result(number, not _intro)
	_intro = false
	_mark_numbers()
	queue_redraw()


func motion_active() -> bool:
	return _wheel != null and bool(_wheel.spinning)


func set_choice(choice: Variant) -> void:
	selected_choice = choice
	_mark_numbers()
	queue_redraw()


## Lights up the numbers of the chosen bet, then the winning pocket once the ball has landed.
func _mark_numbers() -> void:
	if str(state.get("game", "")) != "roulette":
		return
	var lit: Array = Rules.roulette_bet(selected_choice).get("numbers", [])
	if str(state.get("phase", "")) == "settled" and not motion_active():
		lit = [int((state.get("result", {}) as Dictionary).get("number", -1))]
	for n in _numbers.size():
		_numbers[n].modulate = Color(1.25, 1.2, 1.1) if n in lit else Color(0.62, 0.62, 0.62)


func _clear_cards() -> void:
	for card: Control in _cards.values():
		card.queue_free()
	_cards.clear()
	_targets.clear()
	_deal_tweens.clear()


func _sync_cards() -> void:
	var desired: Dictionary = {}
	if str(state.get("game", "blackjack")) != "roulette":
		var dealer: Array = state.get("dealer", [])
		for i in dealer.size():
			desired["dealer:%d" % i] = {"id": int(dealer[i]), "point": Vector2(0.5, 0.23), "index": i, "count": dealer.size(), "hands": 1, "hand": 0}
		for p: Dictionary in state.get("players", []):
			var slot := int(p.get("slot", 0))
			if slot < 0 or slot > 5:
				continue
			var hands: Array = p.get("hands", [])
			if str(state.get("game", "blackjack")) == "high_card" and (int(p.get("card", -1)) >= 0 or str(state.get("phase", "")) == "playing" and bool(p.get("ready", false))):
				hands = [{"cards": [int(p.get("card", -1))]}]
			for h in hands.size():
				var cards: Array = (hands[h] as Dictionary).get("cards", [])
				for i in cards.size():
					desired["%d:%d:%d" % [slot, h, i]] = {"id": int(cards[i]), "point": SEATS[slot] - Vector2(0, 0.13), "index": i, "count": cards.size(), "hands": hands.size(), "hand": h}
	for key: String in _cards.keys():
		if not desired.has(key):
			(_cards[key] as Control).queue_free()
			_cards.erase(key)
	_targets = desired
	var added := 0
	for key: String in desired:
		var info: Dictionary = desired[key]
		if not _cards.has(key):
			var card := Card.new()
			card.card_id = info.id
			_cards[key] = card
			add_child(card)
			_place_card(key, card)
			if not T.reduced_motion() and not _intro:
				var target := card.position
				card.position = Vector2(size.x * 0.72, size.y * 0.18)
				card.modulate.a = 0.0
				var t := card.create_tween().set_parallel(true)
				_deal_tweens[key] = t
				t.tween_property(card, "position", target, 0.36).set_delay(added * 0.055).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
				t.tween_property(card, "modulate:a", 1.0, 0.18).set_delay(added * 0.055)
				added += 1
		else:
			var motion: Tween = _deal_tweens.get(key)
			if motion == null or not motion.is_valid() or not motion.is_running():
				_place_card(key, _cards[key])
			if int(_cards[key].card_id) != int(info.id):
				_cards[key].reveal(info.id, not _intro)


func _layout() -> void:
	if _wheel == null:
		return
	_wheel.position = size * Vector2(0.08, 0.12)
	_wheel.size = size * Vector2(0.40, 0.68)
	_grid.columns = 13
	_grid.position = size * Vector2(0.47, 0.24)
	_grid.size = size * Vector2(0.48, 0.30)
	for key: String in _cards:
		var motion: Tween = _deal_tweens.get(key)
		if motion != null and motion.is_valid():
			motion.kill()
		_cards[key].modulate.a = 1.0 # A stopped deal would leave the card see-through.
		_place_card(key, _cards[key])
	queue_redraw()


func _place_card(key: String, card: Control) -> void:
	var info: Dictionary = _targets[key]
	var scale_factor := minf(size.x / 1320.0, size.y / 700.0)
	var hand_count := int(info.hands)
	var factor := 1.0 if hand_count == 1 else 0.68
	var card_size := Vector2(72, 101) * scale_factor * factor
	var spread := minf(28, 124.0 / maxi(1, int(info.count) - 1)) * scale_factor * factor
	var width := card_size.x + (int(info.count) - 1) * spread
	var point: Vector2 = info.point * size
	if hand_count > 1:
		point += Vector2((int(info.hand) % 2 - 0.5) * 104, -float(int(info.hand) / 2) * 71) * scale_factor
	card.size = card_size
	card.position = point + Vector2(-width * 0.5 + int(info.index) * spread, -card_size.y * 0.5)
	card.z_index = 3 + int(info.index)


func _process(delta: float) -> void:
	if not T.reduced_motion():
		_clock += delta
		queue_redraw()


func _draw() -> void:
	draw_style_box(L.box(L.INK, Color("49343b"), 0, 16), Rect2(Vector2.ZERO, size))
	if _art != null:
		draw_texture_rect(_art, Rect2(Vector2.ZERO, size), false)
	var roulette := str(state.get("game", "blackjack")) == "roulette"
	var turn: Dictionary = state.get("turn", {})
	var phase := str(state.get("phase", "betting"))
	var players: Array = state.get("players", [])
	var scale_factor := minf(size.x / 1320.0, size.y / 700.0)
	for slot in 6:
		var p: Dictionary = {}
		for candidate: Dictionary in players:
			if int(candidate.get("slot", -1)) == slot:
				p = candidate
				break
		var at: Vector2 = (Vector2(0.10 + slot * 0.16, 0.84) if roulette else SEATS[slot]) * size
		var w := (178.0 if roulette else 190.0) * scale_factor
		var rect := Rect2(at - Vector2(w * 0.5, 0), Vector2(w, 82 * scale_factor))
		var active := not turn.is_empty() and int(turn.get("slot", -1)) == slot and phase == "playing"
		var local := int(state.get("local_slot", -1)) == slot
		var border := L.GOLD if active else (Color("917553") if local else Color("5d3c40"))
		if active:
			draw_style_box(L.box(Color(L.GOLD, 0.07 + 0.035 * sin(_clock * 3)), Color(L.GOLD, 0.45), 0, 14), rect.grow(5))
		draw_style_box(L.box(Color("23141b") if not p.is_empty() else Color(0.08, 0.04, 0.06, 0.6), border, 0, 10), rect)
		if p.is_empty():
			_text("SEAT %d" % (slot + 1), rect.position + Vector2(12, 30) * scale_factor, 18 * scale_factor, L.GOLD_DIM, rect.size.x - 24 * scale_factor)
			_text("Open seat", rect.position + Vector2(12, 57) * scale_factor, 17 * scale_factor, L.MUTED, rect.size.x - 24 * scale_factor)
			continue
		var portrait := T.portrait(str(p.get("char", "")), "icon")
		var left := rect.position + Vector2(10, 12) * scale_factor
		if portrait != null:
			draw_texture_rect(portrait, Rect2(left, Vector2(44, 55) * scale_factor), false)
			left.x += 52 * scale_factor
		var name_text := str(p.get("name", "Player")) + (" · YOU" if local else "")
		_text(name_text, left + Vector2(0, 18) * scale_factor, 18 * scale_factor, L.PAPER, rect.end.x - left.x - 8)
		var status := "Ready" if bool(p.get("ready", false)) else "Choosing stake"
		if not bool(p.get("connected", true)):
			status = "Disconnected"
		elif active:
			status = "YOUR TURN" if local else "Playing"
		elif phase == "settled":
			status = "Bet placed" if motion_active() and int(p.get("stake", 0)) > 0 else _outcome(p)
		elif phase == "playing":
			status = "At the table"
		_text(status, left + Vector2(0, 43) * scale_factor, 16 * scale_factor, L.GOLD if active else L.MUTED, rect.end.x - left.x - 8)
		var stake := int(p.get("stake", 0))
		if stake > 0:
			_chip(at + Vector2(0, -18) * scale_factor, 15 * scale_factor, stake)
			_text(str(stake), at + Vector2(19, -15) * scale_factor, 17 * scale_factor, L.GOLD, 60 * scale_factor)
		if not roulette:
			var hands: Array = p.get("hands", [])
			if not hands.is_empty():
				for h in hands.size():
					var hand: Dictionary = hands[h]
					var value := int(hand.get("value", 0))
					var hidden := (hand.get("cards", []) as Array).has(-1)
					var value_text := "?" if hidden else (str(value) + (" soft" if bool(hand.get("soft", false)) else ""))
					if not hidden and str(hand.get("status", "")) == "blackjack":
						value_text = "Blackjack"
					var label_at: Vector2 = at - Vector2(0, size.y * 0.13)
					var label_width := 152.0 * scale_factor
					var active_hand := active and int(turn.get("hand", 0)) == h
					if hands.size() > 1:
						label_at += Vector2((h % 2 - 0.5) * 104, -float(h / 2) * 71 - 42) * scale_factor
						label_width = 96 * scale_factor
						value_text = str(h + 1) + ": " + value_text
					else:
						label_at.y -= 60 * scale_factor
					_text(value_text, label_at - Vector2(label_width / 2, 0), 17 * scale_factor, L.GOLD if active_hand else L.PAPER, label_width)
	if not roulette:
		# One ready player still draws against the dealer, however many friends are watching.
		var shared_deck := str(state.get("game", "")) == "high_card" and players.size() > 1 and (state.get("dealer", []) as Array).is_empty()
		_text("SHARED DECK" if shared_deck else "DEALER", size * Vector2(0.36, 0.105), 19 * scale_factor, L.GOLD, size.x * 0.28)
		var dealer_cards: Array = state.get("dealer", [])
		if not dealer_cards.is_empty() and not dealer_cards.has(-1) and str(state.get("game", "")) == "blackjack":
			var total := 0
			var aces := 0
			for card: int in dealer_cards:
				var rank := card % 13 + 2
				total += 11 if rank == 14 else mini(10, rank)
				aces += 1 if rank == 14 else 0
			while total > 21 and aces > 0:
				total -= 10
				aces -= 1
			_text(str(total) + (" soft" if aces > 0 else ""), size * Vector2(0.38, 0.35), 21 * scale_factor, L.PAPER, size.x * 0.24)
		if (state.get("dealer", []) as Array).is_empty() and not shared_deck:
			_text("Waiting for the deal", size * Vector2(0.33, 0.25), 22 * scale_factor, L.MUTED, size.x * 0.34)
		var title := "BLACKJACK" if str(state.get("game", "blackjack")) == "blackjack" else "HIGH CARD"
		_text(title, size * Vector2(0.30, 0.43), 39 * scale_factor, Color(L.GOLD, 0.65), size.x * 0.40, &"display")
		_text("STANDS ON SOFT 17  ·  BLACKJACK PAYS 3:2" if title == "BLACKJACK" else "ACE HIGH  ·  HIGHEST CARD WINS", size * Vector2(0.28, 0.48), 15 * scale_factor, Color(L.GOLD, 0.72), size.x * 0.44)
	else:
		_text("EUROPEAN ROULETTE", size * Vector2(0.47, 0.19), 29 * scale_factor, L.GOLD, size.x * 0.47, &"display")
		_text("SINGLE ZERO  ·  37 EQUALLY LIKELY POCKETS", size * Vector2(0.47, 0.57), 17 * scale_factor, L.MUTED, size.x * 0.47)
		_text("Choose a number here or an outside bet on the right.", size * Vector2(0.47, 0.63), 18 * scale_factor, L.PAPER, size.x * 0.47)
	if not T.reduced_motion():
		for i in 12:
			var pos := Vector2(fposmod(i * 173.3 + sin(_clock * 0.1 + i) * 18, size.x), fposmod(i * 97.1 - _clock * (1.5 + i * 0.2), size.y))
			draw_circle(pos, 1 + (i % 2) * 0.4, Color(L.GOLD, 0.10))


func _text(value: String, at: Vector2, pixels: float, color: Color, width: float, font_id: StringName = &"body") -> void:
	# TextLine handles long usernames with an ellipsis without covering adjacent seats.
	var line := TextLine.new()
	line.add_string(value, T.font(font_id), maxi(12, int(pixels)))
	line.width = maxf(0, width)
	line.alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.draw(get_canvas_item(), at - Vector2(0, line.get_line_ascent()), color)


func _chip(at: Vector2, radius: float, amount: int) -> void:
	var count := clampi(amount / 50 + 1, 1, 4)
	for i in count:
		var point := at - Vector2(0, i * 4)
		draw_circle(point + Vector2(1, 3), radius, Color("171016"))
		draw_circle(point, radius, Color("b9955e"))
		draw_arc(point, radius - 3, 0, TAU, 24, Color("efdab3"), 1, true)
		for j in 6:
			var direction := Vector2.from_angle(j * TAU / 6)
			draw_line(point + direction * (radius - 1), point + direction * (radius - 5), Color("642a36"), 4, true)


func _outcome(player: Dictionary) -> String:
	for result_player: Dictionary in (state.get("result", {}) as Dictionary).get("players", []):
		if int(result_player.get("slot", -1)) == int(player.get("slot", -2)):
			var outcomes: Array = result_player.get("outcomes", [])
			if outcomes.size() > 1:
				return "%d hands · %+d" % [outcomes.size(), int(result_player.get("net", 0))]
			if not outcomes.is_empty():
				return str(outcomes[0]).replace("_", " ").capitalize()
	var hands: Array = player.get("hands", [])
	if not hands.is_empty():
		return str((hands[0] as Dictionary).get("status", "Round complete")).replace("_", " ").capitalize()
	return "Round complete"
