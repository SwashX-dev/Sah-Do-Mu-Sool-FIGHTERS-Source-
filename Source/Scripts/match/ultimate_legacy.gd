extends RefCounted
## All positions are world pixels, the clock is the caster's simulation age.
## Opaque work goes under the fighter plane. Only leading edges cross in front.
const Atlas = preload("res://Scripts/match/fx_atlas.gd")
const Strokes = preload("res://Scripts/match/ultimate_strokes.gd")
const Expansion = preload("res://Scripts/match/ultimate_expansion.gd")
const Arts = preload("res://Scripts/sim/ultimate_arts.gd")
const C = preload("res://Scripts/sim/sim_const.gd")
const ICE := Color("73caff")
const GOLD := Color("ffcf70")
const ROYAL := Color("b572ff")
const WIND := Color("78e4ff")
const SILVER := Color("e9f6ff")
const EMBER := Color("ff754c")
const RED := Color("ff163b")
const PALETTE := {"jovanni": ICE, "natalie": ROYAL, "annemarie": WIND, "younggeorge": EMBER, "mastergeorge": RED}


static func draw(ci: Node2D, id: String, at: Vector2, height: float, face: float, age: float, target: Vector2,
		aux: float, detail: float, motion: bool, flash: float, front: bool) -> void:
	var mid := at - Vector2(0, height * 0.52)
	match id:
		"jovanni":
			_flashstep(ci, mid, face, age, target - Vector2(0, height * 0.52), detail, motion, front)
		"natalie":
			_high_honor(ci, mid, at, face, age, aux == 0, detail, motion, front)
		"annemarie":
			_tempest(ci, target - Vector2(0, Arts.TEMPEST_CENTER), age, detail, motion, flash, front)
		"younggeorge":
			_rising(ci, mid, at, face, age, detail, motion, front)
		"mastergeorge":
			_authority(ci, target, age, detail, motion, flash, front)
	ci.draw_set_transform(Vector2.ZERO)


static func _flashstep(ci: Node2D, mid: Vector2, face: float, age: float, end: Vector2,
		detail: float, motion: bool, front: bool) -> void:
	if age >= 116:
		return
	if age < 18:
		if not front:
			var radius := 135.0 - age * 5
			Atlas.draw(ci, "ring_thin", mid, Vector2.ONE * radius * 2, Color(ICE, 0.74))
			Atlas.draw(ci, "glint", mid + Vector2(face * 47, -10), Vector2(180, 62), Color(SILVER, age / 18))
		return
	if age < 78:
		var phase := fmod(age - 18, 12.0)
		var slash := -0.46 if floori((age - 18) / 12) % 2 == 0 else 0.32
		if front:
			if phase >= 5:
				ci.draw_set_transform(mid + Vector2(64 * face, -7), slash * face, Vector2(face, 1))
				Strokes._crescent(ci, Vector2(102, 89), -1.4 + (phase - 5) * 0.55, 1.92, 12, Color(ICE, sin((phase - 5) * PI / 7)))
			return
		var track := end - mid
		var dir := track.normalized() if track.length_squared() > 1 else Vector2(face, 0)
		if phase <= 6 and track.length() > 2:
			ci.draw_line(mid, end, Color(ICE, 0.48), 2.3, true)
			Atlas.draw(ci, "glint", end, Vector2.ONE * 46, SILVER)
		ci.draw_set_transform(mid, dir.angle())
		var reach := minf(440, track.length() + 144)
		Atlas.draw(ci, "glow", Vector2(-47, 0), Vector2(reach, 98), Color(ICE, 0.8))
		if motion:
			for k in int(detail * 17):
				var p := Vector2(-reach * fposmod(k * 0.618 + phase * 0.11, 1.0), sin(k * 41.1) * 71)
				Atlas.draw(ci, "streak_1", p, Vector2(72 + 18 * (k % 6), 2 + k % 5), Color(ICE if k % 2 else SILVER, 0.77))
		if phase >= 5:
			ci.draw_set_transform(mid + Vector2(96 * face, -8), slash * face)
			Atlas.draw(ci, "streak_0", Vector2.ZERO, Vector2(315, 26), Color(ICE, sin((phase - 5) * PI / 7)))
	else:
		var u := smoothstep(82, 102, age)
		var strength := smoothstep(78, 88, age) * (1.0 - smoothstep(96, 115, age))
		ci.draw_set_transform(mid, -0.16 * face, Vector2(face, 1))
		if not front:
			Atlas.draw(ci, "glow", Vector2.ZERO, Vector2(420, 134), Color(ICE, strength * 0.79))
			Strokes._crescent(ci, Vector2(205, 67), u * TAU - 1.1, 3.7, 23, Color(ICE, strength))
		else:
			Strokes._crescent(ci, Vector2(181, 58), u * TAU - 2.1, 2.3, 11, Color(SILVER, strength * 0.87))


