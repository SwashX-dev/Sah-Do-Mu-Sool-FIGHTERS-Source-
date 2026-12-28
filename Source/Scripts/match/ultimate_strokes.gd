extends RefCounted
## Drawn on both sides of the fighter plane. No emitters, timers or world state kept
## here. Every mark is reconstructible from the caster's pose and current move age.

const Sim = preload("res://Scripts/sim/match_sim.gd")
const Atlas = preload("res://Scripts/match/fx_atlas.gd")
const T = preload("res://UI/theme/ui_theme.gd")
const SUN := Color("ffe277")
const ICE := Color("64e6ff")
const FIRE := Color("ff693c")
const MINT := Color("51ffad")
const LILAC := Color("ddafff")


## A tapered brush stroke following a projected ellipse, with a broken line at its outer edge.
static func _crescent(ci: Node2D, radii: Vector2, head: float, arc: float, width: float, col: Color) -> void:
	const N := 26
	var pts := PackedVector2Array()
	var rim := PackedVector2Array()
	var colors := PackedColorArray()
	var idx := PackedInt32Array()
	for j in N + 1:
		var u := j / float(N)
		var v := Vector2.from_angle(head - arc * (1.0 - u))
		var p := radii * v
		var w := width * pow(sin(u * PI), 0.65) * (0.34 + 0.66 * u)
		var n := (v / radii).normalized()
		pts.append(p)
		pts.append(p - n * w)
		colors.append(Color(Color.WHITE, col.a * smoothstep(0, 0.36, u)))
		colors.append(Color(col, col.a * 0.52 * u))
		if j > 5 and j < N - 2:
			rim.append(p + n * 6.0)
		if j > 0:
			var b := j * 2
			idx.append_array(PackedInt32Array([b - 2, b - 1, b, b, b - 1, b + 1]))
	RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), idx, pts, colors)
	ci.draw_polyline(rim, col, 2.3, true)


static func holy_spin(ci: Node2D, at: Vector2, face: float, t: float, front: bool, density: float) -> void:
	var glow := smoothstep(0, 10, t) * (1.0 - smoothstep(21, 43, t))
	var sweep := smoothstep(6, 15, t) * (1.0 - smoothstep(18, 31, t))
	var mid := at + Vector2(23 * face, -103)
	if not front:
		for i in 5:
			var ray := (i - 2) * 0.075 + sin(t * 0.06) * 0.08
			ci.draw_set_transform(mid + Vector2((i - 2) * 62, -360), ray)
			Atlas.draw(ci, "shaft", Vector2.ZERO, Vector2(64 + (i % 3) * 36, 1000), Color(SUN, glow * 0.49))
		ci.draw_set_transform(mid)
		Atlas.draw(ci, "glow", Vector2.ZERO, Vector2.ONE * 380, Color(SUN, 0.42 * glow))
		for j in int(28 * density):
			var p := fposmod(j * 0.618 + t * 0.028, 1.0)
			var x := sin(j * 8.7) * (58.0 + 4.4 * j)
			var sz := (30.0 if j % 4 else 61.0) * sin(p * PI)
			Atlas.draw(ci, "glint", Vector2(x, 119.0 - 330.0 * p), Vector2.ONE * sz, Color(Color.WHITE if j % 2 else SUN, glow))
	if sweep > 0:
		var u := smoothstep(5, 23, t)
		var r := Vector2(82 + 69 * u, 24 + 23 * u)
		ci.draw_set_transform(mid, -0.18 * face, Vector2(face, 1))
		if not front:
			Atlas.draw(ci, "ring", Vector2.ZERO, r * 2.25, Color(SUN, sweep))
		var head := (0.09 if front else PI + 0.09) + (1.0 - u) * 0.72
		_crescent(ci, r, head, -PI, 18 if front else 14, Color(SUN, sweep * 0.87))
		_crescent(ci, r * 0.91, head + 0.3, -2.4, 5, Color(Color.WHITE, sweep * 0.75))
		if front:
			Atlas.draw(ci, "glint", Vector2(r.x * 0.95, 0), Vector2(100, 64), Color(SUN, sweep))
	ci.draw_set_transform(Vector2.ZERO)


