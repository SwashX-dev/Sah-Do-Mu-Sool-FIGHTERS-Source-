extends Control
@warning_ignore_start("integer_division")
## In-match HUD. setup(match_view) reads the view's `sim`, `cfg`, `session` and `local_slot`, never writes to them.
## Without those properties it can be driven with bind(sim, cfg, session, local_slot).

const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const Plate = preload("res://UI/hud/hud_plate.gd")
const C = preload("res://Scripts/sim/sim_const.gd")

var sim: RefCounted
var cfg: Dictionary = {}
var session: RefCounted
var local_slot := 0

var _view: Node
var _plates: Array[Plate] = []
var _cd_max: Array[PackedInt32Array] = []
var _count := -1
var _count_t := 9.0
var _set_t := -1.0
var _time_left := -1
var _phase := -1
var _clock := 0.0
var _last_t := 9.0
var _last_text := ""
var _last_col := T.PAPER
var _stocks: PackedInt32Array = []
var _ping := -1
var _quality := 4
var _stalled := false
var _status_t := 0.0
var _rule_labels: Array[String] = []
var _winner_text := ""
var _safe := Rect2()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout)


func setup(match_view: Node) -> void:
	_view = match_view
	if T.mobile and get_node("/root/Controls").touch != null:
		get_node("/root/Controls").touch.bind_match(match_view)
	var s: Variant = match_view.get("sim")
	var c: Variant = match_view.get("cfg")
	var ses: Variant = match_view.get("session")
	var ls: Variant = match_view.get("local_slot")
	bind(s if s is RefCounted else null, c if c is Dictionary else {}, ses if ses is RefCounted else null, int(ls) if ls is int else 0)
	var overlay := match_view.get("overlay") as Control
	if overlay != null:
		overlay.set(&"hud_plates", _plates)
		if overlay.has_method(&"configure"):
			overlay.call(&"configure", cfg)


func bind(new_sim: RefCounted, new_cfg: Dictionary, new_session: RefCounted = null, slot := 0) -> void:
	sim = new_sim
	cfg = new_cfg
	session = new_session
	local_slot = slot
	for p in _plates:
		p.hide()
		p.queue_free()
	_plates.clear()
	_cd_max.clear()
	_stocks = PackedInt32Array()
	_status_t = 0.0
	_count = -1
	_count_t = 9.0
	_set_t = -1.0
	_phase = -1
	_time_left = -1
	_last_t = 9.0
	_ping = -1
	_stalled = false
	_winner_text = ""
	_build_rules()
	var list: Array = cfg.get("players", [])
	var loadouts: Variant = sim.get("loadouts") if sim != null else null
	var mode := str(cfg.get("mode", "local"))
	for i in mini(list.size(), C.MAX_FIGHTERS):
		var pl := Plate.new()
		add_child(pl)
		# A match can replace a shop weapon with the fighter's signature kit.
		var kit: Dictionary = loadouts[i] if loadouts is Array and i < loadouts.size() else {}
		pl.setup(list[i], T.player_color(i), int(cfg.get("stocks", 3)), i, cfg, kit)
		pl.set_compact(list.size() > (2 if T.mobile else 4))
		# MatchView samples a device slot, which can differ from the fighter index online.
		var human := str(list[i].get("kind", "human")) == "human"
		if human and (mode != "online" or i == local_slot) and (mode != "training" or i == 0):
			pl.input_slot = int(list[i].get("local_slot", 0))
		_plates.append(pl)
		_cd_max.append(PackedInt32Array([1, 1, 1, 1]))
		# In the Endless Dojo a fighter can enter on the last stock. Only losing one is news.
		var entry: Dictionary = list[i].get("start", {}) if cfg.has("endless") else {}
		_stocks.append(int(entry.get("stocks", cfg.get("stocks", 3))))
	_layout()


