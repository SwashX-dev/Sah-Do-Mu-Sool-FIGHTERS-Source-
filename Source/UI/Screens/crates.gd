extends "res://UI/widgets/screen.gd"
## Character crates. Economy.open_crate() rolls, pays and saves first; everything after that is presentation,
## so skipping, closing the game or a crash never changes the result.

const Kit = preload("res://UI/Screens/select_kit.gd")
const Reel = preload("res://UI/Screens/crates_reel.gd")
const Burst = preload("res://UI/Screens/crates_burst.gd")
const Rarity = preload("res://UI/widgets/rarity.gd")
const Stars = preload("res://UI/widgets/stars.gd")
const Portrait = preload("res://UI/Screens/select_portrait.gd")

enum Phase { IDLE, SPIN, SUSPENSE, REVEAL }

var phase: Phase = Phase.IDLE
var _reel: Reel
var _odds: Control
var _open: Button
var _note: Label
var _idle_box: Control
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
var _table: Array = []
var _clock := 0.0
var _shake := 0.0
var _header: Array = []


func _init() -> void:
	bg = &"dim"


func enter(_args: Dictionary) -> void:
	_header.append(header("Crates", true))
	_header.append(get_child(0))
	_reel = Reel.new()
	_reel.stopped.connect(_on_stopped)
	add_child(_reel)
	_idle_box = Control.new()
	T.full(_idle_box)
	_idle_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_idle_box)
	_open = Btn.make("Open crate", &"primary", open_crate)
	_open.set(&"press_sound", &"")
	_idle_box.add_child(_open)
	_note = T.label("", &"body", T.PAPER_DIM)
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_idle_box.add_child(_note)
	_odds = Control.new()
	_odds.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_odds.draw.connect(_draw_odds)
	_idle_box.add_child(_odds)
	_dark = ColorRect.new()
	_dark.color = Color(T.INK, 0.0)
	_dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	T.full(_dark)
	add_child(_dark)
	_burst = Burst.new()
	T.full(_burst)
	add_child(_burst)
	_build_reveal()
	resized.connect(_layout)
	_layout()
	_go_idle()


func first_focus() -> Control:
	return _equip if phase == Phase.REVEAL and _equip.visible else (_done if phase == Phase.REVEAL else _open)


func handle_back() -> bool:
	match phase:
		Phase.SPIN:
			_reel.skip()
			return true
		Phase.SUSPENSE:
			return true
		Phase.REVEAL:
			_go_idle()
			return true
	return false


func leave() -> void:
	_economy().call("finish_crate")


func _economy() -> Node:
	return Kit.node("Economy")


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
	var cy := h * 0.415
	_reel.position = Vector2(0, cy - 200.0)
	_reel.size = Vector2(w, 400)
	_open.size = Vector2(460, 84)
	_open.position = Vector2(w * 0.5 - 230.0, cy + 222.0)
	_note.size = Vector2(w - 200.0, 40)
	_note.position = Vector2(100, cy + 316.0)
	_odds.size = Vector2(minf(w - 224.0, 1696.0), 96)
	_odds.position = Vector2((w - _odds.size.x) * 0.5, h - T.MARGIN_BOTTOM - 112.0)
	var left := maxf(T.MARGIN_X, w * 0.5 - 860.0)
	_portrait.size = Vector2(700, h - 150.0)
	_portrait.position = Vector2(left, 60)
	var x := left + 790.0
	var cw := minf(w - x - T.MARGIN_X, 760.0)
	_word.position = Vector2(x, 120)
	_word.size = Vector2(cw, 100)
	_name.position = Vector2(x, 196)
	_name.size = Vector2(cw, 170)
	_status.position = Vector2(x, 380)
	_status.size = Vector2(cw, 44)
	_compare.position = Vector2(x, 432)
	_compare.size = Vector2(cw, 34)
	_stars.position = Vector2(x, 472)
	_stars.font = T.font(&"num")
	_stars.font_size = mini(T.scaled(29), 33)
	_stars.label_width = 196.0
	_stars.star_radius = 13.0
	_stars.row_height = clampf((h - 472.0 - 220.0) / 11.0, 30.0, 40.0)
	_stars.size = Vector2(cw, _stars.row_height * 11.0)
	var bx := x
	for b: Button in [_equip, _again, _done]:
		if b.visible:
			var bw := maxf(200.0, b.get_combined_minimum_size().x)
			b.size = Vector2(bw, 72)
			b.position = Vector2(bx, h - T.MARGIN_BOTTOM - 84.0)
			bx += bw + 18.0
	_odds.queue_redraw()


# ---- Flow ----

