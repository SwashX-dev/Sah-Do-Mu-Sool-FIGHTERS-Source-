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
const MasteryStrip = preload("res://UI/widgets/mastery_strip.gd")
const GEAR_MODES := ["stance", "weapon", "ultimate", "victory"]
const WEAPON_TIPS := {
	"noel": "Start with a light jab. Use a low sweep when opponents rush in.",
	"kyle": "Thrust from beyond kicking range. Chain two quick taps into a full spin.",
	"kaden": "Alternate blades, then cross both swords for the finisher. Strike downward in the air to dive.",
	"gavin": "Use quick staff strikes to keep the pressure on. Sweep low to set up your next attack.",
	"isaiah": "The staff trades some knockback for reach and wide sweeps. Discard it for your strongest launches.",
	"logan": "Catch opponents above you with a rising strike, then follow them into the air.",
	"nolan": "Use quick staff taps to hold space, then return to compact unarmed combinations.",
	"mason": "Keep your guard, check an approach with the staff, and punish a missed attack.",
	"owen": "Control the ground with planted staff strikes before advancing.",
	"jonathan": "Lead with one short staff and follow with the other. Your reach keeps both of them safe.",
	"jovanni": "Draw a long, clean cut as you slip past. Leave before the answer comes.",
	"natalie": "Hold opponents at the tip of the spear. Thrust when they step in, sweep when they wait.",
	"annemarie": "Open the fans to turn an attack aside, then close them to strike. Never stop moving.",
	"younggeorge": "Catch with the crook, then strike with the shaft. The cane rewards a steady rhythm.",
	"mastergeorge": "One measured strike is enough. The crook controls distance, so let opponents come to you.",
}

var char_id := ""
var rarity := "standard"

var _list: VBoxContainer
var _scroll: ScrollContainer
## The cards this fighter can have, a part of _tiles. Master George has one.
var _variants: Array[Tile] = []
var _tiles: Dictionary = {}
var _chars: Array[Tile] = []
var _stage: Control
var _portrait: Portrait
var _preview: Preview
var _name: Label
var _meta: Label
var _rank: Label
var _move: Label
var _tabs: Tabs
var _shade: ColorRect
var _stars: Stars
var _stat_note: Label
var _text: Label
var _mastery: MasteryStrip
var _rewards: Button
var _moves_scroll: ScrollContainer
var _moves: VBoxContainer
var _skills_scroll: ScrollContainer
var _skills: VBoxContainer
var _skill_titles := {}
var _skill_details := {}
var _bindings := {}
var _equip: Button
var _favorite: Button
var _creator: Button
var _filter: Button
var _filter_mode := 0
var _empty_list: Label
var _page := 0
var _per_page := 4
var _page_prev: Button
var _page_next: Button
var _page_label: Label
var _stats_scroll: ScrollContainer
var _stats_box: VBoxContainer
var _gear_scroll: ScrollContainer
var _gear_box: VBoxContainer
var _gear: Dictionary = {}
var _gear_mode := "weapon"
var _gear_buttons: Dictionary = {}
var _status: Label


func _init() -> void:
	bg = &"dim"


