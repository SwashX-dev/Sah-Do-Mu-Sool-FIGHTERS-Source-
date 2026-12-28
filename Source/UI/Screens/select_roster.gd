extends Control
## The roster is one belt across the screen with slanted patches sewn on. Fighters and Random stand in the
## first group, the five creator slots in a second one. Patch size and row count follow from the number of
## entries and the space, so 3 or 40 entries need no change here.

const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const Stars = preload("res://UI/widgets/stars.gd")

signal hovered(index: int)
signal clicked(index: int)

const RANDOM := "?"
const SLANT := 0.16
const MAX_TILE := 148.0
const GAP := 10.0
const GROUP_GAP := 46.0
const PAD_Y := 26.0
const NAMED_FROM := 72.0 ## smaller tiles have no room for a name

var ids: PackedStringArray = []
var locked: Dictionary = {}
## key -> true for entries a match rule excludes. They stay visible with a bar across them.
var barred: Dictionary = {}
## [{"index","color","tag","ready"}]. An index of -1 hides the cursor.
var cursors: Array = []
var rows := 1
var per_row := 1

var _tile := Vector2(120, 120)
var _shown: Array[float] = []
var _hover := -1
var _main := 0 ## entries before the first creator slot
var _own_per_row := 0


func _ready() -> void:
	resized.connect(_measure)
	mouse_exited.connect(func() -> void: _hover = -1)


func set_ids(v: PackedStringArray) -> void:
	ids = v
	_main = ids.size()
	for i in ids.size():
		if Kit.custom_slot(ids[i]) >= 0:
			_main = i
			break
	_shown.resize(ids.size())
	_shown.fill(0.0)
	_measure()


func _measure() -> void:
	if ids.is_empty() or size.x < 10.0:
		return
	var own := ids.size() - _main
	var avail := Vector2(size.x - 2.0 * float(T.MARGIN_X) - (GROUP_GAP if own > 0 and _main > 0 else 0.0), size.y - PAD_Y * 2.0)
	var best := 0.0
	for r in range(1, 5):
		var n := ceili(float(_main) / float(r))
		var m := ceili(float(own) / float(r))
		var h := (avail.y - GAP * float(r - 1)) / float(r)
		var s := minf(minf(h, avail.x / (float(n + m) * 1.04 + SLANT)), MAX_TILE)
		if s > best + 4.0:
			best = s
			rows = r
			per_row = n
			_own_per_row = m
	# A short roster gets wider patches instead of an empty belt.
	var across := float(per_row + _own_per_row)
	_tile = Vector2(best * clampf(avail.x * (0.62 if across < 9.0 else 0.94) / (best * 1.04 * across), 1.0, 1.4), best)
	queue_redraw()


func rect_of(i: int) -> Rect2:
	var pitch := _tile.x * 1.04
	var own := ids.size() > _main
	var total := pitch * float(per_row + _own_per_row) + (GROUP_GAP if own and _main > 0 else 0.0)
	var left := (size.x - total) * 0.5
	var h := _tile.y * float(rows) + GAP * float(rows - 1)
	var row := i / per_row
	var x := 0.0
	if i < _main:
		var in_row := mini(per_row, _main - row * per_row)
		x = left + pitch * (float(i - row * per_row) + float(per_row - in_row) * 0.5)
	else:
		row = (i - _main) / _own_per_row
		x = left + total - pitch * float(_own_per_row - (i - _main - row * _own_per_row))
	return Rect2(Vector2(x, (size.y - h) * 0.5 + float(row) * (_tile.y + GAP)), _tile)


func index_at(p: Vector2) -> int:
	for i in ids.size():
		var r := rect_of(i)
		var off := (r.get_center().y - p.y) * SLANT
		if Rect2(r.position + Vector2(off, 0), r.size).has_point(p):
			return i
	return -1


