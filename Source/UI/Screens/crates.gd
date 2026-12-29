extends "res://UI/widgets/screen.gd"
## Seven golden-coin crates. The confirmed odds and saved reward share the same integer tickets.
const Kit = preload("res://UI/Screens/select_kit.gd")
const Reel = preload("res://UI/Screens/crates_reel.gd")
const Burst = preload("res://UI/Screens/crates_burst.gd")
const CrateArt = preload("res://UI/Screens/crates_art.gd")
const Rarity = preload("res://UI/widgets/rarity.gd")
const Stars = preload("res://UI/widgets/stars.gd")
const Portrait = preload("res://UI/Screens/select_portrait.gd")
## The room goes dark before these are shown.
const SUSPENSE: Array[String] = ["mythical", "divine", "celestial", "ethereal", "transcendent", "grandmaster"]
enum Phase { IDLE, CONFIRM, OPENING, SPIN, SUSPENSE, REVEAL }
var phase: Phase = Phase.IDLE
var _crate_id := "standard"
var _options: Dictionary = {}
var _quote: Dictionary = {}
var _catalog: Array = []
var _crate_buttons: Dictionary = {}
var _idle_box: Control
var _art: CrateArt
var _opening_art: CrateArt
var _intro: Tween
var _opened: Dictionary = {}
var _title: Label
var _description: Label
var _guarantee: Label
var _exclusive: Label
var _pity: Label
var _note: Label
var _effects: Label
var _open: Button
var _skip_button: Button
var _char_token: OptionButton
var _char_target: OptionButton
var _rarity_token: OptionButton
var _rarity_target: OptionButton
var _odds_box: VBoxContainer
var _show_characters := false
var _refreshing := false
var _reel: Reel
var _dark: ColorRect
var _burst: Burst
var _reveal: Control
var _portrait: Portrait
var _word: Label
var _name: Label
var _status: Label
var _stars: Stars
var _compare: Label
var _equip: Button
var _again: Button
var _done: Button
var _result: Dictionary = {}
var _clock := 0.0
var _shake := 0.0
var _header: Array = []

func _init() -> void:
	bg = &"dim"

func enter(args: Dictionary) -> void:
	_header.append(header("Character Crates", true))
	_header.append(get_child(0))
	_catalog = _economy().call("crate_catalog")
	_crate_id = str(args.get("crate", "standard"))
	if not _catalog.any(func(row: Dictionary) -> bool: return str(row["id"]) == _crate_id):
		_crate_id = "standard"
	_build_selection()
	_reel = Reel.new()
	_reel.stopped.connect(_on_stopped)
	add_child(_reel)
	_opening_art = CrateArt.new()
	_opening_art.visible = false
	add_child(_opening_art)
	_dark = ColorRect.new()
	_dark.color = Color(T.INK, 0.0)
	_dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	T.full(_dark)
	add_child(_dark)
	_burst = Burst.new()
	T.full(_burst)
	add_child(_burst)
	_build_reveal()
	_skip_button = Btn.make("Skip animation", &"secondary", _skip)
	_skip_button.visible = false
	add_child(_skip_button)
	resized.connect(_layout)
	_layout()
	_go_idle()

func first_focus() -> Control:
	return _equip if phase == Phase.REVEAL and _equip.visible else (_done if phase == Phase.REVEAL else _crate_buttons.get(_crate_id, _open))

func handle_back() -> bool:
	if phase in [Phase.OPENING, Phase.SPIN]:
		_skip()
		return true
	if phase in [Phase.CONFIRM, Phase.SUSPENSE]:
		return true
	if phase == Phase.REVEAL:
		_go_idle()
		return true
	return false

func leave() -> void:
	_economy().call("finish_crate")

func _economy() -> Node:
	return Kit.node("Economy")

