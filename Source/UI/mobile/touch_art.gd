extends Control
## Redrawn only when a touch changes or the local fighter gains a weapon or meter.
const C := preload("res://Scripts/sim/sim_const.gd")
const T := preload("res://UI/theme/ui_theme.gd")
const NAMES := {C.IN_LIGHT: "LIGHT", C.IN_HEAVY: "HEAVY", C.IN_BLOCK: "BLOCK", C.IN_JUMP: "JUMP",
	C.IN_GRAB: "GRAB", C.IN_DODGE: "DODGE", C.IN_SPECIAL: "SPECIAL", C.IN_ULTIMATE: "ULT"}
const EDGE := Color(0.95, 0.91, 0.86, 0.70)
const WASH := Color(0.025, 0.018, 0.033, 0.57)
const ACTIVE := Color(0.78, 0.07, 0.11, 0.87)


func _draw() -> void:
	var pad := get_parent()
	var scale_by: Vector2 = Vector2.ONE * pad.unit
	draw_set_transform(pad.stick, 0, scale_by)
	_draw_stick(pad.tilt)
	if not pad.practice():
		draw_set_transform(pad.pause_at, 0, scale_by)
		_disc(54, pad.pause_held(), EDGE)
		for x: int in [-16, 4]:
			draw_rect(Rect2(x, -18, 12, 36), T.PAPER)
	for bit: int in pad.buttons:
		if not bit & pad._mask:
			continue
		var radius: float = pad.BUTTONS[bit].z
		var pressed: bool = (pad.down & bit) != 0
		var title: String = NAMES.get(bit, "DROP" if pad.armed else "PICK UP")
		if pad.mini != "":
			if bit == C.IN_LIGHT:
				title = "THROW" if pad.mini == "dodge" else "HIT"
			if bit == C.IN_BLOCK and pad.mini == "dodge":
				title = "CATCH"
		draw_set_transform(pad.buttons[bit], 0, scale_by)
		var charged: bool = bit == C.IN_ULTIMATE and pad.meter == C.ULT_MAX
		var accent := T.GOLD if charged else (T.RED_HOT if bit == C.IN_LIGHT else EDGE)
		_disc(radius, pressed, accent)
		if bit == C.IN_ULTIMATE and pad.meter > 0:
			draw_arc(Vector2.ZERO, radius - 6, -PI / 2, -PI / 2 + TAU * float(pad.meter) / C.ULT_MAX, 56, T.GOLD, 8, true)
		var ink := Color.WHITE if pressed else (Color("ffe395") if charged else T.PAPER)
		var icon_scale := radius / 80.0
		draw_set_transform(pad.buttons[bit] - Vector2(0, radius * 0.21) * pad.unit, 0, scale_by * icon_scale)
		_icon(bit, ink, pad.armed)
		draw_set_transform(pad.buttons[bit], 0, scale_by)
		var f := T.font(&"display")
		var px := roundi(radius * 0.38)
		var w := f.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		var at := Vector2(-w * 0.5, radius * 0.56)
		draw_string_outline(f, at, title, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 5, Color(T.INK, 0.65))
		draw_string(f, at, title, HORIZONTAL_ALIGNMENT_LEFT, -1, px, ink)


func _disc(radius: float, pressed: bool, accent: Color) -> void:
	if pressed:
		# Keep the held state visible around the fingertip.
		draw_circle(Vector2.ZERO, radius + 8, Color(Color.WHITE, 0.65), false, 3, true)
	draw_circle(Vector2.ZERO, radius + 3, Color(T.INK, 0.40), true, -1, true)
	draw_circle(Vector2.ZERO, radius, ACTIVE if pressed else WASH, true, -1, true)
	draw_circle(Vector2.ZERO, radius, Color.WHITE if pressed else accent, false, 5 if pressed else 3, true)
	draw_arc(Vector2.ZERO, radius - 8, 0.85 * PI, 1.65 * PI, 34, Color(accent, 0.48), 2.0, true)


