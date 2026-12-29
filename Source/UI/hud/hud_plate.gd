extends Control
## One player's plate, including the equipment patch and ultimate ribbon.

const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const Rarity = preload("res://UI/widgets/rarity.gd")
const Ability = preload("res://UI/hud/hud_ability.gd")
const Banner = preload("res://UI/hud/player_banner.gd")
const Badge = preload("res://Scripts/meta/shop_badge.gd")
const C = preload("res://Scripts/sim/sim_const.gd")

const SIZE := Vector2(352, 178)
const COMPACT_SIZE := Vector2(292, 174)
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
var ultimate_id := ""
var wind := false
var counter_ready := false
var proficient := false
var _gear: Dictionary = {}
var rarity := "standard"
var color := T.RED
var start_stocks := 3
var last_stock := false
var slot := 0
var team := 0
var compact := false
var weapons_enabled := true
var attack_slow := false
var protected := false
var durability_ticks := 0
var durability_max := 0
var _durability := 0.0
var _durability_shown := 0.0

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
var _weapon_kind := ""
var _banner: Dictionary = {}


var _student: Texture2D


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = SIZE
	size = SIZE
	add_child(ability)
	ability.position = Vector2(0, 116)


func setup(p: Dictionary, col: Color, stocks: int, player_slot := 0, rules: Dictionary = {}, kit: Dictionary = {}) -> void:
	player_name = str(p.get("name", ""))
	char_id = str(p.get("char", ""))
	rarity = str(p.get("rarity", "standard"))
	color = col
	start_stocks = stocks
	_stocks = stocks
	slot = player_slot
	team = maxi(0, int(p.get("team", 0)))
	weapons_enabled = bool(rules.get("weapons", true))
	ability.enabled = bool(rules.get("ultimates", true))
	var data := Kit.character(char_id) if Kit.content() != null else {}
	var custom: Dictionary = p.get("custom", {}) if p.get("custom") is Dictionary else {}
	if custom.is_empty() and kit.get("custom") is Dictionary:
		custom = kit.custom
	_student = preload("res://Scripts/match/custom_portrait.gd").texture(custom)
	ultimate_id = str(kit.get("ultimate_id", custom.get("ultimate", kit.get("id", char_id))))
	var signature := Kit.character(ultimate_id) if Kit.content() != null else {}
	ability.setup(ultimate_id, str(signature.get("ultimate", "Ultimate")))
	if not custom.is_empty():
		player_name = str(custom.get("name", player_name))
		rarity = "standard"
	var weapon: Dictionary = kit.get("weapon", {})
	proficient = bool(weapon.get("proficient", false))
	_weapon_label = str(weapon.get("name", data.get("weapon", "Staff"))).to_upper().trim_prefix("TRADITIONAL ").trim_prefix("BASIC ")
	_weapon_label = _weapon_label.replace("EXTENDED BAMBOO", "LONG").replace("DUAL SHORT", "DUAL")
	var worn: Variant = kit.get("gear", p.get("gear", {}))
	var gear: Dictionary = worn if worn is Dictionary else {}
	_gear = gear.duplicate(true)
	_banner = Banner.item_for(gear)
	_weapon_kind = str(weapon.get("kind", "dual_swords" if char_id == "kaden" else "staff"))
	var weapon_names := {"wood_staff": "WOOD STAFF", "batons": "BATONS", "reinforced": "REINFORCED",
		"practice_sword": "PRACTICE SWORD", "steel_sword": "STEEL SWORD", "spear": "SPEAR", "fans": "FANS",
		"training_cane": "TRAINING CANE", "cane": "CANE", "short_bow": "SHORT BOW", "longbow": "LONGBOW"}
	_weapon_label = weapon_names.get(str(weapon.get("id", gear.get("weapon", ""))), _weapon_label)
	if player_name.strip_edges().is_empty():
		player_name = str(data.get("name", char_id.capitalize()))
	set_compact(compact)


