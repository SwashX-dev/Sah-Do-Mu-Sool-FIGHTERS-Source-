extends Control
## The roulette: framed cards sewn to a belt pass a fixed centre marker. The result is known before it moves.
## The motion is one curve: a short acceleration, then a long ease into the exact stop position.

const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const Rarity = preload("res://UI/widgets/rarity.gd")
const Frame = preload("res://UI/widgets/rarity_frame.gd")

signal stopped()

const PITCH := 262.0
const CARD := Vector2(226, 292)
const ACCEL := 0.55
const EASE_TIME := 5.4
const POWER := 3.4

var strip: Array = []
var stop_index := 0
var spinning := false
var pos := 0.0 ## belt travel in px. A card sits on the marker when pos == index * PITCH

var _t := 0.0
var _land := 0.0
var _from := 0.0
var _card := -1
var _kick := 0.0
var _clock := 0.0
var _glow := 0.0
var _accent := T.RED_HOT
var _duration_scale := 1.0


func configure(crate: Dictionary) -> void:
	_accent = Color(str(crate.get("color", "#d01c26")))
	_duration_scale = clampf(float(crate.get("duration_scale", 1.0)), 0.5, 1.5)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true


## Cards that drift past while nobody opens a crate.
func show_idle(cards: Array) -> void:
	strip = cards
	spinning = false
	pos = 0.0
	_glow = 0.0


func spin(cards: Array, stop: int) -> void:
	strip = cards
	stop_index = stop
	_from = PITCH * 1.0
	# Stops a little off centre, then the marker pulls the card straight.
	_land = float(stop) * PITCH + randf_range(-0.3, 0.3) * CARD.x
	_t = 0.0
	_card = -1
	_glow = 0.0
	spinning = true
	pos = _from


func skip() -> void:
	if spinning:
		_t = ACCEL + EASE_TIME


static func curve(t: float) -> float:
	var r := 1.0 / (1.0 + POWER * ACCEL / (2.0 * EASE_TIME))
	var v := r * POWER / EASE_TIME
	if t <= ACCEL:
		return v * t * t / (2.0 * ACCEL)
	var u := clampf((t - ACCEL) / EASE_TIME, 0.0, 1.0)
	return v * ACCEL * 0.5 + r * (1.0 - pow(1.0 - u, POWER))


