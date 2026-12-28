extends Control
## Crisp vector cards, independent of game logic. Negative card id means face down.

const L := preload("res://UI/Screens/lounge_style.gd")
const T := preload("res://UI/theme/ui_theme.gd")
const RANKS := ["2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "A"]

var card_id := -1
var flip := 1.0:
	set(value):
		flip = value
		queue_redraw()


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)
	queue_redraw()


func reveal(id: int, animate: bool = true) -> void:
	card_id = id
	if animate and not T.reduced_motion():
		flip = 0.0
		create_tween().tween_property(self, "flip", 1.0, 0.28).set_trans(Tween.TRANS_SINE)
	else:
		flip = 1.0
	queue_redraw()


func _draw() -> void:
	var sx := maxf(0.06, absf(flip * 2.0 - 1.0))
	draw_set_transform(Vector2(size.x * (1.0 - sx) * 0.5, 0), 0, Vector2(size.x / 80.0 * sx, size.y / 112.0))
	var rect := Rect2(0, 0, 80, 112)
	var shadow := L.box(Color(0, 0, 0, 0.3), Color(0, 0, 0, 0), 0, 7)
	draw_style_box(shadow, Rect2(Vector2(1, 4), Vector2(82, 114)))
	var hidden := card_id < 0 or flip < 0.5
	draw_style_box(L.box(Color("f3ecdc") if not hidden else Color("351627"), Color("c8b79b"), 0, 6), rect)
	if hidden:
		draw_style_box(L.box(Color("492135"), L.GOLD_DIM, 0, 4), rect.grow(-6))
		for x in range(12, 75, 10):
			for y in range(12, 105, 10):
				draw_circle(Vector2(x, y), 1, Color(L.GOLD, 0.22))
		var diamond := PackedVector2Array([Vector2(40, 28), Vector2(59, 56), Vector2(40, 84), Vector2(21, 56), Vector2(40, 28)])
		draw_polyline(diamond, L.GOLD, 1.2, true)
		draw_string(T.font(&"display"), Vector2(30, 63), "V", HORIZONTAL_ALIGNMENT_CENTER, 20, 24, L.GOLD)
	else:
		var rank := posmod(card_id, 13)
		var suit := posmod(card_id / 13, 4)
		var ink := Color("982e40") if suit in [1, 2] else Color("25232b")
		draw_string(T.font(&"strong"), Vector2(6, 21), RANKS[rank], HORIZONTAL_ALIGNMENT_LEFT, -1, 18, ink)
		_suit(Vector2(12, 31), 5, suit, ink)
		draw_string(T.font(&"strong"), Vector2(56, 105), RANKS[rank], HORIZONTAL_ALIGNMENT_CENTER, 19, 16, ink)
		if rank == 12:
			_suit(Vector2(40, 59), 19, suit, ink)
		elif rank >= 9:
			draw_style_box(L.box(Color("e7dcc6"), Color("cab48e"), 0, 2), Rect2(24, 25, 34, 65))
			var crown := PackedVector2Array([Vector2(27, 39), Vector2(30, 28), Vector2(35, 34), Vector2(40, 24), Vector2(45, 34), Vector2(51, 28), Vector2(54, 39)])
			draw_colored_polygon(crown, L.GOLD_DIM)
			_suit(Vector2(40, 59), 12, suit, ink)
			draw_string(T.font(&"display"), Vector2(30, 84), RANKS[rank], HORIZONTAL_ALIGNMENT_CENTER, 20, 20, ink)
		else:
			var n := rank + 2
			for i in n:
				var columns := 1 if n <= 3 else 2
				var rows := ceili(float(n) / float(columns))
				var x := 40.0 if columns == 1 else 28.0 + (i % 2) * 24.0
				var y := 32.0 + (i / columns) * (48.0 / maxi(1, rows - 1))
				_suit(Vector2(x, y), 5.5, suit, ink)
	draw_set_transform(Vector2.ZERO)


func _suit(at: Vector2, r: float, suit: int, color: Color) -> void:
	match suit:
		0: # clubs
			draw_circle(at + Vector2(0, -r * 0.5), r * 0.55, color)
			draw_circle(at + Vector2(-r * 0.5, r * 0.22), r * 0.55, color)
			draw_circle(at + Vector2(r * 0.5, r * 0.22), r * 0.55, color)
			draw_colored_polygon(PackedVector2Array([at + Vector2(-r * 0.4, r), at + Vector2(0, 0), at + Vector2(r * 0.4, r)]), color)
		1: # diamonds
			draw_colored_polygon(PackedVector2Array([at + Vector2(0, -r), at + Vector2(r * 0.7, 0), at + Vector2(0, r), at + Vector2(-r * 0.7, 0)]), color)
		2: # hearts
			draw_circle(at + Vector2(-r * 0.4, -r * 0.35), r * 0.57, color)
			draw_circle(at + Vector2(r * 0.4, -r * 0.35), r * 0.57, color)
			draw_colored_polygon(PackedVector2Array([at + Vector2(-r * 0.9, -r * 0.1), at + Vector2(r * 0.9, -r * 0.1), at + Vector2(0, r)]), color)
		_: # spades
			draw_circle(at + Vector2(-r * 0.4, r * 0.2), r * 0.55, color)
			draw_circle(at + Vector2(r * 0.4, r * 0.2), r * 0.55, color)
			draw_colored_polygon(PackedVector2Array([at + Vector2(-r * 0.9, r * 0.2), at + Vector2(0, -r), at + Vector2(r * 0.9, r * 0.2)]), color)
			draw_colored_polygon(PackedVector2Array([at + Vector2(-r * 0.4, r), at, at + Vector2(r * 0.4, r)]), color)
