extends Control
## Arena and rules panel. Arena pictures on the left, rule rows and the start button on the right.

const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")

signal changed()
signal start_pressed()

const STOCKS: Array = [1, 2, 3, 4, 5]
const TIMES: Array = [0, 180, 300, 420, 480, 600]
const LEVELS: Array = ["easy", "normal", "hard", "expert", "nightmare"]
const WEAPON_INTERVALS := [0, 10, 20, 30] # Off is a switch, not a zero-second respawn.

var mode := "solo"
var focus := 0
var _arenas: PackedStringArray = []
var _v := {"arena": "dojo", "stocks": 3, "time": 420, "balanced": false, "difficulty": "normal",
	"weapons": true, "weapon_interval": 20}
var _rows: Array[String] = []
var _hover := -1


func setup(m: String, args: Dictionary) -> void:
	mode = m
	_arenas = Kit.content().call("arena_ids")
	if not _arenas.is_empty() and not _arenas.has(_v["arena"]):
		_v["arena"] = _arenas[0]
	_v["difficulty"] = str(args.get("difficulty", "normal"))
	apply(args.get("settings", {}))
	_rows = ["arena"]
	if mode == "solo":
		_rows.append("difficulty")
	if mode != "training":
		_rows.append_array(["stocks", "time"])
	else:
		_v["time"] = 0
	_rows.append("balanced")
	if mode != "online":
		_rows.append_array(["weapons", "start"])
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	focus = _rows.size() - 1 if mode != "online" else 0


func values() -> Dictionary:
	return _v.duplicate()


func apply(s: Dictionary) -> void:
	for k: String in _v:
		if s.has(k):
			_v[k] = int(s[k]) if k in ["stocks", "time", "weapon_interval"] else s[k]
	queue_redraw()


func summary() -> String:
	var parts := PackedStringArray([_text("arena")])
	if mode == "solo":
		parts.append(_text("difficulty"))
	if mode != "training":
		parts.append("%d stock%s" % [_v["stocks"], "" if _v["stocks"] == 1 else "s"])
		parts.append(_text("time"))
	if _v["balanced"]:
		parts.append("Balanced")
	parts.append("Weapons " + _text("weapons"))
	return "   ".join(parts)


func _text(k: String) -> String:
	match k:
		"arena": return str((Kit.content().call("arena", _v["arena"]) as Dictionary).get("name", str(_v["arena"]).capitalize()))
		"stocks": return str(_v["stocks"])
		"time": return "No time limit" if int(_v["time"]) == 0 else Kit.clock(int(_v["time"]))
		"balanced": return "On" if _v["balanced"] else "Off"
		"weapons": return "%d s" % _v["weapon_interval"] if _v["weapons"] else "Off"
		"difficulty": return str(_v["difficulty"]).capitalize()
	return ""


func command(action: String) -> void:
	match action:
		"up", "down":
			focus = posmod(focus + (1 if action == "down" else -1), _rows.size())
			Kit.ui_sound(&"move")
		"left": _change(_rows[focus], -1)
		"right": _change(_rows[focus], 1)
		"accept": start_pressed.emit()
	queue_redraw()


func _change(k: String, dir: int) -> void:
	match k:
		"arena":
			if not _arenas.is_empty():
				_v["arena"] = _arenas[posmod(_arenas.find(_v["arena"]) + dir, _arenas.size())]
		"stocks": _v[k] = STOCKS[posmod(STOCKS.find(_v[k]) + dir, STOCKS.size())]
		"time": _v[k] = TIMES[posmod(maxi(0, TIMES.find(_v[k])) + dir, TIMES.size())]
		"difficulty": _v[k] = LEVELS[posmod(LEVELS.find(_v[k]) + dir, LEVELS.size())]
		"balanced": _v[k] = not _v[k]
		"weapons":
			var current := int(_v["weapon_interval"]) if _v["weapons"] else 0
			var seconds := int(WEAPON_INTERVALS[posmod(WEAPON_INTERVALS.find(current) + dir, WEAPON_INTERVALS.size())])
			_v["weapons"] = seconds > 0
			if seconds > 0:
				_v["weapon_interval"] = seconds
		_: return
	Kit.ui_sound(&"move")
	changed.emit()
	queue_redraw()