func set_compact(value: bool) -> void:
	compact = value
	custom_minimum_size = COMPACT_SIZE if compact else SIZE
	size = custom_minimum_size
	ability.compact = compact
	ability.position = Vector2(3, 140) if compact else Vector2(0, 116)
	ability.size.x = COMPACT_SIZE.x - 6 if compact else 334
	queue_redraw()
	ability.queue_redraw()


func set_weapon_state(armed: bool, ticks: int, full: int) -> void:
	var was_equipped := equipped
	equipped = armed and weapons_enabled
	durability_max = maxi(0, full) if equipped else 0
	durability_ticks = clampi(ticks, 0, durability_max)
	_durability = float(durability_ticks) / durability_max if durability_max > 0 else 0.0
	# Replacements, rollback corrections and unequipping must not retain a stale bar.
	if not was_equipped or not equipped or _durability > _durability_shown or absf(_durability - _durability_shown) > 0.1:
		_durability_shown = _durability


func durability_warning() -> int:
	if not equipped or durability_max <= 0:
		return 0
	return 2 if _durability < 0.1 else (1 if _durability < 0.2 else 0)


func team_color() -> Color:
	return T.player_color(team - 1) if team > 0 else color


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
	_durability_shown = lerpf(_durability_shown, _durability, 1.0 - exp(-delta * 24.0))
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
	if compact:
		_draw_compact()
		return
	# Ink strip with a slanted end. Low, so it stays under the action.
	var strip := PackedVector2Array([Vector2(56, 34), Vector2(SIZE.x, 34), Vector2(SIZE.x - SLANT, 100), Vector2(56, 100)])
	draw_colored_polygon(strip, Color(T.INK, 0.72))
	draw_line(Vector2(56, 100), Vector2(SIZE.x - SLANT, 100), color, 4.0)
	T.draw_stitch(self, Vector2(112, 39), Vector2(SIZE.x - 6, 39), Color(T.PAPER, 0.28), 1.5, 7.0, 5.0)
	# Portrait patch.
	var a := PackedVector2Array([Vector2(SLANT, 6), Vector2(104 + SLANT * 0.5, 6), Vector2(104 - SLANT * 0.5, 106), Vector2(0, 106)])
	draw_colored_polygon(a, Color("1c1418"))
	draw_colored_polygon(a, Color(color, 0.35))
	var tex := _student if _student != null else T.portrait(char_id, "icon")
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
	Badge.draw(self, Rect2(10, 7, 92, 98), _gear, T.font(&"display"))
	if rarity != "standard":
		var d := Vector2(104 + SLANT * 0.5, 6)
		var s := 9.0
		draw_colored_polygon(PackedVector2Array([d + Vector2(0, -s), d + Vector2(s, 0), d + Vector2(0, s), d + Vector2(-s, 0)]), Rarity.color(rarity, _clock))
		draw_polyline(PackedVector2Array([d + Vector2(0, -s), d + Vector2(s, 0), d + Vector2(0, s), d + Vector2(-s, 0), d + Vector2(0, -s)]), T.INK, 2.0, true)
	# Give long names priority over the equipment caption. Keep the weapon itself visible.
	var nf := T.font(&"strong")
	var name_w := 214.0
	var title := "P%d %s" % [slot + 1, player_name]
	if can_pick_up and not weapon_key.is_empty():
		_pickup_patch()
	elif equipped:
		var short_name := nf.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x <= 108.0
		_weapon_patch(short_name)
		name_w = 108.0 if short_name else 188.0
	title = _fit_title(nf, title, 20, name_w)
	var npx := maxi(20, Kit.fit_px(nf, title, 22, name_w))
	# Player colours fade on bright stages, so the name gets its own dark strip.
	var title_w := nf.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, npx).x
	if _banner.is_empty():
		draw_colored_polygon(PackedVector2Array([Vector2(112, 5), Vector2(134 + title_w, 5), Vector2(130 + title_w, 34), Vector2(108, 34)]), Color(T.INK, 0.72))
	else:
		Banner.draw(self, Rect2(112, 4, title_w + 19, 31), _banner)
	_outlined(nf, Vector2(122, 27), title, npx, color.lightened(0.3) if _banner.is_empty() else T.PAPER, 6)
	if team > 0:
		_tag(Rect2(4, 86, 96, 20), "TEAM %d" % team, team_color(), 18)
	if marked:
		_mark_patch()
	if speed_pct < 100 or attack_slow or protected or wind:
		# The simulation resolves immunity and overlapping slowdown effects.
		_status_patch(Rect2(4, 59, 96, 22))
	# Percent.
	var num := T.font(&"display")
	var whole := str(floori(_shown))
	var col := damage_color(_shown)
	var j := Vector2.ZERO
	if _shake > 0.0 and not Kit.reduced_motion():
		j = Vector2(sin(_clock * 91.0 + _seed), cos(_clock * 77.0)) * _shake * 7.0
	var px := Kit.fit_px(num, whole, 66 + roundi(minf(_shake, 1.0) * 6.0), 95)
	var base := Vector2(120, 92) + j
	_outlined(num, base, whole, px, col.lerp(Color.WHITE, minf(_shake, 0.6)), 12)
	var ww := num.get_string_size(whole, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	_outlined(num, base + Vector2(ww + 3, 0), "%", 28, col, 7)
	# Stocks: lengths of belt. The lost one falls away.
	var sx := SIZE.x - 34.0
	if start_stocks > 3:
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
	if weapons_enabled and equipped:
		draw_colored_polygon(PackedVector2Array([Vector2(4, 148), Vector2(340, 148), Vector2(336, 174), Vector2(0, 174)]), Color(T.INK, 0.78))
		_draw_durability(Rect2(98, 157, 187, 6), Vector2(39, 161), Vector2(314, 161))


func _draw_compact() -> void:
	var w := COMPACT_SIZE.x
	draw_colored_polygon(PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w - 5, 112), Vector2(0, 112)]), Color(T.INK, 0.84))
	draw_rect(Rect2(0, 0, 5, 112), color)
	var f := T.font(&"strong")
	var title := "P%d %s" % [slot + 1, player_name]
	var name_w := w - (68 if team > 0 else 24)
	title = _fit_title(f, title, 22, name_w)
	if not _banner.is_empty():
		Banner.draw(self, Rect2(5, 0, w - 7, 31), _banner)
	_outlined(f, Vector2(12, 24), title, 22, color.lightened(0.3) if _banner.is_empty() else T.PAPER, 4)
	if team > 0:
		_tag(Rect2(w - 46, 5, 38, 23), "T%d" % team, team_color(), 20)
	var r := Rect2(10, 34, 60, 68)
	var tex := _student if _student != null else T.portrait(char_id, "icon")
	if tex == null:
		tex = T.portrait(char_id, "bust")
	if tex != null:
		draw_texture_rect(tex, r, false)
	else:
		Kit.bust_figure(self, r, T.PAPER_MUTE)
	draw_rect(r, Rarity.color(rarity, _clock), false, 2.5)
	Badge.draw(self, r, _gear, T.font(&"display"))
	if marked:
		_tag(Rect2(10, 34, 60, 20), "MARK", T.GOLD, 18)
	if speed_pct < 100 or attack_slow or protected or wind:
		_status_patch(Rect2(10, 83, 60, 19))
	var num := T.font(&"display")
	var text := str(floori(_shown))
	var px := mini(62, Kit.fit_px(num, text, 62, 115))
	var col := damage_color(_shown)
	var base := Vector2(80, 87)
	var j := Vector2.ZERO if Kit.reduced_motion() else Vector2(sin(_clock * 91), cos(_clock * 77)) * minf(_shake, 1.0) * 3.0
	_outlined(num, base + j, text, px, col, 8)
	var dw := num.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	_outlined(num, base + Vector2(dw + 2, -1) + j, "%", 25, col, 5)
	var stocks := "OUT" if _stocks <= 0 else "x%d" % _stocks
	Kit.text_c(self, num, Vector2(w - 35, 49), stocks, 30, T.PAPER if last_stock else color.lightened(0.3))
	for i in 4:
		var c := Vector2(w - 69 + i * 18, 78)
		draw_circle(c, 6.5, Color(T.PAPER, 0.16), true, -1, true)
		if _cd[i] <= 0:
			draw_circle(c, 6.5, T.PAPER, true, -1, true)
		else:
			draw_arc(c, 5.0, -PI * 0.5, -PI * 0.5 + TAU * (1.0 - _cd[i]), 16, T.PAPER_DIM, 2.5, true)
		var dir: Vector2 = [Vector2.ZERO, Vector2.RIGHT, Vector2.UP, Vector2.DOWN][i]
		if dir == Vector2.ZERO:
			draw_circle(c, 2, T.INK if _cd[i] <= 0 else T.PAPER, true, -1, true)
		else:
			var o := dir.orthogonal()
			draw_colored_polygon(PackedVector2Array([c + dir * 4.0, c - dir * 2.0 + o * 3.0, c - dir * 2.0 - o * 3.0]), T.INK if _cd[i] <= 0 else T.PAPER)
	var bar := Rect2(80, 101, w - 91, 6)
	draw_rect(bar, Color(T.PAPER, 0.12))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * _trail, bar.size.y)), T.RED_HOT)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * _stamina, bar.size.y)), T.PAPER_DIM)
	draw_rect(Rect2(0, 112, w - 5, 28), Color(T.INK, 0.84))
	if weapons_enabled and equipped:
		_draw_durability(Rect2(106, 122, 128, 6), Vector2(50, 126), Vector2(263, 126))
	elif weapons_enabled and can_pick_up and not weapon_key.is_empty():
		_tag(Rect2(4, 115, w - 8, 22), _fit_title(T.font(&"display"), "%s  PICK UP" % weapon_key, 20, w - 18), Color("60fdd1"), 20)
	else:
		Kit.text_c(self, num, Vector2(w * 0.5, 126), "UNARMED", 20, T.PAPER_DIM)