func _layout() -> void:
	var n := _plates.size()
	if n == 0:
		return
	if T.mobile:
		_mobile_layout(n)
		return
	# Five/six use purpose-sized plates so text stays readable at 720p.
	var dimensions := Plate.COMPACT_SIZE if n > 4 else Plate.SIZE
	var pitch := dimensions.x + (280.0 if n == 2 else (20.0 if n > 4 else 40.0))
	pitch = minf(pitch, maxf(1.0, size.x - 40.0) / float(n))
	var k := minf(1.0, pitch / (dimensions.x + 12.0))
	var x := size.x * 0.5 - pitch * float(n) * 0.5
	for i in n:
		_plates[i].scale = Vector2(k, k)
		_plates[i].position = Vector2(x + pitch * float(i) + (pitch - dimensions.x * k) * 0.5, size.y - dimensions.y * k - 14.0)
	if is_instance_valid(_view):
		var camera := _view.get("cam") as Camera2D
		if camera != null and camera.has_method(&"set_hud_insets"):
			camera.call(&"set_hud_insets", 72.0, dimensions.y * k + 28.0)


## Reserve the thumb zones and keep the fight camera above the lower ribbon.
## The creator's practice arena renders to a separate, differently sized viewport.
func _mobile_layout(n: int) -> void:
	var pad := get_node("/root/Controls").get("touch") as CanvasLayer
	_safe = pad.safe_rect(get_viewport()) if pad and get_viewport() == get_tree().root else Rect2(Vector2.ZERO, size)
	var unit := minf(_safe.size.x / 1920.0, _safe.size.y / 1080.0)
	var dimensions := Plate.COMPACT_SIZE if n > 2 else Plate.SIZE
	var columns := n if n <= 3 else ceili(n * 0.5)
	var rows := ceili(float(n) / columns)
	var left := _safe.position.x + unit * 450
	var right := _safe.end.x - unit * 600
	var pitch := minf((right - left) / columns, (dimensions.x + 48) * unit)
	var k := minf(unit * (1.08 if rows == 1 else 0.84), pitch / (dimensions.x + 12))
	var height := (dimensions.y + 10.0) * k
	for i in n:
		var row := i / columns
		var count := mini(columns, n - row * columns)
		var center := (left + right) * 0.5 + (i % columns - (count - 1) * 0.5) * pitch
		_plates[i].scale = Vector2(k, k)
		_plates[i].position = Vector2(center - dimensions.x * k * 0.5, _safe.end.y - height * (rows - row) - 16 * unit)
	if is_instance_valid(_view):
		var camera := _view.get("cam") as Camera2D
		if camera != null and camera.has_method(&"set_hud_insets"):
			camera.call(&"set_hud_insets", _safe.position.y + 78 * unit, size.y - _safe.end.y + height * rows + 24 * unit)


func _build_rules() -> void:
	_rule_labels.clear()
	if cfg.get("campaign", false):
		# Mission objectives occupy the usual rules panel.
		return
	var armed := bool(cfg.get("weapons", true))
	var balanced := bool(cfg.get("balanced", false))
	var bonuses := bool(cfg.get("bonuses", true))
	if not armed and balanced and not bonuses:
		_rule_labels.append("COMPETITIVE · UNARMED · BASE STATS")
	else:
		if not armed:
			_rule_labels.append("UNARMED")
		if balanced:
			_rule_labels.append("RARITY BONUSES OFF")
		if not bonuses:
			_rule_labels.append("GEAR BONUSES OFF")
	if not bool(cfg.get("ultimates", true)):
		_rule_labels.append("ULTIMATES OFF")
	for p: Dictionary in cfg.get("players", []):
		if int(p.get("team", 0)) > 0:
			_rule_labels.append("TEAMS · FRIENDLY FIRE %s" % ("ON" if bool(cfg.get("friendly_fire", false)) else "OFF"))
			break


func _process(delta: float) -> void:
	_clock += delta
	_count_t += delta
	_last_t += delta
	if _set_t >= 0.0:
		_set_t += delta
	_status_t -= delta
	if _status_t <= 0.0:
		_status_t = 0.25
		_read_status()
	if sim != null:
		var s: Variant = sim.get("S")
		if s is PackedInt64Array and (s as PackedInt64Array).size() >= C.H.SIZE:
			_read(s)
	queue_redraw()