## Follow the actual collision front, including its non-zero initial radius.
static func wave_radius(age: float) -> float:
	if age < Sim.HEAVENFALL_LAND:
		return 0.0
	var tick := mini(floori(age), Sim.HEAVENFALL_END)
	var next := mini(tick + 1, Sim.HEAVENFALL_END)
	return lerpf(Sim.heavenfall_radius(tick), Sim.heavenfall_radius(next), age - floorf(age)) / Sim.SUB


## This mark sits in front of the feet, even if the target is standing still.
## The brackets always span the direct-hit zone. Only the countdown moves.
static func landing_mark(ci: Node2D, landing: Vector2, t: float, owner: Color, motion: bool) -> void:
	if t >= Sim.HEAVENFALL_LAND:
		return
	var alpha := smoothstep(0, 9, t + 1)
	var dive := smoothstep(34, 51, t)
	var radius := float(Sim.HEAVENFALL_CORE) / Sim.SUB
	var hot := ICE.lerp(Color("ffce69"), dive)
	var ink := Color(T.INK, alpha * 0.85)
	ci.draw_set_transform(landing)
	var arc := PackedVector2Array()
	for j in 49:
		arc.append(Vector2.from_angle(TAU * j / 48) * Vector2(radius, 17))
	ci.draw_polyline(arc, ink, 6.5, true)
	ci.draw_polyline(arc, Color(hot, alpha), 3.2, true)
	for side: float in [-1, 1]:
		var edge := Vector2(side * radius, 0)
		var hook := PackedVector2Array([edge + Vector2(0, -21), edge, edge - Vector2(18 * side, 0)])
		ci.draw_polyline(hook, ink, 9, true)
		ci.draw_polyline(hook, Color(Color.WHITE, alpha), 4, true)
		var x := side * (21 + (72 * (1.0 - dive) if motion else 0.0))
		var arrow := PackedVector2Array([Vector2(x + 13 * side, -33), Vector2(x, -22), Vector2(x + 13 * side, -11)])
		ci.draw_polyline(arrow, ink, 10, true)
		ci.draw_polyline(arrow, Color(hot, alpha), 5, true)
	var tip := PackedVector2Array([Vector2(-12, -44), Vector2(0, -29), Vector2(12, -44)])
	ci.draw_polyline(tip, ink, 11, true)
	ci.draw_polyline(tip, Color(owner.lightened(0.23), alpha), 6, true)
	ci.draw_set_transform(Vector2.ZERO)


## A spreading fracture stays on the struck ledge. The pressure front can
## continue through a gap, but never draws a fissure in empty space.
static func _fractures(ci: Node2D, origin: Vector2, reach: float, alpha: float, surfaces: Array) -> void:
	var extent := Vector2(335, 335) if surfaces.is_empty() else Vector2.ZERO
	for span: Array in surfaces:
		if absf(span[1] - origin.y) <= 1 and origin.x >= span[0] and origin.x <= span[0] + span[2]:
			extent = Vector2(origin.x - span[0], span[0] + span[2] - origin.x)
			break
	for j in 6:
		var side := -1.0 if j % 2 else 1.0
		var length := minf(extent.x if side < 0 else extent.y, 335 - 30 * j)
		if length < 1:
			continue
		var start := origin
		for k in range(1, 9):
			var x := minf(length * k / 8, reach)
			var y := x * (0.035 + 0.041 * (j / 2.0)) + 5.3 * sin(7.31 * j + 4.3 * k)
			var end := origin + Vector2(side * x, y)
			var width := 6.3 - k * 0.56
			ci.draw_line(start, end, Color(T.INK, alpha), width + 2, true)
			ci.draw_line(start, end, Color(ICE, alpha * 0.95), width * 0.55, true)
			start = end
			if x >= reach:
				break


