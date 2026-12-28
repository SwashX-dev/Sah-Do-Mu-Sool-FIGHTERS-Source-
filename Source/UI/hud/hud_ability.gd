extends Control
## The lower edge of a fighter's plate. Only charge gains ease in. Spending,
## corrections and active durations always use the simulation's current ticks.

const C = preload("res://Scripts/sim/sim_const.gd")
const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const ACCENTS := {
	"kyle": Color("ffd961"), "kaden": Color("69ddff"), "noel": Color("e1e3ea"),
	"gavin": Color("51ffad"), "isaiah": Color("ff784d"), "logan": Color("daa6ff"),
	"nolan": Color("ef9bff"), "mason": Color("ffe0a1"),
	"owen": Color("ffad68"), "jonathan": Color("a4dfff"),
	"jovanni": Color("80cbff"), "natalie": Color("d7abff"), "annemarie": Color("81edfc"),
	"younggeorge": Color("ff996c"), "mastergeorge": Color("ff5466"),
}

const PHASES := {
	"jovanni": ["FLASHSTEP", "DASH", "GATHER", "SPINNING CUT", "RECOVER"],
	"natalie": ["COUNTER", "SWEEP", "HIGH HONOR", "RADIAL STRIKE", "GUARD"],
	"annemarie": ["OPEN FANS", "TWIN TEMPEST", "VORTEX", "BURST", "RECOVER"],
	"younggeorge": ["RISING MASTER", "PALMS", "KICKS", "CANE STRIKE", "RECOVER"],
	"mastergeorge": ["PLANT CANE", "FORMATION", "SHOCKWAVE", "SHOCKWAVE", "RECOVER"],
}

var button := ""
var compact := false
var enabled := true
var _id := ""
var _title := ""
var _accent := T.PAPER
var _meter := 0
var _shown := 0.0
var _left := 0
var _duration := 0
var _pulse := 0.0
var _stage := 0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(334, 30)


func setup(id: String, title: String) -> void:
	_id = id
	_accent = ACCENTS.get(id, T.PAPER)
	_title = title.to_upper()


func set_state(meter: int, ticks: int, age: int, stage := 0) -> void:
	meter = clampi(meter, 0, C.ULT_MAX) if enabled else 0
	ticks = maxi(0, ticks) if enabled else 0
	age = maxi(0, age)
	if _meter == meter and _left == ticks and _duration == ticks + age and _stage == stage:
		return
	_stage = stage
	_left = ticks
	_duration = ticks + age
	_meter = clampi(meter, 0, C.ULT_MAX)
	var target := float(_meter) / C.ULT_MAX
	if _left > 0 or _meter == C.ULT_MAX or target < _shown:
		_shown = target
	queue_redraw()


func active_title() -> String:
	if _id == "natalie" and _stage == 0 and _left > 0:
		return "GUARD"
	if PHASES.has(_id) and _stage >= 1 and _stage <= 5:
		return PHASES[_id][_stage - 1]
	if _id == "owen":
		return {1: "SET", 2: "TACKLE", 3: "THROW", 4: "FOOTBALL", 5: "TOUCHDOWN"}.get(_stage, _title)
	if _id == "jonathan":
		return {1: "JUDGMENT AXE", 2: "TRACKING", 3: "AIM", 4: "LOCKED", 5: "IMPACT"}.get(_stage, _title)
	return _title.trim_prefix("THE ") if compact else _title


func _process(delta: float) -> void:
	var target := float(_meter) / C.ULT_MAX
	if _shown != target:
		_shown = target if T.reduced_motion() else move_toward(_shown, target, delta * 2.8)
		queue_redraw()
	if _meter == C.ULT_MAX and _left == 0:
		_pulse = 0.0 if T.reduced_motion() or T.setting("reduce_flashing", false) else fmod(_pulse + delta * 0.7, 1.0)
		queue_redraw()
	else:
		_pulse = 0.0


func _strip(x: float, w: float, h: float, col: Color) -> void:
	var y := (size.y - h) * 0.5
	var lean := h * 0.1
	draw_colored_polygon(PackedVector2Array([
		Vector2(x + lean, y), Vector2(x + w + lean, y),
		Vector2(x + w - lean, y + h), Vector2(x - lean, y + h)
	]), col)