## Broken circular register, diamond inlays and four cardinal spear points.
static func _seal(ci: Node2D, p: Vector2, radius: float, aspect: float, angle: float,
		ink: Color, foil: Color, opacity: float, detail: float) -> void:
	if opacity < 0.01 or radius < 2:
		return
	ci.draw_set_transform(p, 0, Vector2(1, aspect))
	ci.draw_arc(Vector2.ZERO, radius, 0, TAU, 81, Color(ink, opacity * 0.36), 10, true)
	ci.draw_arc(Vector2.ZERO, radius * 0.86, 0, TAU, 77, Color(foil, opacity * 0.72), 1.7, true)
	for j in 8:
		var a := angle + j * PI * 0.25
		ci.draw_arc(Vector2.ZERO, radius, a + 0.065, a + 0.72, 14, Color(foil if j % 2 == 0 else ink, opacity), 3.2, true)
		var d := Vector2.from_angle(a)
		var n := d.orthogonal()
		var q := d * radius
		var long := 23.0 if j % 2 == 0 else 10.0
		ci.draw_colored_polygon(PackedVector2Array([q + d * long, q - n * 5, q - d * 12, q + n * 5]), Color(foil, opacity))
		if detail > 0.25:
			for k in 5:
				var v := d.rotated((k + 1) * 0.13)
				ci.draw_line(v * (radius - 8), v * (radius - (17 if k == 2 else 12)), Color(foil, opacity * 0.6), 1.8, true)
	ci.draw_set_transform(Vector2.ZERO)


static func _high_honor(ci: Node2D, mid: Vector2, at: Vector2, face: float, age: float, ready: bool,
		detail: float, motion: bool, front: bool) -> void:
	var t := age if motion else 0.0
	var alpha := smoothstep(0, 17, age + 1) * (1.0 - smoothstep(123, 162, age))
	if not front:
		var radius := 155.0 * (0.4 + 0.6 * smoothstep(0, 22, age)) + 175.0 * smoothstep(100, 120, age)
		if age < 162:
			Atlas.draw(ci, "glow", mid, Vector2.ONE * radius * 2.6, Color(ROYAL, 0.4 * alpha))
			_seal(ci, mid, radius, 1, -0.014 * t, ROYAL, GOLD, alpha, detail)
			if ready and age < 120:
				_seal(ci, mid, radius * 0.68, 1, 0.024 * t, GOLD, ROYAL, alpha * 0.69, 0)
		# Reduced damage persists after control returns. Keep a quiet ankle ring.
		Atlas.draw(ci, "ring_thin", at, Vector2(165, 29), Color(GOLD, 0.68))
		Atlas.draw(ci, "glow", at, Vector2(176, 62), Color(ROYAL, 0.55))
		Expansion.ground_wave(ci, at, age - 120, 36, 330, ROYAL)
	if age >= 30 and age < 96:
		var beat := fmod(age - 30, 22.0) / 22.0
		var dir := face * (-1 if age >= 52 and age < 74 else 1)
		ci.draw_set_transform(mid, dir * (0.31 if front else -0.31), Vector2(dir, 1))
		Strokes._crescent(ci, Vector2(189, 71), TAU * beat - 1.9, 2.5, 16 if not front else 7, Color(GOLD if front else ROYAL, sin(beat * PI) * 0.84))
	if age >= 112 and age < 143:
		var burst := smoothstep(112, 122, age) * (1.0 - smoothstep(123, 143, age))
		ci.draw_set_transform(mid)
		if front:
			Strokes._crescent(ci, Vector2(330, 110), 0.11 + 3.8 * smoothstep(111, 139, age), 2.55, 12, Color(GOLD, burst))
		else:
			for i in 12:
				var angle := i * TAU / 12 + 0.16
				ci.draw_set_transform(mid, angle)
				Atlas.draw(ci, "streak_1", Vector2(204, 0), Vector2(285, 18), Color(GOLD if i % 2 else ROYAL, burst))


