extends RefCounted
## Scales from the HUD portrait to the full standing fighter. Time is supplied by the caller.
const FRAMES := {"crimson":"df3545", "heartbeat":"ff5261", "legend":"ffcf61", "og":"e5ab49", "developers_choice":"ac94ff",
	"golden_legacy":"ffd87b", "infinite_dojo":"60efdf"}
const BANNERS := {"original_player":"dba345", "rivalry":"db394a", "championship":"ffc459"}
const TITLES := {"george_slayer":"George Slayer", "brothers_in_arms":"Brothers in Arms", "legend":"Legend of the Dojo", "og":"OG",
	"representing_dojo":"Representing the Dojo", "mutual_respect":"Mutual Respect", "beyond_dojo":"Beyond the Dojo",
	"endurance":"Endurance", "unbroken":"Unbroken"}


static func title_color(id: String, time: float) -> Color:
	if id == "legend":
		return Color("ffb640").lerp(Color("fffddb"), 0.5 + 0.5 * sin(time * 3.3))
	return Color("ffdb8d") if id == "og" else Color("ffe5d3")


static func banner(ci: CanvasItem, box: Rect2, id: String, time: float) -> void:
	if not BANNERS.has(id):
		return
	var center := box.get_center()
	var radius := minf(box.size.x, box.size.y) * 0.38
	if id == "championship":
		_championship(ci, center, radius, time)
	elif id == "rivalry":
		for side: int in [-1, 1]:
			var col := Color("ed4658") if side == -1 else Color("5fa5ff")
			var tilt := time * 0.8 + (PI if side == 1 else 0.0)
			for i in 5:
				var start := tilt + i * 0.11
				ci.draw_arc(center, radius * (1 - i * 0.064), start, start + 2.62 - i * 0.21, 48, Color(col, 0.65 - i * 0.11), maxf(1, radius * 0.045), true)
			ci.draw_circle(center + Vector2.from_angle(tilt) * radius, radius * 0.05, col, true, -1, true)
	else:
		for i in 40:
			var unit := Vector2.from_angle(TAU * i / 40)
			var end := 1.12 if i % 5 == 0 else 1.0
			ci.draw_line(center + unit * radius * 0.79, center + unit * radius * end, Color("dba34590"), maxf(1, radius * 0.015), true)
		ci.draw_circle(center, radius * 0.72, Color("dba34545"), true, -1, true)
		ci.draw_arc(center, radius * 0.75, 0, TAU, 80, Color("ffcd7890"), 2, true)


static func _championship(ci: CanvasItem, center: Vector2, r: float, time: float) -> void:
	var gold := Color("ffda79")
	var red := Color("be1835")
	for side: int in [-1, 1]:
		var anchor := center + Vector2(0.76 * side, -0.93) * r
		var w := Vector2(0.24 * r, 0)
		var drift := Vector2(0.08 * sin(time * 2.1 + side), 1.52) * r
		var hem := anchor + drift
		var flag := PackedVector2Array([anchor - w, anchor + w, hem + w, hem + Vector2(0, 0.23 * r), hem - w, anchor - w])
		ci.draw_colored_polygon(flag, red if side < 0 else Color("272e65"))
		ci.draw_polyline(flag, gold, maxf(1, r * 0.017), true)
		ci.draw_line(anchor - w * 1.2, anchor + w * 1.2, gold, maxf(2, r * 0.038), true)
		var medal := anchor + drift * 0.31
		ci.draw_circle(medal, 0.139 * r, gold, true, -1, true)
		ci.draw_arc(medal, 0.101 * r, 0, TAU, 28, Color("9a5c21"), maxf(1, r * 0.013), true)
		for i in 3:
			var band := anchor + drift * (0.71 + 0.065 * i)
			ci.draw_polyline([band - w, band + Vector2(0, 0.11 * r), band + w], gold, maxf(1, r * 0.022), true)
	for i in 24:
		var u := fposmod(i * 0.382 + time * (0.16 + 0.018 * (i % 4)), 1.0)
		var p := center + Vector2(sin(i * 35.7 + u) * 1.1, u * 2.2 - 1.1) * r
		var slip := Vector2.from_angle(time * 3.0 + i) * r * 0.052
		ci.draw_line(p, p + slip, Color(gold if i % 2 else Color.WHITE, sin(PI * u)), maxf(1, r * 0.022), true)


