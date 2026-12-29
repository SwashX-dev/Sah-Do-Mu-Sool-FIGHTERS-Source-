extends Control
## Arena and rules panel. Arena pictures on the left, rule rows and the start button on the right.

const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const Bank = preload("res://Scripts/match/sprite_bank.gd")
const Catalog = preload("res://Scripts/match/arena_catalog.gd")
const Model = preload("res://Scripts/meta/match_rules.gd")

signal changed()
signal start_pressed()

const STOCKS: Array = [1, 2, 3, 4, 5]
const TIMES: Array = [0, 180, 300, 420, 480, 600]
const LEVELS: Array = ["easy", "normal", "hard", "expert", "nightmare"]
const WEAPON_INTERVALS := [0, 10, 20, 30] # Off is a switch, not a zero-second respawn.
const PAGE_SIZE := 4

var mode := "solo"
var focus := 0
var _arenas: PackedStringArray = []
var _v := {"arena": "dojo", "stocks": 3, "time": 420, "balanced": false, "difficulty": "normal",
	"weapons": true, "weapon_interval": 20, "ultimates": true, "bonuses": true, "friendly_fire": false,
	"no_george": 1, "custom_fighters": true}
var _rows: Array[String] = []
var _hover := -1
var _page := 0
var _arena_images: Dictionary = {}
## Shown instead of the arena while the room votes or draws one.
var arena_note := ""


func setup(m: String, args: Dictionary) -> void:
	mode = m
	# A copy: packed arrays are shared, and Random belongs to this screen only.
	_arenas = (Kit.content().call("arena_ids") as PackedStringArray).duplicate()
	if mode != "online":
		_arenas.append("random")
	if not _arenas.is_empty() and not _arenas.has(_v["arena"]):
		_v["arena"] = _arenas[0]
	_v["difficulty"] = str(args.get("difficulty", "normal"))
	if mode == "online":
		_v["custom_fighters"] = false # until the room says otherwise
	else:
		_v["no_george"] = Kit.clean_no_george(Model.saved().get("no_george", 1))
	apply(args.get("settings", {}))
	_rows.assign(["weapons", "arena"] if mode != "online" else ["arena"])
	if mode == "solo":
		_rows.append("difficulty")
	_rows.append("no_george")
	# Alone, your own fighters are always welcome.
	if mode in ["local", "online"]:
		_rows.append("custom_fighters")
	if mode != "training":
		_rows.append_array(["stocks", "time"])
	else:
		_v["time"] = 0
	_rows.append("balanced")
	if mode != "online":
		_rows.append_array(["bonuses", "ultimates", "weapon_interval", "start"])
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_ARROW
	focus = 0
	_reveal_arena()


func values() -> Dictionary:
	return _v.duplicate()


func apply(s: Dictionary) -> void:
	for k: String in _v:
		if s.has(k):
			_v[k] = int(s[k]) if k in ["stocks", "time", "weapon_interval"] else s[k]
	_v["no_george"] = Kit.clean_no_george(_v["no_george"])
	_v["custom_fighters"] = bool(_v["custom_fighters"])
	if not _arenas.is_empty() and not _arenas.has(str(_v["arena"])):
		_v["arena"] = _arenas[0]
	_reveal_arena()
	queue_redraw()


func summary() -> String:
	var parts := PackedStringArray([arena_note if arena_note != "" else _text("arena")])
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
		"arena": return "Random arena" if _v["arena"] == "random" else str((Kit.content().call("arena", _v["arena"]) as Dictionary).get("name", str(_v["arena"]).capitalize()))
		"stocks": return str(_v["stocks"])
		"time": return "No time limit" if int(_v["time"]) == 0 else Kit.clock(int(_v["time"]))
		"balanced": return "On" if _v["balanced"] else "Off"
		"bonuses", "ultimates": return "On" if _v[k] else "Off"
		"no_george": return Kit.no_george_text(_v[k])
		"custom_fighters": return "Allowed" if _v[k] else "Not allowed"
		"weapons": return "On" if _v["weapons"] else "Off · all fighters"
		"weapon_interval": return "%d s" % _v["weapon_interval"] if _v["weapons"] else "Disabled"
		"difficulty": return str(_v["difficulty"]).capitalize()
	return ""


func command(action: String) -> void:
	if _rows.is_empty():
		return
	match action:
		"up", "down":
			focus = posmod(focus + (1 if action == "down" else -1), _rows.size())
			Kit.ui_sound(&"move")
		"left": _change(_rows[focus], -1)
		"right": _change(_rows[focus], 1)
		"accept":
			if _rows[focus] == "start":
				start_pressed.emit()
			else:
				_change(_rows[focus], 1)
		"page_prev": _turn_page(-1)
		"page_next": _turn_page(1)
	queue_redraw()