func enter(args: Dictionary) -> void:
	header("Collection", true)
	_list = T.vbox(8)
	_scroll = T.scroll(_list)
	add_child(_scroll)
	_filter = _small_button("All fighters", _cycle_filter)
	add_child(_filter)
	_creator = _small_button("Custom fighters", func() -> void:
		App.goto(&"creator", {"from": "collection"}))
	add_child(_creator)
	_empty_list = T.label("No favorites yet. Star an owned variant to find it here.", &"small", T.PAPER_DIM)
	_empty_list.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_list.add_child(_empty_list)
	_empty_list.hide()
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
	_move.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for l: Label in [_name, _meta, _rank, _move]:
		_stage.add_child(l)
	_preview.move_shown.connect(func(s: String) -> void:
		Kit.fit(_move, s, &"small", _move.size.x, 14))
	for id: String in Array(Rarity.ids()) + [Kit.GRANDMASTER]:
		var t := Tile.new()
		t.rarity = id
		t.pressed.connect(_pick_variant.bind(id, true))
		add_child(t)
		_tiles[id] = t
	_page_prev = _small_button("< Previous", _turn_page.bind(-1))
	_page_next = _small_button("Next >", _turn_page.bind(1))
	_page_label = T.label("", &"small", T.PAPER_DIM)
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_page_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	for control: Control in [_page_prev, _page_label, _page_next]:
		add_child(control)
	_shade = ColorRect.new()
	_shade.color = Color(T.INK, 0.62)
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_shade)
	_tabs = Tabs.new()
	add_child(_tabs)
	_tabs.setup(["Stats", "Moves", "Skills", "Gear"])
	# Leave room for both shoulder-button glyphs at the largest text scale.
	for tab in _tabs.get_children():
		if tab is Button:
			tab.add_theme_font_size_override(&"font_size", mini(26, T.fs(&"h3")))
			for state: StringName in [&"normal", &"hover", &"pressed", &"focus"]:
				tab.add_theme_stylebox_override(state, T.flat(Color.TRANSPARENT, 8, 12))
	_tabs.tab_changed.connect(func(_i: int) -> void: _show_tab())
	_stats_box = T.vbox(12)
	_stats_scroll = T.scroll(_stats_box)
	_stats_scroll.focus_mode = Control.FOCUS_ALL
	add_child(_stats_scroll)
	_stars = Stars.new()
	_stars.reduced_motion = Kit.reduced_motion()
	_stat_note = T.label("", &"small", T.PAPER_DIM)
	_stat_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stats_box.add_child(_stat_note)
	_stats_box.add_child(_stars)
	_text = T.label("", &"small", T.PAPER_DIM)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_stats_box.add_child(_text)
	_mastery = MasteryStrip.new()
	_mastery.custom_minimum_size.x = 0.0
	_stats_box.add_child(_mastery)
	_rewards = _small_button("Mastery rewards", func() -> void: App.goto(&"mastery", {"char": char_id}))
	_stats_box.add_child(_rewards)
	_moves = T.vbox(4)
	_moves_scroll = T.scroll(_moves)
	add_child(_moves_scroll)
	_skills = T.vbox(8)
	_skills_scroll = T.scroll(_skills)
	_skills_scroll.focus_mode = Control.FOCUS_ALL
	add_child(_skills_scroll)
	_gear_box = T.vbox(12)
	_gear_scroll = T.scroll(_gear_box)
	_gear_scroll.focus_mode = Control.FOCUS_ALL
	add_child(_gear_scroll)
	_skill_section("ultimate", "Deal or take damage to fill the meter. Activate on the ground when it’s full.")
	_skills.add_child(T.spacer(0, 8))
	_skills.add_child(Belt.make(0, 0.5))
	_skill_section("weapon", "Press near a pickup to equip. Press again to discard.")
	Controls.input_kind_changed.connect(_update_bindings.unbind(1))
	Controls.bindings_changed.connect(_update_bindings)
	_update_bindings()
	_equip = Btn.make("Equip", &"primary", _on_equip)
	add_child(_equip)
	_favorite = _small_button("Favorite", _toggle_favorite)
	add_child(_favorite)
	_status = T.label("", &"small", T.PAPER_DIM)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	var save := Kit.node("Save")
	for id: String in Kit.roster_ids():
		var c := Tile.new()
		c.kind = "char"
		c.char_id = id
		c.owned = save.call("owns", id)
		c.owned_list = save.call("owned_rarities", id)
		c.custom_minimum_size = Vector2(0, 106 if T.mobile else 82)
		c.favorite = not Kit.favorite_variants(id).is_empty()
		c.tooltip_text = "%s · %d / %d variants owned" % [Kit.char_name(id), c.owned_list.size(), Kit.variants(id).size()]
		c.pressed.connect(_pick.bind(id))
		c.focus_entered.connect(_pick.bind(id))
		_list.add_child(c)
		_chars.append(c)
	resized.connect(_layout)
	_layout()
	var eq: Dictionary = save.call("equipped")
	_pick(str(args.get("char", eq.get("char", ""))))
	if char_id.is_empty() and not _chars.is_empty():
		_pick(_chars[0].char_id)
	if args.has("filter_mode"):
		for i in int(args.filter_mode):
			_cycle_filter()
		_tabs.select(int(args.tab_index))
		_scroll.set_deferred("scroll_vertical", int(args.list_scroll))