func _process(delta: float) -> void:
	_clock += delta
	_kick = maxf(0.0, _kick - delta * 7.0)
	if spinning:
		_t += delta / _duration_scale
		pos = lerpf(_from, _land, curve(_t))
		var now := floori(pos / PITCH + 0.5)
		if now != _card:
			if _card >= 0:
				Kit.ui_sound(&"reel_tick")
				_kick = 1.0
			_card = now
		if _t >= ACCEL + EASE_TIME:
			spinning = false
			Kit.ui_sound(&"reel_stop")
			var tw := create_tween()
			tw.tween_property(self, "pos", float(stop_index) * PITCH, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(self, "_glow", 1.0, 0.3)
			tw.tween_interval(0.25)
			tw.tween_callback(stopped.emit)
	elif _glow <= 0.0 and not strip.is_empty() and not Kit.reduced_motion():
		pos += delta * 34.0
	if is_visible_in_tree():
		queue_redraw()


func _draw() -> void:
	var c := size * 0.5
	draw_rect(Rect2(0, c.y - 172, size.x, 344), Color("100b0f"))
	for y: float in [c.y - 172, c.y + 172]:
		draw_line(Vector2(0, y), Vector2(size.x, y), Color(T.PAPER, 0.35), 2.0)
		var o := 9.0 if y < c.y else -9.0
		T.draw_stitch(self, Vector2(-fmod(pos, 15.0), y + o), Vector2(size.x, y + o), Color(T.PAPER, 0.3))
	if strip.is_empty():
		return
	var half := ceili(size.x * 0.5 / PITCH) + 1
	var mid := roundi(pos / PITCH)
	for i in range(mid - half, mid + half + 1):
		if spinning or _glow > 0.0:
			if i < 0 or i >= strip.size():
				continue
		var x := c.x + float(i) * PITCH - pos
		_draw_card(strip[posmod(i, strip.size())], Vector2(x, c.y), clampf(1.0 - absf(x - c.x) / (size.x * 0.56), 0.0, 1.0), i == stop_index and _glow > 0.0)
	# Marker: two belt points that pinch the centre card.
	var k := _kick * 6.0
	for s: float in [-1.0, 1.0]:
		var y := c.y + s * 172.0
		var tip := y - s * (34.0 - k)
		draw_colored_polygon(PackedVector2Array([Vector2(c.x - 26, y + s * 6), Vector2(c.x + 26, y + s * 6), Vector2(c.x, tip)]), _accent)
		draw_polyline(PackedVector2Array([Vector2(c.x - 26, y + s * 6), Vector2(c.x, tip), Vector2(c.x + 26, y + s * 6)]), T.PAPER, 2.5, true)


func _draw_card(card: Dictionary, at: Vector2, light: float, chosen: bool) -> void:
	var id := str(card.get("char", ""))
	var rar := str(card.get("rarity", "standard"))
	var s := 0.9 + 0.12 * light + (0.06 * _glow if chosen else 0.0)
	draw_set_transform(at, 0.0, Vector2(s, s))
	var r := Rect2(-CARD * 0.5, CARD)
	var col := Rarity.color(rar, _clock)
	if chosen:
		for g in 5:
			draw_rect(r.grow(6.0 + 9.0 * float(g)), Color(col, 0.10 * _glow))
	draw_card(self, r, id, rar, _clock)
	draw_rect(r.grow(8.0), Color(T.INK, 0.72 * (1.0 - light)))
	draw_set_transform(Vector2.ZERO)


## One framed character card. Also used by the collection.
static func draw_card(ci: CanvasItem, r: Rect2, id: String, rar: String, clock: float, owned := true) -> void:
	var col := Rarity.color(rar, clock)
	ci.draw_rect(r, Color("1a1317"))
	ci.draw_polygon(PackedVector2Array([Vector2(r.position.x, r.get_center().y), Vector2(r.end.x, r.get_center().y), r.end, Vector2(r.position.x, r.end.y)]),
		PackedColorArray([Color(col, 0.0), Color(col, 0.0), Color(col, 0.42 if owned else 0.12), Color(col, 0.42 if owned else 0.12)]))
	var big := r.size.y > 200.0
	var foot := 56.0 if big else 0.0
	var art := Rect2(r.position, Vector2(r.size.x, r.size.y - foot))
	var tex := T.portrait(id, "bust")
	if tex != null:
		var ts := tex.get_size()
		var k := maxf(art.size.x / ts.x, art.size.y / ts.y)
		var src := art.size / k
		ci.draw_texture_rect_region(tex, art, Rect2(Vector2((ts.x - src.x) * 0.5, 0.0), src), Color.WHITE if owned else Color(0.2, 0.17, 0.19))
	else:
		Kit.bust_figure(ci, art, T.PAPER_MUTE if owned else Color("30262c"))
	if big:
		var f := T.font(&"display")
		ci.draw_rect(Rect2(r.position.x, r.end.y - foot, r.size.x, foot), Color(T.INK, 0.9))
		var text := Kit.char_name(id)
		Kit.text_c(ci, f, Vector2(r.get_center().x, r.end.y - foot * 0.5), text, Kit.fit_px(f, text, 34, r.size.x - 20.0), T.PAPER)
	if owned:
		Frame.draw_frame(ci, r, rar, 5.0 if big else 3.5, clock)
	else:
		Frame._dashed(ci, r.grow(-2.0), Color(col, 0.4), 2.0, 9.0, 7.0)
		Kit.lock_icon(ci, art.get_center(), 22.0, T.PAPER_MUTE)