func _draw_stick(tilt: Vector2) -> void:
	var on := tilt.length_squared() > 0.17 * 0.17
	var sprint := tilt.length_squared() >= 0.9 * 0.9
	draw_circle(Vector2.ZERO, 162, Color(T.INK, 0.31), true, -1, true)
	for direction: Vector2 in [Vector2.LEFT, Vector2.UP, Vector2.RIGHT, Vector2.DOWN]:
		var angle := direction.angle()
		var side := direction.orthogonal()
		var selected := on and tilt.normalized().dot(direction) > 0.42
		var tint := Color.WHITE if selected else EDGE
		draw_arc(Vector2.ZERO, 159, angle - 0.69, angle + 0.69, 24, tint, 6 if selected else 3, true)
		draw_polyline(PackedVector2Array([direction * 112 - side * 22, direction * 132, direction * 112 + side * 22]), tint, 8, true)
		if side.y != 0:
			draw_polyline(PackedVector2Array([direction * 174 - side * 20, direction * 188, direction * 174 + side * 20]), T.RED_HOT if sprint and selected else EDGE, 6, true)
	var at := tilt * 99.0
	draw_circle(at, 73, ACTIVE if on else WASH, true, -1, true)
	draw_circle(at, 73, Color.WHITE if on else EDGE, false, 4, true)
	draw_circle(at, 12, T.PAPER if on else EDGE, true, -1, true)


func _icon(bit: int, tint: Color, armed: bool) -> void:
	match bit:
		C.IN_JUMP:
			for y: int in [-24, -1]:
				_stroke([-27, y + 23, 0, y, 27, y + 23], tint)
		C.IN_LIGHT:
			draw_colored_polygon(_path([6,-29, -24,5, -4,5, -13,32, 25,-8, 6,-8, 18,-29]), tint)
		C.IN_HEAVY:
			_stroke([-25,11, 2,-16, -8,-26, 5,-28, 28,-5, 26,8, 15,-5, -12,22, -25,11], tint)
			_stroke([-30,28, 28,28], tint, 5)
		C.IN_BLOCK:
			_stroke([-25,-17, 0,-27, 25,-17, 22,5, 16,15, 0,27, -16,15, -22,5, -25,-17], tint)
			_stroke([0,-15, 0,12], tint, 5)
		C.IN_DODGE:
			for x: int in [-21, 2]:
				_stroke([x,-22, x+22,0, x,22], tint)
		C.IN_GRAB:
			_stroke([-12,26, -27,2, -25,-7, -18,-7, -13,2, -13,-20, -4,-21, -4,-26, 7,-26, 7,-19, 18,-19, 18,-11, 26,-11, 26,7, 16,26, -12,26], tint, 6)
			for x: int in [-4,7,17]:
				_stroke([x,-16, x,-2], tint, 5)
		C.IN_SPECIAL:
			_stroke([-7,25, -22,15, -26,-5, -11,2, -14,-11, 2,-29, 5,-15, 22,2, 19,17, 9,25, -7,25], tint, 6)
			draw_colored_polygon(_path([-6,23, 1,1, 10,23]), tint)
		C.IN_ULTIMATE:
			_stroke([-28,0, 0,-28, 28,0, 0,28, -28,0], tint, 6)
			draw_colored_polygon(_path([-11,0, 0,-13, 11,0, 0,13]), tint)
		C.IN_WEAPON:
			var d := -1 if armed else 1
			_stroke([0,20*d, 0,-22*d], tint)
			_stroke([-18,-4*d, 0,-22*d, 18,-4*d], tint)
			_stroke([-27,28*d, 27,28*d], tint, 5)


func _path(xy: Array) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in range(0, xy.size(), 2):
		points.append(Vector2(xy[i], xy[i+1]))
	return points


func _stroke(xy: Array, tint: Color, width := 8.0) -> void:
	draw_polyline(_path(xy), tint, width, true)