func _read_status() -> void:
	# Follow the active device and remaps without resolving glyphs on every draw.
	var controls := get_node_or_null(^"/root/Controls")
	for plate in _plates:
		plate.color = T.player_color(plate.slot)
	if controls != null:
		for plate in _plates:
			if plate.input_slot >= 0:
				plate.weapon_key = str(controls.call(&"glyph_for_slot", plate.input_slot, "weapon"))
				plate.ability.button = str(controls.call(&"glyph_for_slot", plate.input_slot, "ultimate"))
				if T.mobile and plate.input_slot == 0 and controls.touch != null and not controls.touch.pad_active:
					plate.weapon_key = "TAP"
	if session == null or str(cfg.get("mode", "")) != "online" or not session.has_method("status"):
		return
	var st: Dictionary = session.call("status")
	_ping = int(st.get("ping", -1))
	_quality = _bars(st.get("quality", 4))
	_stalled = bool(st.get("stalled", false))


## 0 lost to 4 excellent, the scale of Session.status().
static func _bars(q: Variant) -> int:
	return clampi(int(q), 0, 4) if q is int or q is float else 2


func _read(s: PackedInt64Array) -> void:
	var phase := int(s[C.H.PHASE])
	if phase == C.Ph.COUNTDOWN:
		var n := 3 - maxi(0, int(s[C.H.PHASE_T]) - 1) / C.TICK_RATE
		if n != _count and n > 0:
			show_countdown(n)
	if phase != _phase:
		if _phase == C.Ph.COUNTDOWN and phase == C.Ph.FIGHT:
			show_countdown(0)
		_phase = phase
		if phase == C.Ph.GAME_SET:
			_set_t = 0.0
		elif phase < C.Ph.GAME_SET:
			_set_t = -1.0
	_time_left = int(s[C.H.TIME_LEFT])
	if phase == C.Ph.GAME_SET:
		var winner := int(s[C.H.WINNER])
		var team := int(s[C.H.WINNER_TEAM])
		_winner_text = "TEAM %d WINS" % team if team > 0 else ("P%d WINS" % (winner + 1) if winner >= 0 else "DRAW")
	for i in _plates.size():
		var o: int = C.H.SIZE + i * C.F.SIZE
		if s.size() < o + C.F.SIZE:
			return
		var cd := PackedFloat32Array([0, 0, 0, 0])
		for k in 4:
			var v := int(s[o + C.F.CD_N + k])
			if v <= 0:
				_cd_max[i][k] = 1
			else:
				_cd_max[i][k] = maxi(_cd_max[i][k], v)
				cd[k] = float(v) / float(_cd_max[i][k])
		var stocks := int(s[o + C.F.STOCKS])
		if stocks < _stocks[i] and stocks == 1 and _set_t < 0.0:
			_last_t = 0.0
			_last_text = "Last stock: %s" % _plates[i].player_name
			_last_col = T.player_color(i)
		_stocks[i] = stocks
		var plate := _plates[i]
		plate.set_values(int(s[o + C.F.DAMAGE]), stocks, float(s[o + C.F.STAMINA]) / _stamina_max(i), cd)
		# Read the current snapshot on every frame, including after a rollback or training reset.
		var live := phase < C.Ph.GAME_SET and stocks > 0
		plate.set_weapon_state(live and s[o + C.F.WEAPON] != 0, int(s[o + C.F.DURABILITY]), int(s[o + C.F.DURABILITY_MAX]))
		plate.can_pick_up = live and plate.weapons_enabled and not plate.equipped and plate.input_slot >= 0 and _pickup_in_reach(s, o, i)
		plate.marked = live and s[o + C.F.MARK] != 0
		plate.team = maxi(0, int(s[o + C.F.TEAM]))
		plate.attack_slow = live and s[o + C.F.SLOW_T] > 0
		var guarding := plate.ultimate_id in ["mason", "natalie"] and s[o + C.F.ULT_T] > 0
		plate.protected = live and (s[o + C.F.GUARD_T] > 0 or guarding)
		plate.counter_ready = live and guarding and plate.ultimate_id == "natalie" and s[o + C.F.ULT_STAGE] in [1, 2, 3] and s[o + C.F.ULT_AUX] == 0
		plate.wind = live and s[o + C.F.WIND_T] > 0
		plate.speed_pct = int(sim.call(&"movement_pct", i)) if live and sim.has_method(&"movement_pct") else 100
		plate.ability.set_state(s[o + C.F.ULT_METER] if live else 0, s[o + C.F.ULT_T] if live else 0, s[o + C.F.ULT_AGE], s[o + C.F.ULT_STAGE])