func creator_return_args(args: Dictionary) -> Dictionary:
	args["char"] = char_id
	args["filter_mode"] = _filter_mode
	args["tab_index"] = _tabs.current
	args["list_scroll"] = _scroll.scroll_vertical
	return args


func first_focus() -> Control:
	for c in _chars:
		if c.char_id == char_id and c.visible:
			return c
	return _filter


func _unhandled_input(e: InputEvent) -> void:
	if App.is_blocked() or not is_visible_in_tree():
		return
	if e.is_action_pressed(&"menu_alt"):
		get_viewport().set_input_as_handled()
		_demo()
	elif e.is_action_pressed(&"menu_extra"):
		get_viewport().set_input_as_handled()
		_toggle_favorite()
	elif e is InputEventKey and e.pressed and not e.echo and e.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
		_turn_page(-1 if e.keycode == KEY_PAGEUP else 1)
		get_viewport().set_input_as_handled()


func _demo() -> void:
	if _gear_scroll.visible:
		_preview_gear(GEAR_MODES[(GEAR_MODES.find(_gear_mode) + 1) % GEAR_MODES.size()])
	else:
		_preview.next_demo()


func _pick(id: String) -> void:
	var c := Kit.character(id)
	if c.is_empty() or id == char_id:
		return
	char_id = id
	rarity = Kit.preferred_rarity(id)
	_gear = Kit.gear_for(id)
	_variants.clear()
	for key: String in _tiles:
		_tiles[key].hide()
	for key in Kit.variants(id):
		_variants.append(_tiles[key])
	_page = maxi(0, Kit.variants(id).find(rarity)) / _per_page
	_status.text = ""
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
		var details := str(c.get(action + "_description", WEAPON_TIPS.get(id, "") if action == "weapon" else ""))
		if action == "weapon":
			var weapon := Kit.weapon_info(id, _gear)
			# Every weapon is in the shop now, so only one that replaces the signature weapon changes the guide.
			if str(weapon.id) != Kit.Loadout.default_weapon(id, Content.weapons):
				title.text = str(weapon.name)
				details = str(Kit.gear_item("weapon", str(weapon.id)).get("description", ""))
			details += "\nDurability · %d s" % roundi(float(weapon.duration) / 60.0)
			if _gear.has("skin"):
				details += "   /   " + Kit.gear_name("skin", _gear.skin)
			var skill := Kit.Loadout.specialty_for(id, str(weapon.id), Content.weapons)
			if str(skill.get("name", "")) != "":
				var idle: bool = not skill.get("proficient", false) and not skill.get("unarmed", false)
				details += "\nSpecialty · %s%s" % [skill["name"], " (not with this weapon)" if idle else ""]
		title.add_theme_font_size_override(&"font_size", Kit.fit_px(T.style_font(&"h3"), title.text, mini(T.fs(&"h3"), 38), 490.0))
		_skill_details[action].text = details
	_skills_scroll.scroll_vertical = 0
	_moves_scroll.scroll_vertical = 0
	_build_moves(c)
	_build_gear()
	_mastery.show_fighter(id)
	_refresh(true)
	_layout()


