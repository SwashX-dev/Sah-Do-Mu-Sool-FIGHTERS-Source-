extends PanelContainer
## Short message at the top right. Created by App.toast().

const T := preload("res://UI/theme/ui_theme.gd")

var _kind: StringName = &"info"


func setup(text: String, kind: StringName) -> void:
	_kind = kind
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_SHRINK_END
	add_theme_stylebox_override(&"panel", T.flat(T.INK_3, 32, 18))
	var l := T.label(text, &"body")
	if l.get_minimum_size().x > 620.0:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 620
	add_child(l)


func _ready() -> void:
	var tw := create_tween()
	modulate.a = 0.0
	tw.tween_property(self, "modulate:a", 1.0, T.FAST)
	tw.tween_interval(4.0)
	tw.tween_property(self, "modulate:a", 0.0, T.MED)
	tw.tween_callback(queue_free)


func _draw() -> void:
	draw_rect(Rect2(0, 0, 8, size.y), T.GOLD if _kind == &"reward" else (T.RED if _kind == &"error" else T.PAPER_DIM))
	T.draw_stitch(self, Vector2(16, 0), Vector2(16, size.y), Color(T.PAPER, 0.25))
