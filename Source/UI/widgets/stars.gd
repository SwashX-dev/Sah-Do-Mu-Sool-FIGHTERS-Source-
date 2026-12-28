extends Control
## Star rating rows. One control draws any number of rows, so a full sheet is a single canvas item.
## Rows: [{"label": String, "value": int, "note": String, "good": float}]. The note is optional text after the stars.
## The sixth star is an animated gold star with fine particles. The seventh exists once in the game,
## on Master George's power: a crimson star with a gold rim, drawn larger than the rest.

const T = preload("res://UI/theme/ui_theme.gd")
const GOLD := Color("e8b04a") ## T.GOLD lifted a little, because the star is small
const GOLD_HOT := Color("fff0bd")
const PAPER := T.PAPER
const RED := T.RED_HOT
const EMPTY := Color(0.95, 0.92, 0.85, 0.16)
const CRIMSON := Color("e0142c")
const CRIMSON_HOT := Color("ff5a48")
const CRIMSON_DEEP := Color("4a0410")
const NORMAL_STARS := 6
const MAX_STARS := 7

var rows: Array = []
var font: Font
var font_size := 21
var row_height := 29.0
var star_radius := 9.5
var label_width := 138.0
var mirrored := false
var fill_color := PAPER
var animate := true
var reduced_motion := false
## Star places per row. Seven only while a row needs them, so ordinary sheets keep their size.
var slots := NORMAL_STARS

var _t := 100.0
var _clock := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_rows(new_rows: Array, restart := true) -> void:
	rows = new_rows
	slots = NORMAL_STARS
	for r: Dictionary in rows:
		slots = clampi(int(r.get("value", 0)), slots, MAX_STARS)
	if restart and animate and not reduced_motion:
		_t = 0.0
	else:
		_t = 100.0
	update_minimum_size()
	queue_redraw()


func finish() -> void:
	_t = 100.0
	queue_redraw()


func _get_minimum_size() -> Vector2:
	return Vector2(label_width + star_radius * 2.5 * NORMAL_STARS, row_height * rows.size())


