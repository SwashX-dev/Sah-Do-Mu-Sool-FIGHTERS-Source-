extends Control
## European wheel. Animation lands only on the authoritative result; no outcome generation here.

signal finished

const T := preload("res://UI/theme/ui_theme.gd")
const L := preload("res://UI/Screens/lounge_style.gd")
const ORDER := [0, 32, 15, 19, 4, 21, 2, 25, 17, 34, 6, 27, 13, 36, 11, 30, 8, 23, 10, 5, 24, 16, 33, 1, 20, 14, 31, 9, 22, 18, 29, 7, 28, 12, 35, 3, 26]
const RED := [1, 3, 5, 7, 9, 12, 14, 16, 18, 19, 21, 23, 25, 27, 30, 32, 34, 36]

var angle := 0.0
var ball_angle := -PI / 2.0
var ball_radius := 0.79
var result := -1
var spinning := false
var _tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _process(_delta: float) -> void:
	if spinning:
		queue_redraw()


func show_result(number: int, animate: bool) -> void:
	if number < 0 or number > 36:
		return
	if _tween != null:
		_tween.kill()
	result = number
	var target := angle + TAU * 2.0
	var landing := target + (ORDER.find(number) + 0.5) * TAU / 37.0 - PI / 2.0
	while landing > ball_angle - TAU * 4.0:
		landing -= TAU
	if animate and not T.reduced_motion():
		spinning = true
		ball_radius = 0.91
		_tween = create_tween().set_parallel(true)
		_tween.tween_property(self, "angle", target, 2.6).set_trans(Tween.TRANS_QUART).set_ease(Tween.EASE_OUT)
		_tween.tween_property(self, "ball_angle", landing, 2.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_tween.tween_property(self, "ball_radius", 0.79, 1.3).set_delay(1.1).set_trans(Tween.TRANS_SINE)
		_tween.chain().tween_callback(func() -> void:
			spinning = false
			queue_redraw()
			finished.emit())
	else:
		angle = target
		ball_angle = landing
		ball_radius = 0.79
		spinning = false
		queue_redraw()
		finished.emit()


func _draw() -> void:
	var center := size * 0.5
	var r := minf(size.x, size.y) * 0.48
	draw_circle(center + Vector2(0, 9), r + 8, Color(0, 0, 0, 0.4))
	draw_circle(center, r, Color("45261f"))
	draw_circle(center, r - 4, Color("a67a46"))
	draw_circle(center, r - 8, Color("24151a"))
	for i in 37:
		var a := angle + i * TAU / 37.0 - PI / 2.0
		var b := a + TAU / 37.0
		var n: int = ORDER[i]
		var color := Color("28634e") if n == 0 else (Color("8c283c") if n in RED else Color("18161b"))
		var poly := PackedVector2Array([center + Vector2.from_angle(a) * r * 0.57, center + Vector2.from_angle(a) * r * 0.87, center + Vector2.from_angle(b) * r * 0.87, center + Vector2.from_angle(b) * r * 0.57])
		draw_colored_polygon(poly, color)
		draw_line(poly[0], poly[1], Color("c5a16b"), 1, true)
		var at := center + Vector2.from_angle((a + b) * 0.5) * r * 0.72
		draw_set_transform(at, (a + b) * 0.5 + PI / 2.0)
		draw_string(T.font(&"strong"), Vector2(-12, 5), str(n), HORIZONTAL_ALIGNMENT_CENTER, 24, maxi(12, int(r * 0.068)), L.PAPER)
		draw_set_transform(Vector2.ZERO)
	draw_arc(center, r * 0.88, 0, TAU, 96, L.GOLD_DIM, 3, true)
	draw_circle(center, r * 0.56, Color("492721"))
	draw_arc(center, r * 0.55, 0, TAU, 64, L.GOLD_DIM, 2, true)
	for k in 4:
		var a := angle + k * PI / 2
		draw_line(center + Vector2.from_angle(a) * 12, center + Vector2.from_angle(a) * r * 0.37, L.GOLD_DIM, 8, true)
	draw_circle(center, r * 0.12, Color("d5ad6e"))
	draw_circle(center, r * 0.07, Color("f0d09b"))
	if result >= 0:
		var ball := center + Vector2.from_angle(ball_angle) * r * ball_radius
		draw_circle(ball + Vector2(2, 3), 6, Color(0, 0, 0, 0.45))
		draw_circle(ball, 6, L.PAPER)
		draw_circle(ball + Vector2(-1.5, -1.5), 2, Color.WHITE)
