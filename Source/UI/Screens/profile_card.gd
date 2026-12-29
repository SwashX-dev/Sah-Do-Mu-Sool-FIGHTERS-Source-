extends Control
## A live, read-only version of the player's match appearance.
const T := preload("res://UI/theme/ui_theme.gd")
const Fighter := preload("res://Scripts/match/fighter_view.gd")
const Rarity := preload("res://UI/widgets/rarity.gd")
const Badge := preload("res://Scripts/meta/shop_badge.gd")
const Effects := preload("res://UI/Screens/profile_effects.gd")

var fighter := Fighter.new()
var data := {}
var _front := Control.new()
var _time := 0.4
var _moving := false


func _init() -> void:
	clip_contents = true
	mouse_filter = MOUSE_FILTER_IGNORE
	size_flags_vertical = SIZE_EXPAND_FILL
	fighter.preview_effects = false
	fighter.show_marker = false
	fighter.floor_y = INF
	add_child(fighter)
	_front.mouse_filter = MOUSE_FILTER_IGNORE
	_front.z_index = 20
	add_child(_front)
	_front.draw.connect(_overlay)
	resized.connect(_layout)


func show_card(value: Dictionary) -> void:
	var changed_fighter: bool = data.get("char") != value.char or data.get("rarity") != value.rarity or data.get("gear") != value.gear
	data = value
	_moving = not T.reduced_motion()
	if changed_fighter:
		fighter.setup(data.char, data.rarity)
		fighter.set_gear(data.gear)
		if data.gear.has("skin") or data.gear.has("weapon"):
			fighter.preview_weapon()
		else:
			fighter.play("idle")
		fighter.call("_process", 0.0)
	fighter.set_process(_moving)
	set_process(_moving)
	_layout()


func _layout() -> void:
	var armed: bool = data.get("gear", {}).has("weapon") or data.get("gear", {}).has("skin")
	var factor := minf((size.x - 44) / (342.0 if armed else 226.0), (size.y - 266) / (fighter.height + 24))
	fighter.scale = Vector2.ONE * maxf(0.1, factor)
	fighter.position = Vector2(size.x * 0.47, size.y - 114)
	_front.size = size
	queue_redraw()
	_front.queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	if data.gear.get("banner") in ["rivalry", "championship"]:
		queue_redraw()
	if data.gear.has("frame") or data.gear.get("title") == "legend" or data.gear.get("icon") == "broken_cane":
		_front.queue_redraw()


func _draw() -> void:
	if data.is_empty():
		return
	var box := Rect2(Vector2.ZERO, size)
	var banner := str(data.gear.get("banner", ""))
	var accent := Badge.banner(banner)
	if accent.a == 0:
		accent = T.RED
	draw_rect(box, T.INK_2)
	var panel := Rect2(10, 124, size.x - 20, size.y - 224)
	draw_rect(panel, T.INK_3.lerp(accent, 0.14))
	var p := panel.position
	var e := panel.end
	var w := panel.size.x
	draw_colored_polygon([p + Vector2(0.64 * w, 0), Vector2(e.x, p.y), e - Vector2(0.52 * w, 0), Vector2(p.x, e.y)], Color(accent, 0.17))
	if Effects.BANNERS.has(banner):
		Effects.banner(self, panel, banner, _time)
	else:
		var center := panel.get_center()
		var r := minf(w, panel.size.y) * 0.396
		draw_circle(center, r, Color(accent, 0.42), true, -1, true)
		for i in 3:
			draw_arc(center, r + 5 + i * 3, 0.12 + i * 0.47, 5.2 + i * 0.27, 100, Color(accent, 0.78), 2, true)
		if banner == "dragon":
			for i in 7:
				var d := Vector2(0.02 * i * w, 0)
				draw_line(Vector2(p.x, e.y) + d, Vector2(e.x, p.y) - Vector2(0.25 * w, 0) + d, Color(accent, 0.66), 2, true)
	draw_set_transform(fighter.position, 0, Vector2(1, 0.098))
	draw_circle(Vector2.ZERO, w * 0.26, Color(T.INK, 0.84), true, -1, true)
	draw_set_transform(Vector2.ZERO)


func _overlay() -> void:
	if data.is_empty():
		return
	var frame := str(data.gear.get("frame", ""))
	var icon := str(data.gear.get("icon", ""))
	var title := str(data.gear.get("title", ""))
	var box := Rect2(Vector2.ZERO, size).grow(-5)
	if Effects.FRAMES.has(frame):
		Effects.frame(_front, box, frame, _time)
	elif not frame.is_empty():
		Badge.draw(_front, box, {"frame": frame}, null)
	else:
		_front.draw_rect(box, T.LINE, false, 2)
		T.draw_stitched_rect(_front, box, T.LINE, 5)
	var left := 32.0
	if not icon.is_empty():
		if icon == "broken_cane":
			Effects.cane(_front, Vector2(63, 69), 33, _time)
		else:
			Badge.draw(_front, Rect2(26, 31, 240, 145), {"icon": icon}, null)
		left = 114
	if data.gear.get("nameplate") == "og":
		_front.draw_rect(Rect2(left - 6, 25, size.x - left - 23, 52), Color("422e15"))
		_front.draw_line(Vector2(left - 6, 77), Vector2(size.x - 28, 77), T.GOLD, 2)
	_text(data.name, left, 48, size.x - left - 29, 45, T.PAPER)
	_text(data.labels.get("title", "Dojo fighter"), left, 94, size.x - left - 209, 26, Effects.title_color(title, _time), &"strong")
	_text("OG FOUNDER" if data.og else "OG  /  UNCLAIMED", size.x - 194, 94, 165, 23, T.GOLD if data.og else T.PAPER_MUTE, &"display", HORIZONTAL_ALIGNMENT_RIGHT)
	_text(data.fighter.to_upper(), 30, size.y - 73, size.x * 0.53, 36, T.PAPER)
	_text(Rarity.label(data.rarity).to_upper(), size.x * 0.59, size.y - 73, size.x * 0.41 - 30, 25, Rarity.text_color(data.rarity), &"display", HORIZONTAL_ALIGNMENT_RIGHT)
	var items := PackedStringArray()
	for slot: String in ["outfit", "badge", "skin" if data.labels.has("skin") else "weapon"]:
		if data.labels.has(slot):
			items.append(data.labels[slot])
	_text("  /  ".join(items), 30, size.y - 36, size.x - 60, 23, T.PAPER_DIM, &"body")


func _text(value: String, x: float, y: float, width: float, px: int, color: Color, face: StringName = &"display", align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var font := T.font(face)
	px = mini(px + 3, T.scaled(px))
	while px > 14 and font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > width:
		px -= 1
	_front.draw_string(font, Vector2(x, y + (font.get_ascent(px) - font.get_descent(px)) * 0.5), value, align, width, px, color)