func _change(k: String, dir: int) -> void:
	match k:
		"arena":
			if not _arenas.is_empty():
				_v["arena"] = _arenas[posmod(_arenas.find(_v["arena"]) + dir, _arenas.size())]
		"stocks": _v[k] = STOCKS[posmod(STOCKS.find(_v[k]) + dir, STOCKS.size())]
		"time": _v[k] = TIMES[posmod(maxi(0, TIMES.find(_v[k])) + dir, TIMES.size())]
		"difficulty": _v[k] = LEVELS[posmod(LEVELS.find(_v[k]) + dir, LEVELS.size())]
		"balanced", "bonuses", "ultimates", "weapons", "custom_fighters": _v[k] = not _v[k]
		"no_george": _v[k] = posmod(int(_v[k]) + dir, Kit.GEORGE_RULES.size())
		"weapon_interval":
			if not _v["weapons"]:
				return
			var options := [10, 20, 30]
			_v[k] = options[posmod(options.find(int(_v[k])) + dir, options.size())]
		_: return
	_reveal_arena()
	Kit.ui_sound(&"move")
	changed.emit()
	queue_redraw()


## Changes one rule from outside the panel, for example with the shortcut in the fighter step.
func step_rule(k: String, dir: int) -> void:
	_change(k, dir)


func _list_rect() -> Rect2:
	var w := minf(1176, size.x * 0.52) if T.mobile else minf(620.0, size.x * 0.36)
	return Rect2(size.x - w - 48.0, 28.0, w, size.y - 52.0)


func _row_rect(i: int) -> Rect2:
	var l := _list_rect()
	var n := _rows.size() - int(_rows.has("start"))
	var bh := (72.0 if n >= 6 else 84.0) if mode != "online" else 0.0
	if T.mobile:
		# Two columns give each rule a full thumb-sized row. The start target
		# spans both columns and retains the existing controller order.
		if _rows[i] == "start":
			return Rect2(l.position.x, l.end.y - 86, l.size.x, 86)
		var rows := ceili(n / 2.0)
		var width := (l.size.x - 18.0) / 2.0
		var step := (l.size.y - (98 if bh else 0)) / rows
		return Rect2(l.position.x + floorf(float(i) / rows) * (width + 18), l.position.y + (i % rows) * step, width, step - 4)
	var h := minf(58.0, (l.size.y - bh - 12.0) / float(n))
	if _rows[i] == "start":
		return Rect2(l.position.x, l.end.y - bh, l.size.x, bh)
	return Rect2(l.position.x, l.position.y + h * float(i), l.size.x, h - 4.0)


func _arena_rect(i: int) -> Rect2:
	var full := size.x - _list_rect().size.x - 48.0 - 64.0 - 48.0
	if i / PAGE_SIZE != _page or i < 0 or i >= _arenas.size():
		return Rect2()
	var n := mini(PAGE_SIZE, _arenas.size() - _page * PAGE_SIZE)
	var gap := 12.0
	var width := maxf(24.0, (full - gap * float(n - 1)) / float(n))
	return Rect2(48.0 + (width + gap) * float(i % PAGE_SIZE), 28.0, width, size.y - 124.0)


func page_count() -> int:
	return maxi(1, ceili(float(_arenas.size()) / PAGE_SIZE))


func _reveal_arena() -> void:
	_page = maxi(0, _arenas.find(str(_v["arena"]))) / PAGE_SIZE


func _turn_page(dir: int) -> void:
	if _arenas.is_empty():
		return
	_page = posmod(_page + dir, page_count())
	_v["arena"] = _arenas[_page * PAGE_SIZE]
	focus = _rows.find("arena")
	Kit.ui_sound(&"move")
	changed.emit()
	queue_redraw()


func _page_rect(next: bool) -> Rect2:
	var end := _list_rect().position.x - 64.0
	if T.mobile:
		return Rect2(end - 155 if next else 48, size.y - 90, 155, 76)
	return Rect2(end - 100.0 if next else 48.0, size.y - 76.0, 100.0, 48.0)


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
	for next: bool in [false, true]:
		if _page_rect(next).has_point(b.position):
			_turn_page(1 if next else -1)
			accept_event()
			return
	for i in _arenas.size():
		if _arena_rect(i).has_point(b.position) and _v["arena"] != _arenas[i]:
			_v["arena"] = _arenas[i]
			focus = _rows.find("arena")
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
	for i in range(_page * PAGE_SIZE, mini(_arenas.size(), (_page + 1) * PAGE_SIZE)):
		_draw_arena(i)
	for next: bool in [false, true]:
		var r := _page_rect(next)
		draw_rect(r, T.INK_4)
		Kit.text_c(self, T.font(&"display"), r.get_center(), "Next >" if next else "< Prev", 25, T.PAPER)
	var center := Vector2((_page_rect(false).end.x + _page_rect(true).position.x) * 0.5, size.y - 52.0)
	var pages := page_label()
	Kit.text_c(self, T.font(&"num"), center, pages, Kit.fit_px(T.font(&"num"), pages, 24, _page_rect(true).position.x - _page_rect(false).end.x - 16.0), T.PAPER_DIM)
	var labels := {"arena": "Arena", "difficulty": "Difficulty", "stocks": "Stocks", "time": "Time", "balanced": "Base rarity stats", "bonuses": "Gear bonuses", "ultimates": "Ultimates", "weapons": "Weapons (all)", "weapon_interval": "Spawn interval",
		"no_george": "No George Mode", "custom_fighters": "Custom fighters"}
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