## Distance between two stars. A seventh star closes the row up instead of running past the control.
func step_size() -> float:
	var want := star_radius * 2.5
	if slots <= NORMAL_STARS or size.x <= label_width:
		return want
	var room := size.x - label_width - 4.0
	for r: Dictionary in rows:
		if r.has("note") and font != null:
			room = minf(room, size.x - label_width - 16.0 - font.get_string_size(str(r["note"]), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x)
	return clampf(room / row_steps(), 8.0, want)


## Row width in steps. The seventh star is larger, so it stands a little further out.
func row_steps() -> float:
	return float(slots) + (0.35 if slots > NORMAL_STARS else 0.0)


func _process(delta: float) -> void:
	if not is_visible_in_tree() or rows.is_empty():
		return
	var busy := _t < 1.6
	_t += delta
	_clock += delta
	if busy or (_has_six() and not reduced_motion):
		queue_redraw()


func _has_six() -> bool:
	for r: Dictionary in rows:
		if int(r.get("value", 0)) >= NORMAL_STARS:
			return true
	return false


func _draw() -> void:
	var f: Font = font if font != null else ThemeDB.fallback_font
	var step := step_size()
	var radius := minf(star_radius, step * 0.4)
	for i in rows.size():
		var r: Dictionary = rows[i]
		var cy := row_height * (float(i) + 0.5)
		var value := int(r.get("value", 0))
		var six := value >= NORMAL_STARS
		var seven := value >= MAX_STARS
		var tcol := CRIMSON_HOT if seven else (GOLD if six else Color(PAPER, 0.82))
		var ascent := f.get_ascent(font_size)
		var ty := cy + (ascent - f.get_descent(font_size)) * 0.5
		var label := str(r.get("label", ""))
		var x0 := label_width
		if mirrored:
			var w := f.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			draw_string(f, Vector2(size.x - w, ty), label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, tcol)
			x0 = size.x - label_width
		else:
			draw_string(f, Vector2(0, ty), label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, tcol)
		var dir := -1.0 if mirrored else 1.0
		for s in slots:
			if s >= 5 and s >= value:
				continue
			var c := Vector2(x0 + dir * (step * (float(s) + (0.5 if s < 6 else 0.8))), cy)
			var k := clampf((_t - 0.05 * float(i) - 0.055 * float(s)) / 0.24, 0.0, 1.0)
			if s < value:
				if s == 6:
					_draw_seven(c, clampf((_t - 0.05 * float(i) - 0.62) / 0.5, 0.0, 1.0), radius)
				elif s == 5:
					_draw_six(c, clampf((_t - 0.05 * float(i) - 0.42) / 0.4, 0.0, 1.0), i, radius)
				else:
					star(self, c, radius, EMPTY)
					if k > 0.0:
						var pop := 1.0 + sin(k * PI) * 0.45
						var col := GOLD if six else fill_color
						star(self, c, radius * k * pop, col)
			else:
				star(self, c, radius, EMPTY)
		if r.has("note"):
			var good := float(r.get("good", 0.0))
			var ncol := Color("8fbf7f") if good > 0.0 else (Color("e0564f") if good < 0.0 else Color(PAPER, 0.5))
			var nx := label_width + step * row_steps() + 12.0
			draw_string(f, Vector2(nx, ty), str(r["note"]), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ncol)


func _draw_six(c: Vector2, k: float, seed_i: int, radius: float) -> void:
	if k <= 0.0:
		return
	var pulse := 0.5 + 0.5 * sin(_clock * 3.2)
	var r := radius * 1.42 * (1.0 + (1.0 - k) * 1.1)
	for g in 4:
		draw_circle(c, r * (1.25 + 0.32 * float(g)), Color(GOLD, 0.075 * k * (0.7 + 0.3 * pulse)))
	star(self, c, r + 1.8, Color("7a4a08", k))
	star(self, c, r, Color(GOLD.lerp(GOLD_HOT, 0.25 * pulse), k))
	star(self, c + Vector2(0, -0.6), r * 0.56, Color(GOLD_HOT, 0.75 * k))
	if reduced_motion:
		return
	# A thin glint crosses the star, then fine sparks rise from it.
	var sweep := fmod(_clock * 0.55 + float(seed_i) * 0.21, 1.0)
	if sweep < 0.35:
		var gx := lerpf(-r, r, sweep / 0.35)
		var a := sin(sweep / 0.35 * PI)
		draw_line(c + Vector2(gx, -5.0) , c + Vector2(gx - 3.0, 5.0), Color(1, 1, 1, 0.8 * a), 1.6, true)
	for p in 9:
		var h := fmod(sin(float(p * 37 + seed_i * 91) * 12.9898) * 43758.5453, 1.0)
		h = absf(h)
		var life := fmod(_clock * (0.42 + 0.3 * h) + h * 7.0, 1.0)
		var ang := h * TAU * 3.0 + float(p)
		var pos := c + Vector2(cos(ang) * r * (0.7 + 0.8 * life), sin(ang) * r * 0.7 - life * r * 1.7)
		draw_circle(pos, 1.35 * (1.0 - life * 0.6), Color(GOLD_HOT, sin(life * PI) * 0.9 * k))


## Slow light rays, a breathing crimson halo and embers around a gold-rimmed star. Nothing here blinks,
## so it stays calm with flashes reduced, and with motion reduced it is a still picture.
func _draw_seven(c: Vector2, k: float, radius: float) -> void:
	if k <= 0.0:
		return
	var still := reduced_motion
	var pulse := 0.6 if still else 0.5 + 0.5 * sin(_clock * 2.4)
	var land := 1.0 + pow(1.0 - k, 2.0) * 1.6
	var r := radius * 1.5 * land
	for g in 5:
		draw_circle(c, r * (1.2 + 0.36 * float(g)), Color(CRIMSON, 0.105 * k * (0.65 + 0.35 * pulse)), true, -1.0, true)
	# Eight rays, long and short in turn. They fade to nothing at the tip.
	var spin := 0.2 if still else _clock * 0.35
	for i in 8:
		var a := spin + TAU * float(i) / 8.0
		var dir := Vector2.from_angle(a)
		var side := dir.orthogonal() * r * 0.13
		var reach := r * ((2.15 if i % 2 == 0 else 1.6) + 0.22 * pulse)
		var base := Color(GOLD if i % 2 == 0 else CRIMSON_HOT, 0.6 * k)
		draw_polygon(PackedVector2Array([c - side, c + dir * reach, c + side]), PackedColorArray([base, Color(base, 0.0), base]))
	if not still:
		# One ring leaves the star every few seconds.
		var wave := fmod(_clock * 0.45, 1.0)
		draw_arc(c, r * lerpf(1.0, 2.3, wave), 0.0, TAU, 28, Color(CRIMSON_HOT, 0.55 * k * (1.0 - wave)), 1.6, true)
	star(self, c, r + 3.2, Color(CRIMSON_DEEP, k))
	star(self, c, r + 1.9, Color(GOLD.lerp(GOLD_HOT, 0.35 * pulse), k))
	star(self, c, r, Color(CRIMSON.lerp(CRIMSON_HOT, 0.4 * pulse), k))
	star(self, c + Vector2(0, -0.6), r * 0.5, Color(GOLD_HOT, 0.92 * k))
	if still:
		return
	for p in 12:
		var h := absf(fmod(sin(float(p * 53 + 17) * 12.9898) * 43758.5453, 1.0))
		var life := fmod(_clock * (0.38 + 0.34 * h) + h * 9.0, 1.0)
		var x := (h * 2.0 - 1.0) * r * 1.15 + sin(_clock * 2.0 + float(p)) * r * 0.16
		draw_circle(c + Vector2(x, r * 0.8 - life * r * 2.7), 1.7 * (1.0 - life * 0.7), Color(GOLD_HOT if p % 3 == 0 else CRIMSON_HOT, sin(life * PI) * k))


## Draws one filled five-point star on any canvas item.
static func star(ci: CanvasItem, c: Vector2, r: float, col: Color) -> void:
	if r < 0.4 or col.a <= 0.0:
		return
	var pts := PackedVector2Array()
	for i in 10:
		var a := -PI * 0.5 + PI * 0.2 * float(i)
		var rr := r if i % 2 == 0 else r * 0.46
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	ci.draw_colored_polygon(pts, col)
	pts.append(pts[0])
	ci.draw_polyline(pts, col, 1.0, true)
