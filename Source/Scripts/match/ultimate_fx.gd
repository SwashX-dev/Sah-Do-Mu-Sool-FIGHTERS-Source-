extends Node2D
## Match-only presentation. Persistent visuals are sampled from the state vector,
## including on resimulation. Only short, disposable bursts use the event queue.

const C = preload("res://Scripts/sim/sim_const.gd")
const Fighter = preload("res://Scripts/match/fighter_view.gd")
const Fx = preload("res://Scripts/match/fx.gd")
const Cam = preload("res://Scripts/match/camera.gd")
const Atlas = preload("res://Scripts/match/fx_atlas.gd")
const Callout = preload("res://Scripts/match/ultimate_callout.gd")
const Strokes = preload("res://Scripts/match/ultimate_strokes.gd")
const Marks = preload("res://Scripts/match/match_marks.gd")
const T = preload("res://UI/theme/ui_theme.gd")
const AIR = preload("res://Scripts/match/warped_air.gdshader")
const GHOST = preload("res://Scripts/match/ghost.gdshader")


class Layer:
	extends Node2D
	var paint: Callable

	func _draw() -> void:
		paint.call(self)


var _actors: Array[Fighter] = []
var _cam: Cam
var _fx: Fx
var _strip := Callout.new()
var _air := Polygon2D.new()
var _shader := ShaderMaterial.new()
var _sky: Layer
var _under: Layer
var _ghost: Layer
var _over: Layer
var _labels: Layer
var _s := PackedInt64Array()
var _tick := 0.0
var _digital := 0.0
var _stasis := 0.0
var _focus := 0.0
var low_quality := false
var _ripple := Vector4.ZERO
var _light := PackedFloat32Array()
var _colors: Array[Color] = []
var _motion := true
var _density := 1.0


func setup(actors: Array[Fighter], fx: Fx, cam: Cam, hud_layer: CanvasLayer, low: bool) -> void:
	_actors = actors
	_fx = fx
	_cam = cam
	low_quality = low
	_light.resize(actors.size())
	for f in actors:
		_colors.append(Callout.COLORS.get(f.char_id, T.PAPER))
	_strip.setup(actors)
	hud_layer.add_child(_strip)
	_air.z_index = -2
	var r := cam.bounds.grow(375.0)
	_air.polygon = PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	_air.visible = false
	_shader.shader = AIR
	_air.material = _shader
	add_child(_air)
	_sky = _layer(-1, _draw_sky)
	_under = _layer(3, _draw_under)
	_ghost = _layer(6, _draw_ghosts)
	var gm := ShaderMaterial.new()
	gm.shader = GHOST
	_ghost.material = gm
	_over = _layer(32, _draw_over)
	_labels = _layer(47, _draw_labels)


func _layer(z: int, paint: Callable) -> Layer:
	var l := Layer.new()
	l.paint = paint
	l.z_index = z
	l.visible = false
	add_child(l)
	return l


func _show(layer: Node2D, active: bool) -> void:
	layer.visible = active
	if active:
		layer.queue_redraw()