func _go_idle() -> void:
	phase = Phase.IDLE
	_economy().call("finish_crate")
	_reveal.visible = false
	_idle_box.visible = true
	_burst.clear()
	_dark.color.a = 0.0
	_reel.visible = true
	_show_header(true)
	_table = _economy().call("next_crate_table") if _economy().has_method("next_crate_table") else _economy().call("drop_table")
	var cards: Array = []
	var ids: PackedStringArray = Kit.content().call("character_ids")
	if not ids.is_empty():
		for i in 24:
			cards.append({"char": ids[i % ids.size()], "rarity": Rarity.ids()[(i * 5 + 2) % Rarity.ids().size()]})
	_reel.show_idle(cards)
	var price := int(_economy().call("crate_price"))
	var short := price - int(_economy().call("coins"))
	_open.text = "Open crate   %s" % Kit.comma(price)
	_open.disabled = short > 0 or ids.is_empty()
	if short > 0:
		_note.text = "You need %s more coins. Win matches to earn them." % Kit.comma(short)
	elif bool(_economy().call("is_first_crate")) if _economy().has_method("is_first_crate") else false:
		_note.text = "Your first crate never contains %s or a rarity below Standard." % Kit.char_name("noel")
	else:
		_note.text = "Duplicates are turned into coins."
	footer([[&"ui_accept", "Open"], [&"ui_cancel", "Back", func() -> void: App.back()]])
	_odds.queue_redraw()
	if is_inside_tree() and not _open.disabled:
		_open.grab_focus.call_deferred()


func open_crate() -> void:
	if phase != Phase.IDLE:
		return
	var r: Dictionary = _economy().call("open_crate")
	if not bool(r.get("ok", false)):
		Kit.ui_sound(&"error")
		App.toast("Not enough coins." if str(r.get("error", "")) == "coins" else "The crate could not be saved. No coins were spent.", &"error")
		return
	_result = r["result"]
	phase = Phase.SPIN
	_idle_box.visible = false
	Kit.ui_sound(&"crate_open")
	var f := get_viewport().gui_get_focus_owner()
	if f != null:
		f.release_focus()
	footer([[&"ui_accept", "Skip", func() -> void: _reel.skip()]])
	if Kit.reduced_motion():
		_on_stopped()
	else:
		_reel.spin(r["strip"], int(r["stop_index"]))


func _input(e: InputEvent) -> void:
	if phase != Phase.SPIN or App.is_blocked():
		return
	var click := e is InputEventMouseButton and (e as InputEventMouseButton).pressed and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT
	if click or e.is_action_pressed(&"ui_accept"):
		get_viewport().set_input_as_handled()
		_reel.skip()


func _on_stopped() -> void:
	if phase != Phase.SPIN:
		return
	var rar := str(_result["rarity"])
	var calm := Kit.reduced_motion()
	if rar == "mythical" and not calm:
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
	_shake = 1.0 if rar == "mythical" and not calm else 0.0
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
	_stars.reduced_motion = calm
	_stars.set_rows(Kit.star_rows(c, "" if rar == "standard" else rar))
	_portrait.show_character("")
	_portrait.show_character(id)
	var eq: Dictionary = Kit.node("Save").call("equipped")
	_equip.visible = not (str(eq.get("char", "")) == id and str(eq.get("rarity", "")) == rar)
	_equip.text = "Equip"
	_equip.disabled = false
	_again.text = "Open another   %s" % Kit.comma(int(_economy().call("crate_price")))
	_again.visible = int(_economy().call("coins")) >= int(_economy().call("crate_price"))
	_layout()
	_burst.fire(rar, _portrait.position + _portrait.size * Vector2(0.5, 0.42), _word.position.x)
	footer([[&"ui_accept", "Select"], [&"ui_cancel", "Continue", _go_idle]])
	if not calm:
		_word.pivot_offset = Vector2(0, 50)
		_word.scale = Vector2(1.9, 1.9) if Rarity.tier(rar) >= 6 else Vector2(1.25, 1.25)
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
	if _idle_box.visible and _clock > 0.0:
		_odds.queue_redraw()


## The published odds of the next crate.
func _draw_odds() -> void:
	if _table.is_empty():
		return
	var n := _table.size()
	var w := _odds.size.x / float(n)
	var f := T.font(&"display")
	var nf := T.font(&"num")
	T.draw_double(_odds, Vector2(0, 0), Vector2(_odds.size.x, 0), Color(T.PAPER_MUTE, 0.45), -6.0)
	Kit.text_c(_odds, T.style_font(&"small"), Vector2(_odds.size.x * 0.5, -24), "Odds for this crate", T.fs(&"small"), T.PAPER_MUTE)
	for i in n:
		var row: Dictionary = _table[i]
		var id := str(row["id"])
		var col := Rarity.color(id, _clock)
		var c := Vector2(w * (float(i) + 0.5), 0)
		var text := str(row.get("name", id))
		var px := Kit.fit_px(f, text, T.scaled(26), w - 34.0)
		var tw := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var d := c + Vector2(-tw * 0.5 - 4.0, 36)
		_odds.draw_colored_polygon(PackedVector2Array([d + Vector2(0, -8), d + Vector2(8, 0), d + Vector2(0, 8), d + Vector2(-8, 0)]), col)
		Kit.text_c(_odds, f, c + Vector2(12, 36), text, px, T.PAPER)
		var chance := float(row.get("chance", 0.0))
		Kit.text_c(_odds, nf, c + Vector2(0, 72), ("%.2f" % chance).trim_suffix("0").trim_suffix("0").trim_suffix(".") + "%", T.scaled(30), T.PAPER_DIM)
