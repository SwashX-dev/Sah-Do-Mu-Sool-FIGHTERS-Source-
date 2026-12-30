extends RefCounted
## Shared look for every screen: palette, type scale, style boxes and small builders.
## Usage: const T = preload("res://UI/theme/ui_theme.gd")
##
## Rules: ink ground, lacquer red is the only strong accent, paper white for text, gold only for
## coins, six-star stats and rewards. Square corners. Structure comes from stitched double lines.

# ---- Palette ----
const INK := Color("070608")
const INK_2 := Color("0e0b0e")
const INK_3 := Color("141014")
const INK_4 := Color("1f191e") ## raised surface, row focus
const LINE := Color("53454a") ## hairlines on ink
const LINE_SOFT := Color("372d32")
const RED := Color("b3121b")
const RED_DEEP := Color("6d0a10")
const RED_HOT := Color("d01c26") ## hover and pressed feedback on red only
const PAPER := Color("f1e9dc")
const PAPER_DIM := Color("d9cfc1")
const PAPER_MUTE := Color("afa399")
const GOLD := Color("d9a441")
const GOLD_DEEP := Color("8a6320")
## Default player colours. Prefer player_color(slot), which follows the colour-blind setting.
const PLAYER: Array[Color] = [Color("e8483f"), Color("3f8ef0"), Color("f0b83a"), Color("46b86a"), Color("b17cf5"), Color("29cacf")]

# ---- Layout (design canvas 1920x1080) ----
const MARGIN_X := 112
const MARGIN_TOP := 72
const MARGIN_BOTTOM := 104 ## the prompt bar lives in this band
const GAP := 16
const ROW_H := 68

# ---- Motion ----
const FAST := 0.12
const MED := 0.24
const SLOW := 0.5

## Type scale: style -> [font, size at 100 % text scale, extra line spacing].
const TYPE: Dictionary = {
	&"hero": [&"poster", 148, -28],
	&"title": [&"poster", 84, -12],
	&"h1": [&"display", 64, -8],
	&"h2": [&"display", 44, -4],
	&"item": [&"display", 48, 0],
	&"h3": [&"display", 34, 0],
	&"label": [&"strong", 28, 0],
	&"button": [&"display", 32, 0],
	&"body": [&"body", 26, 4],
	&"small": [&"body", 22, 2],
	&"num_xl": [&"num", 120, 0],
	&"num_l": [&"num", 64, 0],
	&"num": [&"num", 36, 0],
	&"hangul": [&"hangul", 44, 0],
}

const FONT_FILES: Dictionary = {
	&"poster": "res://Assets/Fonts/Anton-Regular.ttf",
	&"display": "res://Assets/Fonts/BarlowCondensed-ExtraBold.ttf",
	&"num": "res://Assets/Fonts/BarlowCondensed-Bold.ttf",
	&"strong": "res://Assets/Fonts/Barlow-SemiBold.ttf",
	&"body": "res://Assets/Fonts/Barlow-Medium.ttf",
	&"hangul": "res://Assets/Fonts/BlackHanSans-Regular.ttf",
	&"hangul_text": "res://Assets/Fonts/GothicA1-SemiBold.ttf",
}

## The web build is the home-screen edition for phones and tablets.
## Keep hardware bindings enabled alongside touch input.
static var mobile := OS.has_feature("android") or OS.has_feature("web") or OS.has_feature("ios")
static var _fonts: Dictionary = {}
static var _theme: Theme = null
static var _theme_scale: float = 0.0
static var _textures: Dictionary = {}
static var _noise: NoiseTexture2D = null


## Drop shared rendering resources before the engine tears down its servers.
static func release_resources() -> void:
	_theme = null
	_theme_scale = 0.0
	_noise = null
	_textures.clear()
	_fonts.clear()


# ---- Settings that change the look ----

static func _settings() -> Node:
	var loop := Engine.get_main_loop() as SceneTree
	return loop.root.get_node_or_null(^"Settings") if loop != null else null


static func setting(key: String, fallback: Variant) -> Variant:
	var s := _settings()
	if s == null:
		return fallback
	var v: Variant = s.call(&"get_value", key, fallback)
	return fallback if v == null else v


static func text_scale() -> float:
	return clampf(float(setting("ui_text_scale", 1.0)), 0.8, 1.5)


static func reduced_motion() -> bool:
	return bool(setting("reduce_motion", false))


## The colour of a player slot. Settings owns the values, including the colour-blind set.
static func player_color(slot: int) -> Color:
	var s := _settings()
	if s != null and s.has_method(&"player_color"):
		return s.call(&"player_color", slot)
	return PLAYER[posmod(slot, PLAYER.size())]


# ---- Fonts ----

