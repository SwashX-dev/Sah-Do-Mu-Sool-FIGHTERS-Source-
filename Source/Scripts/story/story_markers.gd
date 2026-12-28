extends Node2D
## The target of an agility mission, drawn inside the match world. Purely visual: the session decides.

const T := preload("res://UI/theme/ui_theme.gd")

var session: RefCounted
var _clock := 0.0


func _ready() -> void:
	z_index = 60


func _process(delta: float) -> void:
	_clock += delta
	queue_redraw()


func _draw() -> void:
	if session == null or session.get("sim") == null:
		return
	var at: Vector2 = session.call(&"marker")
	if at == Vector2.INF:
		return
	var still := T.reduced_motion()
	var beat := 0.5 if still else 0.5 + 0.5 * sin(_clock * 4.0)
	var center := at - Vector2(0, 78 + (0.0 if still else sin(_clock * 2.6) * 6.0))
	draw_line(at, center, Color(T.GOLD, 0.35), 3.0, true)
	draw_set_transform(at, 0.0, Vector2(1.0, 0.24))
	draw_arc(Vector2.ZERO, 66.0, 0.0, TAU, 40, Color(T.GOLD, 0.55 + 0.35 * beat), 7.0, true)
	draw_set_transform(Vector2.ZERO)
	draw_circle(center, 45.0 + 5.0 * beat, Color(T.GOLD, 0.16))
	draw_circle(center, 31.0, Color(T.INK, 0.88))
	draw_arc(center, 31.0, 0.0, TAU, 40, T.GOLD, 5.0, true)
	var number := str(int(session.call(&"amount")) + 1)
	draw_string(T.font(&"num"), center + Vector2(-30, 13), number, HORIZONTAL_ALIGNMENT_CENTER, 60, 36, T.PAPER)
