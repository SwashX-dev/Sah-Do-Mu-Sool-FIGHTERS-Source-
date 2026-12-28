extends "res://UI/widgets/rarity_picker.gd"
## The variant picker of the select screen. All ordinary rarities stand in two rows, so each keeps a
## diamond that can be read and clicked. A fighter with one fixed form shows its title instead.

const Kit = preload("res://UI/Screens/select_kit.gd")
const ROWS := 2
const ROW_PITCH := 21.0
const ARROW_W := 24.0

## Replaces the diamonds, for example for a custom fighter: the title and a short note.
var fixed_title := ""
var fixed_note := ""


## `id` picks the list: Master George has only his own rarity.
func show_fighter_variants(id: String, have: PackedStringArray, cur: String) -> void:
	fixed_title = ""
	fixed_note = ""
	if Kit.custom_slot(id) >= 0 or id == Kit.MASTER:
		ids = Kit.variants(id)
		owned = ids.duplicate()
		current = ids[0]
		fixed_title = "Custom fighter" if id != Kit.MASTER else str(Kit.Rarity.info(current).get("name", "Grandmaster"))
		fixed_note = "%d stars" % Kit.Custom.BUDGET if id != Kit.MASTER else Kit.multiplier_text(Kit.GRANDMASTER)
		tooltip_text = "%s · %s" % [fixed_title, fixed_note]
		queue_redraw()
		return
	show_variants(have, cur)


func columns() -> int:
	return ceili(float(ids.size()) / float(ROWS))


func _pitch() -> float:
	return minf(28.0, (size.x - ARROW_W * 2.0) / float(maxi(1, columns())))


func _spot(i: int) -> Vector2:
	var per := columns()
	var row := i / per
	var in_row := mini(per, ids.size() - row * per)
	var x := size.x * 0.5 + _pitch() * (float(i - row * per) + 0.5 - float(in_row) * 0.5)
	return Vector2(x, size.y - 9.0 - ROW_PITCH * float(ROWS - 1 - row))


func spot_at(p: Vector2) -> int:
	for i in ids.size():
		var d := (_spot(i) - p).abs()
		if d.x <= _pitch() * 0.5 and d.y <= ROW_PITCH * 0.5:
			return i
	return -1


func _gui_input(e: InputEvent) -> void:
	var b := e as InputEventMouseButton
	if b == null or not b.pressed or b.button_index != MOUSE_BUTTON_LEFT or fixed_title != "" or b.position.y < size.y - ROW_PITCH * ROWS:
		return
	if b.position.x < ARROW_W:
		picked.emit(step(-1))
	elif b.position.x > size.x - ARROW_W:
		picked.emit(step(1))
	else:
		var i := spot_at(b.position)
		if i >= 0 and owned.has(ids[i]):
			picked.emit(ids[i])
	accept_event()


func _process(delta: float) -> void:
	if T.reduced_motion() or bool(T.setting("reduce_flashing", false)):
		return
	_clock += delta
	if is_visible_in_tree() and (current == Kit.GRANDMASTER or Rarity.animated(current)):
		queue_redraw()


func _draw() -> void:
	if ids.is_empty() or owned.is_empty():
		return
	var f := T.font(&"display")
	var nf := T.font(&"num")
	var text := fixed_title if fixed_title != "" else Rarity.label(current)
	var note := fixed_note if fixed_title != "" else Kit.multiplier_text(current)
	var nw := nf.get_string_size(note, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
	var px := Kit.fit_px(f, text, 30, size.x - nw - 16.0)
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	var x := size.x - w - nw - 14.0 if mirrored else 0.0
	draw_string(f, Vector2(x, 26), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, T.GOLD if fixed_title != "" and current != Kit.GRANDMASTER else Kit.rarity_text(current, _clock))
	draw_string(nf, Vector2(x + w + 14.0, 26), note, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, T.PAPER_DIM)
	if fixed_title != "":
		var y := size.y - 24.0
		T.draw_stitch(self, Vector2(0, y), Vector2(size.x, y), Color(Kit.rarity_text(current, _clock) if current == Kit.GRANDMASTER else T.GOLD, 0.6), 2.0)
		return
	for i in ids.size():
		var c := _spot(i)
		var on := ids[i] == current
		var have := owned.has(ids[i])
		var s := minf(9.5, _pitch() * 0.42) * (1.0 if on else 0.74)
		var d := PackedVector2Array([c + Vector2(0, -s), c + Vector2(s, 0), c + Vector2(0, s), c + Vector2(-s, 0)])
		if have:
			draw_colored_polygon(d, Rarity.color(ids[i], _clock))
		d.append(d[0])
		if on or not have:
			draw_polyline(d, T.PAPER if on else Color(T.PAPER, 0.3), 2.5 if on else 1.5, true)
		if favorites.has(ids[i]):
			draw_circle(c + Vector2(s + 1.0, -s), 2.6, T.GOLD, true, -1.0, true)
	if owned.size() > 1:
		var ac := T.PAPER if focused else T.PAPER_MUTE
		for side: float in [-1.0, 1.0]:
			var c := Vector2(9.0 if side < 0.0 else size.x - 9.0, size.y - 9.0 - ROW_PITCH * 0.5)
			draw_polyline(PackedVector2Array([c + Vector2(-4.0 * side, -9), c + Vector2(5.0 * side, 0), c + Vector2(-4.0 * side, 9)]), ac, 3.0, true)