## Called once per displayed frame before the fighters are lit. In a mirror match
## the longest remaining field wins. Each fighter keeps their own ability clock.
func sync(s: PackedInt64Array, fraction: float, done: bool) -> void:
	_s = s
	_tick = s[C.H.TICK] + fraction
	_motion = not _cam.reduce_motion
	_density = _fx.density * (0.38 if low_quality else 0.68)
	_digital = 0.0
	_stasis = 0.0
	_focus = 0.0
	_ripple = Vector4.ZERO
	var casting := false
	var marked := false
	var intro := false
	var moving := false
	var point := Vector2.ZERO
	var magnify := 0.0
	var total := 0.0
	var headroom := 0.0
	var live := not done and s[C.H.PHASE] == C.Ph.FIGHT
	for i in _actors.size():
		_strip.ages[i] = -1.0
		_light[i] = 0.0
		if not live:
			continue
		var b := C.H.SIZE + i * C.F.SIZE
		var f := _actors[i]
		var at := Vector2(s[b + C.F.X], s[b + C.F.Y]) / C.SUB
		marked = marked or s[b + C.F.MARK] > 0
		if s[b + C.F.FLAGS] & C.FL_ABSOLUTE:
			moving = true
			# Hold the point of contact, then open out in the launch direction.
			if s[b + C.F.HITLAG] > 0:
				var lag := float(s[b + C.F.HITLAG])
				var spot := at - Vector2(0, f.height * 0.55)
				_ripple = Vector4(spot.x, spot.y, (14.0 - lag) * 21.0, 0.012 * lag / 13.0)
				point += spot
				magnify += 1.23
			else:
				point += at + Vector2(-f.facing * 170, -f.height * 0.5)
				magnify += 0.84
			total += 1.0
		var left := s[b + C.F.ULT_T]
		if left <= 0:
			continue
		var age := s[b + C.F.ULT_AGE] + fraction
		_strip.ages[i] = age
		casting = true
		intro = intro or age < Callout.LENGTH
		var ramp := smoothstep(0, 9, age + 1)
		var weight := ramp * (1.0 - smoothstep(14.0, 29.0, age))
		var zoom_to := 1.13
		var mid := at + Vector2(45 * f.facing, -f.height * 0.61)
		match f.char_id:
			"gavin":
				var field := smoothstep(0, 23, age + 1) * smoothstep(0, 39, left - fraction)
				_digital = maxf(_digital, field)
				_light[i] = field * 0.76
			"logan":
				var slow := smoothstep(0, 35, age + 1) * smoothstep(0, 45, left - fraction)
				_stasis = maxf(_stasis, slow)
				_light[i] = slow * 0.45
				marked = marked or age < 66
			"kaden":
				weight = ramp * (1.0 - smoothstep(57.0, 78.0, age))
				var rise := smoothstep(9, 16, age) * (1.0 - smoothstep(51, 65, age))
				mid.x = at.x
				mid.y += clampf(f.velocity.y * 0.06, -76, 212)
				# Only lift the ceiling by the space the pose actually needs. At
				# the apex, the floor and the opponent should still clear the HUD.
				headroom = maxf(headroom, minf(300 * rise, _cam.bounds.position.y - at.y + f.height + 84.0))
				zoom_to = lerpf(1.13, 0.91, rise)
				if age >= 56:
					var u := clampf((age - 56) / 23.0, 0.0, 1.0)
					_ripple = Vector4(at.x, at.y, 650 * (1.0 - pow(1.0 - u, 2)), 0.018 * (1.0 - u))
				_light[i] = weight
			"isaiah":
				weight = ramp * (1.0 - smoothstep(24, 38, age))
				_light[i] = weight
				mid.x += f.facing * 67
			_:
				_light[i] = weight
		_focus = maxf(_focus, weight)
		point += mid * weight
		magnify += zoom_to * weight
		total += weight
	if total > 0.0:
		point /= total
		magnify /= total
	_cam.frame_action(point, minf(total, 1.0), magnify, headroom)
	_strip.reduced = not _motion
	var pickup := live and ((s[C.H.PICKUP_T] >= 0 and s[C.H.PICKUP_T] <= C.PICKUP_WARNING) \
			or (s[C.H.OTHER_T] >= 0 and s[C.H.OTHER_T] <= C.PICKUP_WARNING))
	_show(_strip, intro)
	_show(_sky, _focus > 0 or _digital > 0 or _stasis > 0)
	_show(_under, casting or pickup or moving)
	_show(_ghost, (moving or casting) and _density > 0 and _motion)
	_show(_over, casting)
	_show(_labels, marked)
	_air.visible = not low_quality and (_digital > 0 or _stasis > 0 or (_motion and _ripple.w > 0))


## Convert world positions after the camera has selected this frame's zoom.
func project() -> void:
	if not _air.visible:
		return
	var rect := _cam.view_rect()
	var uv := (Vector2(_ripple.x, _ripple.y) - rect.position) / rect.size
	_shader.set_shader_parameter(&"ripple", Vector4(uv.x, uv.y, _ripple.z / rect.size.y, _ripple.w))
	_shader.set_shader_parameter(&"digital", _digital)
	_shader.set_shader_parameter(&"stasis", _stasis)
	_shader.set_shader_parameter(&"tick", _tick)
	_shader.set_shader_parameter(&"motion", _fx.flash_scale if _motion else 0.0)