func _pick_variant(id: String, sound := false) -> void:
	if not Kit.variants(char_id).has(id):
		return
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
	var shortcuts := [[&"nav", "Browse"], [&"ui_accept", "Select"]]
	if not is_locked:
		shortcuts.append([&"menu_alt", "Preview", _demo])
	if have.has(rarity):
		shortcuts.append([&"menu_extra", "Favorite", _toggle_favorite])
	shortcuts.append([&"ui_cancel", "Back", func() -> void: App.back()])
	footer(shortcuts)
	for t in _variants:
		t.char_id = char_id
		t.owned = have.has(t.rarity)
		t.selected = t.rarity == rarity
		t.equipped = str(eq.get("char", "")) == char_id and str(eq.get("rarity", "")) == t.rarity
		t.favorite = Kit.is_favorite(char_id, t.rarity)
		t.tooltip_text = "%s · %s · %s%s" % [Kit.char_name(char_id), Rarity.label(t.rarity), Kit.multiplier_text(t.rarity), " · Favorite" if t.favorite else ""]
		t.queue_redraw()
	_portrait.visible = Kit.portrait(char_id, "select") != null
	_portrait.show_character(char_id, is_locked)
	_preview.show_fighter(char_id, rarity, is_locked, T.PAPER, _gear)
	_stars.set_fighter(Kit.character(char_id), "" if rarity == "standard" else rarity, restart)
	var owned := have.has(rarity)
	var equipped: bool = str(eq.get("char", "")) == char_id and str(eq.get("rarity", "")) == rarity
	_stat_note.text = "%s · %s\nBase stars; rarity changes compared with Standard." % [Rarity.label(rarity), Kit.multiplier_text(rarity)]
	if rarity == Kit.GRANDMASTER:
		_stat_note.text = "%s · %s, his only form\nThe seventh star exists once in the game. Changes compared with Standard." % [Rarity.label(rarity), Kit.multiplier_text(rarity)]
	_equip.disabled = not owned or equipped
	var unavailable := Kit.odds_text(char_id)
	_equip.text = "Equipped" if equipped else ("Equip %s" % Rarity.label(rarity) if owned else unavailable)
	_equip.queue_redraw()
	_favorite.disabled = not owned
	_favorite.text = "Remove favorite" if Kit.is_favorite(char_id, rarity) else "Favorite variant"
	_favorite.tooltip_text = "Favorites appear first in fighter selection and collection."
	_stage.queue_redraw()
	_show_tab()
	_layout()


func _on_equip() -> void:
	var save := Kit.node("Save")
	if not bool(save.call("owns", char_id, rarity)):
		Kit.ui_sound(&"error")
		return
	save.call("equip", char_id, rarity)
	var now: Dictionary = save.call("equipped")
	if now.get("char", "") != char_id or now.get("rarity", "") != rarity:
		_status.text = "Could not save. Please try again."
		if T.mobile:
			_layout()
		Kit.ui_sound(&"error")
		return
	_status.text = ""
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
	b.custom_minimum_size = Vector2(0, 84 if T.mobile else T.scaled(60))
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
	_stats_scroll.visible = stats
	_moves_scroll.visible = _tabs.current == 1
	_skills_scroll.visible = _tabs.current == 2
	_gear_scroll.visible = _tabs.current == 3
	if _gear_scroll.visible and _preview.equipment_mode != _gear_mode:
		_preview_gear(_gear_mode)
	elif not _gear_scroll.visible and _preview.equipment_mode != "":
		_preview.preview_equipment("", true)
	# A hidden tab must not retain keyboard focus.
	var owner := get_viewport().gui_get_focus_owner()
	if owner != null and not owner.is_visible_in_tree():
		var target: Control = [_stats_scroll, _moves_scroll, _skills_scroll, _gear_scroll][_tabs.current]
		target.grab_focus()