func _draw_durability(bar: Rect2, label_at: Vector2, time_at: Vector2) -> void:
	var f := T.font(&"display")
	var warn := durability_warning()
	var ratio := clampf(_durability_shown, 0.0, 1.0)
	var tint := Color("ef765d").lerp(Color("edbf76"), smoothstep(0.0, 0.2, ratio)).lerp(T.PAPER_DIM, smoothstep(0.2, 0.65, ratio))
	var label := "BREAK!" if warn == 2 else ("LOW" if warn == 1 else ("SPECIALTY" if proficient else "WEAPON"))
	if proficient and warn == 0:
		tint = T.GOLD
	Kit.text_c(self, f, label_at, label, Kit.fit_px(f, label, 20, label_at.x * 2.0 - 6.0), tint)
	draw_rect(bar.grow(2), Color(T.INK, 0.9))
	draw_rect(bar, Color(T.PAPER, 0.16))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), tint)
	if warn == 2:
		var alpha := 0.85 if T.setting("reduce_flashing", false) or Kit.reduced_motion() else 0.55 + 0.25 * sin(_clock * 6.0)
		draw_rect(bar.grow(3), Color(tint, alpha), false, 1.5)
	Kit.text_c(self, f, time_at, "%ds" % ceili(float(durability_ticks) / C.TICK_RATE), 20, tint)


