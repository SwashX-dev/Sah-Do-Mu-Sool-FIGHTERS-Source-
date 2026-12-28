extends "res://UI/widgets/screen.gd"
## Player statistics: win rate first, then a table by mode, then results per character.

const LEVELS: Array = [["easy", "Easy"], ["normal", "Normal"], ["hard", "Hard"], ["expert", "Expert"], ["nightmare", "Nightmare"]]
const METRICS: Array = [["Matches", "matches"], ["Wins", "wins"], ["Knockouts", "kos"], ["Falls", "falls"], ["Damage dealt", "damage"], ["Damage received", "damage_taken"], ["Damage avoided", "damage_avoided"], ["Successful combos", "combos"], ["Ultimates used", "ult_uses"], ["Weapons collected", "pickups"], ["Longest combo", "max_combo"], ["Best win streak", "best_streak"], ["Time played", "playtime_seconds"]]

var _scroll: ScrollContainer
var _left: ScrollContainer


func _ready() -> void:
	bg = &"dim"
	header("Statistics")
	footer([[&"nav", "Scroll"], [&"ui_cancel", "Back", App.back]])


func enter(_args: Dictionary) -> void:
	var s := Save.stats()
	var total: Dictionary = s.get("total", {})
	var row := T.hbox(96)
	body().add_child(row)

	var left := T.vbox(8)
	left.custom_minimum_size.x = 480
	var left_scroll := T.scroll(left)
	left_scroll.size_flags_horizontal = Control.SIZE_FILL
	left_scroll.custom_minimum_size.x = 500
	row.add_child(left_scroll)
	_left = left_scroll
	left.add_child(T.label("Win rate", &"body", T.PAPER_DIM))
	left.add_child(T.label("%d%%" % roundi(float(total.get("win_rate", 0.0)) * 100.0), &"hero"))
	var split := Control.new()
	split.custom_minimum_size = Vector2(480, 26)
	split.draw.connect(_draw_split.bind(split, total))
	left.add_child(split)
	var record := T.label("%s wins,  %s losses,  %s draws" % [Coins.grouped(_i(total, "wins")), Coins.grouped(_i(total, "losses")), Coins.grouped(_i(total, "draws"))], &"body", T.PAPER_DIM)
	record.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(record)
	left.add_child(T.spacer(0, 18))
	left.add_child(Belt.make(480))
	left.add_child(T.label("Wins by difficulty", &"h3"))
	var diff: Dictionary = s.get("difficulty_wins", {})
	for l: Array in LEVELS:
		var h := T.hbox(0)
		h.add_child(T.label(String(l[1]), &"body", T.PAPER_DIM))
		h.add_child(T.grow())
		h.add_child(T.label(str(int(diff.get(l[0], 0))), &"body"))
		left.add_child(h)

	var right := T.vbox(0)
	var pad := MarginContainer.new()
	pad.add_theme_constant_override(&"margin_right", 28)
	pad.add_child(right)
	_scroll = T.scroll(pad)
	_scroll.focus_mode = Control.FOCUS_ALL
	row.add_child(_scroll)
	var online: Dictionary = s.get("online", {})
	var solo: Dictionary = s.get("solo", {})
	_line(right, ["", "All", "Online", "Single player"], &"body", T.PAPER_MUTE)
	for e: Array in METRICS:
		var cells: Array = [e[0]]
		for g: Dictionary in [total, online, solo]:
			cells.append(_fmt(String(e[1]), g))
		_line(right, cells, &"num", T.PAPER)
	right.add_child(T.spacer(0, 32))
	right.add_child(T.label("Characters", &"h2"))
	var chars: Dictionary = s.get("chars", {})
	if chars.is_empty():
		var empty := T.label("Play online or in single player to record results.", &"body", T.PAPER_DIM)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		right.add_child(empty)
	_line(right, ["", "Matches", "Wins", "Win rate"], &"body", T.PAPER_MUTE)
	# Keep historical results, then show unplayed fighters in roster order.
	var played: Array = chars.keys()
	played.sort_custom(func(a: String, b: String) -> bool: return _i(chars[a], "matches") > _i(chars[b], "matches"))
	for id in Content.character_ids():
		if not chars.has(id):
			played.append(id)
	for id: String in played:
		var c: Dictionary = chars.get(id, {})
		var matches := _i(c, "matches")
		var rate := "%d%%" % roundi(float(c.get("win_rate", 0.0)) * 100.0) if matches > 0 else "—"
		_line(right, [String(Content.character(id).get("name", id.capitalize())), str(matches), str(_i(c, "wins")), rate], &"num", T.PAPER if matches > 0 else T.PAPER_MUTE)


func first_focus() -> Control:
	return _scroll


func _i(d: Dictionary, key: String) -> int:
	return int(d.get(key, 0))


func _fmt(key: String, g: Dictionary) -> String:
	var v := _i(g, key)
	match key:
		"damage", "damage_taken", "damage_avoided": return Coins.grouped(v) + "%"
		"playtime_seconds": return "%d h %02d m" % [v / 3600, (v / 60) % 60] if v >= 3600 else "%d m" % (v / 60)
	return Coins.grouped(v)


func _line(to: VBoxContainer, cells: Array, style: StringName, col: Color) -> void:
	var h := T.hbox(0)
	h.custom_minimum_size.y = 58
	for i in cells.size():
		var first := i == 0
		var l := T.label(String(cells[i]), &"label" if first else style, T.PAPER_DIM if first else col)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.size_flags_stretch_ratio = 1.4 if first else 1.0
		l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if first else HORIZONTAL_ALIGNMENT_RIGHT
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.add_theme_font_size_override(&"font_size", mini(T.fs(&"label" if first else style), 30))
		h.add_child(l)
	h.draw.connect(func() -> void: h.draw_line(Vector2(0, h.size.y), Vector2(h.size.x, h.size.y), T.LINE, 1.0))
	to.add_child(h)


func _draw_split(c: Control, total: Dictionary) -> void:
	var m := maxf(1.0, float(_i(total, "matches")))
	var w := c.size.x * _i(total, "wins") / m
	var d := c.size.x * _i(total, "draws") / m
	c.draw_rect(Rect2(0, 6, c.size.x, 12), T.LINE_SOFT)
	c.draw_rect(Rect2(0, 6, w, 12), T.RED)
	c.draw_rect(Rect2(w, 6, d, 12), T.PAPER_MUTE)
	T.draw_stitch(c, Vector2(4, 12), Vector2(c.size.x - 4, 12), Color(T.PAPER, 0.3), 1.5)


func _process(delta: float) -> void:
	if _scroll != null and _scroll.has_focus():
		var v := Input.get_axis(&"ui_up", &"ui_down")
		if absf(v) > 0.1:
			_scroll.scroll_vertical += int(v * 900.0 * delta)
			_left.scroll_vertical += int(v * 900.0 * delta)