static func _tempest(ci: Node2D, center: Vector2, age: float, detail: float, motion: bool, flash: float, front: bool) -> void:
	if age >= 152:
		return
	var release := age - Arts.TEMPEST_BURST_AGE
	var strength := smoothstep(0, 23, age) * (1.0 - smoothstep(0, 19, release))
	var converge := smoothstep(22, 107, age)
	var t := age if motion else 0.0
	var inner := float(Arts.TEMPEST_PULSE_RADIUS)
	var outer := float(Arts.TEMPEST_PULL_RADIUS)
	var burst := float(Arts.TEMPEST_BURST_RADIUS)
	if not front:
		if release < 0:
			ci.draw_arc(center, outer, 0, TAU, 112, Color(WIND, 0.43 * strength), 2, true)
			Atlas.draw(ci, "ring", center, Vector2.ONE * inner * 2, Color(SILVER, 0.41 * strength))
			if age >= Arts.TEMPEST_PULSES[0]:
				var hit := fmod(age - Arts.TEMPEST_PULSES[0], 14) / 14.0
				Atlas.draw(ci, "ring_thin", center, Vector2.ONE * lerpf(inner, inner * 2, hit), Color(SILVER, (1.0 - hit) * 0.75))
		Atlas.draw(ci, "glow", center, Vector2(435, 366), Color(WIND, 0.49 * strength * flash))
		Expansion.ground_wave(ci, center + Vector2(0, Arts.TEMPEST_CENTER), release, 34, burst, WIND, flash)
	# Separate the icy and violet fans in height as their two eyes converge.
	# Mirroring the local axes spins the wind ribbons in opposite directions.
	for side: float in [-1, 1]:
		var tint := WIND if side < 0 else Color("c5a1ff")
		var core := center + Vector2(side * 190 * (1.0 - converge), side * 40 * converge)
		ci.draw_set_transform(core, side * 0.29, Vector2(side, 1))
		for j: int in (1 if front else 3):
			var turn: float = t * (0.115 + j * 0.02) + PI * j * 0.76 + (PI if side > 0 else 0)
			var rad := Vector2(inner * 0.66 + 45 * converge + j * 17, 91 + j * 13)
			if front:
				turn = 1.5 + sin(turn) * 0.94
			Strokes._crescent(ci, rad, turn, 1.73 if front else 2.96, 7 if front else 14, Color(tint, strength * (0.64 if front else 0.93)))
		if not front and release < 0:
			ci.draw_set_transform(center, 0, Vector2(side, 1))
			for i in int(detail * 21):
				var u := fposmod(t * 0.021 + i * 0.618, 1)
				var theta := u * 2.44 - 1.22 + sin(i * 32.7) * 0.42
				var v := Vector2.from_angle(theta)
				var p := v * lerpf(outer, 65, u)
				ci.draw_line(p, p + (v + v.orthogonal()) * (13 + 13 * u), Color(tint, strength * sin(u * PI)), 3, true)
	if release >= 0 and not front:
		var u := smoothstep(0, 25, release)
		var alpha := 1.0 - smoothstep(7, 34, release)
		ci.draw_set_transform(center)
		ci.draw_arc(Vector2.ZERO, burst, 0, TAU, 96, Color(SILVER, 0.68 * alpha), 3, true)
		Atlas.draw(ci, "ring", Vector2.ZERO, Vector2.ONE * burst * (0.76 + 1.24 * u), Color(SILVER, alpha))
		# Two fans flare open from the eye on the launch tick.
		for side: float in [-1, 1]:
			var tint := WIND if side < 0 else Color("c5a1ff")
			ci.draw_set_transform(center, 0, Vector2(side, 1))
			Strokes._crescent(ci, Vector2.ONE * burst * (0.71 + 0.29 * u), 0.96 + 0.28 * u, 2.35, 26, Color(tint, alpha))
			for j in 9:
				ci.draw_set_transform(center, (j - 4) * (0.26 if not motion else 0.15 + 0.15 * u) * side, Vector2(side, 1))
				Atlas.draw(ci, "streak_1", Vector2(burst * (0.5 + 0.52 * u), 0), Vector2(227, 22 if j % 2 else 9), Color(tint if j % 2 else SILVER, alpha * flash))


