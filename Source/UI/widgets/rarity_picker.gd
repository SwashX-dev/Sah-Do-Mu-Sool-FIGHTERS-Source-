extends Control
## Variant picker: one diamond per rarity in tier order. Owned variants are filled, missing ones are hollow.

const T = preload("res://UI/theme/ui_theme.gd")
const Rarity = preload("res://UI/widgets/rarity.gd")

signal picked(id: String)

var ids: PackedStringArray = []
var owned: PackedStringArray = []
var favorites: PackedStringArray = []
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
	ids = Rarity.ids()
	owned = []
	for id in ids:
		if have.has(id):
			owned.append(id)
	current = cur
	tooltip_text = "%s · %.2fx · Left / Right to change owned variant" % [Rarity.label(cur), float(Rarity.info(cur).get("multiplier", 1.0))]
	queue_redraw()


## The next owned variant in a direction.
func step(dir: int) -> String:
	var i := owned.find(current)
	return current if owned.is_empty() else owned[posmod(maxi(i, 0) + dir, owned.size())]


func _spot(i: int) -> Vector2:
	var pitch := minf(32.0, (size.x - 48.0) / float(maxi(1, ids.size())))
	var x := (size.x - pitch * ids.size()) * 0.5 + pitch * (float(i) + 0.5)
	return Vector2(x, size.y - 19.0)


func _gui_input(e: InputEvent) -> void:
	var b := e as InputEventMouseButton
	if b == null or not b.pressed or b.button_index != MOUSE_BUTTON_LEFT:
		return
	if ids.is_empty() or b.position.y < size.y - 40.0:
		return
	if b.position.x < 24.0:
		picked.emit(step(-1))
	elif b.position.x > size.x - 24.0:
		picked.emit(step(1))
	else:
		for i in ids.size():
			var hit_width := minf(32.0, (size.x - 48.0) / float(ids.size()))
			if owned.has(ids[i]) and absf(_spot(i).x - b.position.x) <= hit_width * 0.5:
				picked.emit(ids[i])
				break
	accept_event()


func _process(delta: float) -> void:
	if not T.reduced_motion() and not bool(T.setting("reduce_flashing", false)):
		_clock += delta
	if Rarity.animated(current) and is_visible_in_tree() and not T.reduced_motion():
		queue_redraw()


func _draw() -> void:
	if ids.is_empty() or owned.is_empty():
		return
	var f := T.font(&"display")
	var px := 30
	var col := Rarity.text_color(current, _clock)
	var text := Rarity.label(current)
	var m := 1.0
	m = float(Rarity.info(current).get("multiplier", 1.0))
	var note := "%.2fx" % m
	var nf := T.font(&"num")
	var nw := nf.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
	var available := maxf(20.0, size.x - nw - 20.0)
	var measured := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	px = mini(px, floori(float(px) * available / maxf(1.0, measured)))
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var x := size.x - w - nw - 14.0 if mirrored else 0.0
	draw_string(f, Vector2(x, 28), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)
	draw_string(nf, Vector2(x + w + 14.0, 28), note, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, T.PAPER_DIM)
	for i in ids.size():
		var c := _spot(i)
		var on := ids[i] == current
		var radius := minf(10.0, (size.x - 48.0) / float(ids.size()) * 0.38)
		var s := radius if on else radius * 0.72
		var d := PackedVector2Array([c + Vector2(0, -s), c + Vector2(s, 0), c + Vector2(0, s), c + Vector2(-s, 0)])
		if owned.has(ids[i]):
			draw_colored_polygon(d, Rarity.color(ids[i], _clock))
		d.append(d[0])
		draw_polyline(d, T.PAPER if on else (Color(T.PAPER, 0.3) if not owned.has(ids[i]) else Color(0, 0, 0, 0)), 2.5 if on else 1.5, true)
		if favorites.has(ids[i]):
			draw_circle(c + Vector2(0, 13), 2.5, T.GOLD, true, -1.0, true)
	if owned.size() > 1:
		var ac := T.PAPER if focused else T.PAPER_MUTE
		for side: float in [-1.0, 1.0]:
			var ax := 10.0 if side < 0.0 else size.x - 10.0
			var c := Vector2(ax, size.y - 19.0)
			draw_polyline(PackedVector2Array([c + Vector2(-4.0 * side, -9), c + Vector2(5.0 * side, 0), c + Vector2(-4.0 * side, 9)]), ac, 3.0, true)