func _wrapped(text: String, style: StringName = &"body", color: Color = T.PAPER_DIM) -> Label:
	var label := T.label(text, style, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label

func _build_selection() -> void:
	_idle_box = body(0, 166)
	var columns := T.hbox(28)
	_idle_box.add_child(columns)
	var list := T.vbox(8)
	var list_scroll := T.scroll(list)
	list_scroll.custom_minimum_size.x = 330
	list_scroll.size_flags_horizontal = Control.SIZE_FILL
	columns.add_child(list_scroll)
	for crate: Dictionary in _catalog:
		var id := str(crate["id"])
		var button := Btn.make("%s  /  %s" % [str(crate["name"]).trim_suffix(" Crate"), Kit.comma(int(crate["price"]))], &"secondary", _select_crate.bind(id))
		button.add_theme_font_size_override(&"font_size", T.scaled(27))
		button.custom_minimum_size.y = 88
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		button.tooltip_text = str(crate["description"])
		list.add_child(button)
		_crate_buttons[id] = button
	var middle := T.vbox(12)
	var middle_scroll := T.scroll(middle)
	middle_scroll.custom_minimum_size.x = 440
	middle_scroll.size_flags_stretch_ratio = 0.85
	columns.add_child(middle_scroll)
	_art = CrateArt.new()
	_art.custom_minimum_size = Vector2(200, 285)
	middle.add_child(_art)
	_title = _wrapped("", &"h2", T.PAPER)
	middle.add_child(_title)
	_description = _wrapped("")
	middle.add_child(_description)
	_guarantee = _wrapped("", &"label", T.GOLD)
	middle.add_child(_guarantee)
	_exclusive = _wrapped("", &"small", T.PAPER)
	_exclusive.focus_mode = Control.FOCUS_ALL
	middle.add_child(_exclusive)
	_pity = _wrapped("", &"small")
	_pity.focus_mode = Control.FOCUS_ALL
	middle.add_child(_pity)
	_open = Btn.make("Review opening", &"primary", open_crate)
	_open.set(&"press_sound", &"")
	middle.add_child(_open)
	_note = _wrapped("", &"small")
	_note.focus_mode = Control.FOCUS_ALL
	middle.add_child(_note)
	var right := T.vbox(12)
	columns.add_child(T.scroll(right))
	right.add_child(T.label("SINGLE-USE TOKENS", &"h3"))
	right.add_child(_wrapped("Optional. Buy tokens in the Shop using golden coins.", &"small"))
	_char_token = _picker(right, "Character token")
	_char_target = _picker(right, "Target fighter")
	_rarity_token = _picker(right, "Rarity token")
	_rarity_target = _picker(right, "Target rarity")
	_char_token.item_selected.connect(_token_selected.bind("character"))
	_rarity_token.item_selected.connect(_token_selected.bind("rarity"))
	_char_target.item_selected.connect(_target_selected.bind("character"))
	_rarity_target.item_selected.connect(_target_selected.bind("rarity"))
	_effects = _wrapped("", &"small", T.PAPER)
	right.add_child(_effects)
	var tabs := T.hbox(8)
	tabs.add_child(Btn.make("Rarity odds", &"secondary", func() -> void: _show_characters = false; _draw_probability_rows()))
	tabs.add_child(Btn.make("Fighter odds", &"secondary", func() -> void: _show_characters = true; _draw_probability_rows()))
	for button: Button in tabs.get_children():
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override(&"font_size", T.scaled(27))
	right.add_child(tabs)
	right.add_child(_wrapped("Fractions are exact. Percentages are rounded to 6 decimals. All fighters share the same rarity odds, except Master George, who only exists as Grandmaster. Both lists show his one chance.", &"small"))
	_odds_box = T.vbox(8)
	right.add_child(_odds_box)

func _picker(parent: Control, caption: String) -> OptionButton:
	var row := T.hbox(10)
	var label := T.label(caption, &"small")
	label.custom_minimum_size.x = 150
	row.add_child(label)
	var picker := OptionButton.new()
	picker.theme = T.theme()
	picker.add_theme_font_size_override(&"font_size", T.scaled(23))
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.fit_to_longest_item = false
	picker.add_theme_constant_override(&"arrow_margin", 16)
	picker.custom_minimum_size = Vector2(220, 80 if T.mobile else 48)
	row.add_child(picker)
	parent.add_child(row)
	return picker

func _select_crate(id: String) -> void:
	if phase != Phase.IDLE:
		return
	_crate_id = id
	_options.clear()
	_refresh()

func _populate_targets(picker: OptionButton, rows: Array, axis: String) -> void:
	picker.clear()
	for row: Dictionary in rows:
		# No token can aim at Master George or his rarity.
		if row.get("exclusive", false) == true:
			continue
		var id := str(row["id"])
		picker.add_item(Kit.char_name(id) if axis == "character" else Rarity.label(id))
		picker.set_item_metadata(picker.item_count - 1, id)
		if id == str(_options.get(axis, "")):
			picker.select(picker.item_count - 1)
	if picker.item_count > 0:
		_options[axis] = str(picker.get_item_metadata(picker.selected))

func _populate_tokens(picker: OptionButton, axis: String) -> void:
	picker.clear()
	picker.add_item("None")
	picker.set_item_metadata(0, "")
	var stock: Dictionary = Kit.node("Save").get("profile").get("tokens", {})
	var tokens: Dictionary = _economy().call("token_catalog")
	for id: String in tokens:
		if str(tokens[id]["axis"]) != axis:
			continue
		var n := int(stock.get(id, 0))
		picker.add_item("%s (%d)" % [str(tokens[id]["name"]).trim_suffix(" Token"), n])
		var at := picker.item_count - 1
		picker.set_item_metadata(at, id)
		var trial := _options.duplicate(true)
		trial[axis + "_token"] = id
		var valid: Dictionary = _economy().call("crate_quote", _crate_id, trial)
		picker.set_item_disabled(at, n <= 0 or not bool(valid.get("ok", false)))
		if id == str(_options.get(axis + "_token", "")):
			picker.select(at)

func _token_selected(index: int, axis: String) -> void:
	if _refreshing:
		return
	var picker := _char_token if axis == "character" else _rarity_token
	_options[axis + "_token"] = str(picker.get_item_metadata(index))
	_refresh()

func _target_selected(index: int, axis: String) -> void:
	if _refreshing:
		return
	var picker := _char_target if axis == "character" else _rarity_target
	_options[axis] = str(picker.get_item_metadata(index))
	_refresh()

func _refresh() -> void:
	_refreshing = true
	var base: Dictionary = _economy().call("crate_quote", _crate_id)
	if not bool(base.get("ok", false)):
		_open.disabled = true
		_note.text = "Reward data is unavailable. No coins or tokens will be spent."
		_refreshing = false
		return
	_populate_targets(_char_target, base["characters"], "character")
	_populate_targets(_rarity_target, base["rarities"], "rarity")
	_populate_tokens(_char_token, "character")
	_populate_tokens(_rarity_token, "rarity")
	_char_target.disabled = not str(_options.get("character_token", "")).begins_with("char_")
	_rarity_target.disabled = not str(_options.get("rarity_token", "")).begins_with("rarity_")
	_quote = _economy().call("crate_quote", _crate_id, _options)
	var valid := bool(_quote.get("ok", false))
	var view := _quote if valid else base
	_art.configure(view["crate"])
	_title.text = str(view["crate"]["name"]).to_upper()
	_description.text = str(view["crate"]["description"])
	_guarantee.text = "Guaranteed %s or better" % Rarity.label(str(view["minimum"]))
	var special: Dictionary = view["exclusive"]
	_exclusive.text = "Master George is not in this crate."
	if not special.is_empty():
		_exclusive.text = "%s (%s): %s%%, or %s, per opening. Tokens and guarantees never change this chance." % [Kit.char_name(special["character"]), Rarity.label(special["rarity"]), String.num(float(special["chance"]), 6), special["fraction"]]
	var pity: Dictionary = view["pity"]
	_pity.text = "Rare pity: %d / %d   |   Epic pity: %d / %d\nAt the limit, the next eligible crate guarantees that tier or better.%s" % [pity["rare"], pity["rare_limit"], pity["epic"], pity["epic_limit"], "\nFirst crate: Standard or better." if bool(view["first"]) else ""]
	var short := maxi(0, int(view["price"]) - int(view["balance"]))
	_open.text = "Review opening   %s" % Kit.comma(int(view["price"]))
	_open.disabled = short > 0 or not valid
	_note.text = "Duplicate refunds are shown per rarity. Every refund is lower than this crate's price."
	if short > 0:
		_note.text = "You need %s more coins. Play solo or online matches to earn coins." % Kit.comma(short)
	if not valid:
		_note.text = "That token selection is unavailable. Select None or another compatible token."
	_effects.text = "No tokens selected." if not valid or (view["token_effects"] as Array).is_empty() else "\n".join(view["token_effects"]) + "\nWeights are not guaranteed probability multipliers."
	for id: String in _crate_buttons:
		_crate_buttons[id].call("set_kind", &"primary" if id == _crate_id else &"secondary")
	_draw_probability_rows()
	_refreshing = false

func _draw_probability_rows() -> void:
	for child: Node in _odds_box.get_children():
		_odds_box.remove_child(child)
		child.queue_free()
	if not bool(_quote.get("ok", false)):
		return
	var rows: Array = _quote["characters" if _show_characters else "rarities"]
	var header_text := "ELIGIBLE FIGHTERS" if _show_characters else "ELIGIBLE RARITIES / DUPLICATE REFUND"
	_odds_box.add_child(T.label(header_text, &"small", T.PAPER_MUTE))
	for row: Dictionary in rows:
		var id := str(row["id"])
		var name_text := Kit.char_name(id) if _show_characters else Rarity.label(id)
		if _show_characters and bool(row.get("swat", false)):
			name_text += " [SWAT]"
		if row.get("exclusive", false) == true:
			name_text += " [Grandmaster only]" if _show_characters else " [Master George only]"
		var text := "%s   %.6f%%   (%s)" % [name_text, float(row["chance"]), row["fraction"]]
		if not _show_characters:
			text += "   /   %s coins" % Kit.comma(int(row["refund"]))
		var label := _wrapped(text, &"small", T.PAPER if _show_characters else Rarity.color(id).lightened(0.25))
		# A controller can focus every row, so the scroll follows even at large text sizes.
		label.focus_mode = Control.FOCUS_ALL
		label.focus_entered.connect(label.queue_redraw)
		label.focus_exited.connect(label.queue_redraw)
		label.draw.connect(func() -> void:
			if label.has_focus():
				T.draw_focus(label, Rect2(Vector2.ZERO, label.size)))
		label.tooltip_text = "%s: %s of the total probability; %d tickets out of %d." % [name_text, row["fraction"], row["weight"], row["total_weight"]]
		_odds_box.add_child(label)
	_odds_box.add_child(T.label("Total: 100% exactly", &"small", T.PAPER))

func _build_reveal() -> void:
	_reveal = Control.new()
	T.full(_reveal)
	_reveal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_reveal.visible = false
	add_child(_reveal)
	_portrait = Portrait.new()
	_reveal.add_child(_portrait)
	_word = T.label("", &"title")
	_name = T.label("", &"hero")
	_status = T.label("", &"h3", T.PAPER_DIM)
	_compare = T.label("", &"small", T.PAPER_DIM)
	for l: Label in [_word, _name, _status, _compare]:
		_reveal.add_child(l)
	_stars = Stars.new()
	_reveal.add_child(_stars)
	_equip = Btn.make("Equip", &"primary", _on_equip)
	_again = Btn.make("Open another", &"secondary", func() -> void:
		_go_idle()
		open_crate())
	_done = Btn.make("Continue", &"secondary", _go_idle)
	for b: Button in [_equip, _again, _done]:
		_reveal.add_child(b)
	_again.set(&"press_sound", &"")


func _layout() -> void:
	if _reel == null:
		return
	var w := size.x
	var h := size.y
	_reel.position = Vector2(0, h * 0.45 - 200)
	_reel.size = Vector2(w, 400)
	_opening_art.size = Vector2(680, 620)
	_opening_art.position = (size - _opening_art.size) * 0.5
	if _skip_button != null:
		_skip_button.size = Vector2(300, 72)
		_skip_button.position = Vector2(w * 0.5 - 150, h - T.MARGIN_BOTTOM - 90)
	var left := maxf(T.MARGIN_X, w * 0.5 - 860.0)
	_portrait.size = Vector2(700, h - 150.0)
	_portrait.position = Vector2(left, 60)
	var x := left + 790.0
	var cw := minf(w - x - T.MARGIN_X, 760.0)
	var extra := maxf(0.0, T.text_scale() - 1.0)
	_word.position = Vector2(x, 120 - 64 * extra)
	_word.size = Vector2(cw, 100)
	_name.position = Vector2(x, 196 - 36 * extra)
	_name.size = Vector2(cw, 170)
	_status.position = Vector2(x, 380 - 8 * extra)
	_status.size = Vector2(cw, 44)
	_compare.position = Vector2(x, 432)
	_compare.size = Vector2(cw, 34)
	_stars.position = Vector2(x, 472)
	_stars.font = T.font(&"num")
	_stars.font_size = mini(T.scaled(29), 33)
	_stars.label_width = 196.0
	_stars.star_radius = 13.0
	var rows := maxi(11, _stars.rows.size())
	_stars.row_height = clampf((h - 472.0 - 220.0) / rows, 30.0, 40.0)
	_stars.size = Vector2(cw, _stars.row_height * rows)
	var bx := x
	for b: Button in [_equip, _again, _done]:
		if b.visible:
			var bw := maxf(200.0, b.get_combined_minimum_size().x)
			b.size = Vector2(bw, 72)
			b.position = Vector2(bx, h - T.MARGIN_BOTTOM - 84.0)
			bx += bw + 18.0

func _go_idle() -> void:
	phase = Phase.IDLE
	_economy().call("finish_crate")
	_reveal.visible = false
	_idle_box.visible = true
	_opening_art.visible = false
	_skip_button.visible = false
	_burst.clear()
	_dark.color.a = 0.0
	_reel.visible = false
	_show_header(true)
	# Spent single-use tokens are cleared; another opening always asks for fresh confirmation.
	_options.clear()
	_refresh()
	footer([[&"ui_accept", "Select"], [&"ui_cancel", "Back", func() -> void: App.back()]])
	first_focus().grab_focus.call_deferred()

func open_crate() -> void:
	if phase != Phase.IDLE or _open.disabled:
		return
	var quote := _quote.duplicate(true)
	var options := _options.duplicate(true)
	phase = Phase.CONFIRM
	var used := PackedStringArray()
	var tokens: Dictionary = _economy().call("token_catalog")
	for axis: String in ["character", "rarity"]:
		var id := str(options.get(axis + "_token", ""))
		if id != "":
			var caption := str(tokens[id]["name"])
			if str(tokens[id]["effect"]) == "target":
				caption += " (%s)" % (Kit.char_name(str(options[axis])) if axis == "character" else Rarity.label(str(options[axis])))
			used.append(caption)
	var message := "%s: %s golden coins.\nBalance after payment: %s. Minimum: %s.\nTokens: %s.\nProceed with the exact odds and duplicate refunds shown?" % [quote["crate"]["name"], Kit.comma(int(quote["price"])), Kit.comma(int(quote["balance"]) - int(quote["price"])), Rarity.label(str(quote["minimum"])), "none" if used.is_empty() else ", ".join(used)]
	var accepted: bool = await App.confirm("Open this crate?", message, "Open crate", "Cancel")
	if not is_inside_tree():
		return
	phase = Phase.IDLE
	if not accepted:
		_open.grab_focus.call_deferred()
		return
	var current: Dictionary = _economy().call("crate_quote", _crate_id, options)
	if current != quote:
		_refresh()
		App.toast("Your balance, tokens or odds changed. Please review the new opening.", &"error")
		return
	var r: Dictionary = _economy().call("open_crate", _crate_id, options, str(quote["transaction_id"]))
	if not bool(r.get("ok", false)):
		Kit.ui_sound(&"error")
		App.toast("The crate could not be opened (%s). No coins or tokens were spent." % str(r.get("error", "save")), &"error")
		_refresh()
		return
	_result = r["result"]
	_opened = r
	phase = Phase.OPENING
	_idle_box.visible = false
	_opening_art.configure(quote["crate"])
	_opening_art.visible = true
	_skip_button.visible = true
	_skip_button.grab_focus()
	Kit.ui_sound(&"crate_open")
	footer([[&"ui_accept", "Skip", _skip]])
	if Kit.reduced_motion():
		_skip()
	else:
		_intro = create_tween()
		_intro.tween_property(_opening_art, "progress", 1.0, 1.05 * float(quote["crate"].get("duration_scale", 1.0)))
		_intro.tween_callback(_start_reel)

func _start_reel() -> void:
	if phase != Phase.OPENING:
		return
	phase = Phase.SPIN
	_opening_art.visible = false
	_reel.visible = true
	_reel.configure(_quote["crate"])
	_reel.spin(_opened["strip"], int(_opened["stop_index"]))

func _skip() -> void:
	if phase == Phase.OPENING:
		if _intro != null and _intro.is_valid():
			_intro.kill()
		phase = Phase.SPIN
		_opening_art.visible = false
		_on_stopped()
	elif phase == Phase.SPIN:
		_reel.skip()

func _input(e: InputEvent) -> void:
	if phase not in [Phase.OPENING, Phase.SPIN] or App.is_blocked():
		return
	if e.is_action_pressed(&"ui_accept"):
		get_viewport().set_input_as_handled()
		_skip()

func _on_stopped() -> void:
	_skip_button.visible = false
	if phase != Phase.SPIN:
		return
	var rar := str(_result["rarity"])
	var calm := Kit.reduced_motion()
	if rar in SUSPENSE and not calm:
		# The room goes dark and holds its breath before the reveal.
		phase = Phase.SUSPENSE
		var tw := create_tween()
		tw.tween_property(_dark, "color:a", 0.97, 0.7)
		tw.parallel().tween_property(self, "_shake", 1.0, 0.9)
		tw.tween_interval(0.45)
		await tw.finished
		if not is_inside_tree():
			return
	_show_reveal(rar, calm)


func _show_reveal(rar: String, calm: bool) -> void:
	phase = Phase.REVEAL
	_shake = 1.0 if rar in SUSPENSE and not calm else 0.0
	Kit.ui_sound(Rarity.reveal_sound(rar))
	_economy().call("finish_crate")
	var id := str(_result["char"])
	var c := Kit.character(id)
	var dup := bool(_result.get("duplicate", false))
	_reel.visible = false
	_dark.color.a = 0.8
	_show_header(false)
	_reveal.visible = true
	_reveal.modulate.a = 1.0
	_word.text = Rarity.label(rar).to_upper()
	Kit.fit(_name, str(c.get("name", id)).to_upper(), &"hero", _name.size.x)
	_status.text = "Duplicate. %s coins returned." % Kit.comma(int(_result.get("refund", 0))) if dup else "New in your collection"
	_status.add_theme_color_override(&"font_color", T.GOLD if dup else T.PAPER)
	_compare.text = "Compared with Standard" if rar != "standard" else "Standard ratings"
	if rar == "grandmaster":
		_compare.text = "His only form. Ordinary rarities do not apply."
	if c.get("rank", "") != "":
		_compare.text = "%s   ·   %s" % [c["rank"], _compare.text]
	_stars.reduced_motion = calm
	_stars.set_rows(Kit.star_rows(c, "" if rar == "standard" else rar))
	_portrait.show_character("")
	_portrait.show_character(id)
	var eq: Dictionary = Kit.node("Save").call("equipped")
	_equip.visible = not (str(eq.get("char", "")) == id and str(eq.get("rarity", "")) == rar)
	_equip.text = "Equip"
	_equip.disabled = false
	_again.text = "Open another   %s" % Kit.comma(int(_economy().call("crate_price", _crate_id)))
	_again.visible = int(_economy().call("coins")) >= int(_economy().call("crate_price", _crate_id))
	_layout()
	_burst.fire(rar, _portrait.position + _portrait.size * Vector2(0.5, 0.42), _word.position.x)
	footer([[&"ui_accept", "Select"], [&"ui_cancel", "Continue", _go_idle]])
	if not calm:
		_word.pivot_offset = Vector2(0, 50)
		_word.scale = Vector2(1.9, 1.9) if Rarity.tier(rar) >= Rarity.tier("legendary") else Vector2(1.25, 1.25)
		_word.modulate.a = 0.0
		var tw := create_tween().set_parallel()
		tw.tween_property(_word, "scale", Vector2.ONE, 0.34).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		tw.tween_property(_word, "modulate:a", 1.0, 0.16)
		for b: Button in [_equip, _again, _done]:
			b.modulate.a = 0.0
			tw.tween_property(b, "modulate:a", 1.0, 0.3).set_delay(0.5)
	first_focus().grab_focus.call_deferred()


func _show_header(on: bool) -> void:
	for c: Control in _header:
		c.visible = on


func _on_equip() -> void:
	Kit.node("Save").call("equip", _result["char"], _result["rarity"])
	var equipped: Dictionary = Kit.node("Save").call("equipped")
	if str(equipped.get("char", "")) != str(_result["char"]) or str(equipped.get("rarity", "")) != str(_result["rarity"]):
		App.toast("The equipped fighter could not be saved.", &"error")
		return
	App.toast("%s %s equipped" % [Rarity.label(_result["rarity"]), Kit.char_name(_result["char"])])
	_go_idle()


func _process(delta: float) -> void:
	_clock += delta
	if _reveal == null:
		return
	if phase == Phase.REVEAL:
		_word.add_theme_color_override(&"font_color", Rarity.color(str(_result["rarity"]), _clock).lightened(0.3 if Rarity.tier(str(_result["rarity"])) < 2 else 0.05))
		_shake = maxf(0.0, _shake - delta * 1.8)
	var s := _shake * _shake * 13.0 * float(T.setting("screen_shake", 1.0))
	_reveal.position = Vector2(sin(_clock * 71.0), cos(_clock * 83.0)) * s
	_reel.position.x = sin(_clock * 67.0) * (s if phase == Phase.SUSPENSE else 0.0)
	


