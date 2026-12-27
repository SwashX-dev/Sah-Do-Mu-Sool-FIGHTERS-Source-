extends Control
## One player in the room: painted art, name, character, rarity, ready state and ping.

const T := preload("res://UI/theme/ui_theme.gd")
const Badge := preload("res://UI/widgets/player_badge.gd")
const Art := preload("res://UI/widgets/character_art.gd")

var slot := 0
var _info: Dictionary = {}
var _local := false
var _host := false
var _ping := 0
var _quality := -1
var _art: Art
var _front: Control


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(360, 420)
	clip_contents = true


func _ready() -> void:
	_art = Art.new()
	T.full(_art)
	_art.offset_top = 28
	_art.offset_left = 8
	_art.offset_right = -8
	add_child(_art)
	_front = Control.new()
	_front.mouse_filter = Control.MOUSE_FILTER_IGNORE
	T.full(_front)
	_front.draw.connect(_draw_front)
	add_child(_front)
	resized.connect(_redraw)


func show_player(info: Dictionary, local: bool, host: bool) -> void:
	_info = info
	_local = local
	_host = host
	var id := String(info.get("char", ""))
	if _art.char_id != id:
		_art.show_character(id)
	_redraw()


func set_ping(ms: int, quality: int) -> void:
	_ping = ms
	_quality = quality
	_redraw()


func _redraw() -> void:
	queue_redraw()
	if _front != null:
		_front.queue_redraw()


func _text(text: String, at: Vector2, style: StringName, col: Color, width: float, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var f := T.style_font(style)
	var px := T.fs(style)
	while px > 16 and f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > width:
		px -= 1
	_front.draw_string(f, at, text, align, width, px, col)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(T.INK_2, 0.88 if _info.is_empty() else 0.62))


func _draw_front() -> void:
	var w := size.x
	var h := size.y
	var tint := T.player_color(slot)
	if _info.is_empty():
		_front.draw_rect(Rect2(Vector2.ONE, size - Vector2.ONE * 2.0), T.LINE, false, 2.0)
		T.draw_stitched_rect(_front, Rect2(Vector2.ZERO, size), T.LINE, 10.0)
		_text("Open slot", Vector2(32, h * 0.5), &"h2", T.PAPER_MUTE, w - 64)
		_text("Waiting for a player", Vector2(32, h * 0.5 + 40), &"small", T.PAPER_MUTE, w - 64)
		return
	_front.draw_rect(Rect2(0, 0, w, 6), tint)
	_text("Player %d%s" % [slot + 1, ", host" if _host else ""], Vector2(28, 48), &"small", T.PAPER_DIM, w * 0.55)
	var connected := bool(_info.get("connected", true))
	if not _local and connected and _quality >= 0:
		_text("%d ms" % _ping, Vector2(w - 208, 48), &"small", T.PAPER, 130, HORIZONTAL_ALIGNMENT_RIGHT)
		for i in 4:
			var bh := 8.0 + i * 6.0
			var bars := 4 if _ping < 60 else (3 if _ping < 110 else (2 if _ping < 180 else 1))
			_front.draw_rect(Rect2(w - 66 + i * 10, 50 - bh, 6, bh), T.PAPER if i < bars else T.LINE)
	if not T.portrait(_art.char_id, "select"):
		# No art yet: the initial, set large behind the plate.
		_text(_art.char_id.left(1).to_upper(), Vector2(28, h - 240), &"hero", T.LINE, w - 56)
	# Name plate over the lower part of the art.
	var plate := Rect2(0, h - 210, w, 210)
	_front.draw_rect(plate, Color(T.INK, 0.90))
	T.draw_double(_front, Vector2(0, plate.position.y), Vector2(w, plate.position.y), T.LINE, -7.0)
	_text(String(_info.get("name", "Player")), Vector2(28, h - 142), &"h2", T.PAPER, w - 56)
	var rarity := String(_info.get("rarity", ""))
	_front.draw_rect(Rect2(28, h - 116, 10, 22), Badge.rarity_color(rarity))
	_text(Badge.describe(String(_info.get("char", "")), rarity), Vector2(50, h - 97), &"small", T.PAPER_DIM, w - 78)
	var state := Rect2(28, h - 72, w - 56, 48)
	var is_ready := bool(_info.get("ready", false))
	if not connected:
		_state_text("Disconnected", state, T.PAPER_MUTE)
	elif is_ready:
		_front.draw_rect(state, T.PAPER)
		_state_text("Ready", state, T.INK)
	else:
		_front.draw_rect(state, T.LINE, false, 2.0)
		_state_text("Not ready", state, T.PAPER_DIM)


func _state_text(text: String, r: Rect2, col: Color) -> void:
	var f := T.style_font(&"h3")
	var px := mini(T.fs(&"h3"), 36)
	_front.draw_string(f, Vector2(r.position.x, r.get_center().y + (f.get_ascent(px) - f.get_descent(px)) * 0.5), text, HORIZONTAL_ALIGNMENT_CENTER, r.size.x, px, col)
