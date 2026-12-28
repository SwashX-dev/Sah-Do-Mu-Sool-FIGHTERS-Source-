extends Control
## The enamel and lettering come from the same artwork as the wearable.

const Gear := preload("res://Scripts/match/legacy_gear.gd")
const T := preload("res://UI/theme/ui_theme.gd")
const LIGHT := Color("ffe4a0")
const BRONZE := Color("825124")
const STRIKE := 0.38
const DURATION := 2.15

var _age := 0.0
var _burst := -1.0
var _owned := false
var _coin: Texture2D


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	clip_contents = true
	_coin = T.ui_art("coin.webp")
	set_process(not T.reduced_motion())


func set_claimed(value: bool) -> void:
	if _owned != value:
		_owned = value
		queue_redraw()


func celebrate() -> void:
	_burst = 0.0


func _process(delta: float) -> void:
	_age += delta
	if _burst >= 0:
		_burst += delta
		if _burst >= DURATION:
			_burst = -1.0
	queue_redraw()


func _draw() -> void:
	var factor := minf(size.x / 678.0, size.y / 786.0)
	var center := size * 0.5 - Vector2(0, 46 * factor)
	draw_set_transform(center, 0.0, Vector2.ONE * factor)
	_pennant()
	var t := _burst - STRIKE
	var impact := 1.0 - clampf(t / 0.72, 0, 1) if t >= 0 else 0.0
	for i in 13:
		draw_circle(Vector2.ZERO, 330.0 - 15 * i, Color(T.GOLD, 0.016 + impact * 0.025))
	for i in 2:
		var r := 252.0 + 12 * i
		draw_arc(Vector2.ZERO, r, 0, TAU, 160, Color(T.GOLD, 0.62), 2, true)
	for i in 84:
		var ray := Vector2.from_angle(TAU * i / 84)
		var major := i % 7 == 0
		draw_line(ray * 266, ray * (286 if major else 273), LIGHT if major else T.GOLD_DEEP, 3 if major else 1, true)
	_laurels()
	if t >= 0.0:
		_fireworks(t)
	var zoom := 1.0 + 0.012 * sin(_age * 1.8)
	var turn := 1.0
	if _burst >= 0.0 and t < 0.0:
		var spin := _burst / STRIKE
		turn = maxf(0.015, absf(cos(PI * spin)))
		zoom = 1.0 + 0.24 * sin(PI * spin) - 0.16 * spin
	elif t >= 0.0:
		zoom = 1.0 - 0.16 * cos(t * 23) * exp(-t * 7)
	draw_set_transform(center, 0, Vector2(turn, 1.0) * zoom * factor)
	Gear.draw_badge(self, Vector2.ZERO, 384, "og")
	draw_set_transform(center, 0, Vector2.ONE * factor)
	for i in 14:
		var point := Vector2.from_angle(2.39996 * i) * (188 + i % 6 * 11)
		var flash := pow(maxf(0, cos(_age * 1.6 + i * 3.4)), 8)
		_glint(point, 3 + flash * 12, Color(LIGHT, 0.28 + flash * 0.72))
	var caption := "FOUNDER" if _owned else "ORIGINAL PLAYER"
	draw_string(T.font(&"poster"), Vector2(-330, 356), caption, HORIZONTAL_ALIGNMENT_CENTER, 660, 62, LIGHT)
	draw_string(T.font(&"display"), Vector2(-330, 403), "BADGE  /  OWNED" if _owned else "UNIFORM BADGE",
		HORIZONTAL_ALIGNMENT_CENTER, 660, 28, T.PAPER_DIM)


func _pennant() -> void:
	var edge := PackedVector2Array([Vector2(-180, -365), Vector2(180, -365), Vector2(180, 188),
		Vector2(0, 303), Vector2(-180, 188), Vector2(-180, -365)])
	draw_colored_polygon(edge.slice(0, 5), Color("450c16"))
	draw_polyline(edge, BRONZE, 4, true)
	for side: int in [-1, 1]:
		draw_line(Vector2(159 * side, -363), Vector2(159 * side, 180), T.RED_DEEP, 26)
		T.draw_stitch(self, Vector2(167 * side, -359), Vector2(167 * side, 180), T.GOLD)
		T.draw_stitch(self, Vector2(167 * side, 180), Vector2(0, 287), T.GOLD)
	for i in 7:
		var x := (i - 3) * 29.0
		_glint(Vector2(x, -316), 12 if i == 3 else 6, LIGHT if i == 3 else T.GOLD)


func _laurels() -> void:
	for side: int in [-1, 1]:
		for i in 13:
			var angle := 1.28 - 0.127 * i
			var normal := Vector2(side * cos(angle), sin(angle))
			var tangent := Vector2(side * sin(angle), -cos(angle))
			var base := normal * 296
			var tip := base + tangent * 54 + normal * 23
			var leaf := PackedVector2Array([base, base + tangent * 17 + normal * 18,
				tip, base + tangent * 32 + normal * 4])
			draw_colored_polygon(leaf, T.GOLD if i % 2 else Color("c68a37"))
			draw_line(base, tip, LIGHT, 1.8, true)


func _glint(at: Vector2, r: float, tint: Color) -> void:
	if r < 1.5:
		return
	var points := PackedVector2Array()
	for i in 8:
		points.append(at + Vector2.from_angle(i * TAU / 8.0) * r * (1.0 if i % 2 == 0 else 0.27))
	draw_colored_polygon(points, tint)


func _fireworks(elapsed: float) -> void:
	var t := elapsed / (DURATION - STRIKE)
	for i in 3:
		var p := clampf(t * 2 - i * 0.16, 0, 1)
		draw_arc(Vector2.ZERO, 164 + 170 * ease(p, 0.48), 0, TAU, 96, Color(LIGHT, (1 - p) * 0.9), 7 - p * 6, true)
	for i in 58:
		var dir := Vector2.from_angle(2.39996 * i)
		var pos := dir * (100 + (150 + i % 6 * 12) * ease(t, 0.42)) + Vector2(0, 500 * t * t - 190 * t)
		# Fade falling coins before they reach the lettering or the pennant crop.
		var alpha := (1 - t * t) * (1 - smoothstep(258.0, 306.0, absf(pos.y)))
		if i % 4 == 0 and _coin != null:
			var radius := Vector2(maxf(0.08, absf(cos(t * 16 + i))), 1) * (13 + i % 8)
			draw_texture_rect(_coin, Rect2(pos - radius, 2 * radius), false, Color(1, 1, 1, alpha))
		else:
			_glint(pos, (4 + i % 9) * alpha, Color(LIGHT if i % 3 else T.GOLD, alpha))
