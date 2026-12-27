extends Control
## Belt-shaped progress bar. value 0..1, or -1 while the amount is unknown.

const T := preload("res://UI/theme/ui_theme.gd")

var value := 0.0:
	set(v):
		value = v
		queue_redraw()
var _t := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(480, 14)


func _process(delta: float) -> void:
	if value < 0.0 and is_visible_in_tree():
		_t = fmod(_t + delta * 0.6, 1.0)
		queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, Vector2(size.x, 14))
	draw_rect(r, T.LINE_SOFT)
	if value >= 0.0:
		draw_rect(Rect2(0, 0, r.size.x * clampf(value, 0, 1), 14), T.RED)
	else:
		var x := r.size.x * (_t * 1.3 - 0.3)
		draw_rect(Rect2(maxf(0, x), 0, minf(r.size.x * 0.3 + minf(x, 0), r.size.x - maxf(0, x)), 14), T.RED)
	T.draw_stitch(self, Vector2(4, 7), Vector2(r.size.x - 4, 7), Color(T.PAPER, 0.35))