func _small_button(label: String, callback: Callable) -> Button:
	var b := Button.new()
	b.theme = T.theme()
	b.text = label
	b.custom_minimum_size.y = 48
	b.add_theme_font_size_override(&"font_size", mini(T.fs(&"button"), 26))
	for state: StringName in [&"normal", &"hover", &"pressed", &"disabled"]:
		b.add_theme_stylebox_override(state, T.outlined(T.INK_4 if state == &"hover" else T.INK_2, T.LINE, 1, 12, 8))
	b.pressed.connect(callback)
	b.focus_entered.connect(b.queue_redraw)
	b.focus_exited.connect(b.queue_redraw)
	b.draw.connect(func() -> void:
		if b.has_focus():
			T.draw_focus(b, Rect2(Vector2.ZERO, b.size).grow(-3.0)))
	return b


func _toggle_favorite() -> void:
	var save := Kit.node("Save")
	if not save.has_method("toggle_favorite") or not bool(save.call("toggle_favorite", char_id, rarity)):
		_status.text = "Favorite could not be saved. Own this variant first, then try again."
		if T.mobile:
			_layout()
		Kit.ui_sound(&"error")
		return
	_status.text = ""
	Kit.ui_sound(&"confirm")
	for card in _chars:
		card.favorite = not Kit.favorite_variants(card.char_id).is_empty()
		card.queue_redraw()
	var ids := Kit.roster_ids()
	for id in ids:
		for card in _chars:
			if card.char_id == id:
				_list.move_child(card, _list.get_child_count() - 1)
	_apply_filter()
	_refresh(false)


func _cycle_filter() -> void:
	_filter_mode = posmod(_filter_mode + 1, 3)
	_filter.text = ["All fighters", "Owned fighters", "Favorites"][ _filter_mode ]
	_apply_filter()


func _apply_filter() -> void:
	var count := 0
	for card in _chars:
		card.visible = _filter_mode == 0 or (card.owned if _filter_mode == 1 else card.favorite)
		count += int(card.visible)
	_empty_list.visible = count == 0
	var owner := get_viewport().gui_get_focus_owner()
	if owner != null and not owner.is_visible_in_tree():
		_filter.grab_focus()


func page_count() -> int:
	return maxi(1, ceili(float(_variants.size()) / float(_per_page)))


func _turn_page(dir: int) -> void:
	_page = posmod(_page + dir, page_count())
	Kit.ui_sound(&"move")
	_layout()
	# Paging moves focus into the visible cards, without changing the equipped variant.
	var first := _page * _per_page
	if first < _variants.size():
		_variants[first].grab_focus()


func _preview_gear(mode: String) -> void:
	if _gear_buttons.is_empty():
		return
	_gear_mode = mode
	_preview.preview_equipment(mode, true)
	for key: String in _gear_buttons:
		_gear_buttons[key].add_theme_color_override(&"font_color", T.GOLD if key == mode else T.PAPER)


func _build_gear() -> void:
	_gear_scroll.scroll_vertical = 0
	_gear_buttons.clear()
	for child in _gear_box.get_children():
		_gear_box.remove_child(child)
		child.queue_free()
	var title := T.label("Equipped gear", &"h3")
	_gear_box.add_child(title)
	if Save.owns(char_id):
		var modes := T.hbox(6)
		for mode: String in GEAR_MODES:
			var button := _small_button(mode.capitalize(), _preview_gear.bind(mode))
			_gear_buttons[mode] = button
			button.add_theme_font_size_override(&"font_size", 20)
			button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			modes.add_child(button)
		_gear_box.add_child(modes)
	_gear_box.add_child(_small_button("Customize / saved loadouts", func() -> void: App.goto(&"shop", {"char": char_id, "rarity": rarity})))
	for entry: Array in Kit.gear_categories():
		var key := str(entry[0])
		var id := str(_gear.get(key, ""))
		var label := T.label(str(entry[1]).to_upper(), &"small", T.PAPER_MUTE)
		label.add_theme_font_size_override(&"font_size", 19)
		_gear_box.add_child(label)
		var value := T.label(Kit.gear_name(key, id, char_id), &"body")
		value.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_gear_box.add_child(value)
		var item := Kit.gear_item(key, id)
		var bonus := float(item.get("percent", 0))
		if not is_zero_approx(bonus):
			var note := T.label("%+.1f%% %s · when gear bonuses are on" % [bonus, str(item.get("stat", "")).replace("_", " ")], &"small", T.PAPER_DIM)
			note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_gear_box.add_child(note)
	var help := T.label("Collect your weapon in the arena. With gear bonuses off, you use your signature weapon and keep your cosmetics.", &"small", T.PAPER_DIM)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gear_box.add_child(help)


