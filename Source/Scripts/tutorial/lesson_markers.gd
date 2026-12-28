extends Node2D
## Noninteractive world-space lesson targets. The live fighters remain the demonstration.
const T := preload("res://UI/theme/ui_theme.gd")
var lesson: RefCounted
var _time := 0.0


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	if lesson == null or lesson.complete:
		return
	var alpha := 0.72 if T.reduced_motion() else 0.72 + sin(_time * 3.0) * 0.18
	var ink := Color(T.PAPER, alpha)
	match int(lesson.chapter):
		0:
			var x := -200.0 if lesson.step == 0 else (-100.0 if lesson.step == 1 else 80.0)
			draw_line(Vector2(x, -8), Vector2(x, -85), ink, 3.0, true)
			draw_polyline(PackedVector2Array([Vector2(x - 9, -22), Vector2(x, -8), Vector2(x + 9, -22)]), ink, 3.0, true)
			draw_arc(Vector2(x, -3), 24, PI, TAU, 28, ink, 3.0, true)
		2:
			if lesson.step == 0:
				draw_rect(Rect2(-450, -177, 240, 7), ink)
		9:
			draw_line(Vector2(-800, -110), Vector2(-620, -110), ink, 3.0, true)
			draw_polyline(PackedVector2Array([Vector2(-635, -120), Vector2(-620, -110), Vector2(-635, -100)]), ink, 3.0, true)
