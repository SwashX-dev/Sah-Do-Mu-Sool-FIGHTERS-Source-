extends RefCounted
## Local-space, seekable result art. All ornaments draw behind the body, so a
## card can crop tightly around the fighter without hiding hands or faces.
const Gear = preload("res://Scripts/match/legacy_gear.gd")
const Atlas = preload("res://Scripts/match/fx_atlas.gd")
const GOLD := Color("ffb945")
const IVORY := Color("fff1bb")
const RED := Color("ff3456")
const VIOLET := Color("af85ff")
const INK := Color("181124")


static func embers(ci: CanvasItem, height: float, t: float, density: float) -> void:
	for i in int(density * 9):
		var u := fposmod(i * 0.618 + t * (0.33 + 0.046 * (i % 4)), 1.0)
		var x := (1 if i % 2 else -1) * (0.235 + 0.062 * sin(i * 3.2 + u * 5.2))
		var p := Vector2(x, -u * 0.88) * height
		var c := Color(RED if i % 3 else Color("ff8052"), 0.76 * sin(u * PI))
		Atlas.draw(ci, "glow", p, Vector2(17, 17), c)
		ci.draw_line(p, p + Vector2(-1, 2 + i % 3), c, 1.52, true)


static func draw(ci: CanvasItem, id: String, height: float, t: float, density: float, reduced: bool, soft: bool) -> void:
	var center := Vector2(0, -0.56 * height)
	var unit := height / 175.0
	var alpha := (0.54 if soft else 0.88) * smoothstep(0.0, 0.35, t)
	var accent := GOLD
	match id:
		"grandmaster_slayer", "brothers_in_arms": accent = RED
		"rivalry_resolved": accent = Color("70cbff")
		"obsidian": accent = VIOLET
		"legend": accent = Color("ff7458")
	Atlas.draw(ci, "glow", center, Vector2(1.32, 1.46) * height, Color(accent, 0.53 * alpha))
	Atlas.draw(ci, "ring_thin", Vector2(0, -4), Vector2(1.03, 0.145) * height, Color(accent, alpha))
	ci.draw_set_transform(center, 0, Vector2.ONE * unit)
	match id:
		"grandmaster_slayer": _cane(ci, t, alpha)
		"brothers_in_arms": _twin_rings(ci, t, alpha)
		"rivalry_resolved": _ribbons(ci, t, alpha)
		"passing_torch": _lanterns(ci, t, alpha)
		"og": _laurel(ci, t, alpha)
		"legend": _wings(ci, t, alpha)
		"obsidian": _glass(ci, t, alpha)
	if not reduced:
		for j in int(density * 12):
			var u := fposmod(j * 0.548 + t * 0.32, 1.0)
			var pos := Vector2((1 if j % 2 else -1) * (52 + 25 * sin(j * 2.37 + u)), 90 - 171 * u)
			Atlas.draw(ci, "glint", pos, Vector2.ONE * (9 + j % 4 * 3), Color(accent.lerp(IVORY, 0.6), sin(PI * u) * alpha))
	ci.draw_set_transform(Vector2.ZERO)


static func _ribbons(ci: CanvasItem, t: float, alpha: float) -> void:
	var settle := smoothstep(0.35, 1.25, t)
	var colors := [RED, Color("63baff"), GOLD]
	for i in 3:
		var path := PackedVector2Array()
		for j in 33:
			var u := j / 32.0
			var a := (u - 0.5) * PI * 1.42
			var spread := lerpf(28, 7, settle) * (i - 1)
			var radius := 64.0 + spread * cos(2.4 * a + i)
			path.append(Vector2(sin(a), cos(a)) * radius)
		ci.draw_polyline(path, Color(INK, alpha), 7, true)
		ci.draw_polyline(path, Color(colors[i], alpha), 4, true)
		var tip := path[roundi(settle * 32)]
		Atlas.draw(ci, "glint", tip, Vector2.ONE * 17, Color(IVORY, alpha))


static func _lanterns(ci: CanvasItem, t: float, alpha: float) -> void:
	for i in 12:
		var u := fposmod(i * 0.417 + t * 0.24, 1.0)
		var side := -1.0 if i % 2 else 1.0
		var p := Vector2(side * (47 + (i % 3) * 15 + sin(5 * u + i) * 6), 82 - 162 * u)
		var glow := alpha * sin(PI * u)
		Atlas.draw(ci, "glow", p, Vector2.ONE * 44, Color(GOLD, glow * 0.72))
		ci.draw_circle(p, 7, Color(RED, glow), true, -1, true)
		ci.draw_line(p - Vector2(0, 5), p + Vector2(0, 5), Color(IVORY, glow), 4, true)
		for cap: float in [-6, 6]:
			ci.draw_line(p + Vector2(-4, cap), p + Vector2(4, cap), Color(GOLD, glow), 2, true)
		ci.draw_line(p + Vector2(0, 7), p + Vector2(1, 12), Color(GOLD, glow), 1.4, true)