func ambience_speed() -> float:
	return 1.0 - 0.85 * _stasis


func light_actor(i: int, light: Color, rim: Color, key: Vector2, outline: float) -> void:
	if _digital > 0:
		rim = rim.lerp(Color(Strokes.MINT, 0.67), _digital)
		light = light.lerp(Color(0.92, 1.07, 1.0), 0.68 * _digital)
	if _light[i] > 0:
		rim = rim.lerp(Color(_colors[i], 0.94), _light[i])
		light = light.lerp(Color.WHITE.lerp(_colors[i], 0.14) * 1.17, _light[i])
	_actors[i].set_light(light, rim, key, outline)


func _draw_sky(ci: Node2D) -> void:
	var r := _cam.view_rect().grow(44.0)
	if low_quality:
		ci.draw_rect(r, Color(0.11, 0.07, 0.18, _stasis * 0.29))
		ci.draw_rect(r, Color(0.01, 0.095, 0.067, _digital * 0.76))
	ci.draw_rect(r, Color(T.INK, _focus * 0.31 * (1.0 - 0.65 * _digital)))
	if _digital <= 0 or _density <= 0:
		return
	var font := T.font(&"num")
	var count := int(42 * _density)
	var time := _tick if _motion else _tick * 0.12
	# Each column has a different depth, stride and start phase. A discretely
	# changing alphabet leaves a short, brighter head and a dissolving tail.
	const GLYPHS := "10101100110F0X+71A0<>"
	for j in count:
		var speed := 1.8 + fposmod(j * 0.753, 1.0) * 3.6
		var x := r.position.x + fposmod(j * 0.618034 * r.size.x - _cam.base_center().x * 0.09, r.size.x)
		var y := r.position.y + fposmod(j * 257.0 + time * speed, r.size.y + 355.0)
		var size_px := 12 + (j % 4) * 2
		var alpha := _digital * (0.26 + 0.085 * (j % 5))
		for k in 12:
			var pos := Vector2(x, y - k * (size_px + 2.0))
			if not r.has_point(pos):
				continue
			var index := posmod(j * 117 + k * 17 + floori(time / (6 + j % 11)), GLYPHS.length())
			var col := Color(Color("ccffec") if k == 0 else Strokes.MINT, alpha * (1.0 - k / 12.0))
			ci.draw_char(font, pos, GLYPHS.substr(index, 1), size_px, col)
			if k == 0:
				Atlas.draw(ci, "glow", pos + Vector2(4, -6), Vector2.ONE * 48, Color(Strokes.MINT, alpha * 0.4))


func _draw_under(ci: Node2D) -> void:
	var t := _tick if _motion else 0.0
	for slot: int in [0, C.OTHER_SITE]:
		var left := _s[C.H.PICKUP_T + slot]
		if left >= 0 and left <= C.PICKUP_WARNING and not _actors.is_empty():
			var place := Vector2(_s[C.H.PICKUP_X + slot], _s[C.H.PICKUP_Y + slot]) / C.SUB
			var swords := (_actors[0].char_id == "kaden") != (slot != 0)
			Marks.weapon(ci, place, left, t, _density, swords)
	for i in _actors.size():
		var f := _actors[i]
		if f.hidden_body:
			continue
		var b := C.H.SIZE + i * C.F.SIZE
		var mid := f.position - Vector2(0, f.height * 0.5)
		if _s[b + C.F.FLAGS] & C.FL_ABSOLUTE and _s[b + C.F.HITLAG] == 0:
			Strokes.launch(ci, mid, f.velocity, Strokes.FIRE, _density)
		if _stasis > 0 and _s[b + C.F.ULT_AUX2] == 15:
			Strokes.clock_face(ci, f.position + Vector2(0, -7), t * 0.15, _stasis * 0.79, Vector2(0.53, 0.135))
		var age := _strip.ages[i]
		if age < 0:
			continue
		match f.char_id:
			"kyle":
				Strokes.holy_spin(ci, f.position, f.facing, age, false, _density)
			"kaden":
				Strokes.heavenfall(ci, f.position, float(_s[b + C.F.ULT_AUX]) / C.SUB, age, _density)
			"isaiah", "noel":
				Strokes.thrust(ci, f.position, f.facing, age, f.char_id == "isaiah", _density)
			"logan":
				if age < 56.0:
					Strokes.clock_face(ci, mid, age, 0.56 * smoothstep(0, 10, age) * (1.0 - smoothstep(33, 56, age)), Vector2.ONE * 0.85)
			"gavin":
				_draw_pixels(ci, mid, t)