func _status_patch(r: Rect2) -> void:
	var labels: Array[String] = []
	if attack_slow:
		labels.append("ATK SLOW" if not compact else "SLOW")
	if protected:
		labels.append("COUNTER" if counter_ready else "GUARD")
	if wind:
		labels.append("WIND")
	if speed_pct < 100:
		labels.append("MOVE -%d%%" % (100 - speed_pct) if not compact else "MOVE -")
	if labels.is_empty():
		return
	# Separate rows ensure concurrent effects never overwrite one another.
	# With three simultaneous debuffs, rotate the final row so badges never
	# cover another player's HUD. Keep the first warning stationary.
	if labels.size() > 2:
		labels = [labels[0], labels[1 + int(_clock * 1.1) % (labels.size() - 1)]]
	for i in labels.size():
		var at := Rect2(r.position - Vector2(0, i * (r.size.y + 1)), r.size)
		draw_rect(at, Color(T.INK, 0.94))
		Kit.text_c(self, T.font(&"display"), at.get_center(), labels[i], 17 if compact else 18, T.PAPER)


func _tag(r: Rect2, text: String, tint: Color, px: int) -> void:
	draw_rect(r, tint)
	Kit.text_c(self, T.font(&"display"), r.get_center(), text, px, T.INK)


func _fit_title(f: Font, text: String, px: int, max_w: float) -> String:
	if f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= max_w:
		return text
	while text.length() > 1 and f.get_string_size(text + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > max_w:
		text = text.left(text.length() - 1)
	return text + "…"


func _weapon_patch(caption: bool) -> void:
	var left := 239.0 if caption else 320.0
	draw_colored_polygon(PackedVector2Array([Vector2(left, 5), Vector2(359, 5), Vector2(353, 31), Vector2(left - 6, 31)]), Color(T.INK, 0.9))
	var c := Vector2(left + 14, 18)
	var item_ink := T.GOLD if proficient else T.PAPER
	if _weapon_kind == "dual_swords":
		for side: float in [-1.0, 1.0]:
			var d := Vector2(side, -1.0)
			var h := d.orthogonal()
			draw_line(c - d * 9, c + d * 8, T.PAPER, 2.6, true)
			draw_line(c - d * 5 - h * 3, c - d * 5 + h * 3, T.PAPER, 2.0, true)
	elif _weapon_kind == "batons":
		for x: int in [-5, 5]:
			var grip := c + Vector2(x, 0)
			draw_line(grip + Vector2(-4, 8), grip + Vector2(4, -8), T.PAPER, 3.5, true)
	elif _weapon_kind in ["short_bow", "longbow"]:
		draw_arc(c - Vector2(8, 0), 13, -1.05, 1.05, 16, item_ink, 2.3, true)
		draw_line(c - Vector2(2, 11), c + Vector2(-2, 11), item_ink, 1.2, true)
		draw_line(c - Vector2(9, 0), c + Vector2(10, 0), item_ink, 1.6, true)
	elif _weapon_kind in ["cane", "training_cane"]:
		draw_arc(c + Vector2(-3, -5), 4, PI, TAU, 12, item_ink, 2.5, true)
		draw_line(c + Vector2(1, -5), c + Vector2(1, 10), item_ink, 2.5, true)
	elif _weapon_kind == "spear":
		draw_line(c + Vector2(-9, 9), c + Vector2(6, -6), item_ink, 2.2, true)
		draw_colored_polygon(PackedVector2Array([c + Vector2(10, -10), c + Vector2(6, -1), c + Vector2(1, -6)]), item_ink)
	elif _weapon_kind == "fans":
		var pivot := c + Vector2(0, 8)
		draw_arc(pivot, 16, -2.24, -0.9, 14, item_ink, 3.8, true)
		for j in 5:
			draw_line(pivot, pivot + Vector2.from_angle(-2.24 + j * 0.335) * 16, item_ink, 1.4, true)
	elif _weapon_kind in ["sword", "steel_sword"]:
		draw_line(c + Vector2(-9, 9), c + Vector2(9, -9), T.PAPER, 3.5, true)
		draw_line(c + Vector2(-9, 1), c + Vector2(-1, 9), T.PAPER, 2.5, true)
	else:
		var d := Vector2(1, -0.72)
		var reach := 12.0 if char_id == "kyle" else 10.0
		draw_line(c - d * reach, c + d * reach, T.PAPER, 3.6, true)
		for offset: int in [-6, 6]:
			var p := c + d * offset
			draw_line(p - d.orthogonal() * 1.5, p + d.orthogonal() * 1.5, T.INK, 1.7, true)
	if caption:
		var f := T.font(&"display")
		Kit.text_c(self, f, c + Vector2(55, 0), _weapon_label, Kit.fit_px(f, _weapon_label, 18, 82), item_ink)


func _pickup_patch() -> void:
	var f := T.font(&"display")
	var px := Kit.fit_px(f, weapon_key, 18, 74)
	var key_w := maxf(24, f.get_string_size(weapon_key, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + 10)
	var left := 282.0 - key_w
	var above := T.font(&"strong").get_string_size("P%d %s" % [slot + 1, player_name], HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x > left - 133.0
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