static func _cane(ci: CanvasItem, t: float, alpha: float) -> void:
	# The shaft parts on the strike frame. A pale inlay continues right up
	# to both broken ends. After the snap the two pieces frame the salute.
	var part := smoothstep(0.49, 0.97, t)
	for side: float in [-1, 1]:
		var pivot := Vector2(side * part * 52, -4 + side * 17 * part)
		var tip := pivot + Vector2(side * 72, -side * 56).rotated(part * (-0.74 if side < 0 else -0.81))
		var axis := (tip - pivot).normalized()
		var normal := axis.orthogonal()
		ci.draw_line(pivot, tip, Color(INK, alpha), 10, true)
		ci.draw_line(pivot, tip, Color(RED, alpha), 6, true)
		ci.draw_line(pivot + normal, tip + normal, Color(GOLD, alpha), 1.65, true)
		ci.draw_line(pivot + normal * 3.5, pivot + axis * 4.0 - normal * 3.5, Color(IVORY, alpha), 2.4, true)
		if side > 0:
			for width: float in [10, 6, 1.6]:
				var start := normal.angle()
				var col := INK if width > 7 else (RED if width > 3 else GOLD)
				ci.draw_arc(tip - normal * 13, 13, start, start + PI, 18, Color(col, alpha), width, true)
		Atlas.draw(ci, "glint", pivot, Vector2.ONE * (22 + 24 * sin(PI * part)), Color(IVORY, alpha))


static func _twin_rings(ci: CanvasItem, t: float, alpha: float) -> void:
	var sync := smoothstep(0.28, 0.62, t)
	for side: float in [-1, 1]:
		var center := Vector2(side * lerpf(64, 29, sync), -10)
		var hue := RED if side < 0 else GOLD
		for j in 3:
			var a := side * t * 0.74 + j * TAU / 3.0
			ci.draw_arc(center, 44, a, a + 1.89, 24, Color(hue, alpha), 4.7, true)
			ci.draw_arc(center, 49, a, a + 1.41, 18, Color(IVORY, alpha * 0.81), 1.1, true)
			Atlas.draw(ci, "glint", center + Vector2.from_angle(a) * 44, Vector2.ONE * 14, Color(IVORY, alpha))


static func _laurel(ci: CanvasItem, t: float, alpha: float) -> void:
	var rise := smoothstep(0.22, 0.96, t)
	for side: float in [-1, 1]:
		var prev := Vector2(0, 76)
		for i in 12:
			var a := (i + 1) / 12.0 * 2.48
			var p := Vector2(side * 68 * sin(a), 76 * cos(a))
			var k := smoothstep(i * 0.067, i * 0.067 + 0.23, rise)
			var dir := (p - prev).normalized()
			var n := dir.orthogonal() * side
			if k > 0.01:
				ci.draw_line(prev, p, Color(GOLD, alpha * k), 2.2, true)
				for branch: float in [-1, 1]:
					var mid := p + dir * (6 * k) + n * (4 * branch * k)
					var end := p + dir * (14 * k) + n * (10 * branch * k)
					ci.draw_colored_polygon(PackedVector2Array([p, mid + n * 3.2 * k, end, mid - n * 3.2 * k]), Color(GOLD if branch < 0 else IVORY, alpha * k))
			prev = p
		Atlas.draw(ci, "glint", prev, Vector2.ONE * 22, Color(IVORY, rise * alpha))


static func _wings(ci: CanvasItem, t: float, alpha: float) -> void:
	var fan := smoothstep(0.68, 1.34, t)
	for side: float in [-1, 1]:
		for i in 7:
			var base := Vector2(side * 18, 37 - i * 4)
			var elbow := Vector2(side * (49 + 2 * i), 23 - 7 * i)
			var tip := Vector2(side * (64 + 4 * i), 29 - i * (6 + 10.8 * fan))
			var blade := PackedVector2Array([base, elbow + Vector2(0, 5), tip, elbow - Vector2(0, 6)])
			ci.draw_colored_polygon(blade, Color(RED.lerp(GOLD, i / 6.0), alpha * 0.85))
			ci.draw_polyline(PackedVector2Array([base, elbow - Vector2(0, 6), tip]), Color(IVORY, alpha), 1.45, true)


static func _glass(ci: CanvasItem, t: float, alpha: float) -> void:
	var up := smoothstep(0.38, 1.0, t)
	for side: float in [-1, 1]:
		for i in 4:
			var base := Vector2(side * (21 + 13 * i), 83 - i * 12)
			var tip := base + Vector2(side * (6 + i * 4), -up * (153 - i * 27 + 4 * cos(t * 1.9 + i)))
			var facet := base.lerp(tip, 0.36)
			var normal := Vector2(side * 11, -5)
			if up <= 0.01:
				continue
			ci.draw_colored_polygon(PackedVector2Array([base, facet - normal, tip, facet + normal]), Color(INK, alpha))
			ci.draw_colored_polygon(PackedVector2Array([base, facet, tip, facet + normal]), Color(VIOLET, alpha * 0.51))
			ci.draw_polyline(PackedVector2Array([facet - normal, tip, facet + normal]), Color(VIOLET, alpha), 1.45, true)
