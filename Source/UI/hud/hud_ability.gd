extends Control
## The lower edge of a fighter's plate. Only charge gains ease in. Spending,
## corrections and active durations always use the simulation's current ticks.

const C = preload("res://Scripts/sim/sim_const.gd")
const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const ACCENTS := {
	"kyle": Color("ffd961"), "kaden": Color("69ddff"), "noel": Color("e1e3ea"),
	"gavin": Color("51ffad"), "isaiah": Color("ff784d"), "logan": Color("daa6ff"),
}

var button := ""
var _id := ""
var _title := ""
var _accent := T.PAPER
var _meter := 0
var _shown := 0.0
var _left := 0
var _duration := 0
var _pulse := 0.0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(334, 30)


func setup(id: String, title: String) -> void:
	_id = id
	_accent = ACCENTS.get(id, T.PAPER)
	_title = title.to_upper()


func set_state(meter: int, ticks: int, age: int) -> void:
	if _meter == meter and _left == ticks and _duration == ticks + age:
		return
	_left = ticks
	_duration = ticks + age
	_meter = clampi(meter, 0, C.ULT_MAX)
	var target := float(_meter) / C.ULT_MAX
	if _left > 0 or _meter == C.ULT_MAX or target < _shown:
		_shown = target
	queue_redraw()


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
	_strip(-3, 334, 30, Color(T.INK, 0.92))
	_strip(-3, 38, 30, tint if full or active else Color(_accent, 0.14))
	_icon(T.INK if full or active else _accent)
	var label := "ULT %d%%" % floori(100.0 * _meter / C.ULT_MAX)
	if active:
		# Round up to a tenth. The final tick should never read 0.0s.
		label = "%.1fs" % (ceilf(float(_left) * 10.0 / float(C.TICK_RATE)) * 0.1)
	elif full:
		label = "READY"
	Kit.text_c(self, f, Vector2(73, 15), label, 21 if active or full else 19, tint if active or full else T.PAPER)

	if full:
		_ready_banner(f, tint)
		return
	var fill := float(_left) / float(_duration) if active else _shown
	const LEFT := 113.0
	const WIDTH := 214.0
	var h := 23.0 if active else 12.0
	_strip(LEFT, WIDTH, h, Color(T.PAPER, 0.17))
	if fill > 0.0:
		var w := maxf(1.0, WIDTH * fill)
		_strip(LEFT, w, h, _accent.darkened(0.52) if active else _accent)
		_strip(LEFT + w - 1.0, 1.8, h, Color.WHITE)
	if active:
		var px := Kit.fit_px(f, _title, 19, 202)
		var at := Vector2(220.0 - f.get_string_size(_title, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x * 0.5, 15.0 + (f.get_ascent(px) - f.get_descent(px)) * 0.5)
		draw_string_outline(f, at, _title, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 4, Color(T.INK, 0.75))
		draw_string(f, at, _title, HORIZONTAL_ALIGNMENT_LEFT, -1, px, T.PAPER)
	else:
		for i in range(1, 4):
			_strip(LEFT + WIDTH * float(i) * 0.25, 2, h, Color(T.INK, 0.72))


func _ready_banner(f: Font, tint: Color) -> void:
	_strip(111, 218, 26, tint)
	if _pulse > 0.0:
		var x := 113.0 + 193.0 * _pulse
		var glint := Color(Color.WHITE, 0.36 * sin(_pulse * PI))
		_strip(x, 13, 26, glint)
		_strip(x + 16, 4, 26, glint)
	var space := 0.0
	if not button.is_empty():
		var px := Kit.fit_px(f, button, 17, 76)
		space = maxf(24.0, f.get_string_size(button, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + 12.0)
		_strip(115, space, 20, T.INK)
		Kit.text_c(self, f, Vector2(115.0 + space * 0.5, 15), button, px, T.PAPER)
	Kit.text_c(self, f, Vector2(220.0 + space * 0.5, 15), _title, Kit.fit_px(f, _title, 19, 198.0 - space), T.INK)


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
		_: # Noel's clenched fist.
			for i in 4:
				draw_rect(Rect2(-9 + 5 * i, -10 + absi(i - 1), 3.5, 9), ink)
			draw_colored_polygon(PackedVector2Array([Vector2(-11, -3), Vector2(-6, 0), Vector2(10, 0), Vector2(6, 6), Vector2(6, 10), Vector2(-6, 10), Vector2(-6, 6), Vector2(-11, 2)]), ink)
	draw_set_transform(Vector2.ZERO)
