extends Control
## Variant picker: one diamond per rarity in tier order. Owned variants are filled, missing ones are hollow.

const T = preload("res://UI/theme/ui_theme.gd")
const Rarity = preload("res://UI/widgets/rarity.gd")

signal picked(id: String)

var ids: PackedStringArray = []
var owned: PackedStringArray = []
var current := "standard"
var focused := false: set = set_focused
var mirrored := false
var _clock := 0.0


func _ready() -> void:
	ids = Rarity.ids()
	custom_minimum_size = Vector2(280, 74)


func set_focused(v: bool) -> void:
	focused = v
	queue_redraw()


func show_variants(have: PackedStringArray, cur: String) -> void:
	owned = have
	current = cur
	queue_redraw()


## The next owned variant in a direction.
func step(dir: int) -> String:
	var i := owned.find(current)
	return current if owned.is_empty() else owned[posmod(maxi(i, 0) + dir, owned.size())]


func _spot(i: int) -> Vector2:
	var pitch := minf(32.0, (size.x - 60.0) / float(maxi(1, ids.size())))
	var x := 30.0 + pitch * (float(i) + 0.5)
	if mirrored:
		x = size.x - 30.0 - pitch * (float(ids.size() - 1 - i) + 0.5)
	return Vector2(x, size.y - 19.0)


func _gui_input(e: InputEvent) -> void:
	var b := e as InputEventMouseButton
	if b == null or not b.pressed or b.button_index != MOUSE_BUTTON_LEFT:
		return
	var first := _spot(0).x - 32.0
	var last := _spot(ids.size() - 1).x + 32.0
	if absf(b.position.x - first) < 15.0:
		picked.emit(step(-1))
	elif absf(b.position.x - last) < 15.0:
		picked.emit(step(1))
	else:
		for i in ids.size():
			if owned.has(ids[i]) and _spot(i).distance_to(b.position) < 17.0:
				picked.emit(ids[i])
	accept_event()


func _process(delta: float) -> void:
	_clock += delta
	if current == "mythical" and is_visible_in_tree():
		queue_redraw()


func _draw() -> void:
	if ids.is_empty() or owned.is_empty():
		return
	var f := T.font(&"display")
	var px := 30
	var col := Rarity.color(current, _clock)
	var text := Rarity.label(current)
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var m := 1.0
	m = float(Rarity.info(current).get("multiplier", 1.0))
	var note := "%.2fx" % m
	var nf := T.font(&"num")
	var nw := nf.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
	var x := size.x - w - nw - 14.0 if mirrored else 0.0
	draw_string(f, Vector2(x, 28), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col.lightened(0.25) if Rarity.tier(current) in [0, 1] else col)
	draw_string(nf, Vector2(x + w + 14.0, 28), note, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, T.PAPER_DIM)
	for i in ids.size():
		var c := _spot(i)
		var on := ids[i] == current
		var s := 12.0 if on else 8.0
		var d := PackedVector2Array([c + Vector2(0, -s), c + Vector2(s, 0), c + Vector2(0, s), c + Vector2(-s, 0)])
		if owned.has(ids[i]):
			draw_colored_polygon(d, Rarity.color(ids[i], _clock))
		d.append(d[0])
		draw_polyline(d, T.PAPER if on else (Color(T.PAPER, 0.3) if not owned.has(ids[i]) else Color(0, 0, 0, 0)), 2.5 if on else 1.5, true)
	if owned.size() > 1:
		var ac := T.PAPER if focused else T.PAPER_MUTE
		for side: float in [-1.0, 1.0]:
			var ax := (_spot(0).x - 32.0) if side < 0.0 else (_spot(ids.size() - 1).x + 32.0)
			var c := Vector2(ax, size.y - 19.0)
			draw_polyline(PackedVector2Array([c + Vector2(-4.0 * side, -9), c + Vector2(5.0 * side, 0), c + Vector2(-4.0 * side, 9)]), ac, 3.0, true)
