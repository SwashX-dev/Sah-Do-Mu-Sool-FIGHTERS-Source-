extends RefCounted
## The whole effect lives behind the fighter plane. Local coordinates follow the
## feet, including in mirrored selection cards and result screen previews.
const Atlas = preload("res://Scripts/match/fx_atlas.gd")
const RED := Color("ff163b")
const WINE := Color("870021")
const HOT := Color("ff7557")
const TIERS := ["refined", "enhanced", "elite", "exalted", "ascendant", "divine", "ethereal"]


static func crimson(ci: CanvasItem, h: float, seconds: float, velocity: Vector2, power: float,
		density: float, reduced: bool, motion: bool, flash: bool) -> void:
	var time := seconds * (1.0 if motion and not reduced else 0.19)
	var pulse := 0.5 + sin(time * 3.8) * (0.5 if flash else 0.15)
	var alpha := (0.46 if reduced else 0.88) * (0.85 + 0.11 * pulse + 0.12 * power)
	var center := Vector2(0, -h * 0.53)
	var spread := h * (1.0 + 0.18 * power + 0.07 * pulse)
	var drift := Vector2.ZERO
	if motion and not reduced:
		drift = -velocity.limit_length(1040) * 0.13
		if drift.length_squared() > 16:
			ci.draw_set_transform(center + 0.51 * drift, drift.angle())
			Atlas.draw(ci, "streak_0", Vector2.ZERO, Vector2(spread + drift.length() * 2, h * 0.61), Color(RED, 0.6 * alpha))
			ci.draw_set_transform(Vector2.ZERO)
	Atlas.draw(ci, "glow", center + drift * 0.22, Vector2(1.8, 2.4) * spread, Color(WINE, alpha))
	Atlas.draw(ci, "glow", center, Vector2(1.34, 2.1) * spread, Color(RED, alpha))
	Atlas.draw(ci, "glow", Vector2(0, -7), Vector2(spread * 1.82, h * 0.47), Color(RED, alpha))
	var wave := fposmod(time * 0.69, 1.0)
	Atlas.draw(ci, "ring_thin", Vector2(0, -3), Vector2(1, 0.15) * spread * (0.7 + wave),
		Color(HOT, 0.75 * alpha * sin(wave * PI)))
	# Separate columns of flame share one indexed mesh. Their inner edges have
	# hotter cores, the outer edge breaks up into tapered ribbons as heat rises.
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var count := 3 if reduced else 4 + int(density * 3)
	for side: float in [-1, 1]:
		for i in count:
			var seed := i * 2.39 + side * 1.46
			var depth := float(i) / count
			var sway := time * (3.1 + 0.53 * i) + seed
			var top := spread * (1.26 - depth * 0.48 + sin(sway * 0.79) * 0.12)
			var base := h * (0.045 + depth * 0.25)
			var width := h * (0.22 - depth * 0.119) * (1.0 + 0.2 * sin(sway))
			for j in 14:
				var u := j / 13.0
				var fold := sin(u * 8.5 - sway) + sin(u * 18.0 - 1.65 * sway) * 0.32
				var shape := sin(u * PI) * (0.13 + 0.046 * fold) + u * (0.04 + 0.1 * sin(u * 5 - sway))
				var p := Vector2(side * (base + spread * shape), -top * u) + drift * u * u
				var half := side * width * (0.48 + 0.13 * fold) * (1.0 - u * u)
				var a := alpha * (1.0 - u * 0.48) * (0.68 + depth * 0.31)
				var k := points.size()
				points.append(p - Vector2(half, 0))
				points.append(p + Vector2(half, 0))
				colors.append(Color(HOT.lerp(RED, depth), a))
				colors.append(Color(RED.lerp(WINE, depth), a * 0.18))
				if j > 0:
					indices.append_array(PackedInt32Array([k-2, k-1, k, k, k-1, k+1]))
	RenderingServer.canvas_item_add_triangle_array(ci.get_canvas_item(), indices, points, colors)
	if reduced:
		return
	for i in int(25 * density):
		var u := fposmod(i * 0.618 + time * (0.49 + 0.081 * (i % 4)), 1.0)
		var p := Vector2((1 if i % 2 else -1) * spread * (0.36 + 0.108 * sin(i * 21.1 + u * 6.0)), -spread * 1.32 * u) + drift * u
		ci.draw_line(p, p + Vector2(sin(i * 4.6) * 3.0, 3 + i % 10),
			Color(HOT if i % 3 == 1 else WINE, alpha * sin(PI * u)), 1.5 + i % 3, true)
	if motion and flash and density > 0.0:
		for side: float in [-1, 1]:
			var gate := smoothstep(0.45, 0.94, sin(time * 4.15 + 1.8 * side) + power * 0.23)
			if gate <= 0.0:
				continue
			var bolt := PackedVector2Array()
			for j in 11:
				var u := j * 0.1
				var zig := sin(j * 13.9 + floorf(time * 9)) * 0.063 + (j % 2) * 0.074
				bolt.append(Vector2(side * spread * (0.27 + 0.09 * sin(PI * u) + zig), -spread * (u + 0.11)) + drift * u)
			ci.draw_polyline(bolt, Color(RED, gate * 0.62), 5.5, true)
			ci.draw_polyline(bolt, Color("ffd0a8", gate * 0.92), 1.7, true)


