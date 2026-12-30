extends Button
## Menu entries share one input target, even while the brush and lettering are moving.

const T := preload("res://UI/theme/ui_theme.gd")
const Brush := preload("res://UI/widgets/brush.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")

enum Kind { CATEGORY, DESTINATION, SHORTCUT }

# Monochrome, drawn at twice the largest display size. The icon and its lettering tint together.
const ICONS := {
	"Play": "M14 6 L41 24 L14 42 Z M6 9 V39",
	"Story": "M24 13 Q15 6 4 9 V37 Q15 34 24 41 Q33 34 44 37 V9 Q33 6 24 13 V41 M10 17 L17 19 M31 19 L38 17 M10 24 L17 26 M31 26 L38 24",
	"Fighters": "M11 5 L18 3 L24 10 L30 3 L37 5 L45 22 L38 26 L34 19 V31 L37 43 H11 L14 31 V19 L10 26 L3 22 Z M12 6 L22 19 M36 6 L18 29 M14 29 H34 M23 30 L19 38 M24 30 L30 35",
	"Competition": "M13 6 H35 V16 Q35 28 24 31 Q13 28 13 16 Z M13 10 H4 Q4 24 15 24 M35 10 H44 Q44 24 33 24 M24 31 V38 M17 38 H31 L35 43 H13 Z",
	"Shop": "M8 15 H40 L43 42 H5 Z M16 21 V12 A8 8 0 0 1 32 12 V21 M19 31 L23 35 L31 27",
	"Social": "M4 7 H34 V28 H18 L10 35 V28 H4 Z M41 17 H44 V37 H38 V44 L30 37 H22 M12 17 H13 M19 17 H20 M26 17 H27",
	"Settings": "M5 12 H12 M22 12 H43 M5 24 H28 M38 24 H43 M5 36 H12 M22 36 H43 M12 7 H22 V17 H12 Z M28 19 H38 V29 H28 Z M12 31 H22 V41 H12 Z",
	"Friends": "M25 15 A8 8 0 1 1 9 15 A8 8 0 1 1 25 15 M3 41 V38 Q3 28 17 28 Q31 28 31 38 V41 M32 8 A8 8 0 0 1 32 23 M35 29 Q44 30 44 39 V41",
	"Invitations": "M4 10 H44 V38 H4 Z M5 12 L24 27 L43 12 M5 37 L17 23 M43 37 L31 23",
	"Daily Reward": "M4 16 H44 V24 H4 Z M8 24 V42 H40 V24 M24 17 V42 M24 16 C-4 16 13 -8 24 16 C52 16 35 -8 24 16",
	"Main Menu": "M3 23 L24 5 L45 23 M9 19 V42 H19 V29 H29 V42 H39 V19",
}

var kind: Kind
var caption: String
var hint: String
var active := false
var note := ""
var note_color := T.PAPER_DIM
var _icon: Texture2D
var _brush: Brush
var _shift := 0.0
var _motion: Tween


func configure(title: String, description: String, style: Kind, action: Callable) -> void:
	kind = style
	caption = title
	hint = description
	set_meta(&"label", title)
	accessibility_name = title
	accessibility_description = hint
	mouse_default_cursor_shape = CURSOR_POINTING_HAND
	for state: StringName in [&"normal", &"hover", &"pressed", &"focus", &"hover_pressed"]:
		add_theme_stylebox_override(state, StyleBoxEmpty.new())
	if kind != Kind.DESTINATION:
		var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="96" height="96" viewBox="0 0 48 48"><path d="%s" fill="none" stroke="white" stroke-width="3.6" stroke-linejoin="round" stroke-linecap="round"/></svg>'
		var img := Image.new()
		if img.load_svg_from_string(svg % ICONS[title]) == OK:
			_icon = ImageTexture.create_from_image(img)
	_brush = Brush.new(T.RED, 56 if kind == Kind.CATEGORY else 42)
	_brush.show_behind_parent = true
	add_child(_brush)
	resized.connect(_layout)
	focus_entered.connect(_highlight.bind(true))
	focus_exited.connect(_highlight.bind(false))
	pressed.connect(func() -> void: AudioDirector.play_ui(&"confirm"))
	pressed.connect(action)


