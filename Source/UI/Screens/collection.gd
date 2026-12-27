extends "res://UI/widgets/screen.gd"
## Every character and every rarity variant, owned or missing, with the star sheet and a move list that plays
## each move on the living fighter.

const Kit = preload("res://UI/Screens/select_kit.gd")
const Rarity = preload("res://UI/widgets/rarity.gd")
const Stars = preload("res://UI/Screens/select_stats.gd")
const Preview = preload("res://UI/Screens/select_preview.gd")
const Portrait = preload("res://UI/Screens/select_portrait.gd")
const Tile = preload("res://UI/Screens/collection_tile.gd")
const Tabs = preload("res://UI/widgets/tabs.gd")
const WEAPON_TIPS := {
	"noel": "Start with a light jab. Use a low sweep when opponents rush in.",
	"kyle": "Thrust from beyond kicking range. Chain two quick taps into a full spin.",
	"kaden": "Alternate blades, then cross both swords for the finisher. Strike downward in the air to dive.",
	"gavin": "Use quick staff strikes to keep the pressure on. Sweep low to set up your next attack.",
	"isaiah": "The staff trades some knockback for reach and wide sweeps. Discard it for your strongest launches.",
	"logan": "Catch opponents above you with a rising strike, then follow them into the air.",
}

var char_id := ""
var rarity := "standard"

var _list: VBoxContainer
var _scroll: ScrollContainer
var _variants: Array[Tile] = []
var _chars: Array[Tile] = []
var _stage: Control
var _portrait: Portrait
var _preview: Preview
var _name: Label
var _meta: Label
var _rank: Label
var _move: Label
var _tabs: Tabs
var _stars: Stars
var _stat_note: Label
var _text: Label
var _moves_scroll: ScrollContainer
var _moves: VBoxContainer
var _skills_scroll: ScrollContainer
var _skills: VBoxContainer
var _skill_titles := {}
var _skill_details := {}
var _bindings := {}
var _equip: Button


func _init() -> void:
	bg = &"dim"


func enter(args: Dictionary) -> void:
	header("Collection", true)
	_list = T.vbox(8)
	_scroll = T.scroll(_list)
	add_child(_scroll)
	_stage = Control.new()
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.clip_contents = true
	_stage.draw.connect(_draw_stage)
	add_child(_stage)
	_portrait = Portrait.new()
	_portrait.modulate = Color(1, 1, 1, 0.2)
	_stage.add_child(_portrait)
	_preview = Preview.new()
	_stage.add_child(_preview)
	_name = T.label("", &"title")
	_meta = T.label("", &"label", T.PAPER_DIM)
	_rank = T.label("", &"num")
	_move = T.label("", &"label", T.PAPER)
	_move.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for l: Label in [_name, _meta, _rank, _move]:
		_stage.add_child(l)
	_preview.move_shown.connect(func(s: String) -> void: _move.text = s)
	for id in Rarity.ids():
		var t := Tile.new()
		t.rarity = id
		t.pressed.connect(_pick_variant.bind(id, true))
		add_child(t)
		_variants.append(t)
	_tabs = Tabs.new()
	add_child(_tabs)
	_tabs.setup(["Stats", "Moves", "Skills"])
	# Leave room for both shoulder-button glyphs at the largest text scale.
	for tab in _tabs.get_children():
		if tab is Button:
			tab.add_theme_font_size_override(&"font_size", mini(29, T.fs(&"h3")))
			for state: StringName in [&"normal", &"hover", &"pressed", &"focus"]:
				tab.add_theme_stylebox_override(state, T.flat(Color.TRANSPARENT, 12, 12))
	_tabs.tab_changed.connect(func(_i: int) -> void: _show_tab())
	_stars = Stars.new()
	_stars.reduced_motion = Kit.reduced_motion()
	add_child(_stars)
	_stat_note = T.label("", &"small", T.PAPER_DIM)
	add_child(_stat_note)
	_text = T.label("", &"small", T.PAPER_DIM)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_text)
	_moves = T.vbox(4)
	_moves_scroll = T.scroll(_moves)
	add_child(_moves_scroll)
	_skills = T.vbox(8)
	_skills_scroll = T.scroll(_skills)
	add_child(_skills_scroll)
	_skill_section("ultimate", "Deal or take damage to fill the meter. Activate on the ground when it’s full.")
	_skills.add_child(T.spacer(0, 8))
	_skills.add_child(Belt.make(0, 0.5))
	_skill_section("weapon", "Press near a pickup to equip. Press again to discard.")
	Controls.input_kind_changed.connect(_update_bindings.unbind(1))
	Controls.bindings_changed.connect(_update_bindings)
	_update_bindings()
	_equip = Btn.make("Equip", &"primary", _on_equip)
	add_child(_equip)
	var save := Kit.node("Save")
	for id: String in Kit.content().call("character_ids"):
		var c := Tile.new()
		c.kind = "char"
		c.char_id = id
		c.owned = save.call("owns", id)
		c.owned_list = save.call("owned_rarities", id)
		c.custom_minimum_size = Vector2(0, 100)
		c.pressed.connect(_pick.bind(id))
		c.focus_entered.connect(_pick.bind(id))
		_list.add_child(c)
		_chars.append(c)
	footer([[&"nav", "Browse"], [&"ui_accept", "Select"], [&"menu_alt", "Preview moves", _demo], [&"ui_cancel", "Back", func() -> void: App.back()]])
	resized.connect(_layout)
	_layout()
	var eq: Dictionary = save.call("equipped")
	_pick(str(args.get("char", eq.get("char", ""))))