func _draw() -> void:
	var active := _left > 0
	var full := not active and _meter == C.ULT_MAX
	var f := T.font(&"display")
	var tint := _accent.lerp(Color.WHITE, 0.16 * (1.0 - cos(_pulse * TAU)))
	_strip(0, size.x - 3, 30, Color(T.INK, 0.92))
	if not enabled:
		Kit.text_c(self, f, size * 0.5, "ULTIMATES OFF", 20, T.PAPER_MUTE)
		return
	_strip(-3, 38, 30, tint if full or active else Color(_accent, 0.14))
	_icon(T.INK if full or active else _accent)
	var label := "ULT %d%%" % floori(100.0 * _meter / C.ULT_MAX)
	if active:
		# Round up to a tenth. The final tick should never read 0.0s.
		label = "%.1fs" % (ceilf(float(_left) * 10.0 / float(C.TICK_RATE)) * 0.1)
	elif full:
		label = "READY"
	var left := 100.0 if compact else 113.0
	Kit.text_c(self, f, Vector2((34.0 + left) * 0.5, 15), label, 21 if active or full else 19, tint if active or full else T.PAPER)

	if full:
		_ready_banner(f, tint)
		return
	var fill := clampf(float(_left) / maxi(_duration, 1), 0.0, 1.0) if active else _shown
	var width := size.x - left - 7.0
	var h := 23.0 if active else 12.0
	_strip(left, width, h, Color(T.PAPER, 0.17))
	if fill > 0.0:
		var w := maxf(1.0, width * fill)
		_strip(left, w, h, _accent.darkened(0.52) if active else _accent)
		_strip(left + w - 1.0, 1.8, h, Color.WHITE)
	if active:
		var caption := active_title()
		var px := Kit.fit_px(f, caption, 20, width - 10)
		var at := Vector2(left + width * 0.5 - f.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x * 0.5, 15.0 + (f.get_ascent(px) - f.get_descent(px)) * 0.5)
		draw_string_outline(f, at, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 4, Color(T.INK, 0.75))
		draw_string(f, at, caption, HORIZONTAL_ALIGNMENT_LEFT, -1, px, T.PAPER)
	else:
		for i in range(1, 4):
			_strip(left + width * float(i) * 0.25, 2, h, Color(T.INK, 0.72))


