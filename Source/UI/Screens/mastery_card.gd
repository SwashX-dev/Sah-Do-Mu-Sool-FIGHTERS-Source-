extends Button
## One milestone reward. Shows the real reward: the fighter's own painting, finish, uniform, frame or title.

const T := preload("res://UI/theme/ui_theme.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")
const Emblem := preload("res://UI/widgets/mastery_emblem.gd")
const Catalog := preload("res://Scripts/mastery/mastery_catalog.gd")
const Bank := preload("res://Scripts/match/sprite_bank.gd")

const KINDS := {"icon": "Icon", "victory": "Victory pose", "skin": "Weapon skin", "outfit": "Outfit", "frame": "Animated frame", "title": "Title"}

var char_id := ""
var reward: Dictionary = {}
var equipped := false
var _clock := 0.0
var _pose: Dictionary = {}


func _init() -> void:
	flat = true
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	for n: StringName in [&"normal", &"hover", &"pressed", &"focus", &"disabled"]:
		add_theme_stylebox_override(n, StyleBoxEmpty.new())
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	mouse_entered.connect(grab_focus)


func show_reward(id: String, row: Dictionary, is_equipped: bool) -> void:
	char_id = id
	reward = row
	equipped = is_equipped
	_pose = {}
	if reward.category == "victory" and FileAccess.file_exists(Bank.directory(id) + "/sprites/sprites.json"):
		var last := Catalog.victory_pose(id, 99.0, true)
		if not last.is_empty():
			var frames := Bank.resolve(Bank.get_bank(id), str(last.anim))
			_pose = frames[posmod(int(last.index), frames.size())]
	tooltip_text = "%s: %s" % [KINDS[reward.category], reward.name]
	queue_redraw()


func state_text() -> String:
	return "Equipped" if equipped else ("Unlocked" if reward.unlocked else "Level %d" % int(reward.level))


func _process(delta: float) -> void:
	if not reward.is_empty() and reward.category == "frame" and is_visible_in_tree() and not T.reduced_motion():
		_clock += delta
		queue_redraw()


func _draw() -> void:
	if reward.is_empty():
		return
	var r := Rect2(Vector2.ZERO, size)
	var col := Emblem.colors(char_id)
	var open: bool = reward.unlocked
	draw_rect(r, T.INK_4 if has_focus() else T.INK_2)
	var text_h := 66.0
	var art := Rect2(10, 10, size.x - 20, size.y - text_h - 14)
	draw_rect(art, (col.b as Color).lerp(T.INK, 0.55 if open else 0.82))
	match str(reward.category):
		"icon": Emblem.draw(self, art.grow(-4), char_id, int(reward.level), 1.0)
		"victory": _draw_pose(art)
		"skin": _draw_weapon(art)
		"outfit": _draw_jacket(art)
		"frame": _draw_frame_art(art, col)
		"title": _draw_title(art, col)
	if not open:
		draw_rect(art, Color(T.INK, 0.5))
		var lock := art.position + Vector2(18, 18)
		draw_circle(lock, 16, T.INK)
		Kit.lock_icon(self, lock, 17, T.PAPER)
	var f := T.font(&"display")
	var label := str(reward.name)
	var w := size.x - 20.0
	Kit.text_c(self, f, Vector2(size.x * 0.5, size.y - 48.0), label, Kit.fit_px(f, label, mini(T.scaled(24), 30), w), T.PAPER if open else T.PAPER_DIM)
	var bf := T.font(&"strong")
	var line := "%s  ·  %s" % [KINDS[reward.category], state_text()]
	Kit.text_c(self, bf, Vector2(size.x * 0.5, size.y - 20.0), line, Kit.fit_px(bf, line, mini(T.scaled(18), 24), w), T.GOLD if equipped else (T.PAPER_DIM if open else T.PAPER_MUTE))
	draw_rect(r.grow(-1.0), col.a if open else T.LINE, false, 2.0)
	if has_focus():
		draw_rect(r.grow(-2.0), T.PAPER, false, 4.0)


func _draw_pose(art: Rect2) -> void:
	if _pose.is_empty():
		Kit.figure(self, Vector2(art.get_center().x, art.end.y - 6), art.size.y * 0.92, 1.0, T.PAPER_DIM, T.INK, "rise")
		return
	var src: Rect2 = _pose.rect
	var k := minf((art.size.y - 8.0) / src.size.y, (art.size.x - 8.0) / src.size.x)
	var d := src.size * k
	draw_texture_rect_region(_pose.tex, Rect2(Vector2(art.get_center().x - d.x * 0.5, art.end.y - d.y - 4.0), d), src)