func _list_rect() -> Rect2:
	var w := minf(620.0, size.x * 0.36)
	return Rect2(size.x - w - 48.0, 28.0, w, size.y - 52.0)


func _row_rect(i: int) -> Rect2:
	var l := _list_rect()
	var n := _rows.size() - int(_rows.has("start"))
	var bh := (72.0 if n >= 6 else 84.0) if mode != "online" else 0.0
	var h := minf(58.0, (l.size.y - bh - 12.0) / float(n))
	if _rows[i] == "start":
		return Rect2(l.position.x, l.end.y - bh, l.size.x, bh)
	return Rect2(l.position.x, l.position.y + h * float(i), l.size.x, h - 4.0)


func _arena_rect(i: int) -> Rect2:
	var full := size.x - _list_rect().size.x - 48.0 - 64.0 - 48.0
	var n := maxi(1, _arenas.size())
	var sel := maxi(0, _arenas.find(_v["arena"]))
	var gap := 12.0
	# The chosen arena opens wide, the others stay as narrow strips.
	var thin := clampf((full * 0.42 - gap * float(n)) / float(maxi(1, n - 1)), 40.0, 150.0)
	var wide := full - (thin + gap) * float(n - 1)
	var x := 48.0
	for k in i:
		x += (wide if k == sel else thin) + gap
	return Rect2(x, 28.0, wide if i == sel else thin, size.y - 52.0)


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion:
		var p := (e as InputEventMouseMotion).position
		for i in _rows.size():
			if _row_rect(i).has_point(p) and focus != i:
				focus = i
				Kit.ui_sound(&"move")
				queue_redraw()
	var b := e as InputEventMouseButton
	if b == null or not b.pressed or b.button_index != MOUSE_BUTTON_LEFT:
		return
	for i in _arenas.size():
		if _arena_rect(i).has_point(b.position) and _v["arena"] != _arenas[i]:
			_v["arena"] = _arenas[i]
			Kit.ui_sound(&"move")
			changed.emit()
	for i in _rows.size():
		var r := _row_rect(i)
		if r.has_point(b.position):
			if _rows[i] == "start":
				start_pressed.emit()
			else:
				_change(_rows[i], -1 if b.position.x < r.position.x + r.size.x * 0.66 else 1)
	queue_redraw()
	accept_event()


func _draw() -> void:
	if size.x < 400.0 or size.y < 200.0 or _rows.is_empty():
		return
	draw_rect(Rect2(Vector2.ZERO, size), T.INK_2)
	T.draw_double(self, Vector2(0, 2), Vector2(size.x, 2), Color(T.PAPER, 0.35), -8.0)
	for i in _arenas.size():
		_draw_arena(i)
	var labels := {"arena": "Arena", "difficulty": "Difficulty", "stocks": "Stocks", "time": "Time", "balanced": "Balanced stats", "weapons": "Weapon spawns"}
	for i in _rows.size():
		var r := _row_rect(i)
		var on := i == focus
		if _rows[i] == "start":
			if r.size.y < 10.0:
				continue
			draw_rect(r, T.RED_HOT if on else T.RED_DEEP)
			T.draw_stitched_rect(self, r, Color(T.PAPER, 0.5), 7.0)
			Kit.text_c(self, T.font(&"poster"), r.get_center(), "START MATCH", 42, T.PAPER)
			if on:
				T.draw_focus(self, r.grow(-1.0))
			continue
		if on:
			draw_rect(r, T.INK_4)
			draw_rect(Rect2(r.position, Vector2(6, r.size.y)), T.RED)
		draw_line(Vector2(r.position.x, r.end.y + 1.0), Vector2(r.end.x, r.end.y + 1.0), T.LINE_SOFT, 1.0)
		var f := T.style_font(&"label")
		var px := mini(T.fs(&"label"), int(r.size.y * 0.65))
		px = Kit.fit_px(f, labels[_rows[i]], px, r.size.x * 0.42 - 28.0)
		var ty := r.get_center().y + (f.get_ascent(px) - f.get_descent(px)) * 0.5
		draw_string(f, Vector2(r.position.x + 22.0, ty), labels[_rows[i]], HORIZONTAL_ALIGNMENT_LEFT, -1, px, T.PAPER if on else T.PAPER_DIM)
		var vx := r.position.x + r.size.x * 0.42
		var vr := Rect2(vx, r.position.y, r.end.x - vx - 14.0, r.size.y)
		var text := _text(_rows[i])
		Kit.text_c(self, f, vr.get_center(), text, Kit.fit_px(f, text, px, vr.size.x - 64.0), T.PAPER)
		for d: float in [-1.0, 1.0]:
			var c := Vector2(vr.position.x + 14.0 if d < 0.0 else vr.end.x - 14.0, vr.get_center().y)
			draw_polyline(PackedVector2Array([c + Vector2(-4.0 * d, -9), c + Vector2(5.0 * d, 0), c + Vector2(-4.0 * d, 9)]), T.PAPER if on else T.PAPER_MUTE, 3.0, true)


