extends RefCounted
## Original vector ink, beadwork and leather shading. Persistent effects use only
## the supplied snapshot age, so seeking/rollback never leaves orphaned emitters.

const Sim = preload("res://Scripts/sim/match_sim.gd")
const Atlas = preload("res://Scripts/match/fx_atlas.gd")
const Strokes = preload("res://Scripts/match/ultimate_strokes.gd")
const Timeline = preload("res://Scripts/match/ultimate_timeline.gd")
const T = preload("res://UI/theme/ui_theme.gd")
const ROSE := Color("ff8eae")
const GOLD := Color("ffe4a0")
const AMBER := Color("ffae66")
const BLUE := Color("a4d9ff")
const PAPER := Color("fff9e9")
const INK := Color("211c2b")
const EFFECTS := ["ink", "embers", "lotus", "frost", "aurora", "sunburst"]


static func _outline(ci: Node2D, points: PackedVector2Array, color: Color, width: float = 3.0) -> void:
	var closed := points.duplicate()
	closed.append(points[0])
	ci.draw_polyline(closed, color, width, true)


static func _glyph(ci: Node2D, at: Vector2, glyph: String, size: int, color: Color) -> void:
	var font := T.font(&"display")
	var width := font.get_string_size(glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var p := at + Vector2(-width * 0.5, size * 0.33)
	ci.draw_string_outline(font, p, glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 5, Color(INK, color.a))
	ci.draw_string(font, p, glyph, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


static func _cross(ci: Node2D, at: Vector2, size: float, alpha: float) -> void:
	var outline := Color(INK, alpha * 0.75)
	ci.draw_line(at - Vector2(0, size * 0.64), at + Vector2(0, size * 0.72), outline, size * 0.26, true)
	ci.draw_line(at + Vector2(-size * 0.43, -size * 0.23), at + Vector2(size * 0.43, -size * 0.23), outline, size * 0.26, true)
	ci.draw_line(at - Vector2(0, size * 0.64), at + Vector2(0, size * 0.72), Color(GOLD, alpha), size * 0.15, true)
	ci.draw_line(at + Vector2(-size * 0.43, -size * 0.23), at + Vector2(size * 0.43, -size * 0.23), Color(GOLD, alpha), size * 0.15, true)
	ci.draw_line(at - Vector2(1, size * 0.55), at + Vector2(-1, size * 0.6), Color(PAPER, alpha), maxf(1, size * 0.04), true)


## Low-profile wave. No radial screen rays; its edge travels along the ground.
static func ground_wave(ci: Node2D, at: Vector2, age: float, duration: float,
		radius: float, color: Color, flash: float = 1.0) -> void:
	if age < 0 or age >= duration:
		return
	var u := age / duration
	var spread := 0.08 + 0.92 * (1.0 - pow(1.0 - u, 3.0))
	var alpha := 1.0 - smoothstep(0.35, 1.0, u)
	ci.draw_set_transform(at)
	Atlas.draw(ci, "ring", Vector2.ZERO, Vector2(radius * 2, radius * 0.36) * spread, Color(color, alpha * 0.65))
	Atlas.draw(ci, "ring_thin", Vector2.ZERO, Vector2(radius * 1.91, radius * 0.31) * spread, Color(PAPER, alpha * 0.78))
	Atlas.draw(ci, "glow", Vector2.ZERO, Vector2(radius * 1.1, 120) * spread, Color(color, alpha * 0.2 * flash))
	for face: float in [-1, 1]:
		ci.draw_set_transform(at + Vector2(radius * spread * face, -12), -0.07 * face, Vector2(face, 1))
		Atlas.draw(ci, "streak_1", Vector2(-42, 0), Vector2(94, 6) * (1.0 - u * 0.4), Color(PAPER, alpha * 0.8))
	ci.draw_set_transform(Vector2.ZERO)


static func nolan_pulse(ci: Node2D, at: Vector2, height: float, age: float, density: float,
		motion: bool, flash: float) -> void:
	var radius := float(Sim.SLUR_RADIUS) / Sim.SUB
	if age >= 12 and age < 38:
		var warning := smoothstep(12, 27, age) * (1 - smoothstep(30, 38, age))
		ci.draw_arc(at, radius, -PI, PI, 96, Color(ROSE, warning * 0.5), 3, true)
		for side: float in [-1, 1]:
			var edge := at + Vector2(radius * side, 0)
			ci.draw_line(edge - Vector2(0, 26), edge + Vector2(0, 6), Color(PAPER, warning), 4, true)
	ground_wave(ci, at, age - Timeline.NOLAN_PULSE, 26, radius, ROSE, flash)
	if age < 30 or age >= 61:
		return
	var u := (age - 30) / 31.0
	var alpha := 1.0 - smoothstep(0.45, 1.0, u)
	var spread := smoothstep(0, 1, u) if motion else 0.65
	const SYMBOLS := ["*", "#", "!", "@", "%", "*", "!", "*"]
	var count := mini(SYMBOLS.size(), ceili(10 * density))
	for j in count:
		var angle := -PI + j * PI / maxf(1, count - 1)
		var pos := at + Vector2(0, -height * 0.7) + Vector2(cos(angle) * radius * 0.89, sin(angle) * 195 - 35) * spread
		_glyph(ci, pos, SYMBOLS[j], 23 + j % 3 * 4, Color(PAPER if j % 2 else ROSE, alpha))


## The twin speed lines last as long as the caster's boost, even at rest.
static func tempo(ci: Node2D, at: Vector2, age: float, left: int, motion: bool) -> void:
	var alpha := smoothstep(30, 46, age) * smoothstep(0, 30, left)
	var angle := age * 0.073 if motion else 0.0
	ci.draw_set_transform(at - Vector2(0, 9), -0.06)
	for j in 2:
		Strokes._crescent(ci, Vector2(67, 13), angle + j * PI, 2.37, 5, Color(ROSE, alpha * 0.85))
	ci.draw_set_transform(Vector2.ZERO)


## The bubble contains punctuation only. No dialogue is hidden behind the beep.
static func censorship(ci: Node2D, head: Vector2, face: float, age: float, reduced: bool, slot: int) -> void:
	if age < 25 or age >= 62:
		return
	var alpha := smoothstep(25, 30, age) * (1.0 - smoothstep(48, 62, age))
	var pop := 1.0 if reduced else 0.9 + 0.1 * smoothstep(25, 32, age)
	var center := head + Vector2(face * 63, -53 - (slot % 2) * 12)
	ci.draw_set_transform(center, 0 if reduced else -0.035 * face, Vector2.ONE * pop)
	var tail := PackedVector2Array([Vector2(-face * 35, 23), Vector2(-face * 49, 59), Vector2(-face * 10, 27)])
	ci.draw_colored_polygon(tail, Color(PAPER, alpha))
	_outline(ci, tail, Color(INK, alpha), 4)
	var shape := PackedVector2Array([Vector2(-104, -27), Vector2(-84, -44), Vector2(72, -41),
		Vector2(105, -24), Vector2(109, 20), Vector2(85, 35), Vector2(-84, 36), Vector2(-109, 16)])
	ci.draw_colored_polygon(shape, Color(PAPER, alpha))
	_outline(ci, shape, Color(INK, alpha), 5)
	ci.draw_line(Vector2(-82, -32), Vector2(54, -33), Color(ROSE, alpha * 0.72), 3, true)
	_glyph(ci, Vector2(0, -2), "@#$%!" if age < 40 else "*****!", 40, Color(INK, alpha))
	ci.draw_set_transform(Vector2.ZERO)


static func slow_symbols(ci: Node2D, head: Vector2, tick: float, left: float, slot: int, motion: bool) -> void:
	var alpha := smoothstep(0, 35, left) * 0.95
	for j in 3:
		var angle: float = j * TAU / 3 + slot * 0.73 + (tick * 0.037 if motion else 0.0)
		var p := head + Vector2(cos(angle) * 35, -19 + sin(angle) * 8)
		_glyph(ci, p, "*", 25 if sin(angle) > 0 else 20, Color(ROSE.lerp(PAPER, 0.6), alpha))


## Behind/in front of the fighter on separate layers. An upright prayer rosary
## settles into a waist orbit without hiding the face or implying invincibility.
static func rosary(ci: Node2D, at: Vector2, height: float, age: float, left: float,
		front: bool, density: float, motion: bool, flash: float, ally: bool = false, blessed: bool = true, guard: float = 0.0) -> void:
	var show := smoothstep(0, 13, age + 1) if not ally else 1.0
	var dissolve := 1.0 - smoothstep(0, 45, left)
	var alpha := show * (1.0 - dissolve)
	var intro := (1.0 - smoothstep(23, 43, age)) if not ally else 0.0
	var center := at - Vector2(0, height * 0.53)
	var rx := (58.0 if ally else 79.0) + 8.0 * intro + guard * 13.0
	var ry := lerpf(23.0, height * 0.54, intro) + 11.0 * guard
	var count := 12 if ally else 24
	var clock := age if motion else 0.0
	var turn := (clock * 0.026 + 0.13 * sin(clock * 0.072)) * (1.0 - intro)
	var tilt := sin(clock * 0.047) * (1.0 - intro) * 0.18
	if not front and guard > 0:
		Atlas.draw(ci, "ring", center, Vector2(rx, height * 0.59) * 2.5, Color(GOLD, alpha * guard))
		Atlas.draw(ci, "glow", center, Vector2.ONE * 275, Color(PAPER, guard * flash * 0.75))
	if not front and not ally:
		for j in 3:
			var offset := (j - 1) * 53.0
			Atlas.draw(ci, "shaft", center + Vector2(offset, -155), Vector2(38 + j * 11, 540), Color(GOLD, intro * alpha * 0.38 * flash))
		Atlas.draw(ci, "glow", center, Vector2(250, height * 1.74), Color(GOLD, alpha * (0.32 + intro * 0.35) * flash))
		ground_wave(ci, at, age - 18, 32, float(Sim.ROSARY_RADIUS) / Sim.SUB, GOLD, flash)
	for j in count:
		var angle := j * TAU / count + turn
		var next_angle := (j + 1) * TAU / count + turn
		var near := sin(angle) >= 0
		if near != front:
			continue
		var offset := Vector2(cos(angle) * rx, sin(angle) * ry).rotated(tilt)
		var p := center + offset + Vector2(cos(angle) * dissolve * 35, -dissolve * (20 + j % 5 * 6))
		var next := center + Vector2(cos(next_angle) * rx, sin(next_angle) * ry).rotated(tilt)
		if dissolve < 0.2:
			ci.draw_line(p, next, Color(GOLD, alpha * 0.76), 1.8, true)
		elif density > 0 and j % 2 == 0:
			Atlas.draw(ci, "glint", p, Vector2.ONE * (34 * sin(PI * dissolve)), Color(GOLD, flash * alpha))
		var size := (3.0 if ally else (5.1 if j % 6 else 7.2)) * (1.0 - dissolve * 0.55)
		ci.draw_circle(p, size + 1.6, Color(INK, alpha * 0.74), true, -1, true)
		ci.draw_circle(p, size, Color(GOLD, alpha), true, -1, true)
		ci.draw_circle(p + Vector2(-size * 0.24, -size * 0.3), size * 0.4, Color(PAPER, alpha), true, -1, true)
		if j % 6 == 0 and density > 0:
			Atlas.draw(ci, "glow", p, Vector2.ONE * size * 6, Color(GOLD, alpha * 0.55 * flash))
	# The pendant breaks away on a rescue. The orbit and protection remain.
	if front and not ally and blessed:
		var cross_at := center + Vector2(0, ry + 24)
		ci.draw_line(center + Vector2(0, ry), cross_at - Vector2(0, 15), Color(GOLD, alpha), 1.5, true)
		_cross(ci, cross_at, 19 + 5 * intro, alpha)
	if not front and density > 0 and not ally:
		for j in int(8 * density):
			var u := fposmod(j * 0.381 + (age * 0.008 if motion else 0), 1.0)
			var p := at + Vector2(sin(j * 7.51) * 88, -14 - u * (height + 35))
			Atlas.draw(ci, "spark_dot", p, Vector2.ONE * (4 + j % 3 * 2), Color(PAPER, sin(u * PI) * alpha * 0.64 * flash))


static func _football_shape(size: Vector2, top: float = 1.0, bottom: float = 1.0) -> PackedVector2Array:
	var p := PackedVector2Array()
	for j in 19:
		var u := j / 18.0
		p.append(Vector2((u - 0.5) * size.x, -pow(sin(u * PI), 0.8) * size.y * 0.5 * top))
	for j in range(17, 0, -1):
		var u := j / 18.0
		p.append(Vector2((u - 0.5) * size.x, pow(sin(u * PI), 0.8) * size.y * 0.5 * bottom))
	return p


static func football_object(ci: Node2D, center: Vector2, size: Vector2, alpha: float,
		rotation: float = 0.0, flash: float = 1.0) -> void:
	if alpha <= 0.001:
		return
	ci.draw_set_transform(center, rotation)
	var shape := _football_shape(size)
	Atlas.draw(ci, "glow", Vector2.ZERO, size * Vector2(1.3, 1.6), Color(AMBER, alpha * 0.18 * flash))
	ci.draw_colored_polygon(shape, Color(Color("91452e"), alpha))
	# Hand-cut leather bands follow the pointed silhouette instead of being an oval icon.
	ci.draw_colored_polygon(_football_shape(size * Vector2(0.96, 0.91), 0.28, 1.0), Color(Color("572e2c"), alpha))
	ci.draw_colored_polygon(_football_shape(size * Vector2(0.9, 0.74), 1.0, 0.25), Color(Color("bb6940"), alpha))
	var shine := PackedVector2Array()
	for j in 17:
		var u := (j + 1) / 18.0
		shine.append(Vector2((u - 0.5) * size.x * 0.93, -pow(sin(u * PI), 0.8) * size.y * 0.35))
	ci.draw_polyline(shine, Color(Color("edb77b"), alpha * 0.8), maxf(2, size.y * 0.025), true)
	_outline(ci, shape, Color(INK, alpha), maxf(2.5, size.y * 0.026))
	# Twin broad end stripes, a curved seam, five raised laces and small stitch holes.
	for side: float in [-1, 1]:
		var stripe := PackedVector2Array()
		for j in 9:
			var y := (j / 8.0 - 0.5) * size.y * 0.78
			stripe.append(Vector2(side * size.x * (0.29 - 0.04 * pow(absf(y) / (size.y * 0.39), 2)), y))
		ci.draw_polyline(stripe, Color(PAPER, alpha * 0.95), maxf(3.0, size.x * 0.047), true)
	ci.draw_line(Vector2(-size.x * 0.19, -size.y * 0.055), Vector2(size.x * 0.19, -size.y * 0.055), Color(INK, alpha), maxf(2, size.y * 0.045), true)
	for j in 5:
		var x := (j - 2) * size.x * 0.067
		ci.draw_line(Vector2(x + 1, -size.y * 0.15), Vector2(x - 1, size.y * 0.05), Color(INK, alpha), maxf(3, size.x * 0.022), true)
		ci.draw_line(Vector2(x, -size.y * 0.15), Vector2(x - 2, size.y * 0.035), Color(PAPER, alpha), maxf(2, size.x * 0.013), true)
	ci.draw_set_transform(Vector2.ZERO)


## Sideline dashes and a row of chevrons point along the locked charge.
static func tackle_warning(ci: Node2D, at: Vector2, face: float, age: float, owner: Color, motion: bool) -> void:
	if age >= Sim.TOUCHDOWN_START:
		return
	var alpha := smoothstep(0, 5, age + 1)
	var progress := age / Sim.TOUCHDOWN_START
	ci.draw_set_transform(at - Vector2(0, 26), 0, Vector2(face, 1))
	var path := PackedVector2Array([Vector2(53, -11), Vector2(339, -11), Vector2(373, 0), Vector2(339, 11), Vector2(53, 11)])
	ci.draw_colored_polygon(path, Color(INK, alpha * 0.64))
	ci.draw_line(Vector2(53, 14), Vector2(53 + 295 * progress, 14), Color(owner.lightened(0.32), alpha), 5, true)
	for j in 9:
		var x := 67 + j * 31
		ci.draw_line(Vector2(x, -16), Vector2(x, -10), Color(PAPER, alpha * 0.84), 3, true)
	for j in 4:
		var x: float = 93 + 73 * j + (33 * progress if motion else 0)
		var tip := PackedVector2Array([Vector2(x, -17), Vector2(x + 20, 0), Vector2(x, 17)])
		ci.draw_polyline(tip, Color(INK, alpha), 11, true)
		ci.draw_polyline(tip, Color(PAPER if j <= progress * 4 else AMBER, alpha), 6, true)
	ci.draw_set_transform(Vector2.ZERO)


static func touchdown(ci: Node2D, landing: Vector2, age: float, slot: int, owner: Color,
		density: float, motion: bool, flash: float, front: bool) -> void:
	var ball := Timeline.football(landing, age, slot)
	if ball.is_empty():
		return
	var center: Vector2 = ball.center
	var size: Vector2 = ball.size
	var alpha: float = ball.alpha
	if not front:
		if age < Timeline.FOOTBALL_IMPACT:
			var warning := smoothstep(67, 75, age)
			ci.draw_set_transform(landing)
			Atlas.draw(ci, "shadow", Vector2.ZERO, Vector2(310, 44) * (0.65 + float(ball.drop) * 0.35), Color(INK, warning * 0.6))
			Atlas.draw(ci, "ring_thin", Vector2.ZERO, Vector2(620, 104), Color(owner.lerp(AMBER, 0.45), warning * 0.8))
			for side: float in [-1, 1]:
				var x := side * (130 + (slot % 3) * 9)
				ci.draw_line(Vector2(x, -19), Vector2(x + side * 26, -19), Color(PAPER, warning), 3, true)
				ci.draw_line(Vector2(x, -19), Vector2(x, -36), Color(PAPER, warning), 3, true)
			ci.draw_set_transform(Vector2.ZERO)
			_owner_badge(ci, landing + Vector2((slot % 3 - 1) * 47, 26), slot, owner, warning)
		ground_wave(ci, landing, age - 112, 26, 560, AMBER, flash)
		return
	var angle := 0.0 if not motion else sin(age * 0.07) * 0.07 * (1.0 - float(ball.drop))
	football_object(ci, center, size, alpha, angle, flash)
	if age >= 96 and age < 112 and motion:
		for j in int(6 * density):
			ci.draw_set_transform(center + Vector2((j - 2.5) * 37, -84 - j % 3 * 20), PI * 0.5)
			Atlas.draw(ci, "streak_1", Vector2.ZERO, Vector2(120 + float(ball.drop) * 90, 4), Color(PAPER, alpha * 0.55))
		ci.draw_set_transform(Vector2.ZERO)
	if age >= 112 and density > 0:
		var u := clampf((age - 112) / 26.0, 0, 1)
		for j in int(12 * density):
			var side := -1.0 if j % 2 else 1.0
			var p := landing + Vector2(side * (35 + j * 9) * u, -40 - sin(u * PI) * (45 + j % 4 * 22))
			ci.draw_set_transform(p, j * 0.7 + (u * side if motion else 0))
			var petal := PackedVector2Array([Vector2(-8, 0), Vector2(-1, -5), Vector2(11, 0), Vector2(2, 5)])
			ci.draw_colored_polygon(petal, Color(AMBER if j % 3 else PAPER, 1.0 - u))
		ci.draw_set_transform(Vector2.ZERO)


static func _owner_badge(ci: Node2D, at: Vector2, slot: int, color: Color, alpha: float) -> void:
	ci.draw_line(at + Vector2(-12, 0), at + Vector2(12, 0), Color(INK, alpha * 0.85), 21, true)
	var font := T.font(&"num")
	ci.draw_string(font, at + Vector2(-9, 5), str(slot + 1), HORIZONTAL_ALIGNMENT_LEFT, 18, 16, Color(color, alpha))


static func judgment_target(ci: Node2D, landing: Vector2, target: Vector2, target_height: float,
		age: float, slot: int, owner: Color, motion: bool) -> void:
	if age < 12 or age >= 77:
		return
	var alpha := smoothstep(12, 19, age) * (1.0 - smoothstep(72, 77, age))
	var locked := age >= Timeline.JUDGMENT_LOCK
	var tint := BLUE.lerp(PAPER, 0.45) if locked else owner.lerp(BLUE, 0.45)
	ci.draw_set_transform(landing, 0, Vector2(1, 0.23))
	ci.draw_arc(Vector2.ZERO, 240, 0, TAU, 64, Color(INK, alpha * 0.8), 12, true)
	for j in 4:
		var angle := j * PI * 0.5 + (age * 0.008 if motion and not locked else PI * 0.25)
		ci.draw_arc(Vector2.ZERO, 240, angle, angle + (1.56 if locked else 0.74), 18, Color(tint, alpha * 0.9), 6, true)
	ci.draw_set_transform(Vector2.ZERO)
	if locked:
		var diamond := PackedVector2Array([landing + Vector2(0, -42), landing + Vector2(18, -24),
			landing + Vector2(0, -6), landing + Vector2(-18, -24)])
		ci.draw_colored_polygon(diamond, Color(INK, alpha * 0.7))
		_outline(ci, diamond, Color(tint, alpha), 3)
		ci.draw_line(landing + Vector2(0, -35), landing + Vector2(0, -22), Color(PAPER, alpha), 3, true)
	else:
		var mid := target - Vector2(0, target_height * 0.5)
		var half := Vector2(39, target_height * 0.57)
		for x: float in [-1, 1]:
			for y: float in [-1, 1]:
				var p := mid + half * Vector2(x, y)
				var points := PackedVector2Array([p - Vector2(15 * x, 0), p, p - Vector2(0, 17 * y)])
				ci.draw_polyline(points, Color(INK, alpha), 6, true)
				ci.draw_polyline(points, Color(tint, alpha), 3, true)
	_owner_badge(ci, landing + Vector2((slot % 3 - 1) * 36, 24), slot, owner, alpha)


static func judgment_arc(ci: Node2D, at: Vector2, height: float, face: float, landing: Vector2,
		age: float, density: float, motion: bool, flash: float) -> void:
	if age < 12:
		Atlas.draw(ci, "ring_thin", at, Vector2(130 - 5 * age, 20), Color(BLUE, age / 18))
	elif age < 56:
		if motion:
			Strokes.launch(ci, at - Vector2(0, height * 0.5), Vector2(0, -850), BLUE, density * (1.0 - smoothstep(24, 43, age)))
		if age >= 38:
			var u := smoothstep(38, 56, age)
			ci.draw_set_transform(at - Vector2(0, height * 0.53), -0.12 * face, Vector2(face, 1))
			Strokes._crescent(ci, Vector2(height * 0.62, height * 0.72), lerpf(0.3, -1.75, u), -1.4,
				12, Color(BLUE, sin(u * PI) * 0.7))
			ci.draw_set_transform(Vector2.ZERO)
	elif age < 72:
		var u := smoothstep(56, 67, age)
		ci.draw_set_transform(at - Vector2(0, height * 0.5), 0, Vector2(face, 1))
		Strokes._crescent(ci, Vector2(height * 0.5, height * 0.62), lerpf(-1.7, 1.1, u), 1.55, 17, Color(BLUE, 0.8))
		ci.draw_set_transform(Vector2.ZERO)
		if motion:
			Strokes.launch(ci, at - Vector2(0, height * 0.7), Vector2(0, 1600), BLUE, density)
	ground_wave(ci, landing, age - 72, 28, 240, BLUE, flash)


## Shop accents keep the signature effect and its warning colors intact.
static func cosmetic(ci: Node2D, id: String, at: Vector2, height: float, age: float,
		left: float, density: float, motion: bool, flash: float, seed: int = 0) -> void:
	if id not in EFFECTS or density <= 0:
		return
	var alpha := smoothstep(0, 9, age + 1) * smoothstep(0, 28, left)
	# Low settings and simultaneous casts can leave just one mote, hidden
	# behind the caster. Keep one on each side unless particles are disabled.
	for j in maxi(2, int(8 * density)):
		var u := fposmod(0.22 + j * 0.618 + seed * 0.13 + (age * 0.008 if motion else 0), 1.0)
		var x := (-1.0 if j % 2 else 1.0) * (height * 0.29 + j % 3 * 9 + sin(j * 8.7 + seed) * 5)
		var p := at + Vector2(x, -12 - u * (height + 32))
		var fade := sin(u * PI) * alpha
		match id:
			"aurora":
				ci.draw_set_transform(p, sin(u * TAU) * 0.4)
				Atlas.draw(ci, "shaft", Vector2.ZERO, Vector2(18, 105), Color(Color("71ffcb"), fade * 0.58))
				Atlas.draw(ci, "glint", Vector2(0, 12), Vector2.ONE * 22, Color(Color("bbffef"), fade))
			"sunburst":
				ci.draw_set_transform(p, (p - at + Vector2(0, height * 0.5)).angle())
				Atlas.draw(ci, "streak_0", Vector2(25, 0), Vector2(84, 7), Color(Color("ffc15b"), fade))
				Atlas.draw(ci, "glint", Vector2(7, 0), Vector2.ONE * 35, Color(GOLD, fade))
			"ink":
				ci.draw_set_transform(p, -0.4 + j % 3 * 0.3)
				Atlas.draw(ci, "streak_1", Vector2.ZERO, Vector2(22 + j % 4 * 4, 5), Color(PAPER, fade * 0.7))
				Atlas.draw(ci, "streak_1", Vector2(0, 1), Vector2(24 + j % 4 * 4, 3), Color(INK, fade))
			"embers":
				Atlas.draw(ci, "glow", p, Vector2.ONE * 24, Color(AMBER, fade * 0.38 * flash))
				ci.draw_line(p + Vector2(-3, 10), p, Color(Color("ef7544"), fade * 0.8), 2.3, true)
				ci.draw_circle(p, 2.5, Color(GOLD, fade), true, -1, true)
			"lotus":
				ci.draw_set_transform(p, -0.6 + j * 0.53 + (age * 0.005 if motion else 0))
				var petal := PackedVector2Array([Vector2(-9, 0), Vector2(-3, -5), Vector2(4, -5), Vector2(10, 0), Vector2(3, 4), Vector2(-3, 4)])
				ci.draw_colored_polygon(petal, Color(Color("ecb6cf"), fade * 0.9))
				ci.draw_line(Vector2(-7, 0), Vector2(7, -1), Color(PAPER, fade * 0.8), 1, true)
			"frost":
				ci.draw_set_transform(p, j * 0.73)
				for k in 3:
					var v := Vector2.from_angle(k * PI / 3) * (6 + j % 3)
					ci.draw_line(-v, v, Color(BLUE, fade * 0.9), 1.6, true)
				ci.draw_circle(Vector2.ZERO, 1.5, Color(PAPER, fade), true, -1, true)
		ci.draw_set_transform(Vector2.ZERO)
