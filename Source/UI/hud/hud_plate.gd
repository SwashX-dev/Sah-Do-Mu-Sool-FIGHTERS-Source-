extends Control
## One player's plate, including the equipment patch and ultimate ribbon.

const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const Rarity = preload("res://UI/widgets/rarity.gd")
const Ability = preload("res://UI/hud/hud_ability.gd")

const SIZE := Vector2(352, 146)
const SLANT := 16.0

var ability := Ability.new()
var input_slot := -1
var weapon_key := ""
var can_pick_up := false
var equipped := false
var marked := false
var speed_pct := 100
var player_name := ""
var char_id := ""
var rarity := "standard"
var color := T.RED
var start_stocks := 3
var last_stock := false

var _damage := 0
var _shown := 0.0
var _stocks := 3
var _stamina := 1.0
var _trail := 1.0
var _cd := PackedFloat32Array([0, 0, 0, 0])
var _flash := PackedFloat32Array([0, 0, 0, 0])
var _shake := 0.0
var _drop := 0.0
var _clock := 0.0
var _seed := 0.0
var _weapon_label := ""


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = SIZE
	size = SIZE
	add_child(ability)
	ability.position = Vector2(0, 116)


func setup(p: Dictionary, col: Color, stocks: int) -> void:
	player_name = str(p.get("name", ""))
	char_id = str(p.get("char", ""))
	rarity = str(p.get("rarity", "standard"))
	color = col
	start_stocks = stocks
	_stocks = stocks
	var data := Kit.character(char_id) if Kit.content() != null else {}
	ability.setup(char_id, str(data.get("ultimate", "Ultimate")))
	_weapon_label = str(data.get("weapon", "Staff")).to_upper().trim_prefix("TRADITIONAL ").trim_prefix("BASIC ")
	_weapon_label = _weapon_label.replace("EXTENDED BAMBOO", "LONG").replace("DUAL SHORT", "DUAL")


## damage in tenths, stamina 0..1, cd = four values 0..1 (0 = ready)
func set_values(damage: int, stocks: int, stamina: float, cd: PackedFloat32Array) -> void:
	if damage > _damage:
		_shake = clampf(_shake + 0.35 + float(damage - _damage) / 160.0, 0.0, 1.6)
	_damage = damage
	if stocks < _stocks:
		_drop = 1.0
	_stocks = stocks
	last_stock = stocks == 1 and start_stocks > 1
	_stamina = clampf(stamina, 0.0, 1.0)
	for i in 4:
		if _cd[i] > 0.0 and cd[i] <= 0.0:
			_flash[i] = 1.0
		_cd[i] = cd[i]


static func damage_color(d: float) -> Color:
	var stops: Array = [[0.0, T.PAPER], [40.0, Color("f3cfa6")], [80.0, Color("ef8f5a")], [120.0, Color("e2432f")], [180.0, Color("c0121c")]]
	for i in range(1, stops.size()):
		if d <= float(stops[i][0]):
			return (stops[i - 1][1] as Color).lerp(stops[i][1], (d - float(stops[i - 1][0])) / (float(stops[i][0]) - float(stops[i - 1][0])))
	return stops[-1][1]


func _process(delta: float) -> void:
	_clock += delta
	var target := float(_damage) / 10.0
	_shown = target if absf(target - _shown) < 0.6 or target < _shown else lerpf(_shown, target, 1.0 - exp(-delta * 22.0))
	_shake = maxf(0.0, _shake - delta * 3.6)
	_drop = maxf(0.0, _drop - delta * 1.6)
	_trail = maxf(_stamina, _trail - delta * 0.6)
	for i in 4:
		_flash[i] = maxf(0.0, _flash[i] - delta * 2.4)
	_seed = randf()
	queue_redraw()


func _outlined(f: Font, at: Vector2, text: String, px: int, col: Color, w := 7) -> void:
	draw_string_outline(f, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, w, Color(T.INK, 0.92))
	draw_string(f, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)


