extends RefCounted
## Profile cosmetics shared by the fitting room and player cards.

const Bank := preload("res://Scripts/match/sprite_bank.gd")
const Catalog := preload("res://Scripts/mastery/mastery_catalog.gd")
const BANNERS := {"studio":"aaa193", "crimson":"b3121b", "dragon":"d9a441", "midnight":"57658e", "sunrise":"e47e51", "pine":"327e6d"}
const FRAMES := {"bronze":"c88252", "laurel":"d7ab4e", "jade":"64cda8"}
const TITLES := {"early_bird":"Early Bird", "steady_hand":"Steady Hand", "contender":"Contender"}


static func banner(id: String) -> Color:
	return Color(BANNERS[id]) if BANNERS.has(id) else Color.TRANSPARENT


static func draw(ci: CanvasItem, rect: Rect2, gear: Dictionary, font: Font) -> void:
	var frame := str(gear.get("frame", ""))
	var title := str(gear.get("title", ""))
	var icon := str(gear.get("icon", ""))
	var label := str(TITLES.get(title, ""))
	var color := Color("e6c280")
	var light := color.lightened(0.35)
	var mastery := frame.begins_with("mastery_")
	if FRAMES.has(frame):
		color = Color(FRAMES[frame])
		light = color.lightened(0.56)
	if mastery:
		var colors := Catalog.frame_colors(frame)
		color = colors.get("a", color)
		light = colors.get("b", light)
	if title.begins_with("mastery_"):
		label = Catalog.title(title)
	if FRAMES.has(frame) or mastery:
		var cut := minf(10.0, rect.size.y * 0.12)
		var p := rect.position
		var e := rect.end
		var points := PackedVector2Array([p + Vector2(cut, 0), Vector2(e.x, p.y), e - Vector2(0, cut),
			e - Vector2(cut, 0), Vector2(p.x, e.y), p + Vector2(0, cut), p + Vector2(cut, 0)])
		ci.draw_polyline(points, color.darkened(0.65), 4.0, true)
		ci.draw_polyline(points, color, 2.0, true)
		for side: int in [-1, 1]:
			var corner := p if side == 1 else e
			var offset := Vector2.ONE * cut * side
			ci.draw_line(corner + Vector2(0, offset.y * 2), corner + Vector2(offset.x * 2, 0), light, 2.5, true)
			if frame == "laurel" or mastery:
				for i in 3:
					var tip := corner + Vector2(offset.x * (2.4 + i), offset.y * 0.6)
					ci.draw_line(tip, tip + Vector2(offset.x * 0.5, -offset.y * 0.35), light, 2, true)
		if mastery:
			var t := float(Time.get_ticks_msec() % 2800) / 2800.0
			var glint := Vector2(lerpf(p.x + cut, e.x, t), p.y)
			ci.draw_circle(glint, 3, light, true, -1, true)
	var stamp_size := minf(rect.size.x * 0.27, rect.size.y * 0.46)
	var stamp := Rect2(rect.position + Vector2(5, 5), Vector2.ONE * stamp_size)
	if icon in ["lotus", "sun"]:
		var center := stamp.get_center()
		var r := stamp_size * 0.46
		ci.draw_circle(center, r, Color("19151c"), true, -1, true)
		if icon == "sun":
			for i in 8:
				var v := Vector2.from_angle(TAU * i / 8)
				ci.draw_line(center + v * r * 0.58, center + v * r * 0.81, Color("eba958"), 2, true)
		else:
			for i in 5:
				ci.draw_circle(center + Vector2.from_angle(TAU * i / 5 - PI * 0.5) * r * 0.5, r * 0.28, Color("dc9fc8"), true, -1, true)
		ci.draw_circle(center, r * (0.41 if icon == "sun" else 0.23), Color("f9ce77"), true, -1, true)
	elif not Catalog.char_of(icon).is_empty():
		var tex := Bank.icon(Catalog.char_of(icon))
		if tex:
			ci.draw_rect(stamp.grow(2), color)
			ci.draw_rect(stamp, Color("19151c"))
			ci.draw_texture_rect(tex, stamp, false)
	if label.is_empty() or font == null:
		return
	var h := clampf(rect.size.y * 0.2, 14, 25)
	var bar := Rect2(rect.position.x + 4, rect.end.y - h - 3, rect.size.x - 8, h)
	var px := int(h * 0.78)
	while px > 9 and font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > bar.size.x - 6:
		px -= 1
	ci.draw_rect(bar, Color("171419ec"))
	var baseline := bar.position + Vector2(0, (h - font.get_height(px)) * 0.5 + font.get_ascent(px))
	ci.draw_string(font, baseline, label, HORIZONTAL_ALIGNMENT_CENTER, bar.size.x, px, light)