static func heavenfall(ci: Node2D, at: Vector2, floor_y: float, t: float, density: float,
		motion: bool = true, flash: float = 1.0, target: Vector2 = Vector2.INF, surfaces: Array = []) -> void:
	var landing := Vector2(at.x, floor_y) if target == Vector2.INF else target
	if t >= Sim.HEAVENFALL_LAND:
		_aftershock(ci, landing, t, density, motion, flash, surfaces)
		return
	var strength := smoothstep(1, 12, t)
	var charge := strength * (1.0 - smoothstep(12, 26, t))
	var dive := smoothstep(40, 53, t)
	var mid := at + Vector2(0, -75)
	if charge > 0:
		var pad := Vector2(at.x, floor_y)
		Atlas.draw(ci, "ring", pad, Vector2(206, 44) * (1 + 1.8 * smoothstep(11, 24, t)), Color(ICE, charge))
		Atlas.draw(ci, "glow", pad, Vector2(366, 142), Color(ICE, charge * flash))
	Atlas.draw(ci, "glow", landing, Vector2(362, 116), Color(ICE, (0.32 + 0.5 * dive) * strength * flash))
	Atlas.draw(ci, "glow", mid, Vector2(258, 385), Color(ICE, strength * 0.68 * flash))
	if t < 12:
		return
	var apex := smoothstep(27, 34, t) * (1.0 - smoothstep(43, 48, t))
	var tail := Vector2.DOWN if t < 44 else (mid - landing).normalized()
	var tilt := tail.angle() - PI * 0.5
	ci.draw_set_transform(mid, tilt)
	Atlas.draw(ci, "shaft", Vector2(0, 225), Vector2(126 + dive * 65, 686), Color(ICE, 0.52 * (1.0 - apex) * flash))
	if motion:
		for j in 3:
			var u := fposmod(t * 0.052 + 0.33333 * j, 1.0)
			var r := Vector2(110 + 245 * u, 25 + 45 * u)
			Atlas.draw(ci, "ring_thin", Vector2(0, 32 + 332 * u), r, Color(ICE, 0.85 * (1.0 - u) * (1.0 - apex)))
		for j in int(22 * density):
			var u := fposmod(j * 0.354 + t * 0.066, 1.0)
			var pt := Vector2(sin(j * 17.77) * 86, 22 + u * 363)
			ci.draw_set_transform(mid + pt.rotated(tilt), tail.angle())
			Atlas.draw(ci, "streak_1", Vector2.ZERO, Vector2(130 + 60 * (j % 3), 4 + j % 5), Color(ICE if j % 2 else Color.WHITE, (1.0 - apex) * sin(u * PI)))
	ci.draw_set_transform(mid)
	Atlas.draw(ci, "ring_thin", Vector2.ZERO, Vector2.ONE * (350 - 152 * apex), Color(ICE, apex * 0.9))
	Atlas.draw(ci, "glint", Vector2(0, 62), Vector2(405, 180), Color(Color.WHITE, apex * flash))
	ci.draw_set_transform(Vector2.ZERO)


static func _aftershock(ci: Node2D, landing: Vector2, t: float, density: float, motion: bool, flash: float, surfaces: Array) -> void:
	var age := t - Sim.HEAVENFALL_LAND
	var radius := wave_radius(t)
	var alpha := 1.0 - smoothstep(12, 24, age)
	_fractures(ci, landing, radius, alpha, surfaces)
	Atlas.draw(ci, "shaft", landing + Vector2(0, -170), Vector2(208, 600), Color(ICE, 0.56 * alpha * flash))
	Atlas.draw(ci, "ring", landing, Vector2(2.0, 0.32) * radius, Color(ICE, alpha))
	if age >= 5:
		var echo := wave_radius(t - 5) * 0.76
		Atlas.draw(ci, "ring_thin", landing, Vector2(2, 0.29) * echo, Color(Color.WHITE, alpha * 0.83))
	for side: float in [-1, 1]:
		ci.draw_set_transform(landing + Vector2(side * radius, -40), 0.28 * side, Vector2(side, 1))
		Atlas.draw(ci, "glow", Vector2.ZERO, Vector2(241, 181), Color(ICE, alpha * 0.61 * flash))
		Atlas.draw(ci, "streak_0", Vector2(-104, 21), Vector2(332, 23), Color(ICE, alpha * 0.9))
		Atlas.draw(ci, "streak_1", Vector2(-58, 47), Vector2(244, 12), Color(Color.WHITE, alpha))
		_crescent(ci, Vector2(65, 98), 0.38, 2.1, 20, Color(ICE, alpha))
		if motion:
			for j in int(13 * density):
				var u := clampf((age - j * 0.56) / 17, 0, 1)
				var p := landing + Vector2(side * (44 + 41 * j) * u, -sin(PI * u) * (68 + 19 * (j % 5)))
				ci.draw_set_transform(p, side * (j + 4 * u))
				Atlas.draw(ci, "streak_1", Vector2.ZERO, Vector2(43, 13), Color(ICE if j % 2 else Color.WHITE, alpha * sin(PI * u)))
	ci.draw_set_transform(Vector2.ZERO)