## Keep the seven intermediate signatures separate from the original tier
## shader and its motes. All ornament is on the outside of the silhouette.
static func trim(ci: CanvasItem, id: String, h: float, t: float, a: Color, b: Color, density: float) -> void:
	var root := Vector2(0, -4)
	var radius := 0.45 * h
	if id == "ethereal":
		a = Color("99deff").lerp(Color("dfc7ff"), 0.5 + 0.5 * sin(t * 2))
		b = Color("baffe9")
	for side: float in [-1, 1]:
		var offset := Vector2(side * radius, 0)
		var p := root + offset
		match id:
			"refined":
				ci.draw_line(p * Vector2(0.6, 1), p, Color("dbe9ff", 0.75), 1.6, true)
				Atlas.draw(ci, "glint", p, Vector2(22, 24), Color.WHITE)
			"enhanced":
				ci.draw_arc(p - offset * 0.4, 9, 0, TAU, 14, Color(a, 0.8), 1.8, true)
				ci.draw_circle(p - offset * 0.4, 3, b, true, -1, true)
			"elite", "exalted":
				var col := Color("ffdb84") if id == "exalted" else Color("599fff")
				for j in (2 if id == "exalted" else 1):
					var c := p - Vector2(side * 14 * j, 12 + 5 * sin(t * 1.7 + j))
					var diamond := PackedVector2Array([c + Vector2.UP * 10, c + Vector2.RIGHT * 5,
						c + Vector2.DOWN * 10, c + Vector2.LEFT * 5, c + Vector2.UP * 10])
					ci.draw_colored_polygon(diamond.slice(0, 4), a)
					ci.draw_polyline(diamond, col, 1.6, true)
			"ascendant", "divine":
				for j in 3:
					var c := p + Vector2(8 * side * j, -6 - j * 14)
					ci.draw_line(c, c + Vector2(side * (10 + j * 4), -19 + j * 4), Color(a, 0.78), 3, true)
					Atlas.draw(ci, "glint", c, Vector2.ONE * 20, b)
				if id == "divine":
					Atlas.draw(ci, "shaft", p * Vector2(0.74, 1) - Vector2(0, h * 0.46), Vector2(h * 0.32, h * 1.28), Color(a, 0.43))
			"ethereal":
				for j in 2:
					var strand := PackedVector2Array()
					for k in 18:
						var u := k / 17.0
						strand.append(root + Vector2(offset.x * (0.9 + 0.14 * sin(t * 2.2 - u * 7.5 + j * PI)), -u * h * 1.06))
					ci.draw_polyline(strand, Color(a if j else b, 0.45), 1.75, true)
					if density > 0:
						Atlas.draw(ci, "glint", strand[int(fposmod(t * 0.42 + j * 0.5, 1) * 17)], Vector2.ONE * 25, b)
	Atlas.draw(ci, "ring_thin", root, Vector2(radius * 2.5, h * 0.14), Color(a, 0.5))