func page_label() -> String:
	# Random is a choice, not another installed arena.
	var total := _arenas.size() - int(_arenas.has("random"))
	return "%d arenas   ·   Page %d / %d" % [total, _page + 1, page_count()]


func _arena_art(path: String) -> Texture2D:
	# Use the same imported or loose artwork as the arena view, once per screen.
	if not _arena_images.has(path):
		_arena_images[path] = Bank.load_texture(path)
	return _arena_images[path]


func _draw_art(tex: Texture2D, r: Rect2, on: bool) -> void:
	var ts := tex.get_size()
	var k := maxf(r.size.x / ts.x, r.size.y / ts.y)
	var src := r.size / k
	draw_texture_rect_region(tex, r, Rect2((ts - src) * 0.5, src), Color.WHITE if on else Color(0.64, 0.61, 0.61))


## A portrait crop can hide whole platforms. Keep the full playable layout
## under each picture, with solid ground and pass-through beams distinguished.
func _draw_layout(a: Dictionary, box: Rect2, on: bool) -> void:
	var bounds := Rect2()
	for group: String in ["solids", "platforms"]:
		for piece: Array in a.get(group, []):
			var span := Rect2(piece[0], piece[1], piece[2], piece[3] if group == "solids" else 1)
			bounds = span if not bounds.has_area() else bounds.merge(span)
	if not bounds.has_area():
		return
	var k := minf((box.size.x - 32) / bounds.size.x, (box.size.y - 22) / bounds.size.y)
	var origin := box.get_center() - bounds.get_center() * k
	var line := T.PAPER if on else T.PAPER_MUTE
	for solid: Array in a.get("solids", []):
		var block := Rect2(origin + Vector2(solid[0], solid[1]) * k, Vector2(solid[2], solid[3]) * k)
		draw_rect(block, Color(line, 0.45))
		draw_line(block.position, Vector2(block.end.x, block.position.y), line, 3.0)
	for beam: Array in a.get("platforms", []):
		var start := origin + Vector2(beam[0], beam[1]) * k
		draw_line(start, start + Vector2(beam[2] * k, 0), T.GOLD if on else line, 3.0)


func _draw_arena(i: int) -> void:
	var r := _arena_rect(i)
	var id := _arenas[i]
	var on: bool = id == _v["arena"]
	var a: Dictionary = Kit.content().call("arena", id)
	draw_rect(r, Color("1a1216"))
	if id == "random":
		Kit.text_c(self, T.font(&"poster"), r.get_center() - Vector2(0, 24), "?", 100, T.PAPER)
	var dir := str(Kit.content().call("arena_dir", id))
	if id != "random" and not _arena_images.has(id):
		_arena_images[id] = Catalog.thumbnail(Kit.content(), id)
	var thumbnail: Texture2D = _arena_images.get(id)
	var picture := Rect2(r.position, Vector2(r.size.x, r.size.y - 152.0))
	if thumbnail != null:
		_draw_art(thumbnail, picture, on)
	else:
		for l: Dictionary in a.get("layers", []):
			if str(l.get("blend", "mix")) != "mix":
				continue
			var tex := _arena_art(dir.path_join(str(l.get("file", ""))))
			if tex != null:
				_draw_art(tex, picture, on)
	if id != "random":
		_draw_layout(a, Rect2(r.position.x, picture.end.y, r.size.x, 94.0), on)
	draw_rect(Rect2(r.position.x, r.end.y - 58.0, r.size.x, 58.0), Color(T.INK, 0.86))
	var f := T.font(&"display")
	var name_text := "Random arena" if id == "random" else str(a.get("name", id.capitalize()))
	draw_string(f, Vector2(r.position.x + 12.0, r.end.y - 19.0), name_text, HORIZONTAL_ALIGNMENT_LEFT, -1, Kit.fit_px(f, name_text, 32, r.size.x - 24.0), T.PAPER if on else T.PAPER_DIM)
	if on:
		draw_rect(r, T.PAPER, false, 3.0)
	else:
		draw_rect(r, T.LINE, false, 2.0)