func _gui_input(event: InputEvent) -> void:
	# Rebuilding a page beneath a stationary cursor must never steal pad focus.
	if event is InputEventMouseMotion and event.relative != Vector2.ZERO and not has_focus() and not App.is_blocked():
		grab_focus()


func set_note(value: String, color := T.PAPER_DIM) -> void:
	note = value
	note_color = color
	accessibility_name = caption if note.is_empty() else caption + ", " + note
	queue_redraw()


func mark(on: bool) -> void:
	active = on
	queue_redraw()


func _layout() -> void:
	_brush.position = Vector2(-10 if kind == Kind.CATEGORY else 0, 1)
	_brush.size = Vector2(size.x + (20 if kind == Kind.CATEGORY else 0), size.y - 2)
	queue_redraw()


func _highlight(on: bool) -> void:
	_brush.paint(on)
	var target := 9.0 if on else 0.0
	if _motion:
		_motion.kill()
	if T.reduced_motion():
		_set_shift(target)
		return
	_motion = create_tween()
	_motion.tween_method(_set_shift, _shift, target, T.FAST).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _set_shift(amount: float) -> void:
	_shift = amount
	queue_redraw()


func _draw() -> void:
	if size.x <= 0 or size.y <= 0:
		return
	var primary := kind == Kind.CATEGORY
	var shortcut := kind == Kind.SHORTCUT
	var lit := has_focus() or active
	var ink := T.PAPER if lit else T.PAPER_DIM
	var mid := size.y * 0.5
	var x := 18.0 + _shift
	var right := size.x - (44 if primary else 20)
	var baseline := mid
	if active and not has_focus():
		draw_rect(Rect2(0, 6, 6, size.y - 12), T.RED_HOT)
		draw_rect(Rect2(6, 6, size.x - 6, size.y - 12), Color(T.RED_DEEP, 0.3))
	if _icon:
		var side := 42 if primary else 36
		draw_texture_rect(_icon, Rect2(x, mid - side * 0.5, side, side), false, ink)
		x += side + (19 if primary else 13)
	if primary and lit:
		draw_polyline(PackedVector2Array([Vector2(right + 12, mid - 9), Vector2(right + 21, mid), Vector2(right + 12, mid + 9)]), ink, 4, true)
	elif kind == Kind.DESTINATION:
		if has_focus():
			draw_rect(Rect2(5, 10, 4, size.y - 20), T.PAPER)
		else:
			draw_line(Vector2(19, size.y - 1), Vector2(size.x - 12, size.y - 1), Color(T.PAPER_MUTE, 0.16), 1.0)
	elif shortcut:
		draw_line(Vector2(0, 15), Vector2(0, size.y - 15), Color(T.PAPER_MUTE, 0.4), 2)
	if not note.is_empty():
		var num := T.font(&"num")
		var small := clampi(T.scaled(24), 22, 28)
		var w := num.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, small).x
		if shortcut:
			baseline -= 14
			Kit.text_c(self, num, Vector2(x + w / 2, mid + 17), note, small, T.PAPER if has_focus() else note_color)
		else:
			right -= w
			Kit.text_c(self, num, Vector2(right + w / 2, mid), note, small, T.PAPER if has_focus() else note_color)
			right -= 12
	var font := T.font(&"poster" if primary else &"display")
	var px := T.scaled(47 if primary else (31 if shortcut else 36))
	if T.mobile:
		px = T.scaled(50 if primary else (31 if shortcut else 43))
	px = mini(px, 34 if shortcut else floori(size.y * (0.66 if primary else 0.72)))
	var title := caption.to_upper() if primary or shortcut else caption
	px = Kit.fit_px(font, title, px, right - x)
	draw_string(font, Vector2(x, baseline + (font.get_ascent(px) - font.get_descent(px)) / 2), title, HORIZONTAL_ALIGNMENT_LEFT, -1, px, ink)