static func _knot(ci: CanvasItem, origin: Vector2, scale: float, time: float, ink: Color) -> void:
	var path := PackedVector2Array()
	for i in 49:
		var a := i * TAU / 48.0
		path.append(origin + Vector2(2.25 * sin(a), 0.88 * sin(2.0 * a)) * scale)
	ci.draw_polyline(path, ink.darkened(0.68), maxf(2.0, scale * 0.49), true)
	ci.draw_polyline(path, ink, maxf(1.0, scale * 0.24), true)
	var phase := fposmod(time * 1.96, TAU)
	for a: float in [phase, phase + PI]:
		var p := origin + Vector2(2.25 * sin(a), 0.88 * sin(2.0 * a)) * scale
		ci.draw_circle(p, scale * 0.29, Color.WHITE, true, -1, true)


static func frame(ci: CanvasItem, box: Rect2, id: String, time: float) -> void:
	if not FRAMES.has(id):
		return
	var ink := Color(FRAMES[id])
	var light := ink.lightened(0.62)
	var scale := clampf(minf(box.size.x, box.size.y) / 190.0, 0.46, 1.65)
	var cut := 11 * scale
	var pulse := pow(maxf(0.0, cos(time * 5)), 10)
	if id == "heartbeat":
		ink = ink.lerp(light, pulse)
	ci.draw_rect(box, ink.darkened(0.64), false, 4 * scale)
	ci.draw_rect(box.grow(-scale), ink, false, 1.8 * scale)
	for side: int in [-1, 1]:
		var p := box.position if side == 1 else box.end
		var u := Vector2.RIGHT * side
		var v := Vector2.DOWN * side
		ci.draw_colored_polygon([p, p + u * cut * 2, p + v * cut * 2], ink)
		ci.draw_line(p + u * cut * 2.4, p + v * cut * 2.4, light, 1.4 * scale, true)
		if id == "golden_legacy":
			var gem := p + (u + v) * cut * 0.68
			ci.draw_colored_polygon([gem - u * cut * 0.45, gem - v * cut * 0.54, gem + u * cut * 0.45, gem + v * cut * 0.54], Color("b00d2e"))
			var inset := p + (u + v) * scale * 5.0
			ci.draw_line(inset, inset + u * (box.size.x - scale * 10.0), light, 1.2 * scale, true)
			ci.draw_line(inset, inset + v * (box.size.y - scale * 10.0), ink, 1.2 * scale, true)
		if id == "infinite_dojo":
			_knot(ci, p + u * box.size.x * 0.5 + v * cut * 1.14, minf(cut, box.size.x * 0.12), time, ink)
		if id in ["legend", "og", "developers_choice"]:
			for i in 3:
				var base := p + u * cut * (3.1 + i * 0.65) + v * 3 * scale
				ci.draw_line(base, base + (v - u) * cut * (0.8 - i * 0.15), light, 2.1 * scale, true)
			var beam := fposmod(time * 0.28, 1.0)
			var head := p + u * box.size.x * beam
			ci.draw_line(head, head - u * minf(box.size.x * beam, cut * 2.6), light, 2 * scale, true)
			ci.draw_circle(head, 2.5 * scale, Color.WHITE, true, -1, true)
		if id == "heartbeat":
			var origin := p + u * box.size.x * 0.5
			var trace := PackedVector2Array()
			for d in [Vector2(-3,0), Vector2(-1.4,0), Vector2(-1,0.6), Vector2(-0.6,0), Vector2(-0.12,2), Vector2(0.32,0), Vector2(0.9,0.8), Vector2(1.4,0), Vector2(3,0)]:
				trace.append(origin + cut * (d.x * u + d.y * v * (0.64 + pulse * 0.4)))
			ci.draw_polyline(trace, ink, 2.4 * scale, true)


static func cane(ci: CanvasItem, at: Vector2, radius: float, time: float) -> void:
	var flash := pow(maxf(0, cos(time * 3.5)), 6)
	var split := Vector2(0.06, 0.08) * radius * (1 + flash)
	ci.draw_circle(at, radius, Color("1c0c12"), true, -1, true)
	ci.draw_arc(at, radius, 0, TAU, 48, Color("da4050"), maxf(1, radius * 0.06), true)
	var hook := at - split + Vector2(0.34, -0.35) * radius
	var wood := Color("f2c377")
	ci.draw_arc(hook, radius * 0.18, -PI, 0.6, 18, wood, radius * 0.12, true)
	ci.draw_line(hook - Vector2(0.18 * radius, 0), at - split, wood, radius * 0.12, true)
	ci.draw_line(at + split, at + Vector2(-0.46, 0.7) * radius, wood, radius * 0.12, true)
	for side: int in [-1, 1]:
		var spark := Vector2(side, 0.28 * side) * radius
		ci.draw_line(at + spark * 0.2, at + spark * (0.43 + 0.27 * flash), Color("ff887b").lerp(Color.WHITE, flash), radius * 0.08, true)