static func font(id: StringName) -> Font:
	if _fonts.has(id):
		return _fonts[id]
	var fv := FontVariation.new()
	var path := String(FONT_FILES.get(id, FONT_FILES[&"body"]))
	fv.base_font = load(path) as Font if ResourceLoader.exists(path) else ThemeDB.fallback_font
	if id != &"hangul" and id != &"hangul_text":
		var hangul_id := &"hangul" if id == &"poster" or id == &"display" else &"hangul_text"
		fv.fallbacks = [font(hangul_id)]
	if id == &"num" or id == &"body" or id == &"strong":
		fv.opentype_features = {TextServerManager.get_primary_interface().name_to_tag("tnum"): 1}
	if id == &"poster":
		fv.spacing_glyph = 1
	_fonts[id] = fv
	return fv


static func style_font(style: StringName) -> Font:
	return font(TYPE[style][0])


## Font size in design pixels after the player's text scale.
static func fs(style: StringName) -> int:
	return scaled(int(TYPE[style][1]))


## Large display sizes grow less than body text, so a 130 % text scale never breaks a layout.
static func scaled(px: int) -> int:
	var s := text_scale()
	if px > 40:
		s = lerpf(1.0, s, clampf(40.0 / float(px), 0.25, 1.0))
	return roundi(float(px) * s)


# ---- Text ----

static func label(text: String, style: StringName = &"body", color: Color = PAPER) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	style_label(l, style, color)
	return l


static func style_label(l: Label, style: StringName, color: Color = PAPER) -> void:
	l.add_theme_font_override(&"font", style_font(style))
	l.add_theme_font_size_override(&"font_size", fs(style))
	l.add_theme_constant_override(&"line_spacing", int(TYPE[style][2]))
	l.add_theme_color_override(&"font_color", color)


