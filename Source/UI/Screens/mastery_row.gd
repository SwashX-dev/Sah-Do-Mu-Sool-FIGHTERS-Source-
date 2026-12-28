extends Button
## One fighter in the mastery roster: patch, name, level and progress to the next level.

const T := preload("res://UI/theme/ui_theme.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")
const Emblem := preload("res://UI/widgets/mastery_emblem.gd")

## Accept from the keyboard or a gamepad. A click only selects.
signal opened()

var char_id := ""
var status: Dictionary = {}
var owned := true
var _clicked := false
var selected := false:
	set(v):
		selected = v
		queue_redraw()


func _init() -> void:
	flat = true
	custom_minimum_size = Vector2(0, 84)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for n: StringName in [&"normal", &"hover", &"pressed", &"focus", &"disabled"]:
		add_theme_stylebox_override(n, StyleBoxEmpty.new())
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	mouse_entered.connect(queue_redraw)
	mouse_exited.connect(queue_redraw)


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		_clicked = true
	elif e is InputEventKey or e is InputEventJoypadButton or e is InputEventAction:
		_clicked = false


func _pressed() -> void:
	if not _clicked:
		opened.emit()


func show_status(id: String, data: Dictionary, is_owned: bool) -> void:
	char_id = id
	status = data
	owned = is_owned
	tooltip_text = "%s, mastery level %d" % [Kit.char_name(id), int(data.level)]
	queue_redraw()


func _draw() -> void:
	if status.is_empty():
		return
	var r := Rect2(Vector2.ZERO, size)
	var col := Emblem.colors(char_id)
	draw_rect(r, T.INK_4 if selected or is_hovered() else Color(T.INK_2, 0.9))
	if selected:
		draw_rect(Rect2(0, 0, 6, size.y), col.a)
	Emblem.draw(self, Rect2(14, 6, 72, 72), char_id, int(status.level), float(status.ratio), -1.0, not owned)
	var x := 100.0
	var w := size.x - x - 18.0
	var num := "%d" % int(status.level)
	var nf := T.font(&"num")
	var num_px := mini(T.scaled(34), 42)
	var num_w := nf.get_string_size(num, HORIZONTAL_ALIGNMENT_LEFT, -1, num_px).x
	var f := T.font(&"display")
	var text := Kit.char_name(char_id)
	draw_string(f, Vector2(x, 42), text, HORIZONTAL_ALIGNMENT_LEFT, w - num_w - 10.0, Kit.fit_px(f, text, mini(T.scaled(32), 38), w - num_w - 10.0), T.PAPER if owned else T.PAPER_MUTE)
	draw_string(nf, Vector2(x + w - num_w, 43), num, HORIZONTAL_ALIGNMENT_LEFT, -1, num_px, col.glow if int(status.level) >= int(status.max) else T.PAPER_DIM)
	var bar := Rect2(x, 58, w, 8)
	draw_rect(bar, T.LINE_SOFT)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * float(status.ratio), bar.size.y)), col.a)
	if has_focus():
		T.draw_focus(self, r.grow(-6.0))