## A practice staff in the reward's five colours.
func _draw_weapon(art: Rect2) -> void:
	var p: Array = Catalog.skin_palette(Catalog.item_id(char_id)).map(func(c: String) -> Color: return Color(c))
	if p.size() != 5:
		return
	var a := art.position + Vector2(art.size.x * 0.12, art.size.y * 0.84)
	var b := art.position + Vector2(art.size.x * 0.88, art.size.y * 0.16)
	var side := (b - a).normalized().orthogonal()
	draw_line(a, b, p[0], 17.0, true)
	draw_line(a, b, p[1], 12.0, true)
	draw_line(a + side * -3.0, b + side * -3.0, p[2], 3.0, true)
	for t: Array in [[0.0, 0.05, 3], [0.36, 0.64, 4], [0.34, 0.36, 3], [0.64, 0.66, 3], [0.95, 1.0, 3]]:
		draw_line(a.lerp(b, t[0]), a.lerp(b, t[1]), p[t[2]], 17.0, true)
	for i in 6:
		var at := a.lerp(b, 0.38 + float(i) * 0.046)
		draw_line(at - side * 8.0, at + side * 8.0 + (b - a).normalized() * 6.0, (p[4] as Color).lightened(0.25), 2.0, true)


## A folded uniform jacket in the reward's three colours.
func _draw_jacket(art: Rect2) -> void:
	var col := Catalog.outfit_colors(Catalog.item_id(char_id))
	if col.is_empty():
		return
	var h := art.size.y * 0.86
	var c := art.get_center() + Vector2(0, h * 0.02)
	var at := func(x: float, y: float) -> Vector2: return c + Vector2(x, y) * h
	var body: Color = col.primary
	for s: float in [-1.0, 1.0]:
		var sleeve := PackedVector2Array([at.call(0.2 * s, -0.46), at.call(0.36 * s, -0.4), at.call(0.62 * s, 0.1), at.call(0.45 * s, 0.18), at.call(0.24 * s, -0.12)])
		draw_colored_polygon(sleeve, body.lightened(0.06 if s < 0.0 else 0.0))
		draw_line(at.call(0.62 * s, 0.1), at.call(0.45 * s, 0.18), col.trim, h * 0.045, true)
	draw_colored_polygon(PackedVector2Array([at.call(-0.2, -0.46), at.call(0.2, -0.46), at.call(0.27, -0.1), at.call(0.24, 0.16), at.call(0.31, 0.48),
		at.call(-0.31, 0.48), at.call(-0.24, 0.16), at.call(-0.27, -0.1)]), body)
	draw_colored_polygon(PackedVector2Array([at.call(-0.1, -0.46), at.call(0.1, -0.46), at.call(0.0, -0.18)]), (col.secondary as Color).darkened(0.35))
	draw_line(at.call(0.13, -0.46), at.call(-0.12, 0.14), col.secondary, h * 0.07, true)
	draw_line(at.call(-0.13, -0.46), at.call(0.03, -0.12), col.secondary, h * 0.07, true)
	draw_line(at.call(0.165, -0.45), at.call(-0.08, 0.14), col.trim, h * 0.018, true)
	draw_line(at.call(-0.245, 0.17), at.call(0.245, 0.17), T.INK, h * 0.085, true)
	draw_line(at.call(0.0, 0.19), at.call(0.09, 0.38), T.INK, h * 0.055, true)
	draw_line(at.call(-0.01, 0.19), at.call(-0.09, 0.36), T.INK, h * 0.055, true)
	draw_line(at.call(-0.3, 0.465), at.call(0.3, 0.465), col.trim, h * 0.022, true)


func _draw_frame_art(art: Rect2, col: Dictionary) -> void:
	var side := art.size.y * 0.82
	Emblem.draw(self, Rect2(art.get_center() - Vector2.ONE * side * 0.5, Vector2.ONE * side), char_id, Catalog.max_level(), 1.0, _clock)
	var glint := lerpf(art.position.x, art.end.x, fmod(_clock * 0.4, 1.0))
	T.draw_stitched_rect(self, art, Color(col.glow, 0.75), 5.0)
	draw_circle(Vector2(glint, art.position.y + 5.0), 3.5, col.glow, true, -1.0, true)
	draw_circle(Vector2(art.position.x + art.end.x - glint, art.end.y - 5.0), 3.5, col.glow, true, -1.0, true)


func _draw_title(art: Rect2, col: Dictionary) -> void:
	var c := art.get_center()
	var half := Vector2(art.size.x * 0.46, art.size.y * 0.2)
	var p := PackedVector2Array([c + Vector2(-half.x, -half.y), c + Vector2(half.x, -half.y), c + Vector2(half.x - 12, 0), c + half,
		c + Vector2(-half.x, half.y), c + Vector2(-half.x + 12, 0)])
	draw_colored_polygon(p, col.a)
	T.draw_stitch(self, c + Vector2(-half.x + 16, -half.y + 6), c + Vector2(half.x - 16, -half.y + 6), Color(col.glow, 0.7), 1.5)
	T.draw_stitch(self, c + Vector2(-half.x + 16, half.y - 6), c + Vector2(half.x - 16, half.y - 6), Color(col.glow, 0.7), 1.5)
	var f := T.font(&"display")
	var text := Catalog.title(Catalog.item_id(char_id))
	Kit.text_c(self, f, c, text, Kit.fit_px(f, text, 30, half.x * 2.0 - 36.0), T.INK if (col.a as Color).get_luminance() > 0.45 else T.PAPER)
