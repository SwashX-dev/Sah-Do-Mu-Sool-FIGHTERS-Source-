extends RefCounted
## The LED reads the rendered snapshot, so it also follows replay corrections.

const C = preload("res://Scripts/sim/sim_const.gd")
const Atlas = preload("res://Scripts/match/fx_atlas.gd")
const COLORS := [Color("ff655d"), Color("56caff"), Color("ffcf42"), Color("77efb2"), Color("de90ff"), Color("ff9f71")]
var clock := "LIVE"
var stocks := PackedInt32Array()
var won := -1.0


func sync(state: PackedInt64Array, ticks: int) -> void:
	if state[C.H.PHASE] >= C.Ph.GAME_SET:
		won = maxf(won, 0.0)
		clock = "FINAL"
	else:
		won = -1.0
		var seconds := ceili(ticks / float(C.TICK_RATE))
		clock = "%d:%02d" % [floori(seconds / 60.0), seconds % 60] if ticks >= 0 else "LIVE"
	stocks.resize(state[C.H.COUNT])
	for i in stocks.size():
		stocks[i] = state[C.H.SIZE + i * C.F.SIZE + C.F.STOCKS]


func advance(delta: float) -> void:
	if won >= 0.0:
		won += delta


func paint(ci: CanvasItem, id: String, t: float, gust: float, reduced: bool, density: float) -> void:
	var pro := id == "championship"
	var cheer := 1.0 if won >= 0.0 else minf(gust, 1.0)
	if pro:
		_display(ci)
		for side: int in [-1, 1]:
			var hue := Color("5dcaff") if side < 0 else Color("ff71c8")
			var at := Vector2(960 + 621 * side, 215)
			var tilt := 0.57 + sin(t * 0.56) * (0.05 if reduced else 0.34)
			ci.draw_set_transform(at, tilt * side)
			ci.draw_texture_rect_region(Atlas.texture(), Rect2(-146, 0, 292, 730), Atlas.region("shaft"), Color(hue, 0.35))
			Atlas.draw(ci, "glow", Vector2.ZERO, Vector2(148, 148), Color(hue, 0.68))
		ci.draw_set_transform(Vector2.ZERO)
	else:
		ci.draw_rect(Rect2(804, 345, 362, 94), Color("101a28"))
		ci.draw_set_transform(Vector2(985, 392) - Vector2(960, 344) * 0.38, 0.0, Vector2.ONE * 0.38)
		_display(ci)
		ci.draw_set_transform(Vector2.ZERO)
	# A wave of light sticks rises across the stands on impacts.
	for i in int((106 if pro else 48) * density):
		var x := 1920.0 * fmod(i * 0.61803, 1.0)
		var row := i % 3
		var y := 740.0 - 106 * row + 14 * sin(i * 34.7)
		if pro:
			y -= pow((x - 960) / 960, 2) * row * 45
		else:
			if x > 875 and x < 1060:
				continue
			y = 721.0 - (i % 4) * 30 + sin(i * 34.7) * 5
		var beat := sin(t * 3.1 - x / 113 + row)
		var base := Vector2(x, y)
		var tip := base + Vector2(beat * 6, -11 - (beat + 1) * (2 if reduced else 4 + cheer * 5))
		var col := Color(COLORS[i % COLORS.size()], 0.6 + 0.22 * beat)
		ci.draw_line(base, tip, col, 2.4, true)
		Atlas.draw(ci, "glow", tip, Vector2(16, 16), col)


func _display(ci: CanvasItem) -> void:
	var font := ThemeDB.fallback_font
	ci.draw_string(font, Vector2(824, 367), clock, HORIZONTAL_ALIGNMENT_CENTER, 272, 68, Color("fff0bc"))
	for i in stocks.size():
		var side := -1 if i % 2 == 0 else 1
		var x := 960 + side * (190 + floori(i * 0.5) * 108)
		var tint: Color = COLORS[i]
		ci.draw_string(font, Vector2(x - 50, 322), "P%d" % (i + 1), HORIZONTAL_ALIGNMENT_CENTER, 100, 27, tint)
		ci.draw_string(font, Vector2(x - 50, 383), str(stocks[i]), HORIZONTAL_ALIGNMENT_CENTER, 100, 56, tint)


func celebrate(ci: CanvasItem, density: float, reduced: bool) -> void:
	if won < 0.0 or won > 5.0:
		return
	for i in int((36 if reduced else 124) * density):
		var phase := won * (0.21 + fmod(i * 0.431, 0.22))
		if phase >= 1.0:
			continue
		var x := 1650 * (fmod(i * 0.61803, 1.0) - 0.5) + sin(i + phase * 14) * 34
		var y := lerpf(-770.0, 94.0, phase) + sin(i * 61.0) * 81
		ci.draw_set_transform(Vector2(x, y), i + phase * 15)
		ci.draw_rect(Rect2(-3, -7, 6, 14), Color(COLORS[i % COLORS.size()], 1.0 - smoothstep(0.75, 1.0, phase)))
	ci.draw_set_transform(Vector2.ZERO)