func _pickup_in_reach(s: PackedInt64Array, o: int, fighter := -1) -> bool:
	if not bool(cfg.get("weapons", true)):
		return false
	var slot := s[o + C.F.PICKUP_SLOT]
	if s[C.H.PHASE] != C.Ph.FIGHT or s[o + C.F.HITLAG] > 0 or s[o + C.F.ULT_STAGE] > 0:
		return false
	var state := s[o + C.F.STATE]
	if state != C.St.AIR and (state > C.St.CROUCH or s[o + C.F.GROUNDED] == 0):
		return false
	const R := C.PICKUP_RADIUS * C.SUB
	if fighter >= 0 and sim != null and sim.has_method(&"nearest_pickup"):
		var pickup: Dictionary = sim.call(&"nearest_pickup", fighter)
		return not pickup.is_empty() and int(pickup.get("distance", R * R + 1)) <= R * R
	if slot < 0 or C.H.PICKUP_T + slot >= C.H.SIZE or s[C.H.PICKUP_T + slot] != 0:
		return false
	var dx := s[o + C.F.X] - s[C.H.PICKUP_X + slot]
	var dy := s[o + C.F.Y] - s[C.H.PICKUP_Y + slot]
	return dx * dx + dy * dy <= R * R


func _stamina_max(i: int) -> float:
	var l: Variant = sim.get("loadouts")
	if l is Array and i < (l as Array).size():
		var v: Variant = ((l as Array)[i] as Dictionary).get("stamina_max", 0)
		if (v is int or v is float) and float(v) > 0.0:
			return float(v)
	return 1000.0


func show_countdown(n: int) -> void:
	_count = n
	_count_t = 0.0


func _big(text: String, y: float, px: int, k: float, col := T.PAPER) -> void:
	var f := T.font(&"poster")
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	draw_set_transform(Vector2(size.x * 0.5, y), 0.0, Vector2(k, k))
	var at := Vector2(-w * 0.5, (f.get_ascent(px) - f.get_descent(px)) * 0.5)
	draw_string_outline(f, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, 22, Color(T.INK, 0.9 * col.a))
	draw_string(f, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)
	draw_set_transform(Vector2.ZERO)


func _band(y: float, h: float, k: float) -> void:
	# A torn red stroke behind large words.
	var w := size.x * k
	var x := (size.x - w) * 0.5
	draw_colored_polygon(PackedVector2Array([Vector2(x - 40, y - h * 0.5), Vector2(x + w + 90, y - h * 0.5), Vector2(x + w + 40, y + h * 0.5), Vector2(x - 90, y + h * 0.5)]), Color(T.RED_DEEP, 0.92))
	T.draw_stitch(self, Vector2(x, y - h * 0.5 + 9), Vector2(x + w, y - h * 0.5 + 9), Color(T.PAPER, 0.5))
	T.draw_stitch(self, Vector2(x, y + h * 0.5 - 9), Vector2(x + w, y + h * 0.5 - 9), Color(T.PAPER, 0.5))


