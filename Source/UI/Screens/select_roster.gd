extends Control
## The roster is one belt across the screen with slanted patches sewn on. Patch size and row count follow
## from the number of characters and the space, so 3 or 24 characters need no change here.

const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const Stars = preload("res://UI/widgets/stars.gd")

signal hovered(index: int)
signal clicked(index: int)

const RANDOM := "?"
const SLANT := 0.16
const MAX_TILE := 148.0

var ids: PackedStringArray = []
var locked: Dictionary = {}
## [{"index","color","tag","ready"}]. An index of -1 hides the cursor.
var cursors: Array = []
var rows := 1
var per_row := 1

var _tile := Vector2(120, 120)
var _shown: Array[float] = []
var _hover := -1


func _ready() -> void:
	resized.connect(_measure)
	mouse_exited.connect(func() -> void: _hover = -1)


func set_ids(v: PackedStringArray) -> void:
	ids = v
	_shown.resize(ids.size())
	_shown.fill(0.0)
	_measure()


func _measure() -> void:
	if ids.is_empty() or size.x < 10.0:
		return
	var avail := Vector2(size.x - 2.0 * float(T.MARGIN_X), size.y - 52.0)
	var best := 0.0
	for r in range(1, 5):
		var n := ceili(float(ids.size()) / float(r))
		var h := (avail.y - 10.0 * float(r - 1)) / float(r)
		var s := minf(minf(h, avail.x / (float(n) * 1.04 + SLANT)), MAX_TILE)
		if s > best + 4.0:
			best = s
			rows = r
			per_row = n
	# A short roster gets wider patches instead of an empty belt.
	_tile = Vector2(best * clampf(avail.x * 0.62 / (best * 1.04 * float(per_row)), 1.0, 1.4), best)
	queue_redraw()


func rect_of(i: int) -> Rect2:
	var row := i / per_row
	var in_row := mini(per_row, ids.size() - row * per_row)
	var pitch := _tile.x * 1.04
	var total := pitch * float(in_row)
	var h := _tile.y * float(rows) + 10.0 * float(rows - 1)
	var y := (size.y - h) * 0.5 + float(row) * (_tile.y + 10.0)
	var x := (size.x - total) * 0.5 + pitch * float(i - row * per_row)
	return Rect2(Vector2(x, y), _tile)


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
	var row := posmod(index / per_row + dir.y, rows)
	var x := rect_of(index).get_center().x
	var best := index
	var gap := 1e9
	for i in range(row * per_row, mini(ids.size(), (row + 1) * per_row)):
		var d := absf(rect_of(i).get_center().x - x)
		if d < gap:
			gap = d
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
	var order: Array[int] = []
	for i in ids.size():
		if _shown[i] <= 0.0:
			order.append(i)
	for i in ids.size():
		if _shown[i] > 0.0:
			order.append(i)
	for i in order:
		_draw_tile(i)


func _draw_tile(i: int) -> void:
	var id := ids[i]
	var k := _shown[i]
	var r := rect_of(i)
	var is_locked := bool(locked.get(id, false))
	var q := _quad(r, -2.0 + 5.0 * k)
	var bg := Color("1d161b").lerp(Color("35191d"), k)
	draw_colored_polygon(q, bg)
	if id == RANDOM:
		Kit.text_c(self, T.font(&"poster"), r.get_center() - Vector2(0, r.size.y * 0.1), "?", roundi(r.size.y * 0.5), T.PAPER)
		Kit.text_c(self, T.font(&"num"), Vector2(r.get_center().x - r.size.y * SLANT * 0.33, r.end.y - r.size.y * 0.16), "Random", roundi(clampf(r.size.y * 0.17, 14, 24)), T.PAPER_DIM)
	else:
		var tex := T.portrait(id, "icon")
		if tex == null:
			tex = T.portrait(id, "bust")
		var col := Color(0.2, 0.17, 0.19) if is_locked else Color.WHITE.lerp(Color(0.72, 0.7, 0.7), 1.0 - k)
		if tex != null:
			var pts := q
			var uv := PackedVector2Array()
			# The head sits above the name strip. Tiles too small for a name use their full height.
			var named := r.size.y >= 84.0
			var c := r.get_center() - Vector2(0, r.size.y * (0.12 if named else 0.0))
			for p: Vector2 in pts:
				uv.append(Vector2(0.5, 0.5) + (p - c) / (r.size.y * ((0.78 if named else 0.96) + 0.05 * k)))
			draw_polygon(pts, PackedColorArray([col]), uv, tex)
		else:
			Kit.bust_figure(self, r.grow_individual(-r.size.y * SLANT, 0, -r.size.y * SLANT, -4), Color("30262c") if is_locked else T.PAPER_MUTE)
		if is_locked:
			Kit.lock_icon(self, r.get_center(), r.size.y * 0.24, T.PAPER_MUTE)
		if not Kit.favorite_variants(id).is_empty():
			Stars.star(self, r.position + Vector2(20, 19), 9.0, T.GOLD)
		if r.size.y >= 84.0:
			var f := T.font(&"display")
			var px := Kit.fit_px(f, Kit.char_name(id), roundi(r.size.y * 0.2), r.size.x * 0.86)
			var base := Vector2(r.get_center().x - r.size.y * SLANT * 0.36, r.end.y - r.size.y * 0.13)
			var strip := PackedVector2Array([q[3].lerp(q[0], 0.26), q[2].lerp(q[1], 0.26), q[2], q[3]])
			draw_colored_polygon(strip, Color(T.INK, 0.82))
			Kit.text_c(self, f, base, Kit.char_name(id), px, T.PAPER_MUTE if is_locked else T.PAPER)
	var line := q.duplicate()
	line.append(q[0])
	draw_polyline(line, Color(T.PAPER, 0.22), 1.5, true)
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