func first_focus() -> Control:
	for c in _chars:
		if c.char_id == char_id:
			return c
	return _chars[0] if not _chars.is_empty() else null


func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed(&"menu_alt") and not App.is_blocked():
		get_viewport().set_input_as_handled()
		_demo()


func _demo() -> void:
	_preview.next_demo()


func _pick(id: String) -> void:
	var c := Kit.character(id)
	if c.is_empty() or id == char_id:
		return
	char_id = id
	var save := Kit.node("Save")
	var eq: Dictionary = save.call("equipped")
	var have: PackedStringArray = save.call("owned_rarities", id)
	rarity = str(eq["rarity"]) if str(eq.get("char", "")) == id else ("standard" if have.has("standard") or have.is_empty() else have[have.size() - 1])
	for t in _chars:
		t.selected = t.char_id == id
	_name.text = str(c.get("name", id)).to_upper()
	_meta.text = str(c.get("height_label", ""))
	Kit.set_rank(_rank, c)
	var sig: Dictionary = c.get("signature", {})
	_text.text = "%s\n%s  ·  %s" % [str(c.get("description", "")), str(sig.get("name", "")), str(sig.get("text", ""))]
	for action: String in _skill_titles:
		var title: Label = _skill_titles[action]
		title.text = str(c.get(action, ""))
		title.add_theme_font_size_override(&"font_size", Kit.fit_px(T.style_font(&"h3"), title.text, mini(T.fs(&"h3"), 38), 490.0))
		_skill_details[action].text = str(c.get(action + "_description", WEAPON_TIPS.get(id, "") if action == "weapon" else ""))
	_skills_scroll.scroll_vertical = 0
	_moves_scroll.scroll_vertical = 0
	_build_moves(c)
	_refresh(true)
	_layout()


func _pick_variant(id: String, sound := false) -> void:
	if rarity == id:
		if bool(Kit.node("Save").call("owns", char_id, id)):
			_on_equip()
		return
	rarity = id
	if sound:
		Kit.ui_sound(&"move")
	_refresh(false)


func _refresh(restart: bool) -> void:
	var save := Kit.node("Save")
	var have: PackedStringArray = save.call("owned_rarities", char_id)
	var eq: Dictionary = save.call("equipped")
	var is_locked := have.is_empty()
	for t in _variants:
		t.char_id = char_id
		t.owned = have.has(t.rarity)
		t.selected = t.rarity == rarity
		t.equipped = str(eq.get("char", "")) == char_id and str(eq.get("rarity", "")) == t.rarity
		t.queue_redraw()
	_portrait.visible = T.portrait(char_id, "select") != null
	_portrait.show_character(char_id, is_locked)
	_preview.show_fighter(char_id, rarity, is_locked)
	_stars.set_fighter(Kit.character(char_id), "" if rarity == "standard" else rarity, restart)
	var owned := have.has(rarity)
	var equipped: bool = str(eq.get("char", "")) == char_id and str(eq.get("rarity", "")) == rarity
	Kit.fit(_stat_note, "%s%s" % [Rarity.label(rarity), "" if rarity == "standard" else ", compared with Standard"], &"small", 510.0)
	_equip.disabled = not owned or equipped
	var unavailable := "Legacy rarity" if char_id == "noel" else "Not owned. Found in crates"
	_equip.text = "Equipped" if equipped else ("Equip %s" % Rarity.label(rarity) if owned else unavailable)
	_equip.queue_redraw()
	_stage.queue_redraw()
	_show_tab()


func _on_equip() -> void:
	var save := Kit.node("Save")
	if not bool(save.call("owns", char_id, rarity)):
		Kit.ui_sound(&"error")
		return
	save.call("equip", char_id, rarity)
	Kit.ui_sound(&"ready")
	_refresh(false)
	for t in _variants:
		if t.rarity == rarity:
			t.grab_focus()


