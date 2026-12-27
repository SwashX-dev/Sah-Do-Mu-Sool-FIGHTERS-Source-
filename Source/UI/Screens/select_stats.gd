extends "res://UI/widgets/stars.gd"
## Both fighter sheets share the standard ratings. Gavin's secret is a separate
## readout below them, with no numerical value, rarity bonus or gameplay stat.

const Kit = preload("res://UI/Screens/select_kit.gd")
const SECRET := "Reality Manipulation"
const GREEN := Color("6defac")

var has_reality := false
var _glitch := false


func set_fighter(c: Dictionary, rarity := "", restart := true) -> void:
	has_reality = c.get("id") == "gavin"
	_glitch = has_reality and not reduced_motion and not bool(T.setting("reduce_flashing", false))
	set_rows(Kit.star_rows(c, rarity), restart)


func row_count() -> int:
	return rows.size() + int(has_reality)


func _get_minimum_size() -> Vector2:
	return Vector2(super().x, row_height * row_count())


func _process(delta: float) -> void:
	var prev := int(_clock * 16.0)
	super(delta)
	if _glitch and int(_clock * 16.0) != prev:
		queue_redraw()


func _draw() -> void:
	super()
	if not has_reality:
		return
	var f := T.font(&"num")
	var y := (float(rows.size()) + 0.5) * row_height
	var x := minf(size.x - 37.0, label_width + star_radius * 11.0)
	var px := Kit.fit_px(f, SECRET, font_size, x - 43.0)
	var w := f.get_string_size(SECRET, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	Kit.text_c(self, f, Vector2(size.x - w * 0.5 if mirrored else w * 0.5, y), SECRET, px, GREEN)
	var center := Vector2(size.x - x if mirrored else x, y)
	var h := minf(30.0, row_height - 3.0)
	var panel := Rect2(center - Vector2(32, h * 0.5), Vector2(64, h))
	draw_rect(panel, Color(GREEN, 0.1))
	for side: float in [-1.0, 1.0]:
		var edge := center + Vector2(side * 32.0, 0)
		draw_line(edge - Vector2(0, h * 0.36), edge + Vector2(0, h * 0.36), GREEN, 2.0)
	# A brief horizontal tear every few seconds. The question marks stay legible.
	var frame := int(_clock * 16.0) % 43 if _glitch else 0
	if frame in [6, 7, 9]:
		var shift := -3.0 if frame == 7 else 3.0
		Kit.text_c(self, f, center - Vector2(shift, 0), "???", font_size, Color(GREEN, 0.45))
		draw_rect(Rect2(center + Vector2(-26.0 + shift * 2.0, shift), Vector2(52, 1.5)), GREEN)
		center.x += shift
	Kit.text_c(self, f, center, "???", font_size, GREEN.lightened(0.25))