func _draw_art(tex: Texture2D, r: Rect2, on: bool) -> void:
	var ts := tex.get_size()
	var k := maxf(r.size.x / ts.x, r.size.y / ts.y)
	var src := r.size / k
	draw_texture_rect_region(tex, r, Rect2((ts - src) * 0.5, src), Color.WHITE if on else Color(0.45, 0.42, 0.42))


func _draw_arena(i: int) -> void:
	var r := _arena_rect(i)
	var id := _arenas[i]
	var on: bool = id == _v["arena"]
	var a: Dictionary = Kit.content().call("arena", id)
	draw_rect(r, Color("1a1216"))
	var dir := str(Kit.content().call("arena_dir", id))
	var thumbnail := T.art(dir.path_join(str(a["thumbnail"]))) if a.has("thumbnail") else null
	var drew := thumbnail != null
	if drew:
		_draw_art(thumbnail, r, on)
	else:
		for l: Dictionary in a.get("layers", []):
			if str(l.get("blend", "mix")) != "mix":
				continue
			var tex := T.art(dir.path_join(str(l.get("file", ""))))
			if tex != null:
				_draw_art(tex, r, on)
				drew = true
	# The platform layout, to scale. Useful with artwork too, so it always shows for the chosen arena.
	if on or not drew:
		var blast: Array = a.get("camera", [-1100, -800, 1100, 400])
		var span := float(blast[2]) - float(blast[0])
		var k := minf(r.size.x * 0.96 / span, r.size.y * 0.7 / 800.0)
		var o := Vector2(r.get_center().x, r.position.y + r.size.y * 0.66)
		var col := Color(T.PAPER, 0.9 if on else 0.35)
		for s: Array in a.get("solids", []):
			var b := Rect2(o + Vector2(float(s[0]), float(s[1])) * k, Vector2(float(s[2]), float(s[3])) * k).intersection(r)
			if not drew:
				draw_rect(b, Color(T.RED, 0.9 if on else 0.4))
			draw_line(b.position + Vector2(0, 2), Vector2(b.end.x, b.position.y + 2), Color(T.INK, 0.6), 6.0)
			draw_line(b.position, Vector2(b.end.x, b.position.y), col, 3.0)
		for p: Array in a.get("platforms", []):
			var at := o + Vector2(float(p[0]), float(p[1])) * k
			draw_line(at + Vector2(0, 2), at + Vector2(float(p[2]) * k, 2), Color(T.INK, 0.6), 6.0)
			draw_line(at, at + Vector2(float(p[2]) * k, 0), col, 3.0)
	if on:
		draw_rect(Rect2(r.position.x, r.end.y - 58.0, r.size.x, 58.0), Color(T.INK, 0.86))
		var f := T.font(&"display")
		var name_text := str(a.get("name", id.capitalize()))
		draw_string(f, Vector2(r.position.x + 18.0, r.end.y - 19.0), name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, Kit.fit_px(f, name_text, 36, r.size.x - 36.0), T.PAPER)
		draw_rect(r, T.PAPER, false, 3.0)
	else:
		draw_rect(r, T.LINE, false, 2.0)