func step(index: int, dir: Vector2i) -> int:
	if ids.is_empty():
		return 0
	if dir.x != 0:
		return posmod(index + dir.x, ids.size())
	if rows < 2:
		return index
	# The entry of the next row that stands closest, in either group.
	var from := rect_of(index).get_center()
	var pitch := _tile.y + GAP
	var top := rect_of(0).get_center().y
	var row := posmod(roundi((from.y - top) / pitch) + dir.y, rows)
	var best := index
	var gap := 1e9
	for i in ids.size():
		var c := rect_of(i).get_center()
		if roundi((c.y - top) / pitch) == row and absf(c.x - from.x) < gap:
			gap = absf(c.x - from.x)
			best = i
	return best


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		var i := index_at((e as InputEventMouseMotion).position)
		if i != _hover:
			_hover = i
			if i >= 0:
				hovered.emit(i)
	elif e is InputEventMouseButton and (e as InputEventMouseButton).pressed and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var i := index_at((e as InputEventMouseButton).position)
		if i >= 0:
			clicked.emit(i)
			accept_event()


func _process(delta: float) -> void:
	var dirty := false
	for i in _shown.size():
		var want := 0.0
		for c: Dictionary in cursors:
			if int(c["index"]) == i:
				want = 1.0
		if not is_equal_approx(_shown[i], want):
			_shown[i] = move_toward(_shown[i], want, delta * 9.0)
			dirty = true
	if dirty:
		queue_redraw()


func _quad(r: Rect2, grow := 0.0) -> PackedVector2Array:
	var g := r.grow(grow)
	var s := g.size.y * SLANT * 0.5
	return PackedVector2Array([g.position + Vector2(s, 0), Vector2(g.end.x + s, g.position.y), g.end - Vector2(s, 0), Vector2(g.position.x - s, g.end.y)])


func _draw() -> void:
	var w := size.x
	var band := Rect2(0, 10, w, size.y - 20)
	draw_rect(band, Color("120d11"))
	draw_rect(Rect2(0, band.position.y, w, 2), Color(T.PAPER, 0.35))
	draw_rect(Rect2(0, band.end.y - 2, w, 2), Color(T.PAPER, 0.35))
	T.draw_stitch(self, Vector2(0, band.position.y + 9), Vector2(w, band.position.y + 9), Color(T.PAPER, 0.28))
	T.draw_stitch(self, Vector2(0, band.end.y - 9), Vector2(w, band.end.y - 9), Color(T.PAPER, 0.28))
	if _main > 0 and _main < ids.size():
		# A seam between the roster and the player's own fighters.
		var x := (rect_of(per_row - 1).end.x + rect_of(_main).position.x) * 0.5
		var lean := (band.size.y - 36.0) * SLANT * 0.5
		T.draw_stitch(self, Vector2(x + lean, band.position.y + 18), Vector2(x - lean, band.end.y - 18), Color(T.GOLD, 0.6))
	var order: Array[int] = []
	for i in ids.size():
		if _shown[i] <= 0.0:
			order.append(i)
	for i in ids.size():
		if _shown[i] > 0.0:
			order.append(i)
	for i in order:
		_draw_tile(i)


func _draw_name(r: Rect2, q: PackedVector2Array, text: String, col: Color) -> void:
	if r.size.y < NAMED_FROM:
		return
	var strip := PackedVector2Array([q[3].lerp(q[0], 0.28), q[2].lerp(q[1], 0.28), q[2], q[3]])
	draw_colored_polygon(strip, Color(T.INK, 0.84))
	var f := T.font(&"display")
	var px := Kit.fit_px(f, text, clampi(roundi(r.size.y * 0.21), 18, 30), r.size.x * 0.88)
	Kit.text_c(self, f, Vector2(r.get_center().x - r.size.y * SLANT * 0.36, r.end.y - r.size.y * 0.14), text, px, col)