static func _rising(ci: Node2D, mid: Vector2, at: Vector2, face: float, age: float, detail: float, motion: bool, front: bool) -> void:
	var heat := smoothstep(10, 53, age) * (1.0 - smoothstep(102, 137, age))
	if not front:
		Atlas.draw(ci, "glow", mid, Vector2(285, 370), Color(RED, 0.51 * heat))
		Atlas.draw(ci, "ring_thin", at, Vector2(217, 35), Color(EMBER, 0.8 * heat))
		if motion:
			for j in int(17 * detail):
				var u := fposmod(age * 0.021 + j * 0.618, 1)
				var p := at + Vector2(sin(j * 2.4 + u * 1.2) * 72, -u * 210)
				Atlas.draw(ci, "wisp_0", p, Vector2(25, 66), Color(RED, heat * sin(PI * u) * 0.82))
	if age >= 16 and age < 48 and not front:
		var beat := fmod(age - 16, 8.0) / 8
		ci.draw_set_transform(mid - Vector2(0, 21), sin(age * 0.38) * 0.18 * face, Vector2(face, 1))
		Atlas.draw(ci, "streak_0", Vector2(89 * beat, 0), Vector2(185, 24), Color(EMBER, sin(beat * PI)))
	elif age >= 52 and age < 88 and front:
		var beat := fmod(age - 52, 12.0) / 12
		ci.draw_set_transform(mid, 0, Vector2(face, 1))
		Strokes._crescent(ci, Vector2(149, 105), 1.53 - beat * 3.12, -1.7, 11, Color(EMBER, sin(beat * PI)))
	elif age >= 90 and age < 115:
		var u := smoothstep(90, 106, age)
		ci.draw_set_transform(mid + Vector2(face * 31, 0), 0, Vector2(face, 1))
		Strokes._crescent(ci, Vector2(182, 133), 1.42 - u * 3.85, -2.42, 19, Color(GOLD if front else RED, sin(u * PI)))
		ci.draw_set_transform(Vector2.ZERO)
		if not front:
			Expansion.ground_wave(ci, at + Vector2(face * 82, 0), age - 96, 19, 181, EMBER)


static func _authority(ci: Node2D, origin: Vector2, age: float, detail: float, motion: bool, flash: float, front: bool) -> void:
	if front or age > 136:
		return
	var alpha := smoothstep(12, 30, age) * (1.0 - smoothstep(70, 124, age))
	var radius := lerpf(58, 460, smoothstep(20, 59, age))
	var t := age if motion else 0.0
	Atlas.draw(ci, "glow", origin, Vector2(radius * 3, 269), Color(RED, alpha * 0.74))
	_seal(ci, origin, radius, 0.233, t * 0.021, RED, Color("ffae72"), alpha, detail)
	_seal(ci, origin, radius * 0.66, 0.233, -t * 0.032, GOLD, RED, alpha, detail)
	Expansion.ground_wave(ci, origin, age - 22, 27, 196, RED, flash)
	if age < 60:
		for j in int(21 * detail):
			var p := origin + Vector2.from_angle(j * 2.4 - t * 0.02) * Vector2(radius, radius * 0.22)
			var ray := Vector2(24, 102 + 47 * sin(j * 3.8 + t * 0.19))
			Atlas.draw(ci, "shaft", p - Vector2(0, ray.y * 0.5), ray, Color(RED, alpha * 0.69))
		return
	var hit := 1.0 - smoothstep(62, 101, age)
	Atlas.draw(ci, "crack_1", origin + Vector2(0, 11), Vector2(685, 72), Color(RED, alpha))
	Atlas.draw(ci, "shaft", origin - Vector2(0, 216), Vector2(228, 548), Color(GOLD, 0.52 * hit * flash))
	Atlas.draw(ci, "ring", origin - Vector2(0, 57), Vector2.ONE * (55 + (age - 60) * 44), Color(RED, hit * 0.7))
	Expansion.ground_wave(ci, origin, age - 60, 57, 878, RED, flash)


