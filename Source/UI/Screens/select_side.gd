extends Control
## One player's half of the select screen: tall portrait on the outer edge, name over it, the star sheet beside it
## and the living fighter near the centre line. The right half is the mirror of the left.

const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const Stars = preload("res://UI/Screens/select_stats.gd")
const Picker = preload("res://UI/Screens/select_variants.gd")
const Portrait = preload("res://UI/Screens/select_portrait.gd")
const Preview = preload("res://UI/Screens/select_preview.gd")

var mirrored := false
var color := T.RED
## 0 while choosing fighters, 1 in the arena step. The sheet leaves and the name grows.
var compact := 0.0: set = set_compact

var portrait: Portrait
var preview: Preview
var stars: Stars
var picker: Picker

var _shade: Control
var _sheet: Control
var _name: Label
var _meta: Label
var _rank: Label
var _style: Label
var _desc: Label
var _weapon_label: Label
var _weapon: Label
var _ultimate_label: Label
var _ultimate: Label
var _effect: Label
var _tag: Label
var _empty: Label
var _move: Label
var _equipment := ""
var _action := ""
var _lock_text: Label
var _char := ""
var _data: Dictionary = {}
var _ready_k := 0.0
var _is_ready := false
var _tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait = Portrait.new()
	portrait.mirrored = mirrored
	add_child(portrait)
	_shade = Control.new()
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shade.draw.connect(_draw_shade)
	add_child(_shade)
	preview = Preview.new()
	preview.facing = -1 if mirrored else 1
	add_child(preview)
	_sheet = Control.new()
	_sheet.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Above the auras and ultimate effects of both players, still below their bodies.
	_sheet.z_index = 1
	add_child(_sheet)
	stars = Stars.new()
	stars.reduced_motion = Kit.reduced_motion()
	stars.mirrored = mirrored
	_sheet.add_child(stars)
	picker = Picker.new()
	picker.mouse_filter = Control.MOUSE_FILTER_STOP
	_sheet.add_child(picker)
	var align := HORIZONTAL_ALIGNMENT_RIGHT if mirrored else HORIZONTAL_ALIGNMENT_LEFT
	_weapon_label = _label(_sheet, &"num", T.PAPER_MUTE, align)
	_weapon_label.text = "WEAPON"
	_weapon = _label(_sheet, &"h3", T.PAPER, align)
	_ultimate_label = _label(_sheet, &"num", T.PAPER_MUTE, align)
	_ultimate = _label(_sheet, &"h3", T.PAPER, align)
	_effect = _label(_sheet, &"small", T.PAPER_DIM, align, true)
	_lock_text = _label(_sheet, &"body", T.PAPER_DIM, align, true)
	var outer := HORIZONTAL_ALIGNMENT_RIGHT if mirrored else HORIZONTAL_ALIGNMENT_LEFT
	_name = _label(self, &"hero", T.PAPER, outer)
	_meta = _label(self, &"num", T.PAPER, outer)
	_rank = _label(self, &"num", T.PAPER, outer)
	_style = _label(self, &"small", T.PAPER_DIM, outer, true)
	_desc = _label(self, &"small", T.PAPER_DIM, outer, true)
	_tag = _label(self, &"h3", T.PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	_tag.add_theme_stylebox_override(&"normal", T.flat(color, 14, 0))
	_empty = _label(self, &"h2", T.PAPER_DIM, HORIZONTAL_ALIGNMENT_CENTER, true)
	_move = _label(self, &"small", T.PAPER, HORIZONTAL_ALIGNMENT_CENTER)
	preview.move_shown.connect(func(t: String) -> void:
		_action = t
		_update_caption())
	resized.connect(layout)


func _label(to: Control, style: StringName, col: Color, align: HorizontalAlignment, wrap := false) -> Label:
	var l := T.label("", style, col)
	l.horizontal_alignment = align
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	to.add_child(l)
	return l


func set_compact(v: float) -> void:
	compact = v
	if is_node_ready():
		layout()


## d: {char, rarity, owned (rarities), locked, tag, hint, custom, barred}. `char` is a roster key. `custom`
## is a remote player's build, and `barred` says why a match rule excludes this fighter.
func show_state(d: Dictionary) -> void:
	var id := str(d.get("char", ""))
	var is_locked := bool(d.get("locked", false))
	var custom: Dictionary = d.get("custom", {})
	var barred := str(d.get("barred", ""))
	var c := Kit.custom_sheet(custom) if not custom.is_empty() else Kit.character(id)
	if c.is_empty():
		id = ""
	_tag.text = str(d.get("tag", ""))
	_empty.text = str(d.get("hint", "")) if id == "" else ""
	# Before a player joins, a silhouette holds the place.
	var ghost := str(d.get("ghost", ""))
	portrait.show_character(id if id != "" else ghost, is_locked or id == "", custom)
	var gear: Dictionary = d.get("gear", {})
	_equipment = ""
	if id != "" and not is_locked:
		var captions := PackedStringArray()
		if gear.has("outfit"):
			captions.append(Kit.gear_name("outfit", gear.outfit, id))
		if gear.has("skin"):
			captions.append(Kit.gear_name("skin", gear.skin))
		_equipment = " · ".join(captions)
	preview.show_fighter(id, str(d.get("rarity", "standard")), is_locked, color, gear, custom)
	preview.visible = id != ""
	var on := id != ""
	_sheet.visible = on
	for l: Label in [_name, _meta, _style, _desc]:
		l.visible = on
	var changed := id != _char or c != _data
	_data = c
	if changed or not on:
		Kit.set_rank(_rank, c)
	if on:
		picker.visible = not is_locked and barred == ""
		_lock_text.visible = not picker.visible
		picker.mirrored = mirrored
		var fixed := id if custom.is_empty() else Kit.custom_key(0)
		picker.show_fighter_variants(fixed, d.get("owned", PackedStringArray()), str(d.get("rarity", "standard")))
		picker.favorites = Kit.favorite_variants(id)
		_weapon.text = Kit.gear_name("weapon", str(gear.get("weapon", "")), id)
		if barred != "":
			_lock_text.text = barred
		elif is_locked:
			_lock_text.text = "Locked. Open character crates to get %s." % str(c.get("name", id))
		_lock_text.add_theme_color_override(&"font_color", T.RED_HOT.lightened(0.35) if barred != "" else T.PAPER_DIM)
		if changed:
			_meta.text = str(c.get("height_label", "%d cm" % int(c.get("height_cm", 170))))
			_style.text = str(c.get("style", ""))
			_desc.text = str(c.get("description", ""))
			var sig: Dictionary = c.get("signature", {})
			_weapon_label.visible = _weapon.text != ""
			_ultimate_label.text = "ULTIMATE" if c.has("ultimate") else "SIGNATURE"
			_ultimate.text = str(c.get("ultimate", sig.get("name", "")))
			_effect.text = str(c.get("ultimate_description", sig.get("text", "")))
			stars.set_fighter(c)
			if not Kit.reduced_motion():
				if _tween != null:
					_tween.kill()
				_tween = create_tween()
				_name.modulate.a = 0.0
				_tween.tween_property(_name, "modulate:a", 1.0, 0.22)
	_char = id
	layout()


func _update_caption() -> void:
	var caption := _equipment if _action.is_empty() else _action
	Kit.fit(_move, caption, &"small", 252, 14)
	_move.size = Vector2(260, 34)
	_move.add_theme_color_override(&"font_color", T.PAPER_DIM if _action.is_empty() else T.PAPER)


func set_ready_mark(v: bool) -> void:
	if v == _is_ready:
		return
	_is_ready = v
	if v and not Kit.reduced_motion():
		_ready_k = 0.0
		create_tween().tween_property(self, "_ready_k", 1.0, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		_ready_k = 1.0 if v else 0.0
	_shade.queue_redraw()


func _process(_d: float) -> void:
	if _is_ready and _ready_k != 1.0:
		_shade.queue_redraw()


func _mx(x: float, w: float) -> float:
	return size.x - x - w if mirrored else x


func layout() -> void:
	if size.x < 200.0 or size.y < 200.0 or not is_node_ready():
		return
	var w := size.x
	var h := size.y
	var wide := clampf((w - 960.0) / 330.0, 0.0, 1.0)
	var pw := lerpf(396.0, 540.0, wide)
	portrait.position = Vector2(_mx(0.0, pw + 60.0), 46.0)
	portrait.size = Vector2(pw + 60.0, h - 46.0)
	_shade.position = Vector2.ZERO
	_shade.size = size
	_shade.queue_redraw()
	var margin := 48.0 + 40.0 * wide
	# Text block over the portrait, built upwards from the bottom.
	var tw := pw - margin + 10.0
	var y := h - 18.0
	var full := compact < 0.5
	_desc.visible = _char != "" and full
	_style.visible = _char != "" and full
	for l: Label in [_desc, _style]:
		if l.visible:
			_shrink(l, tw, h * (0.19 if l == _desc else 0.09))
			l.size = Vector2(tw, 0)
			l.custom_minimum_size.x = tw
			var lh := _text_height(l, tw)
			y -= lh
			l.position = Vector2(_mx(margin, tw), y)
			l.size = Vector2(tw, lh)
			y -= 8.0
	var rank_w := _rank.size.x + 12.0 if _rank.visible else 0.0
	Kit.fit(_meta, _meta.text, &"num", tw - rank_w)
	var mh := maxf(_meta.get_combined_minimum_size().y, _rank.size.y)
	y -= mh + 4.0
	_meta.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_meta.size = Vector2(tw - rank_w, mh)
	_meta.position = Vector2(_mx(margin, tw - rank_w), y)
	_rank.position = Vector2(_mx(margin + tw - _rank.size.x, _rank.size.x), y + (mh - _rank.size.y) * 0.5)
	Kit.fit(_name, str(_data.get("name", _char)).to_upper() if _char != "" else "", &"hero", tw)
	_name.size = Vector2(tw, 0)
	var nh := float(_name.get_theme_font_size(&"font_size")) * 1.16
	_name.size = Vector2(tw, nh)
	_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	y -= nh + 2.0
	_name.position = Vector2(_mx(margin, tw), y)
	# The tag is a small patch in the player's colour.
	Kit.fit(_tag, _tag.text, &"h3", tw - 60.0)
	var tag_w := _tag.get_combined_minimum_size().x + 28.0
	_tag.size = Vector2(tag_w, 46)
	_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_tag.position = Vector2(_mx(14.0, tag_w), 0.0)
	_empty.size = Vector2(290, 240)
	_empty.position = Vector2(_mx(w - 306.0, 290.0), h * 0.34)
	# Sheet.
	var sw := 292.0
	var sx := pw + 24.0 + 30.0 * wide
	_sheet.position = Vector2(_mx(sx, sw), 0.0)
	_sheet.size = Vector2(sw, h)
	_sheet.modulate.a = 1.0 - clampf(compact * 2.0, 0.0, 1.0)
	picker.mouse_filter = Control.MOUSE_FILTER_STOP if full else Control.MOUSE_FILTER_IGNORE
	picker.position = Vector2(0, 14)
	picker.size = Vector2(sw, 74)
	_lock_text.position = Vector2(0, 14)
	_shrink(_lock_text, sw, 80.0)
	_lock_text.size = Vector2(sw, 74)
	stars.font = T.font(&"num")
	stars.font_size = Kit.fit_px(stars.font, "Attack speed", mini(T.scaled(24), 28), 138.0)
	stars.star_radius = 10.0
	stars.label_width = 142.0
	# Align the eleven base ratings across both players, even when Gavin has an extra line.
	stars.row_height = clampf((h - 366.0) / float(Kit.STATS.size() + 1), 24.0, 40.0)
	stars.update_minimum_size()
	stars.position = Vector2(0, 104)
	stars.size = Vector2(sw, stars.row_height * stars.row_count())
	var sy := stars.position.y + stars.size.y
	# Leave space for the back foot of a wide stance near the floor.
	var inset := lerpf(34.0, 0.0, wide)
	var detail_w := sw - inset
	var detail_x := inset if mirrored else 0.0
	for l: Label in [_weapon_label, _weapon, _ultimate_label, _ultimate]:
		if not l.visible or l.text.is_empty():
			continue
		var caption := l == _weapon_label or l == _ultimate_label
		if caption:
			sy += 9.0
		var px := mini(T.scaled(19), 21) if caption else mini(T.scaled(30), 32)
		l.add_theme_font_size_override(&"font_size", Kit.fit_px(l.get_theme_font(&"font"), l.text, px, detail_w))
		l.position = Vector2(detail_x, sy)
		l.size = Vector2(detail_w, l.get_combined_minimum_size().y)
		sy += l.size.y
	_shrink(_effect, detail_w, h - sy - 12.0)
	_effect.position = Vector2(detail_x, sy)
	_effect.size = Vector2(detail_w, _text_height(_effect, detail_w))
	# Living fighter. Both halves use the same zoom, so the height difference is real.
	var cx := w - lerpf(132.0, 230.0, maxf(wide * 0.8, compact))
	preview.size = Vector2(300, h - 64.0)
	preview.position = Vector2(_mx(cx - 150.0, 300.0), 0.0)
	preview.zoom = preview_zoom()
	_update_caption()
	_move.position = Vector2(_mx(cx - 130.0, 260.0), h - 46.0)


func preview_zoom() -> float:
	# A taller canvas gives more headroom without widening the gap between the sheets.
	var max_zoom := clampf(2.8 + (size.x - 960.0) / 140.0, 2.8, 3.4)
	return clampf((size.y - 190.0) / 190.0, 1.0, max_zoom)


func fighter_x() -> float:
	return position.x + preview.position.x + 150.0


## Lowers the font size, never below 18, until a wrapped text fits the height.
func _shrink(l: Label, w: float, max_h: float) -> void:
	l.add_theme_font_size_override(&"font_size", T.fs(&"small"))
	while _text_height(l, w) > max_h and l.get_theme_font_size(&"font_size") > 18:
		l.add_theme_font_size_override(&"font_size", l.get_theme_font_size(&"font_size") - 1)


func _text_height(l: Label, w: float) -> float:
	if l.text == "":
		return 0.0
	var f := l.get_theme_font(&"font")
	var px := l.get_theme_font_size(&"font_size")
	var th := f.get_multiline_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, w, px).y
	return th + ceilf(th / f.get_height(px)) * 3.0 + 6.0


func _draw_shade() -> void:
	var w := size.x
	var h := size.y
	if _char != "":
		# Ink rises behind the name block and sits softly behind the sheet, so text stays readable over any art.
		var clear := Color(T.INK, 0.0)
		var ink := Color(T.INK, 0.93)
		var solid_w := portrait.size.x - 150.0
		var x0 := _mx(0.0, 0.0)
		var x1 := _mx(solid_w, 0.0)
		var x2 := _mx(portrait.size.x + 40.0, 0.0)
		var top := h * (0.28 if compact < 0.5 else 0.4)
		var mid := h * (0.57 if compact < 0.5 else 0.72)
		_shade.draw_polygon(PackedVector2Array([Vector2(x0, top), Vector2(x1, top), Vector2(x1, mid), Vector2(x0, mid)]), PackedColorArray([clear, clear, ink, ink]))
		_shade.draw_polygon(PackedVector2Array([Vector2(x1, top), Vector2(x2, top), Vector2(x2, mid), Vector2(x1, mid)]), PackedColorArray([clear, clear, clear, ink]))
		_shade.draw_rect(Rect2(Vector2(minf(x0, x1), mid), Vector2(absf(x1 - x0), h - mid)), ink)
		_shade.draw_polygon(PackedVector2Array([Vector2(x1, mid), Vector2(x2, mid), Vector2(x2, h), Vector2(x1, h)]), PackedColorArray([ink, clear, clear, ink]))
		var k := 0.9 * (1.0 - clampf(compact * 2.0, 0.0, 1.0))
		if k > 0.0:
			var back := Color(T.INK, k)
			var s0 := _sheet.position.x - 70.0
			var s1 := _sheet.position.x + _sheet.size.x
			_shade.draw_rect(Rect2(s0 + 70.0, 0, s1 - s0 - 70.0, h), back)
			_shade.draw_polygon(PackedVector2Array([Vector2(s0, 0), Vector2(s0 + 70, 0), Vector2(s0 + 70, h), Vector2(s0, h)]), PackedColorArray([clear, back, back, clear]))
			_shade.draw_polygon(PackedVector2Array([Vector2(s1, 0), Vector2(s1 + 70, 0), Vector2(s1 + 70, h), Vector2(s1, h)]), PackedColorArray([back, clear, clear, back]))
	# Player colour: a lacquer bar on the outer edge.
	_shade.draw_rect(Rect2(_mx(0.0, 14.0), 0, 14, h), color)
	T.draw_stitch(_shade, Vector2(_mx(7.0, 0.0), 4), Vector2(_mx(7.0, 0.0), h), Color(T.PAPER, 0.55))
	if _is_ready:
		var k := _ready_k
		var pw2 := 66.0
		var ph := 134.0
		var at := Vector2(lerpf(preview.position.x + 150.0 - pw2 * 0.5, _mx(portrait.size.x + 24.0, pw2), minf(1.0, compact * 1.5)), 8.0)
		var s := lerpf(1.7, 1.0, k)
		_shade.draw_set_transform(at + Vector2(pw2, ph) * 0.5, deg_to_rad(-4.0 if not mirrored else 4.0), Vector2(s, s))
		Kit.patch(_shade, Rect2(-pw2 * 0.5, -ph * 0.5, pw2, ph), "준비", Color(color, clampf(k * 1.5, 0.0, 1.0)))
		_shade.draw_set_transform(Vector2.ZERO)
		Kit.text_c(_shade, T.font(&"display"), at + Vector2(pw2 * 0.5, ph + 18.0), "Ready", 28, T.PAPER)