func _draw() -> void:
	_draw_timer()
	_draw_rules()
	if str(cfg.get("mode", "")) == "online":
		_draw_ping()
	if _count_t < 0.95 and _count >= 0 and _set_t < 0.0:
		var pop := 1.0 + 0.5 * pow(maxf(0.0, 1.0 - _count_t / 0.16), 2.0)
		if Kit.reduced_motion():
			pop = 1.0
		var a := clampf((0.95 - _count_t) / 0.25, 0.0, 1.0)
		_big("GO" if _count == 0 else str(_count), size.y * 0.36, 230 if _count > 0 else 260, pop, Color(T.PAPER, a))
	if _last_t < 1.8 and _set_t < 0.0:
		var a := clampf(minf(_last_t / 0.12, (1.8 - _last_t) / 0.4), 0.0, 1.0)
		var f := T.font(&"display")
		var w := f.get_string_size(_last_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x + 60.0
		var r := Rect2(size.x * 0.5 - w * 0.5, 118, w, 58)
		draw_rect(r, Color(T.INK, 0.8 * a))
		draw_rect(Rect2(r.position, Vector2(8, r.size.y)), Color(_last_col, a))
		Kit.text_c(self, f, r.get_center() + Vector2(4, 0), _last_text, 40, Color(T.PAPER, a))
	if _set_t >= 0.0:
		var k := 1.0 - pow(1.0 - clampf(_set_t / 0.28, 0.0, 1.0), 3.0)
		if Kit.reduced_motion():
			k = 1.0
		_band(size.y * 0.36, 210.0, k)
		_big("GAME SET", size.y * 0.36, 168, lerpf(1.35, 1.0, k), Color(T.PAPER, k))
		Kit.text_c(self, T.font(&"display"), Vector2(size.x * 0.5, size.y * 0.36 + 145), _winner_text, 44, T.PAPER)
	if _stalled:
		Kit.text_c(self, T.font(&"display"), Vector2(size.x * 0.5, size.y * 0.24), "Waiting for players", 40, T.PAPER)


func _draw_rules() -> void:
	var f := T.font(&"display")
	var start := Vector2(24, 18) + _safe.position
	var pos := start
	var limit := maxf(270.0, size.x * 0.5 - 120)
	for caption in _rule_labels:
		var px := Kit.fit_px(f, caption, 22, limit - 44)
		var width := f.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + 22
		if pos.x > start.x and pos.x + width > limit:
			pos = Vector2(start.x, pos.y + 33)
		var r := Rect2(pos, Vector2(width, 28))
		draw_rect(r, Color(T.INK, 0.82))
		Kit.text_c(self, f, r.get_center(), caption, px, T.PAPER_DIM)
		pos.x += width + 8


func _draw_timer() -> void:
	if int(cfg.get("time", 0)) <= 0 or _time_left < 0:
		return
	var sec := ceili(float(_time_left) / float(C.TICK_RATE))
	var hot := sec <= 30
	var f := T.font(&"num")
	var text := Kit.clock(sec)
	var px := 50 if hot else 44
	var w := f.get_string_size("00:00" if text.length() > 4 else "0:00", HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + 52.0
	var r := Rect2(size.x * 0.5 - w * 0.5, 0, w, 62)
	r.position.y = _safe.position.y
	draw_colored_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), Vector2(r.end.x - 14, r.end.y), Vector2(r.position.x + 14, r.end.y)]), Color(T.INK, 0.91))
	T.draw_stitch(self, Vector2(r.position.x + 20, r.end.y - 6), Vector2(r.end.x - 18, r.end.y - 6), Color(T.PAPER, 0.35), 1.5)
	var urgent: bool = hot and (bool(T.setting("reduce_flashing", false)) or T.reduced_motion() or fmod(_clock, 1.0) < 0.5)
	Kit.text_c(self, f, r.get_center() - Vector2(0, 4), text, px, Color("ff897a") if urgent else T.PAPER)


func _draw_ping() -> void:
	var x := size.x - 34.0
	if T.mobile:
		x = _safe.end.x - 184.0
		draw_set_transform(Vector2(0, _safe.position.y))
	var col: Color = [T.RED_HOT, T.RED_HOT, Color("ef8f5a"), T.PAPER, T.PAPER][_quality]
	for i in 4:
		var h := 8.0 + 6.0 * float(i)
		draw_rect(Rect2(x - float(3 - i) * 10.0 - 8.0, 46.0 - h, 7.0, h), col if i < _quality else Color(T.PAPER, 0.25))
	if _ping >= 0:
		var f := T.font(&"num")
		var text := "%d ms" % _ping
		var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
		draw_string_outline(f, Vector2(x - 52.0 - w, 45), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, 6, T.INK)
		draw_string(f, Vector2(x - 52.0 - w, 45), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, T.PAPER)
	if T.mobile:
		draw_set_transform(Vector2.ZERO)
