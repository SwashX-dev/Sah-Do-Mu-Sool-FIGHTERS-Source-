extends RefCounted
## Layer-local transport and street details. All distances are in backdrop pixels.

const Atlas = preload("res://Scripts/match/fx_atlas.gd")
const Bank = preload("res://Scripts/match/sprite_bank.gd")
var lead_car: Texture2D
var carriage: Texture2D


func setup(id: String) -> void:
	if id == "subway" or id == "seoul":
		lead_car = Bank.load_texture("res://Arenas/Subway/lead.webp")
		carriage = Bank.load_texture("res://Arenas/Subway/unit.webp")


func paint(ci: CanvasItem, id: String, time: float, reduced: bool, tunnel: float) -> void:
	var t := time * (0.28 if reduced else 1.0)
	match id:
		"seoul":
			_rail(ci, fmod(t * 221, 3880.0), 737, 0.34)
			for i in 28:
				var side := 1 if i % 2 == 0 else -1
				var car := Vector2(fposmod(i * 113.0 + side * (62 + i % 5 * 9) * t, 1940.0) - 10, 773 + side * 3)
				var col := Color("ff6251") if side < 0 else Color("fff1ba")
				ci.draw_line(car, car + Vector2(7, 0), col, 2.2)
				Atlas.draw(ci, "glow", car, Vector2(34, 15), col)
		"subway":
			_rail(ci, (fmod(t, 16.0) - 4.0) * 2110, 935, 3.85)
		"garage":
			for x: int in [358, 1562]:
				ci.draw_set_transform(Vector2(x, 273), t * 2.2)
				for i in 6:
					var blade := PackedVector2Array([Vector2(8, -5), Vector2(49, -21), Vector2(62, -14), Vector2(64, 4), Vector2(9, 7)])
					for k in blade.size():
						blade[k] = blade[k].rotated(i * PI / 3)
					ci.draw_colored_polygon(blade, Color("74919bba"))
					ci.draw_line(blade[0], blade[1], Color("b9dce2b0"), 1.8, true)
				ci.draw_circle(Vector2.ZERO, 12, Color("304252"))
				ci.draw_circle(Vector2.ZERO, 6, Color("a2b1ae"))
		"construction":
			var nose := Vector2(fmod(510 + t * 53, 2490.0) - 48, 184 + 23 * sin(t * 0.14))
			ci.draw_line(nose - Vector2(6, 0), nose - Vector2(27, 0), Color("56445a"), 4, true)
			ci.draw_line(nose - Vector2(15, 0), nose - Vector2(23, 7), Color("56445a"), 3, true)
			ci.draw_line(nose - Vector2(26, 0), nose - Vector2(30, 5), Color("56445a"), 2, true)
			Atlas.draw(ci, "streak_1", nose - Vector2(225, 0), Vector2(420, 6), Color("fff6da94"))
		"backstreet":
			_pedestrians(ci, t)
		"train":
			_countryside(ci, t, tunnel)


func _rail(ci: CanvasItem, lead: float, bottom: float, scale: float) -> void:
	if not lead_car or not carriage:
		return
	for i in 6:
		var x := lead - (i + 1) * 510 * scale
		if x > 1920 or x < -515 * scale:
			continue
		ci.draw_set_transform(Vector2(x, bottom), 0, Vector2.ONE * scale)
		ci.draw_texture_rect(lead_car if i == 0 else carriage, Rect2(0, -110, 512, 110), false)
		if i == 0:
			Atlas.draw(ci, "glow", Vector2(496, -41), Vector2(175, 116), Color("fff8cd"))
	ci.draw_set_transform(Vector2.ZERO)


static func _pedestrians(ci: CanvasItem, t: float) -> void:
	for i in 3:
		var feet := Vector2(fmod(168 + 691 * i + t * 72, 2180.0) - 130, 757)
		ci.draw_set_transform(feet, 0, Vector2.ONE * (2.0 + i * 0.12))
		var coat := Color("181b33d9")
		var step := sin(t * 5 + i) * 10
		var bob := absf(step) * 0.2
		ci.draw_circle(Vector2(1, -62 + bob), 8, coat)
		ci.draw_colored_polygon(PackedVector2Array([Vector2(-8, -54 + bob), Vector2(7, -54 + bob),
			Vector2(11, -20), Vector2(-14, -20)]), coat)
		for side: int in [-1, 1]:
			var foot := Vector2(step * side, 0)
			ci.draw_line(Vector2(0, -24), foot, coat, 6, true)
			ci.draw_line(foot, foot + Vector2(5, 0), coat, 4, true)
		var top := Vector2(8, -68 + bob)
		ci.draw_line(Vector2(4, -46), Vector2(8, -39), coat, 6, true)
		ci.draw_line(top, top + Vector2(0, 32), coat, 1.3)
		var canopy := PackedVector2Array()
		for j in 17:
			var angle := PI * j / 16
			canopy.append(top + Vector2(32 * cos(angle), -15 * sin(angle)))
		ci.draw_colored_polygon(canopy, Color("58203ad9") if i == 1 else coat)
		ci.draw_polyline(canopy, Color("8ba6c89e"), 1.1, true)


static func _countryside(ci: CanvasItem, t: float, tunnel: float) -> void:
	# Three speeds give depth. The carriage roof is a separate fixed world surface.
	var city := smoothstep(2, 5, fmod(t, 16.0)) * (1 - smoothstep(11, 15, fmod(t, 16.0)))
	for i in 27:
		var x := fposmod(i * 82 - t * 140, 2214.0) - 148
		var h := 36 + 141 * absf(sin(i * 651.2)) * city
		var base := Vector2(x, 802 - h)
		ci.draw_rect(Rect2(base, Vector2(85, 306 + h)), Color("384966a6"))
		ci.draw_rect(Rect2(base, Vector2(15, 306 + h)), Color("a1cede5c"))
		if h > 75:
			for j in 3:
				ci.draw_rect(Rect2(x + 14, 820 - h + 17 * j, 41, 4), Color("ffd89185"))
	for i in 4:
		var x := fposmod(i * 740 - t * 1030, 2960.0) - 460
		ci.draw_rect(Rect2(x, 356, 16, 724), Color("1c2e3fc8"))
		ci.draw_rect(Rect2(x - 70, 367, 156, 12), Color("1c2e3fc8"))
		ci.draw_rect(Rect2(x, 487, 16, 12), Color("f9e1b2"))
	for i in 9:
		var x := fposmod(265 * i - t * 475, 2585.0) - 330
		var y := 929 + 89 * sin(i * 43.0)
		Atlas.draw(ci, "mist", Vector2(x, y), Vector2(665, 225), Color("8fbb9794"))
	if tunnel > 0:
		ci.draw_rect(Rect2(0, 0, 1920, 1080), Color(0.07, 0.08, 0.15, 0.66 * tunnel))
