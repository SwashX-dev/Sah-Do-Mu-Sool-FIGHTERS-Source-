extends Button
## One arena in a grid: picture, name, favorite mark and the players who voted for it.

const T := preload("res://UI/theme/ui_theme.gd")

signal star_pressed

const NAME_H := 46.0
const BADGE := 38.0

var id := ""
var title := ""
var favorite := false:
	set(v):
		favorite = v
		queue_redraw()
## Picked by this player, or part of the map pool.
var marked := false:
	set(v):
		marked = v
		queue_redraw()
var picture: Texture2D = null:
	set(v):
		picture = v
		queue_redraw()
## [slot, character, confirmed] of everybody who voted for this arena.
var votes: Array = []:
	set(v):
		if v != votes:
			votes = v
			queue_redraw()


func setup(arena_id: String, arena_name: String, height: float) -> void:
	id = arena_id
	title = arena_name
	accessibility_name = arena_name
	custom_minimum_size = Vector2(0, height)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clip_contents = false
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func _ready() -> void:
	for style: StringName in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]:
		add_theme_stylebox_override(style, StyleBoxEmpty.new())
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	mouse_entered.connect(func() -> void:
		if not disabled:
			grab_focus())


func star_rect() -> Rect2:
	return Rect2(size.x - NAME_H, size.y - NAME_H, NAME_H, NAME_H)


func _gui_input(e: InputEvent) -> void:
	var b := e as InputEventMouseButton
	if b != null and b.button_index == MOUSE_BUTTON_LEFT and star_rect().has_point(b.position) and not disabled:
		if b.pressed:
			star_pressed.emit()
		accept_event()


func _draw() -> void:
	var on := has_focus()
	var photo := Rect2(0, 0, size.x, size.y - NAME_H)
	draw_rect(Rect2(Vector2.ZERO, size), T.INK_3)
	if picture != null:
		cover(self, picture, photo, Color.WHITE if on or marked or not votes.is_empty() else Color(0.74, 0.72, 0.72))
	draw_rect(Rect2(0, photo.end.y, size.x, NAME_H), T.INK_4 if on else T.INK_2)
	var font := T.font(&"display")
	var px := T.scaled(26)
	while px > 15 and font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > size.x - NAME_H - 20.0:
		px -= 1
	draw_string(font, Vector2(12, photo.end.y + (NAME_H + font.get_ascent(px) - font.get_descent(px)) * 0.5), title, HORIZONTAL_ALIGNMENT_LEFT, size.x - NAME_H - 12.0, px, T.PAPER if on or marked else T.PAPER_DIM)
	star(self, star_rect().get_center(), 11.0, favorite, T.PAPER if favorite or on else T.PAPER_MUTE)
	for i in votes.size():
		badge(self, Rect2(8.0 + i * (BADGE + 4.0), 8.0, BADGE, BADGE), votes[i][0], votes[i][1], votes[i][2])
	draw_rect(Rect2(Vector2.ONE, size - Vector2(2, 2)), T.RED if marked else T.LINE, false, 4.0 if marked else 2.0)
	if on:
		T.draw_focus(self, Rect2(Vector2.ZERO, size).grow(-3.0))


## Fills `rect` with the middle of the picture.
static func cover(canvas: CanvasItem, tex: Texture2D, rect: Rect2, tint: Color = Color.WHITE) -> void:
	var full := tex.get_size()
	var part := rect.size / maxf(rect.size.x / full.x, rect.size.y / full.y)
	canvas.draw_texture_rect_region(tex, rect, Rect2((full - part) * 0.5, part), tint)


static func star(canvas: CanvasItem, at: Vector2, radius: float, filled: bool, color: Color) -> void:
	var points := PackedVector2Array()
	for i in 10:
		points.append(at + Vector2.from_angle(-PI / 2.0 + i * PI / 5.0) * (radius if i % 2 == 0 else radius * 0.44))
	if filled:
		canvas.draw_colored_polygon(points, color)
	points.append(points[0])
	canvas.draw_polyline(points, color, 2.0, true)


## The fighter of a player inside a frame of their colour. The seat number says the same without colour,
## a full frame means the vote is confirmed.
static func badge(canvas: CanvasItem, rect: Rect2, slot: int, char_id: String, confirmed: bool) -> void:
	var tint := T.player_color(slot)
	canvas.draw_rect(rect, T.INK)
	var icon := T.portrait(char_id, "icon")
	if icon != null:
		canvas.draw_texture_rect(icon, rect.grow(-3.0), false, Color.WHITE if confirmed else Color(0.8, 0.8, 0.8))
	var px := int(rect.size.y * 0.42)
	var tag := Rect2(rect.end - Vector2(px * 0.8, px), Vector2(px * 0.8, px))
	canvas.draw_rect(tag, tint)
	canvas.draw_string(T.font(&"num"), Vector2(tag.position.x, tag.end.y - px * 0.14), str(slot + 1), HORIZONTAL_ALIGNMENT_CENTER, tag.size.x, px, T.INK)
	if confirmed:
		canvas.draw_rect(rect.grow(-1.5), tint, false, 3.0)
	else:
		canvas.draw_line(Vector2(rect.position.x, rect.end.y), rect.end, tint, 3.0)