func _skill_section(action: String, instructions: String) -> void:
	var heading := T.hbox(12)
	var label := T.label(action.to_upper(), &"num", T.PAPER_DIM)
	label.add_theme_font_size_override(&"font_size", mini(26, T.scaled(23)))
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	heading.add_child(label)
	var key := T.label("", &"label", T.INK)
	key.add_theme_stylebox_override(&"normal", T.flat(T.PAPER_DIM, 10, 2))
	key.add_theme_font_size_override(&"font_size", mini(24, T.scaled(20)))
	heading.add_child(key)
	_bindings[action] = key
	_skills.add_child(heading)
	var title := T.label("", &"h3")
	_skill_titles[action] = title
	_skills.add_child(title)
	var detail := T.label("", &"small")
	_skill_details[action] = detail
	for line: Label in [detail, T.label(instructions, &"small", T.PAPER_DIM)]:
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.add_theme_font_size_override(&"font_size", mini(T.fs(&"small"), 24))
		_skills.add_child(line)


func _update_bindings() -> void:
	for action: String in _bindings:
		var glyph := Controls.glyph_for_slot(0, action)
		_bindings[action].text = glyph if glyph != "" else "Unbound"


func _build_moves(c: Dictionary) -> void:
	for n in _moves.get_children():
		_moves.remove_child(n)
		n.queue_free()
	var moves: Dictionary = c.get("moves", {})
	var order: Array = Array(Kit.SPECIALS)
	for id: String in Kit.MOVE_LABELS:
		if not order.has(id):
			order.append(id)
	_move_row("Three-hit combo", "Combo", 0.0, func() -> void: _preview.play_combo())
	for id: String in order:
		if not moves.has(id):
			continue
		var m: Dictionary = moves[id]
		var dmg := 0.0
		for h: Dictionary in m.get("hits", []):
			dmg += float(h.get("dmg", 0)) / 10.0
		_move_row(str(m.get("name", id)), str(Kit.MOVE_LABELS[id]), dmg, func() -> void: _preview.play_move(id))


func _move_row(title: String, key: String, dmg: float, act: Callable) -> void:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, T.scaled(60))
	for n: StringName in [&"normal", &"hover", &"pressed", &"focus"]:
		b.add_theme_stylebox_override(n, StyleBoxEmpty.new())
	b.draw.connect(func() -> void:
		var on := b.has_focus()
		if on:
			b.draw_rect(Rect2(Vector2.ZERO, b.size), T.INK_4)
			b.draw_rect(Rect2(0, 0, 6, b.size.y), T.RED)
		b.draw_line(Vector2(0, b.size.y), b.size, T.LINE_SOFT, 1.0)
		var f := T.font(&"display")
		var f2 := T.font(&"body")
		b.draw_string(f, Vector2(20, b.size.y * 0.48), title, HORIZONTAL_ALIGNMENT_LEFT, -1, Kit.fit_px(f, title, T.scaled(27), b.size.x - 130.0), T.PAPER if on else T.PAPER_DIM)
		b.draw_string(f2, Vector2(20, b.size.y * 0.87), key, HORIZONTAL_ALIGNMENT_LEFT, -1, T.scaled(20), T.PAPER_MUTE)
		if dmg > 0.0:
			var text := ("%.1f" % dmg).trim_suffix(".0") + "%"
			var nf := T.font(&"num")
			var w := nf.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x
			b.draw_string(nf, Vector2(b.size.x - w - 16.0, b.size.y * 0.68), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, T.PAPER))
	b.mouse_entered.connect(b.grab_focus)
	b.focus_entered.connect(b.queue_redraw)
	b.focus_exited.connect(b.queue_redraw)
	b.pressed.connect(func() -> void:
		Kit.ui_sound(&"confirm")
		act.call())
	_moves.add_child(b)


func _show_tab() -> void:
	var stats := _tabs.current == 0
	_stars.visible = stats
	_stat_note.visible = stats
	_text.visible = stats
	_moves_scroll.visible = _tabs.current == 1
	_skills_scroll.visible = _tabs.current == 2