func _ready_banner(f: Font, tint: Color) -> void:
	var left := 100.0 if compact else 111.0
	var width := size.x - left - 5.0
	_strip(left, width, 26, tint)
	if _pulse > 0.0:
		var x := left + 2.0 + (width - 28.0) * _pulse
		var glint := Color(Color.WHITE, 0.36 * sin(_pulse * PI))
		_strip(x, 13, 26, glint)
		_strip(x + 16, 4, 26, glint)
	var space := 0.0
	if not button.is_empty():
		var px := Kit.fit_px(f, button, 17, 54 if compact else 76)
		space = maxf(24.0, f.get_string_size(button, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + 12.0)
		_strip(left + 4, space, 20, T.INK)
		Kit.text_c(self, f, Vector2(left + 4.0 + space * 0.5, 15), button, px, T.PAPER)
	var title := _title.trim_prefix("THE ") if compact else _title
	Kit.text_c(self, f, Vector2(left + (width + space) * 0.5, 15), title, Kit.fit_px(f, title, 20, width - 12.0 - space), T.INK)


## Single-colour seals stay distinct when the badge reverses to ink at full charge.
func _icon(ink: Color) -> void:
	draw_set_transform(Vector2(16, 15))
	match _id:
		"kyle": # A radiant cross inside a spinning halo.
			draw_arc(Vector2.ZERO, 10.5, -2.0, 0.7, 16, ink, 2.4, true)
			draw_arc(Vector2.ZERO, 10.5, PI - 2.0, PI + 0.7, 16, ink, 2.4, true)
			draw_rect(Rect2(-1.5, -7, 3, 15), ink)
			draw_rect(Rect2(-6, -3, 12, 3), ink)
		"kaden": # Skyfall and the two edges of its shockwave.
			draw_colored_polygon(PackedVector2Array([Vector2(-9, -4), Vector2(-3, -1), Vector2(0, -12), Vector2(3, -1), Vector2(9, -4), Vector2(0, 9)]), ink)
			draw_line(Vector2(-13, 6), Vector2(-3, 10), ink, 2.5, true)
			draw_line(Vector2(13, 6), Vector2(3, 10), ink, 2.5, true)
		"gavin": # Wireframe cube with displaced pixels.
			draw_polyline(PackedVector2Array([Vector2(0, -11), Vector2(10, -6), Vector2(10, 5), Vector2(0, 11), Vector2(-10, 5), Vector2(-10, -6), Vector2(0, -11)]), ink, 2.2, true)
			draw_polyline(PackedVector2Array([Vector2(-10, -6), Vector2(0, 0), Vector2(10, -6)]), ink, 2.2, true)
			draw_line(Vector2.ZERO, Vector2(0, 10), ink, 2.2)
			draw_rect(Rect2(-14, -2, 7, 2), ink)
			draw_rect(Rect2(7, 2, 7, 2), ink)
		"isaiah": # Impact burst, streaking to the right.
			draw_colored_polygon(PackedVector2Array([Vector2(-14, 1), Vector2(-2, -2), Vector2(-6, -9), Vector2(2, -5), Vector2(5, -12), Vector2(7, -4), Vector2(14, -4), Vector2(9, 1), Vector2(13, 7), Vector2(6, 5), Vector2(5, 12), Vector2(1, 5), Vector2(-8, 9), Vector2(-2, 3)]), ink)
		"logan": # Silent conversation.
			draw_polyline(PackedVector2Array([Vector2(-11, -8), Vector2(11, -8), Vector2(11, 6), Vector2(0, 6), Vector2(-6, 11), Vector2(-6, 6), Vector2(-11, 6), Vector2(-11, -9)]), ink, 2.4, true)
			for x in [-6, 0, 6]:
				draw_circle(Vector2(x, -1), 1.7, ink, true, -1, true)
		"nolan": # Censored speech: symbols only.
			draw_polyline(PackedVector2Array([Vector2(-12, -9), Vector2(12, -9), Vector2(12, 5), Vector2(1, 5), Vector2(-5, 10), Vector2(-5, 5), Vector2(-12, 5), Vector2(-12, -9)]), ink, 2.0, true)
			for x in [-6, 5]:
				for a in 3:
					var d := Vector2.from_angle(a * PI / 3.0) * 3.5
					draw_line(Vector2(x, -2) - d, Vector2(x, -2) + d, ink, 1.5, true)
		"mason": # Rosary beads and a small crucifix.
			for i in 9:
				var a := -PI + float(i) * TAU / 10.0
				draw_circle(Vector2(cos(a) * 8.5, sin(a) * 7.0 - 3), 1.8, ink, true, -1, true)
			draw_line(Vector2(0, 3), Vector2(0, 12), ink, 2.3, true)
			draw_line(Vector2(-4, 7), Vector2(4, 7), ink, 2.3, true)
		"owen": # Football, with laces that also read at small sizes.
			draw_polyline(PackedVector2Array([Vector2(-13, 0), Vector2(-6, -8), Vector2(5, -8), Vector2(13, 0), Vector2(6, 8), Vector2(-5, 8), Vector2(-13, 0)]), ink, 2.1, true)
			draw_line(Vector2(-6, 0), Vector2(6, 0), ink, 1.8, true)
			for x in [-4, 0, 4]:
				draw_line(Vector2(x, -3), Vector2(x, 3), ink, 1.6, true)
		"jonathan": # A descending heel and landing target.
			draw_line(Vector2(0, -12), Vector2(0, 5), ink, 3.5, true)
			draw_polyline(PackedVector2Array([Vector2(-6, -1), Vector2(0, 6), Vector2(6, -1)]), ink, 3.0, true)
			draw_arc(Vector2(0, 4), 9, 0.2, PI - 0.2, 16, ink, 2, true)
		"jovanni": # A broken cut with three speed lines.
			draw_colored_polygon(PackedVector2Array([Vector2(-11, 11), Vector2(0, -2), Vector2(-4, -2), Vector2(13, -11), Vector2(3, 1), Vector2(8, 1)]), ink)
			for j in 3:
				draw_line(Vector2(-13, -8 + j * 5), Vector2(-4 - 3 * j, -8 + j * 5), ink, 1.8, true)
		"natalie": # Spearhead and broken guard circle.
			draw_arc(Vector2.ZERO, 10, -1.05, PI + 1.05, 26, ink, 2.0, true)
			draw_colored_polygon(PackedVector2Array([Vector2(0, -12), Vector2(4, -2), Vector2(0, 2), Vector2(-4, -2)]), ink)
			draw_line(Vector2.ZERO, Vector2(0, 8), ink, 2.4, true)
		"annemarie":
			for side: float in [-1, 1]:
				var pivot := Vector2(2.5 * side, 9)
				var start := -PI * 0.5 + side * 0.43
				draw_arc(pivot, 17, start - 0.48, start + 0.48, 12, ink, 3, true)
				for j in 3:
					draw_line(pivot, pivot + Vector2.from_angle(start + (j - 1) * 0.46) * 17, ink, 1.85, true)
		"younggeorge": # Rising double chevron.
			for y in [-3, 6]:
				draw_polyline(PackedVector2Array([Vector2(-11, y + 4), Vector2(0, y - 6), Vector2(11, y + 4)]), ink, 3.2, true)
		"mastergeorge": # Crook planted at the centre of a concentric wave.
			draw_arc(Vector2(-3, -7), 4, -PI, 0, 14, ink, 2.6, true)
			draw_line(Vector2(1, -7), Vector2(1, 8), ink, 2.6, true)
			draw_set_transform(Vector2(16, 22), 0, Vector2(1, 0.36))
			draw_arc(Vector2.ZERO, 12, -PI, PI, 24, ink, 4.5, true)
		_: # Noel's clenched fist.
			for i in 4:
				draw_rect(Rect2(-9 + 5 * i, -10 + absi(i - 1), 3.5, 9), ink)
			draw_colored_polygon(PackedVector2Array([Vector2(-11, -3), Vector2(-6, 0), Vector2(10, 0), Vector2(6, 6), Vector2(6, 10), Vector2(-6, 10), Vector2(-6, 6), Vector2(-11, 2)]), ink)
	draw_set_transform(Vector2.ZERO)