func _draw() -> void:
	var out := _stocks <= 0
	modulate.a = 0.45 if out else 1.0
	# Ink strip with a slanted end. Low, so it stays under the action.
	var strip := PackedVector2Array([Vector2(56, 34), Vector2(SIZE.x, 34), Vector2(SIZE.x - SLANT, 100), Vector2(56, 100)])
	draw_colored_polygon(strip, Color(T.INK, 0.72))
	draw_line(Vector2(56, 100), Vector2(SIZE.x - SLANT, 100), color, 4.0)
	T.draw_stitch(self, Vector2(112, 39), Vector2(SIZE.x - 6, 39), Color(T.PAPER, 0.28), 1.5, 7.0, 5.0)
	# Portrait patch.
	var a := PackedVector2Array([Vector2(SLANT, 6), Vector2(104 + SLANT * 0.5, 6), Vector2(104 - SLANT * 0.5, 106), Vector2(0, 106)])
	draw_colored_polygon(a, Color("1c1418"))
	draw_colored_polygon(a, Color(color, 0.35))
	var tex := T.portrait(char_id, "icon")
	if tex == null:
		tex = T.portrait(char_id, "bust")
	if tex != null:
		var uv := PackedVector2Array()
		for p: Vector2 in a:
			uv.append(Vector2(p.x / 108.0, (p.y - 4.0) / 106.0))
		draw_polygon(a, PackedColorArray([Color.WHITE]), uv, tex)
	else:
		Kit.bust_figure(self, Rect2(14, 8, 80, 97), T.PAPER_MUTE)
	var ring := a.duplicate()
	ring.append(a[0])
	draw_polyline(ring, Rarity.color(rarity, _clock), 4.0, true)
	if rarity != "standard":
		var d := Vector2(104 + SLANT * 0.5, 6)
		var s := 9.0
		draw_colored_polygon(PackedVector2Array([d + Vector2(0, -s), d + Vector2(s, 0), d + Vector2(0, s), d + Vector2(-s, 0)]), Rarity.color(rarity, _clock))
		draw_polyline(PackedVector2Array([d + Vector2(0, -s), d + Vector2(s, 0), d + Vector2(0, s), d + Vector2(-s, 0), d + Vector2(0, -s)]), T.INK, 2.0, true)
	# Give long names priority over the equipment caption. Keep the weapon itself visible.
	var nf := T.font(&"strong")
	var name_w := 214.0
	if can_pick_up and not weapon_key.is_empty():
		_pickup_patch()
	elif equipped:
		var short_name := nf.get_string_size(player_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x <= 108.0
		_weapon_patch(short_name)
		name_w = 108.0 if short_name else 188.0
	var npx := Kit.fit_px(nf, player_name, 22, name_w)
	_outlined(nf, Vector2(122, 27), player_name, npx, T.PAPER, 6)
	if marked:
		_mark_patch()
	if speed_pct < 100:
		# The simulation resolves immunity and overlapping slowdown effects.
		draw_colored_polygon(PackedVector2Array([Vector2(7, 81), Vector2(97, 81), Vector2(94, 104), Vector2(3, 104)]), Color(T.INK, 0.91))
		Kit.text_c(self, T.font(&"display"), Vector2(50, 92), "SLOW %d%%" % (100 - speed_pct), 18, T.PAPER)
	# Percent.
	var num := T.font(&"display")
	var whole := str(floori(_shown))
	var col := damage_color(_shown)
	var j := Vector2.ZERO
	if _shake > 0.0 and not Kit.reduced_motion():
		j = Vector2(sin(_clock * 91.0 + _seed), cos(_clock * 77.0)) * _shake * 7.0
	var px := 66 + roundi(minf(_shake, 1.0) * 10.0)
	var base := Vector2(120, 92) + j
	_outlined(num, base, whole, px, col.lerp(Color.WHITE, minf(_shake, 0.6)), 12)
	var ww := num.get_string_size(whole, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	_outlined(num, base + Vector2(ww + 4, 0), "%", 32, col, 9)
	# Stocks: lengths of belt. The lost one falls away.
	var sx := SIZE.x - 34.0
	if start_stocks > 5:
		_outlined(num, Vector2(sx - 40, 66), "x%d" % _stocks, 30, T.PAPER, 6)
	else:
		for i in start_stocks:
			var c := Vector2(sx - float(start_stocks - 1 - i) * 22.0, 57)
			if i < _stocks:
				var hot := last_stock and fmod(_clock, 0.9) < 0.45
				_stock(c, T.PAPER if hot else color.lightened(0.12), 1.0)
			elif i == _stocks and _drop > 0.0:
				_stock(c + Vector2(0, (1.0 - _drop) * 26.0), Color(T.PAPER, _drop), 1.0 + (1.0 - _drop) * 0.6)
			else:
				_stock(c, Color(T.PAPER, 0.16), 1.0)
	# Special cooldowns: neutral, side, up, down.
	for i in 4:
		var c := Vector2(SIZE.x - 34.0 - float(3 - i) * 22.0 - 4.0, 81)
		var ready_now := _cd[i] <= 0.0
		draw_circle(c, 8.0, Color(T.PAPER, 0.16), true, -1.0, true)
		if ready_now:
			draw_circle(c, 8.0, T.PAPER.lerp(Color.WHITE, _flash[i]), true, -1.0, true)
			if _flash[i] > 0.0:
				draw_arc(c, 8.0 + (1.0 - _flash[i]) * 10.0, 0, TAU, 20, Color(T.PAPER, _flash[i]), 2.0, true)
		else:
			draw_arc(c, 6.5, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - _cd[i]), 20, T.PAPER_DIM, 3.0, true)
		var ic := T.INK if ready_now else T.PAPER_MUTE
		var dir: Vector2 = [Vector2.ZERO, Vector2.RIGHT, Vector2.UP, Vector2.DOWN][i]
		if dir == Vector2.ZERO:
			draw_circle(c, 2.6, ic, true, -1.0, true)
		else:
			var o := dir.orthogonal()
			draw_colored_polygon(PackedVector2Array([c + dir * 5.0, c - dir * 2.6 + o * 4.2, c - dir * 2.6 - o * 4.2]), ic)
	# Stamina along the lower edge.
	var bar := Rect2(114, 106, SIZE.x - 114 - SLANT - 2, 6)
	draw_rect(bar.grow(1.5), Color(T.INK, 0.8))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * _trail, bar.size.y)), Color(T.RED_HOT, 0.8))
	var low := _stamina < 0.2 and fmod(_clock, 0.4) < 0.2
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * _stamina, bar.size.y)), T.RED_HOT if low else T.PAPER_DIM)