func _layout() -> void:
	if _equip == null:
		return
	var w := size.x
	var h := size.y
	var top := 176.0
	var bottom := h - T.MARGIN_BOTTOM - 22.0
	var rw := 520.0
	var rx := w - T.MARGIN_X - rw
	_scroll.position = Vector2(T.MARGIN_X - 8.0, top - 8.0)
	_scroll.size = Vector2(316, bottom - top + 8.0)
	var sx := T.MARGIN_X + 340.0
	var sw := rx - sx - 40.0
	var n := float(_variants.size())
	var gap := 12.0
	var tw := minf(128.0, (sw - gap * (n - 1.0)) / n)
	var th := tw * 1.36
	_stage.position = Vector2(sx, top - 8.0)
	_stage.size = Vector2(sw, bottom - top - th - 24.0)
	for i in _variants.size():
		_variants[i].size = Vector2(tw, th)
		_variants[i].position = Vector2(sx + (sw - (tw + gap) * n + gap) * 0.5 + (tw + gap) * float(i), bottom - th)
	_portrait.position = Vector2(sw * 0.2, 0)
	_portrait.size = Vector2(minf(sw * 0.62, 560.0), _stage.size.y - 40.0)
	_preview.size = Vector2(minf(sw, 460.0), _stage.size.y - 42.0)
	_preview.position = Vector2(sw * 0.58 - _preview.size.x * 0.5, 0)
	_preview.zoom = clampf((_stage.size.y - 120.0) / 200.0, 1.0, 3.6)
	_name.position = Vector2(20, 8)
	_name.size = Vector2(sw * 0.5, 100)
	_meta.position = Vector2(22, maxf(114.0, 14.0 + T.style_font(&"title").get_height(T.fs(&"title"))))
	_rank.position = Vector2(22, _meta.position.y + _meta.get_combined_minimum_size().y + 12.0)
	_move.position = Vector2(sw * 0.58 - 250.0, _stage.size.y - 38.0)
	_move.size = Vector2(500, 36)
	_tabs.position = Vector2(rx, top - 12.0)
	_equip.position = Vector2(rx, bottom - 72.0)
	_equip.size = Vector2(rw, 72)
	_stat_note.position = Vector2(rx, top + 64.0)
	_stars.position = Vector2(rx, top + 102.0)
	_stars.font = T.font(&"num")
	_stars.font_size = mini(T.scaled(25), 30)
	_stars.label_width = 170.0
	_stars.star_radius = 11.0
	# The summary keeps the chosen text size when it fits above the button and shrinks only when it does not.
	var row_min := float(_stars.font_size) * 1.05
	var rows := float(maxi(1, _stars.row_count()))
	var stars_y := top + 102.0
	var text_end := bottom - 72.0 - 16.0
	var px := T.fs(&"small")
	var lines := _text_height(px, rw)
	while px > 18 and stars_y + row_min * rows + 12.0 + lines > text_end:
		px -= 1
		lines = _text_height(px, rw)
	_stars.row_height = clampf((text_end - lines - 12.0 - stars_y) / rows, minf(row_min, 26.0), 40.0)
	_stars.update_minimum_size()
	_stars.size = Vector2(rw, _stars.row_height * rows)
	_stars.queue_redraw()
	_text.add_theme_font_size_override(&"font_size", px)
	_text.position = Vector2(rx, stars_y + _stars.size.y + 12.0)
	_text.size = Vector2(rw, lines)
	_moves_scroll.position = Vector2(rx, top + 64.0)
	_moves_scroll.size = Vector2(rw, bottom - 92.0 - top - 64.0)
	_skills_scroll.position = _moves_scroll.position + Vector2(0, 8)
	_skills_scroll.size = _moves_scroll.size - Vector2(0, 8)
	_skills_scroll.focus_mode = Control.FOCUS_ALL if _skills.get_combined_minimum_size().y > _skills_scroll.size.y else Control.FOCUS_NONE
	_stage.queue_redraw()


func _text_height(px: int, width: float) -> float:
	var f := T.style_font(&"small")
	var rows := ceilf(f.get_multiline_string_size(_text.text, HORIZONTAL_ALIGNMENT_LEFT, width, px).y / f.get_height(px))
	return rows * (f.get_height(px) + 2.0)


func _draw_stage() -> void:
	var s := _stage.size
	var fy := s.y - 46.0
	_stage.draw_rect(Rect2(Vector2.ZERO, s), Color(T.INK, 0.72))
	_stage.draw_rect(Rect2(0, fy, s.x, s.y - fy), Color("17100f"))
	_stage.draw_line(Vector2(0, fy), Vector2(s.x, fy), Color("4a2a22"), 2.0)
	var f := T.font(&"display")
	var col := Rarity.color(rarity)
	_stage.draw_string(f, Vector2(20, s.y - 14), Rarity.label(rarity), HORIZONTAL_ALIGNMENT_LEFT, -1, 30, col.lightened(0.25) if Rarity.tier(rarity) < 2 else col)
	_stage.draw_string(T.font(&"num"), Vector2(32.0 + f.get_string_size(Rarity.label(rarity), HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x, s.y - 14), "%.2fx" % Kit.multiplier(rarity), HORIZONTAL_ALIGNMENT_LEFT, -1, 26, T.PAPER_DIM)
	T.draw_double(_stage, Vector2(0, 0), Vector2(s.x, 0), Color(T.PAPER, 0.25), -7.0)