func _draw_pixels(ci: Node2D, mid: Vector2, t: float) -> void:
	Atlas.draw(ci, "glow", mid, Vector2(210, 309), Color(Strokes.MINT, _digital * 0.41))
	for i in int(16 * _density):
		var u := fposmod(i * 0.386 + t * (0.008 + 0.003 * (i % 3)), 1.0)
		var p := mid + Vector2(sin(i * 12.1) * 68, 95.0 - u * 213)
		var col := Color(Strokes.MINT, _digital * sin(u * PI))
		ci.draw_rect(Rect2(p, Vector2(4 + i % 3, 4 + i % 3)), col)
		if i % 4 == 0:
			ci.draw_line(p, p + Vector2(46, 0), col, 1.5)


func _draw_ghosts(ci: Node2D) -> void:
	for i in _actors.size():
		var f := _actors[i]
		var b := C.H.SIZE + i * C.F.SIZE
		if f.hidden_body or _s[b + C.F.HITLAG] > 0 or f.velocity.length_squared() < 2500.0:
			continue
		var col := Color.TRANSPARENT
		var digital := _digital > 0 and _s[b + C.F.ULT_AUX2] in [60, 130]
		if _s[b + C.F.FLAGS] & C.FL_ABSOLUTE:
			col = Strokes.FIRE
		elif f.char_id == "kaden" and _s[b + C.F.ULT_STAGE] > 0:
			col = Strokes.ICE
		elif digital:
			col = Color(Strokes.MINT, _digital)
		elif _stasis > 0 and _s[b + C.F.ULT_AUX2] == 15:
			col = Color(Strokes.LILAC, _stasis)
		else:
			continue
		var fr := f.current_frame()
		if fr.is_empty():
			continue
		var r: Rect2 = fr["rect"]
		for j in range(1, 4 if _density > 0.5 else 2):
			var dist := clampf(f.velocity.length() * 0.029, 9, 89) * j
			var pos := f.position - f.velocity.normalized() * dist
			var fade := Color(col, col.a * (0.32 - j * 0.083))
			var bands := 9 if digital else 1
			ci.draw_set_transform_matrix(Transform2D(0, pos) * f._xf)
			for k in bands:
				var src := Rect2(r.position + Vector2(0, r.size.y * k / bands), Vector2(r.size.x, r.size.y / bands))
				var tear := sin(floorf(_tick / 4.0) + 8.1 * k) * 9.0 if digital else 0.0
				ci.draw_texture_rect_region(fr["tex"], Rect2(src.position - r.position + Vector2(tear, 0), src.size), src, fade)
	ci.draw_set_transform(Vector2.ZERO)


func _draw_over(ci: Node2D) -> void:
	for i in _actors.size():
		var f := _actors[i]
		if not f.hidden_body and _strip.ages[i] >= 0 and f.char_id == "kyle":
			Strokes.holy_spin(ci, f.position, f.facing, _strip.ages[i], true, _density)


func _draw_labels(ci: Node2D) -> void:
	for i in _actors.size():
		var f := _actors[i]
		if f.hidden_body:
			continue
		var b := C.H.SIZE + i * C.F.SIZE
		var age := _strip.ages[i]
		var marked := _s[b + C.F.MARK] != 0
		if marked:
			Marks.bible(ci, f.head_pos(), _tick if _motion else 0.0)
		if age >= 0 and age < 66 and f.char_id == "logan":
			Marks.mumble(ci, f.head_pos() - Vector2(0, 48 if marked else 0), age, f.facing, not _motion)
