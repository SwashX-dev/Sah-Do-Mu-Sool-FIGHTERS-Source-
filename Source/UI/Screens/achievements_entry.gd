extends Button
## A controller-focusable row for a challenge or for one of its rewards.

const T := preload("res://UI/theme/ui_theme.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")

var selected := false
var _name := ""
var _status := ""
var _value := ""
var _earned := false
var _progress := -1.0


func _init() -> void:
	flat = true
	theme = T.theme()
	for state: StringName in [&"normal", &"hover", &"pressed", &"focus"]:
		add_theme_stylebox_override(state, StyleBoxEmpty.new())
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	mouse_entered.connect(grab_focus)


func configure(title: String, status: String, earned: bool, value := "", progress := -1.0) -> void:
	_name = title
	_status = status
	_earned = earned
	_value = value
	_progress = progress
	accessibility_name = " ".join([title, status, value])
	custom_minimum_size.y = clampf(T.scaled(94 if progress >= 0 else 78), 80, 112)
	queue_redraw()


func select(active: bool) -> void:
	selected = active
	queue_redraw()


func _draw() -> void:
	var box := Rect2(Vector2.ZERO, size)
	var color := T.GOLD if _earned else T.PAPER_MUTE
	draw_rect(box, T.INK_4 if selected else T.INK_2)
	if selected:
		draw_rect(Rect2(0, 0, 6, size.y), T.GOLD if _earned else T.RED_HOT)
	var x := 22.0
	if _progress >= 0.0:
		var center := Vector2(46, size.y * 0.5)
		draw_circle(center, 19, T.INK_3, true, -1, true)
		draw_arc(center, 19, -PI * 0.5, PI * 1.5, 36, T.LINE, 3, true)
		if _progress > 0:
			draw_arc(center, 19, -PI * 0.5, TAU * _progress - PI * 0.5, 36, T.GOLD, 3, true)
		if _earned:
			draw_polyline(PackedVector2Array([center + Vector2(-9, 0), center + Vector2(-3, 6), center + Vector2(9, -7)]), color, 3, true)
		else:
			draw_arc(center + Vector2(0, -3), 5, PI, TAU, 12, color, 2.5, true)
			draw_rect(Rect2(center + Vector2(-8, -2), Vector2(16, 11)), color)
			draw_circle(center + Vector2(0, 3), 2, T.INK_3)
		x = 86.0
	var right := size.x - 22
	var available := right - x
	var mid := size.y * 0.5
	if _value != "":
		var value_px := mini(30, T.scaled(26))
		var width := T.font(&"num").get_string_size(_value, HORIZONTAL_ALIGNMENT_LEFT, -1, value_px).x
		Kit.text_c(self, T.font(&"num"), Vector2(right - width * 0.5, mid), _value, value_px, color)
		available -= width + 16
	var px := Kit.fit_px(T.font(&"strong"), _name, mini(34, T.scaled(28)), available)
	var caption := Kit.fit_px(T.font(&"strong"), _status, mini(24, T.scaled(19)), available)
	draw_string(T.font(&"strong"), Vector2(x, mid - 2), _name, HORIZONTAL_ALIGNMENT_LEFT, available, px, T.PAPER)
	draw_string(T.font(&"strong"), Vector2(x, mid + caption + 4), _status, HORIZONTAL_ALIGNMENT_LEFT, available, caption, color if _earned else T.PAPER_DIM)
	if has_focus():
		draw_rect(box.grow(-1.5), T.PAPER, false, 2.0)