func _draw_tile(i: int) -> void:
	var id := ids[i]
	var k := _shown[i]
	var r := rect_of(i)
	var is_locked := bool(locked.get(id, false))
	var is_barred := bool(barred.get(id, false))
	var slot := Kit.custom_slot(id)
	var empty := slot >= 0 and Kit.custom_data(id).is_empty()
	var q := _quad(r, -2.0 + 5.0 * k)
	draw_colored_polygon(q, Color("1d161b").lerp(Color("35191d"), k))
	var mid := r.get_center() - Vector2(0, r.size.y * 0.1)
	if id == RANDOM:
		Kit.text_c(self, T.font(&"poster"), mid, "?", roundi(r.size.y * 0.5), T.PAPER)
		_draw_name(r, q, "Random", T.PAPER_DIM)
	elif empty:
		var arm := r.size.y * 0.15
		var plus := T.PAPER if k > 0.5 else T.PAPER_MUTE
		draw_line(mid - Vector2(arm, 0), mid + Vector2(arm, 0), plus, 4.0)
		draw_line(mid - Vector2(0, arm), mid + Vector2(0, arm), plus, 4.0)
		_draw_name(r, q, "Create", T.PAPER_DIM if not is_barred else T.PAPER_MUTE)
	else:
		var tex := Kit.portrait(id, "icon")
		if tex == null:
			tex = Kit.portrait(id, "bust")
		var col := Color(0.2, 0.17, 0.19) if is_locked else Color.WHITE.lerp(Color(0.72, 0.7, 0.7), 1.0 - k)
		if is_barred:
			col = Color(0.42, 0.36, 0.38)
		if tex != null:
			var uv := PackedVector2Array()
			# The head sits above the name strip. Tiles too small for a name use their full height.
			var named := r.size.y >= NAMED_FROM
			var c := r.get_center() - Vector2(0, r.size.y * (0.12 if named else 0.0))
			for p: Vector2 in q:
				uv.append(Vector2(0.5, 0.5) + (p - c) / (r.size.y * ((0.78 if named else 0.96) + 0.05 * k)))
			draw_polygon(q, PackedColorArray([col]), uv, tex)
		else:
			Kit.bust_figure(self, r.grow_individual(-r.size.y * SLANT, 0, -r.size.y * SLANT, -4), Color("30262c") if is_locked else T.PAPER_MUTE)
		if is_locked and not is_barred:
			Kit.lock_icon(self, mid, r.size.y * 0.24, T.PAPER_MUTE)
		if not Kit.favorite_variants(id).is_empty():
			Stars.star(self, r.position + Vector2(20, 19), 9.0, T.GOLD)
		_draw_name(r, q, Kit.char_name(id), T.PAPER_MUTE if is_locked or is_barred else (T.GOLD if slot >= 0 else T.PAPER))
	if is_barred:
		# A ring with a bar: a match rule excludes this entry.
		var rad := r.size.y * 0.21
		draw_circle(mid, rad + 3.0, Color(T.INK, 0.6), true, -1.0, true)
		draw_arc(mid, rad, 0.0, TAU, 32, T.RED_HOT, 4.0, true)
		draw_line(mid - Vector2(rad, rad) * 0.7, mid + Vector2(rad, rad) * 0.7, T.RED_HOT, 4.0, true)
	var line := q.duplicate()
	line.append(q[0])
	draw_polyline(line, Color(T.GOLD, 0.45) if slot >= 0 and not empty else Color(T.PAPER, 0.22), 1.5, true)
	_draw_cursors(i, r, k)


func _draw_cursors(i: int, r: Rect2, k: float) -> void:
	var mine: Array = []
	for c: Dictionary in cursors:
		if int(c["index"]) == i:
			mine.append(c)
	for n in mine.size():
		var c: Dictionary = mine[n]
		var col: Color = c["color"]
		var o := _quad(r, 4.0 + 5.0 * k)
		if mine.size() == 1:
			var full := o.duplicate()
			full.append(o[0])
			draw_polyline(full, col, 5.0, true)
		elif n == 0:
			draw_polyline(PackedVector2Array([o[3].lerp(o[2], 0.5), o[3], o[0], o[0].lerp(o[1], 0.5)]), col, 5.0, true)
		else:
			draw_polyline(PackedVector2Array([o[0].lerp(o[1], 0.5), o[1], o[2], o[2].lerp(o[3], 0.5)]), col, 5.0, true)
		# The tag sits on the top edge, left for player 1 and right for player 2.
		var f := T.font(&"display")
		var px := 24
		var tw := f.get_string_size(str(c["tag"]), HORIZONTAL_ALIGNMENT_LEFT, -1, px).x + 20.0
		var tx := (o[0].x + 2.0) if str(c["tag"]) != "P2" and str(c["tag"]) != "CPU" else (o[1].x - tw - 2.0)
		var tr := Rect2(tx, o[0].y - 17.0, tw, 30.0)
		draw_rect(tr, col)
		Kit.text_c(self, f, tr.get_center(), str(c["tag"]), px, T.PAPER)
