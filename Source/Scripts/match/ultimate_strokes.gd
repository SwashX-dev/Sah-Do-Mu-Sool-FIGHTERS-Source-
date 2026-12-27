extends RefCounted
## Drawn on both sides of the fighter plane. No emitters, timers or world state kept
## here. Every mark is reconstructible from the caster's pose and current move age.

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


static func heavenfall(ci: Node2D, at: Vector2, floor_y: float, t: float, density: float) -> void:
	var floor_point := Vector2(at.x, floor_y)
	var charge := smoothstep(0, 11, t) * (1.0 - smoothstep(12, 26, t))
	var dive := smoothstep(41, 47, t)
	if t < 56.0:
		var strength := smoothstep(4, 14, t)
		Atlas.draw(ci, "glow", floor_point, Vector2(490, 130), Color(ICE, 0.61 * maxf(charge, dive)))
		Atlas.draw(ci, "ring", floor_point, Vector2(1110, 111) * (0.3 + 0.7 * dive), Color(ICE, 0.21 * strength + 0.53 * dive))
		Atlas.draw(ci, "ring_thin", floor_point, Vector2(242, 44) * (1.4 - 0.64 * dive), Color(Color.WHITE, 0.91 * strength))
		var mid := at + Vector2(0, -75)
		Atlas.draw(ci, "glow", mid, Vector2(258, 385), Color(ICE, strength * 0.68))
		if t > 11.0:
			var apex := smoothstep(27, 34, t) * (1.0 - smoothstep(43, 48, t))
			var sign_y := 1.0 if t < 44.0 else -1.0
			ci.draw_set_transform(mid, 0.0, Vector2(1.0, sign_y))
			Atlas.draw(ci, "shaft", Vector2(0, 225), Vector2(126, 686), Color(ICE, strength * 0.45))
			for j in 3:
				var u := fposmod(t * 0.052 + 0.33333 * j, 1.0)
				var r := Vector2(110 + 245 * u, 25 + 45 * u)
				Atlas.draw(ci, "ring_thin", Vector2(0, 32 + 332 * u), r, Color(ICE, 0.85 * (1.0 - u) * (1.0 - apex)))
			for j in int(17 * density):
				var u := fposmod(j * 0.354 + t * 0.066, 1.0)
				var pt := Vector2(sin(j * 17.77) * 86, 22 + u * 363)
				ci.draw_set_transform(mid + pt * Vector2(1, sign_y), PI * 0.5)
				Atlas.draw(ci, "streak_1", Vector2.ZERO, Vector2(130 + 60 * (j % 3), 4 + j % 5), Color(ICE if j % 2 else Color.WHITE, (1.0 - apex) * sin(u * PI)))
			ci.draw_set_transform(mid)
			Atlas.draw(ci, "ring_thin", Vector2.ZERO, Vector2.ONE * (350 - 152 * apex), Color(ICE, apex * 0.9))
			Atlas.draw(ci, "glint", Vector2(0, 62), Vector2(405, 180), Color(Color.WHITE, apex))
			ci.draw_set_transform(Vector2.ZERO)
	else:
		var u := clampf((t - 56.0) / 24.0, 0.0, 1.0)
		var spread := 1.0 - pow(1.0 - u, 3.0)
		var a := 1.0 - smoothstep(0.42, 1.0, u)
		Atlas.draw(ci, "shaft", floor_point + Vector2(0, -170), Vector2(208, 600), Color(ICE, 0.42 * a))
		Atlas.draw(ci, "ring", floor_point, Vector2(1160, 224) * maxf(spread, 0.02), Color(ICE, a))
		for dir: float in [-1, 1]:
			ci.draw_set_transform(floor_point + Vector2(dir * 560 * spread, -40), 0.28 * dir, Vector2(dir, 1))
			Atlas.draw(ci, "glow", Vector2.ZERO, Vector2(241, 181), Color(ICE, a * 0.61))
			Atlas.draw(ci, "streak_0", Vector2(-104, 21), Vector2(332, 23), Color(ICE, a * 0.9))
			Atlas.draw(ci, "streak_1", Vector2(-58, 47), Vector2(244, 12), Color(Color.WHITE, a))
			_crescent(ci, Vector2(65, 98), 0.38, 2.1, 20, Color(ICE, a))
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
