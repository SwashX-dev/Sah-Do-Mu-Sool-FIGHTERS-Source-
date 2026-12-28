extends Button
## One of six focusable seats. Team, input, CPU level and readiness remain readable over portrait art.

const T := preload("res://UI/theme/ui_theme.gd")
const Badge := preload("res://UI/widgets/player_badge.gd")
const Art := preload("res://UI/widgets/character_art.gd")
const Model := preload("res://Scripts/meta/match_rules.gd")

var slot := 0
var empty_hint := "Add a CPU"
var _info: Dictionary = {}
var _local := false
var _host := false
var _problem := ""
var _ping := 0
var _quality := -1
var _art: Art
var _front: Control


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(300, 264)
	clip_contents = true
	flat = true
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func _ready() -> void:
	for style: StringName in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]:
		add_theme_stylebox_override(style, StyleBoxEmpty.new())
	_art = Art.new()
	T.full(_art)
	_art.offset_top = 32
	_art.offset_left = 74
	_art.offset_bottom = -65
	add_child(_art)
	_art.show_character(str(_info.get("char", "")), "bust")
	_front = Control.new()
	_front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	T.full(_front)
	_front.draw.connect(_draw_front)
	add_child(_front)
	resized.connect(_redraw)
	focus_entered.connect(_redraw)
	focus_exited.connect(_redraw)
	mouse_entered.connect(func() -> void:
		if not disabled:
			grab_focus()
		_redraw())
	mouse_exited.connect(_redraw)


## `problem` says why the match rules reject this fighter. The seat is marked until another one is chosen.
func show_player(info: Dictionary, local: bool, host: bool, problem: String = "") -> void:
	_info = info.duplicate(true)
	_local = local
	_host = host
	_problem = problem
	var id := str(info.get("char", ""))
	if _art != null and _art.char_id != id:
		_art.show_character(id, "bust")
	tooltip_text = "Open slot. " + empty_hint if info.is_empty() else "%s: %s. %s" % [
		str(info.get("name", "Player")), _fighter_text(),
		problem if not problem.is_empty() else team_text(int(info.get("team", 0)))]
	_redraw()


func _fighter_text() -> String:
	var id := str(_info.get("char", ""))
	if id == "random":
		return "Random fighter"
	var custom: Variant = _info.get("custom", {})
	if custom is Dictionary and not custom.is_empty():
		return "%s, Custom fighter" % str(custom.get("name", "Custom"))
	return Badge.describe(id, str(_info.get("rarity", "standard")))


## The same words as in the match and the results. The colour of a team can change with the settings.
static func team_text(team: int) -> String:
	return "Free-for-all" if team <= 0 else "Team %d" % team


func set_ping(ms: int, quality: int) -> void:
	_ping = ms
	_quality = quality
	_redraw()


func _redraw() -> void:
	queue_redraw()
	if _front != null:
		_front.queue_redraw()


func _text(words: String, at: Vector2, style: StringName, col: Color, width: float, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var font := T.style_font(style)
	var px := T.fs(style)
	while px > 16 and font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > width:
		px -= 1
	_front.draw_string(font, at, words, align, width, px, col)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(T.INK_4 if has_focus() else T.INK_2, 0.94))


func _draw_front() -> void:
	var w := size.x
	var h := size.y
	var tint := T.player_color(slot)
	var team := int(_info.get("team", 0))
	if team > 0:
		tint = T.player_color(team - 1)
	_front.draw_rect(Rect2(0, 0, w, 5), tint if not _info.is_empty() else T.LINE)
	if has_focus() and not disabled:
		T.draw_focus(_front, Rect2(2, 2, w - 4, h - 4))
	if _info.is_empty():
		T.draw_stitched_rect(_front, Rect2(8, 8, w - 16, h - 16), T.LINE, 10.0)
		_text("%02d" % (slot + 1), Vector2(24, 52), &"num", T.PAPER_MUTE, w - 48)
		_text("OPEN SLOT", Vector2(24, h * 0.54), &"h2", T.PAPER_DIM, w - 48)
		_text(empty_hint, Vector2(24, h * 0.54 + 38), &"small", T.PAPER_MUTE, w - 48)
		return
	var cpu := str(_info.get("kind", "human")) == "cpu"
	var role := "CPU" if cpu else ("YOU" if _local else "PLAYER")
	_text("%02d / %s%s" % [slot + 1, role, " / HOST" if _host else ""], Vector2(22, 36), &"small", T.PAPER, w - 44)
	_text(team_text(team), Vector2(22, 68), &"small", tint.lightened(0.25), w - 44)
	var detail := str(_info.get("difficulty", "normal")).capitalize() if cpu else str(_info.get("device_label", ""))
	if detail.is_empty() and not _local and _quality >= 0:
		detail = "%d ms" % _ping
	_text(detail, Vector2(22, 100), &"small", T.PAPER_DIM, w * 0.52)
	var plate_y := h - 135.0
	_front.draw_rect(Rect2(0, plate_y, w, h - plate_y), Color(T.INK, 0.94))
	_front.draw_line(Vector2(20, plate_y), Vector2(w - 20, plate_y), T.LINE, 1.0)
	_text(str(_info.get("name", "Player")), Vector2(22, plate_y + 40), &"h3", T.PAPER, w - 44)
	_text(_fighter_text(), Vector2(22, plate_y + 71), &"small", T.PAPER_DIM, w - 44)
	var connected := bool(_info.get("connected", true))
	var ready := bool(_info.get("ready", false))
	var state := "RECONNECTING" if not connected else ("CPU READY" if cpu else ("READY" if ready else "NOT READY"))
	var col := T.PAPER if connected and ready else T.PAPER_MUTE
	if not _problem.is_empty():
		state = "NOT ALLOWED BY THE RULES"
		col = T.RED_HOT
	_front.draw_rect(Rect2(22, h - 41, 7, 18), tint if connected and ready else T.LINE)
	_text(state, Vector2(39, h - 24), &"small", col, w - 61)