func _process(delta: float) -> void:
	for scroll: ScrollContainer in [_stats_scroll, _moves_scroll, _skills_scroll, _gear_scroll]:
		if scroll != null and scroll.has_focus():
			scroll.scroll_vertical += roundi(Input.get_axis(&"ui_up", &"ui_down") * 800.0 * delta)


func _layout() -> void:
	if _equip == null:
		return
	var w := size.x
	var h := size.y
	var top := 176.0
	var bottom := h - T.MARGIN_BOTTOM - 22.0
	var margin := minf(T.MARGIN_X, w * 0.055)
	var available := w - 2.0 * margin
	var lw := clampf(available * 0.17, 220.0, 300.0)
	var rw := clampf(available * 0.31, 390.0, 560.0)
	var rx := w - margin - rw
	var sx := margin + lw + 24.0
	var sw := rx - sx - 24.0
	var action_h := 80.0 if T.mobile else 48.0
	_filter.position = Vector2(margin, top)
	_filter.size = Vector2(lw, action_h)
	_creator.position = Vector2(margin, bottom - action_h)
	_creator.size = Vector2(lw, action_h)
	_scroll.position = Vector2(margin, top + action_h + 12)
	_scroll.size = Vector2(lw, bottom - top - 2 * (action_h + 12))
	var new_per_page := 5 if sw >= 780.0 else (4 if sw >= 620.0 else (3 if sw >= 420.0 else 2))
	if new_per_page != _per_page:
		_per_page = new_per_page
		_page = maxi(0, Kit.variants(char_id).find(rarity)) / _per_page
	_page = clampi(_page, 0, page_count() - 1)
	var th := clampf((bottom - top) * 0.24, 140.0, 196.0)
	var tw := (sw - 12.0 * float(_per_page - 1)) / float(_per_page)
	_stage.position = Vector2(sx, top)
	_stage.size = Vector2(sw, bottom - top - th - action_h - 30)
	for i in _variants.size():
		var tile := _variants[i]
		tile.visible = i / _per_page == _page
		tile.size = Vector2(tw, th)
		tile.position = Vector2(sx + (tw + 12.0) * float(i % _per_page), bottom - action_h - 12 - th)
		if _variants.size() == 1:
			tile.position.x = sx + (sw - tw) * 0.5
		if tile.visible:
			if _variants.size() <= _per_page:
				# No pages to turn, so the arrows leave the cards as usual.
				tile.focus_neighbor_left = NodePath()
				tile.focus_neighbor_right = NodePath()
				tile.focus_neighbor_bottom = NodePath()
				continue
			tile.focus_neighbor_left = _page_prev.get_path() if i % _per_page == 0 else _variants[i - 1].get_path()
			tile.focus_neighbor_right = _page_next.get_path() if i % _per_page == _per_page - 1 or i == _variants.size() - 1 else _variants[i + 1].get_path()
			tile.focus_neighbor_bottom = _page_next.get_path()
	var bw := minf(190 if T.mobile else 140, sw * 0.29)
	_page_prev.position = Vector2(sx, bottom - action_h)
	_page_prev.size = Vector2(bw, action_h)
	_page_next.position = Vector2(sx + sw - bw, bottom - action_h)
	_page_next.size = Vector2(bw, action_h)
	_page_label.position = Vector2(sx + bw, bottom - action_h)
	_page_label.size = Vector2(sw - bw * 2.0, action_h)
	_page_label.text = "%d / %d" % [_page + 1, page_count()] if page_count() > 1 else "The only form"
	_page_prev.visible = page_count() > 1
	_page_next.visible = page_count() > 1
	_page_prev.tooltip_text = "Previous rarity page · Page Up"
	_page_next.tooltip_text = "Next rarity page · Page Down"
	_portrait.position = Vector2(sw * 0.15, 70)
	_portrait.size = Vector2(sw * 0.75, maxf(40.0, _stage.size.y - 112.0))
	_preview.size = Vector2(minf(sw, 460.0), _stage.size.y - 82.0)
	_preview.position = Vector2(sw * 0.58 - _preview.size.x * 0.5, 38)
	_preview.weapon_zoom_limit = sw * 0.4 / 168.0
	_preview.zoom = clampf((_stage.size.y - 148.0) / 200.0, 0.55, 3.6)
	Kit.fit(_name, _name.text, &"title", sw - 36.0)
	_name.position = Vector2(18, 4)
	_name.size = Vector2(sw - 36.0, _name.get_theme_font_size(&"font_size") * 1.18)
	_meta.position = Vector2(20, _name.position.y + _name.size.y + 4.0)
	_rank.position = Vector2(20, _meta.position.y + _meta.get_combined_minimum_size().y + 8.0)
	_move.position = Vector2(sw * 0.45, _stage.size.y - 40.0)
	_move.size = Vector2(sw * 0.55 - 16.0, 34)
	Kit.fit(_move, _move.text, &"small", _move.size.x, 14)
	_shade.position = Vector2(rx - 12, top - 12)
	_shade.size = Vector2(rw + 24, bottom - top + 12)
	_tabs.position = Vector2(rx, top - 12)
	_favorite.position = Vector2(rx, bottom - action_h - 80)
	_favorite.size = Vector2(rw, action_h)
	_equip.position = Vector2(rx, bottom - 68)
	_equip.size = Vector2(rw, 68)
	_equip.add_theme_font_size_override(&"font_size", Kit.fit_px(T.font(&"display"), _equip.text, T.fs(&"button"), rw - 84))
	_status.position = Vector2(rx, bottom - action_h - 138)
	_status.size = Vector2(rw, 48)
	_status.add_theme_font_size_override(&"font_size", 18)
	_stars.font = T.font(&"num")
	_stars.font_size = mini(T.scaled(25), 28)
	_stars.label_width = maxf(128.0, rw * 0.32)
	_stars.star_radius = minf(11.0, rw * 0.022)
	_stars.row_height = maxf(32.0, _stars.font_size * 1.25)
	_stars.update_minimum_size()
	_stars.queue_redraw()
	for scroll: ScrollContainer in [_stats_scroll, _moves_scroll, _skills_scroll, _gear_scroll]:
		scroll.position = Vector2(rx, top + (72 if T.mobile else 60))
		var end := _favorite.position.y if T.mobile and _status.text.is_empty() else _status.position.y
		scroll.size = Vector2(rw, maxf(60.0, end - 10 - scroll.position.y))
		if scroll == _moves_scroll:
			scroll.focus_mode = Control.FOCUS_ALL
	for title: Label in _skill_titles.values():
		title.add_theme_font_size_override(&"font_size", Kit.fit_px(T.font(&"display"), title.text, mini(T.fs(&"h3"), 38), rw - 20.0))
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
	_stage.draw_string(f, Vector2(20, s.y - 14), Rarity.label(rarity), HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Kit.rarity_text(rarity))
	_stage.draw_string(T.font(&"num"), Vector2(32.0 + f.get_string_size(Rarity.label(rarity), HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x, s.y - 14), Kit.multiplier_text(rarity), HORIZONTAL_ALIGNMENT_LEFT, -1, 26, T.PAPER_DIM)
	T.draw_double(_stage, Vector2(0, 0), Vector2(s.x, 0), Color(T.PAPER, 0.25), -7.0)