## Use the actual simulation front. Duplicate at all support heights, so the
## warning on a raised platform is the same height as it is on the main deck.
static func wave(ci: Node2D, origin: Vector2, radius: float, surfaces: Array, detail: float, flash: float) -> void:
	if radius <= 0 or radius > 2560:
		return
	for side: float in [-1, 1]:
		var point := origin + Vector2(side * radius, 0)
		if surfaces.is_empty():
			_front(ci, point, side, detail, flash)
		for span: Array in surfaces:
			if point.x >= span[0] - 8 and point.x <= span[0] + span[2] + 8:
				_front(ci, Vector2(point.x, span[1]), side, detail, flash)
	ci.draw_set_transform(Vector2.ZERO)


static func _front(ci: Node2D, p: Vector2, side: float, detail: float, flash: float) -> void:
	ci.draw_set_transform(p, 0, Vector2(side, 1))
	Atlas.draw(ci, "glow", Vector2(-70, -68), Vector2(382, 323), Color(RED, 0.81))
	Atlas.draw(ci, "streak_0", Vector2(-118, -12), Vector2(360, 56), Color(RED, 0.97))
	Atlas.draw(ci, "streak_1", Vector2(-73, -7), Vector2(221, 10), Color(GOLD, flash))
	ci.draw_set_transform(p - Vector2(0, 84), 0, Vector2(side, 1))
	Strokes._crescent(ci, Vector2(47, 86), -1.49, -2.99, 22, Color(RED, 0.97))
	for k in int(13 * detail):
		var y := -79 + fposmod(k * 31.3, 156)
		Atlas.draw(ci, "streak_1", Vector2(-26 - k * 9, y), Vector2(92 + 9 * k, 2 + k % 5), Color(GOLD, 0.54))


## Arrow centre is the collision centre. Orient the head and the fletching
## along current velocity, including the fall after the apex.
static func arrow(ci: Node2D, shot: Dictionary, tint: Color, fraction: float, motion: bool) -> void:
	var v := Vector2(shot.vx, shot.vy) / C.SUB
	var mid := Vector2(shot.x, shot.y) / C.SUB
	if shot.age > 0 and motion and fraction > 0:
		mid -= v * (1.0 - fraction)
	var reach := 41.0 if shot.kind == "longbow" else 31.0
	var ink := Color("211728")
	ci.draw_set_transform(mid, v.angle())
	if motion:
		Atlas.draw(ci, "streak_1", Vector2(-reach - 36, 0), Vector2(135, 7), Color(tint, 0.74))
	Atlas.draw(ci, "glow", Vector2.ZERO, Vector2(reach * 3.4, 32), Color(tint, 0.52))
	ci.draw_line(Vector2(-reach, 0), Vector2(reach - 4, 0), ink, 5, true)
	ci.draw_line(Vector2(-reach, 0), Vector2(reach - 4, 0), GOLD, 2, true)
	for side: float in [-1, 1]:
		var vane := PackedVector2Array([Vector2(-reach, 0), Vector2(-reach - 5, 7 * side), Vector2(-reach + 10, 6 * side), Vector2(-reach + 17, 0)])
		ci.draw_colored_polygon(vane, tint)
		ci.draw_polyline(vane, ink, 1.4, true)
	var point := PackedVector2Array([Vector2(reach + 4, 0), Vector2(reach - 12, -6), Vector2(reach - 9, 0), Vector2(reach - 12, 6)])
	ci.draw_colored_polygon(point, SILVER)
	point.append(point[0])
	ci.draw_polyline(point, ink, 1.75, true)
	ci.draw_set_transform(Vector2.ZERO)