## The wake tapers horizontally for Isaiah and vertically for Kaden. The high-speed
## end of each line always terminates behind the moving body.
static func launch(ci: Node2D, mid: Vector2, velocity: Vector2, col: Color, density: float) -> void:
	ci.draw_set_transform(mid, velocity.angle())
	for i in int(11 * density):
		var y := sin(7.36 * i) * 58
		var length := minf(velocity.length() * 0.105, 593.0) * (0.52 + 0.16 * (i % 4))
		Atlas.draw(ci, "streak_0", Vector2(-length * 0.53, y), Vector2(length, 5 + i % 8), Color(col if i % 3 else Color.WHITE, 0.72))
	ci.draw_set_transform(Vector2.ZERO)


static func thrust(ci: Node2D, at: Vector2, face: float, t: float, isaiah: bool, density: float) -> void:
	var windup := 24.0 if isaiah else 18.0
	var c := FIRE if isaiah else Color.WHITE
	var charge := smoothstep(0, windup, t) * (1.0 - smoothstep(windup - 1, windup + 1, t))
	var origin := at + Vector2(face * 31, -107 if isaiah else -89)
	ci.draw_set_transform(origin, -0.08 * face, Vector2(face, 1))
	if charge > 0.001:
		var r := 138.0 - 91 * charge
		Atlas.draw(ci, "glow", Vector2.ZERO, Vector2.ONE * 272, Color(c, charge * 0.77))
		Atlas.draw(ci, "ring_thin", Vector2.ZERO, Vector2.ONE * r * 2.4, Color(c, charge))
		for j in int(16 * density):
			var v := Vector2.from_angle(j * 2.399)
			var pt := v * r * (1.1 + 0.37 * (j % 3))
			ci.draw_set_transform(origin + pt, v.angle())
			Atlas.draw(ci, "streak_1", Vector2.ZERO, Vector2(72, 7), Color(c if j % 2 else T.INK, charge))
	if t >= windup:
		var u := clampf((t - windup + 1) / 19.0, 0.0, 1.0)
		var a := 1.0 - smoothstep(0.36, 1.0, u)
		var k := 1.0 - pow(1.0 - u, 3.0)
		ci.draw_set_transform(origin, -0.08 * face, Vector2(face, 1))
		Atlas.draw(ci, "streak_0", Vector2(70, 0), Vector2(332, 52), Color(T.INK, a * 0.82))
		Atlas.draw(ci, "streak_1", Vector2(87, 0), Vector2(365, 29), Color(c, a * 0.95))
		var mid := origin + Vector2(face * (58 + k * (91 if isaiah else 140)), -6)
		ci.draw_set_transform(mid, -0.12 * face, Vector2(face, 1))
		var radius := Vector2(29 + 33 * k, 47 + 71 * k)
		_crescent(ci, radius * 1.05, 1.48, 3.04, 17, Color(T.INK, a * 0.62))
		_crescent(ci, radius, 1.39, 2.91, 12, Color(c, a))
		if isaiah:
			Atlas.draw(ci, "glint", Vector2.ZERO, Vector2(213, 96), Color(FIRE, a * 0.65))
	ci.draw_set_transform(Vector2.ZERO)


static func clock_face(ci: Node2D, mid: Vector2, t: float, strength: float, stretch: Vector2 = Vector2.ONE) -> void:
	ci.draw_set_transform(mid, 0, stretch)
	Atlas.draw(ci, "glow", Vector2.ZERO, Vector2.ONE * 388, Color(LILAC, strength * 0.6))
	ci.draw_arc(Vector2.ZERO, 108, 0, TAU, 68, Color(LILAC, strength * 0.82), 2.5, true)
	for i in 12:
		var v := Vector2.from_angle(i * TAU / 12)
		ci.draw_line(v * (89 if i % 3 == 0 else 96), v * 103, Color(Color.WHITE, strength), 3.1, true)
	for i in 2:
		var a := -PI * 0.5 + t * (0.14 if i == 0 else 0.012)
		ci.draw_line(Vector2.ZERO, Vector2.from_angle(a) * (81 if i == 0 else 62), Color(LILAC, strength * 0.9), 4.0, true)
	ci.draw_set_transform(Vector2.ZERO)