## A label that wraps. Give it a width so containers can compute the height.
static func paragraph(text: String, width: float, style: StringName = &"body", color: Color = PAPER_DIM) -> Label:
	var l := label(text, style, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = width
	return l


# ---- Style boxes ----

static func flat(bg: Color, pad_x: float = 0.0, pad_y: float = 0.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.content_margin_left = pad_x
	s.content_margin_right = pad_x
	s.content_margin_top = pad_y
	s.content_margin_bottom = pad_y
	s.anti_aliasing = false
	return s


static func outlined(bg: Color, line: Color, width: int = 2, pad_x: float = 0.0, pad_y: float = 0.0) -> StyleBoxFlat:
	var s := flat(bg, pad_x, pad_y)
	s.border_color = line
	s.set_border_width_all(width)
	return s


static func panel_box() -> StyleBoxFlat:
	return flat(Color(INK_2, 0.93), 36, 32)


# ---- Layout helpers ----

static func vbox(gap: int = GAP) -> VBoxContainer:
	var b := VBoxContainer.new()
	b.add_theme_constant_override(&"separation", gap)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


static func hbox(gap: int = GAP) -> HBoxContainer:
	var b := HBoxContainer.new()
	b.add_theme_constant_override(&"separation", gap)
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return b


static func spacer(w: float = 0.0, h: float = 0.0) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, h)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func grow() -> Control:
	var c := spacer()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return c


static func full(c: Control) -> Control:
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return c


## Scroll area that follows focus. Put one container inside it.
static func scroll(child: Control) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.follow_focus = true
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_EXPAND_FILL
	child.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.add_child(child)
	return s


# ---- Textures ----

## Loads artwork if it exists, otherwise null. Callers draw a procedural version instead.
static func art(path: String) -> Texture2D:
	if _textures.has(path):
		return _textures[path]
	var t: Texture2D = null
	if ResourceLoader.exists(path):
		t = load(path) as Texture2D
	_textures[path] = t
	return t


static func ui_art(file: String) -> Texture2D:
	return art("res://Assets/UI/" + file)


## Character directories are named after the character ("kyle" -> "Kyle"). kind: select, bust, icon.
static func portrait(char_id: String, kind: String = "bust") -> Texture2D:
	# The packed filesystem is case-sensitive, including multi-word fighter names.
	var tree := Engine.get_main_loop() as SceneTree
	var content := tree.root.get_node_or_null("Content") if tree else null
	var dir := str(content.call(&"character_dir", char_id)) if content else ""
	if dir.is_empty():
		return null
	return art(dir.path_join("portraits").path_join(kind + ".webp"))


static func logo() -> Texture2D:
	return art("res://Assets/Branding/logo_official.png")


## Shared seamless noise for ink edges, mist and grain.
static func noise() -> NoiseTexture2D:
	if _noise == null:
		var n := FastNoiseLite.new()
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 0.012
		n.fractal_octaves = 5
		n.seed = 7
		_noise = NoiseTexture2D.new()
		_noise.width = 512
		_noise.height = 512
		_noise.seamless = true
		_noise.noise = n
	return _noise


# ---- Stitching: the shared structural motif ----

## Dashed thread along a line, like the stitching on a belt.
static func draw_stitch(c: CanvasItem, from: Vector2, to: Vector2, color: Color, width: float = 2.0, dash: float = 9.0, gap: float = 6.0) -> void:
	var length := from.distance_to(to)
	if length < 1.0:
		return
	var dir := (to - from) / length
	var pts := PackedVector2Array()
	var p := 0.0
	while p < length:
		pts.append(from + dir * p)
		pts.append(from + dir * minf(p + dash, length))
		p += dash + gap
	c.draw_multiline(pts, color, width)


## Solid line with a stitched line next to it.
static func draw_double(c: CanvasItem, from: Vector2, to: Vector2, color: Color, offset: float = 6.0) -> void:
	c.draw_line(from, to, color, 2.0)
	var n := (to - from).normalized().orthogonal() * -offset
	draw_stitch(c, from + n, to + n, Color(color, color.a * 0.7))


static func draw_stitched_rect(c: CanvasItem, r: Rect2, color: Color, inset: float = 7.0) -> void:
	var a := r.grow(-inset)
	draw_stitch(c, a.position, Vector2(a.end.x, a.position.y), color)
	draw_stitch(c, Vector2(a.end.x, a.position.y), a.end, color)
	draw_stitch(c, a.end, Vector2(a.position.x, a.end.y), color)
	draw_stitch(c, Vector2(a.position.x, a.end.y), a.position, color)


## Focus mark: one clear shape used by every control.
static func draw_focus(c: CanvasItem, r: Rect2) -> void:
	# An ink keyline separates the ring from both bright portraits and dark panels.
	c.draw_rect(r.grow(4.0), INK, false, 7.0)
	c.draw_rect(r.grow(4.0), PAPER, false, 3.0)


# ---- Godot theme for plain controls ----

static func theme() -> Theme:
	if _theme != null and is_equal_approx(_theme_scale, text_scale()):
		return _theme
	_theme_scale = text_scale()
	var t := Theme.new()
	t.default_font = font(&"body")
	t.default_font_size = fs(&"body")
	t.set_color(&"font_color", &"Label", PAPER)
	t.set_font(&"font", &"Button", style_font(&"button"))
	t.set_font_size(&"font_size", &"Button", fs(&"button"))
	for n: StringName in [&"font_color", &"font_hover_color", &"font_focus_color", &"font_pressed_color", &"font_hover_pressed_color"]:
		t.set_color(n, &"Button", PAPER)
	t.set_color(&"font_disabled_color", &"Button", PAPER_MUTE)
	t.set_stylebox(&"normal", &"Button", outlined(INK_3, Color("796a68"), 2, 32, 14))
	t.set_stylebox(&"hover", &"Button", outlined(INK_4, PAPER_MUTE, 2, 32, 14))
	t.set_stylebox(&"pressed", &"Button", outlined(RED_DEEP, RED, 2, 32, 14))
	t.set_stylebox(&"disabled", &"Button", outlined(INK_2, LINE_SOFT, 2, 32, 14))
	t.set_stylebox(&"focus", &"Button", outlined(Color.TRANSPARENT, PAPER, 3))
	t.set_stylebox(&"normal", &"LineEdit", outlined(INK, Color("796a68"), 2, 20, 14))
	t.set_stylebox(&"focus", &"LineEdit", outlined(Color(0, 0, 0, 0), PAPER, 3, 20, 14))
	t.set_stylebox(&"read_only", &"LineEdit", outlined(INK_2, LINE_SOFT, 2, 20, 14))
	t.set_color(&"font_color", &"LineEdit", PAPER)
	t.set_color(&"font_placeholder_color", &"LineEdit", PAPER_MUTE)
	t.set_color(&"caret_color", &"LineEdit", PAPER)
	t.set_color(&"selection_color", &"LineEdit", RED)
	t.set_stylebox(&"panel", &"PanelContainer", panel_box())
	t.set_stylebox(&"panel", &"ScrollContainer", StyleBoxEmpty.new())
	t.set_stylebox(&"focus", &"ScrollContainer", StyleBoxEmpty.new())
	t.set_stylebox(&"scroll", &"VScrollBar", flat(Color(PAPER, 0.06), 4, 0))
	t.set_stylebox(&"scroll_focus", &"VScrollBar", flat(Color(PAPER, 0.06), 4, 0))
	t.set_stylebox(&"grabber", &"VScrollBar", flat(PAPER_MUTE, 5, 9))
	t.set_stylebox(&"grabber_highlight", &"VScrollBar", flat(PAPER, 5, 9))
	t.set_stylebox(&"grabber_pressed", &"VScrollBar", flat(RED_HOT, 5, 9))
	t.set_stylebox(&"panel", &"TooltipPanel", outlined(INK_2, LINE, 1, 14, 8))
	_theme = t
	return t