func _weapon_patch(caption: bool) -> void:
	var left := 239.0 if caption else 320.0
	draw_colored_polygon(PackedVector2Array([Vector2(left, 5), Vector2(359, 5), Vector2(353, 31), Vector2(left - 6, 31)]), Color(T.INK, 0.9))
	var c := Vector2(left + 14, 18)
	if char_id == "kaden":
		for side: float in [-1.0, 1.0]:
			var d := Vector2(side, -1.0)
			var h := d.orthogonal()
			draw_line(c - d * 9, c + d * 8, T.PAPER, 2.6, true)
			draw_line(c - d * 5 - h * 3, c - d * 5 + h * 3, T.PAPER, 2.0, true)
	else:
		var d := Vector2(1, -0.72)
		var reach := 12.0 if char_id == "kyle" else 10.0
		draw_line(c - d * reach, c + d * reach, T.PAPER, 3.6, true)
		for offset: int in [-6, 6]:
			var p := c + d * offset
			draw_line(p - d.orthogonal() * 1.5, p + d.orthogonal() * 1.5, T.INK, 1.7, true)
	if caption:
		var f := T.font(&"display")
		Kit.text_c(self, f, c + Vector2(55, 0), _weapon_label, Kit.fit_px(f, _weapon_label, 18, 82), T.PAPER)


func _pickup_patch() -> void:
	var f := T.font(&"display")
	var px := Kit.fit_px(f, weapon_key, 18, 74)
	var key_w := maxf(24, f.get_string_size(weapon_key, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + 10)
	var left := 282.0 - key_w
	var above := T.font(&"strong").get_string_size(player_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x > left - 133.0
	if above:
		draw_set_transform(Vector2(0, -28))
	draw_colored_polygon(PackedVector2Array([Vector2(left, 5), Vector2(359, 5), Vector2(353, 31), Vector2(left - 6, 31)]), Color("60fdd1"))
	draw_rect(Rect2(left + 1, 8, key_w, 20), T.INK)
	Kit.text_c(self, f, Vector2(left + 1 + key_w * 0.5, 18), weapon_key, px, T.PAPER)
	Kit.text_c(self, f, Vector2(318, 18), "PICK UP", 19, T.INK)
	draw_set_transform(Vector2.ZERO)


func _mark_patch() -> void:
	# Match the leather and gold book above the fighter.
	draw_rect(Rect2(1, 12, 27, 32), T.INK)
	draw_rect(Rect2(3, 14, 23, 28), T.GOLD)
	draw_rect(Rect2(5, 16, 19, 21), Color("642322"))
	draw_rect(Rect2(6, 38, 20, 2), T.PAPER)
	draw_rect(Rect2(13, 19, 3, 15), T.PAPER)
	draw_rect(Rect2(9, 23, 11, 3), T.PAPER)


## One stock: a short slanted length of belt with a stitch down the middle.
func _stock(c: Vector2, col: Color, s: float) -> void:
	draw_colored_polygon(PackedVector2Array([c + Vector2(-4, -9) * s, c + Vector2(10, -9) * s, c + Vector2(6, 9) * s, c + Vector2(-8, 9) * s]), col)
	if col.a > 0.5:
		draw_line(c + Vector2(2.4, -6) * s, c + Vector2(-0.4, 6) * s, Color(T.INK, 0.45), 2.0)
