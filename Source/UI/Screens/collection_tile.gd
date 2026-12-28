extends Button
## A focusable card. kind "char": a roster row with name and owned variants. kind "variant": one framed rarity card.

const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const Rarity = preload("res://UI/widgets/rarity.gd")
const Frame = preload("res://UI/widgets/rarity_frame.gd")
const Stars = preload("res://UI/widgets/stars.gd")

var kind := "variant"
var char_id := ""
var rarity := "standard"
var owned := true
var owned_list: PackedStringArray = []
var selected := false: set = set_selected
var equipped := false
var favorite := false
var _clock := 0.0


func _ready() -> void:
	flat = true
	for n: StringName in [&"normal", &"hover", &"pressed", &"focus", &"disabled"]:
		add_theme_stylebox_override(n, StyleBoxEmpty.new())
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)
	mouse_entered.connect(grab_focus)


func set_selected(v: bool) -> void:
	selected = v
	queue_redraw()


func _process(delta: float) -> void:
	if not Kit.reduced_motion() and not bool(T.setting("reduce_flashing", false)) and is_visible_in_tree():
		_clock += delta
		if kind == "variant" and owned and (Rarity.animated(rarity) or rarity == Kit.GRANDMASTER):
			queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	if kind == "variant":
		draw_rect(r, T.INK_4 if selected else T.INK_2)
		var art_rect := Rect2(12, 12, size.x - 24, maxf(20.0, size.y - 82.0))
		var tex := Kit.portrait(char_id, "icon")
		if tex != null:
			var side := minf(art_rect.size.x, art_rect.size.y)
			draw_texture_rect(tex, Rect2(art_rect.get_center() - Vector2.ONE * side * 0.5, Vector2.ONE * side), false, Color.WHITE if owned else Color(0.23, 0.22, 0.25))
		else:
			Kit.bust_figure(self, art_rect, T.PAPER_DIM if owned else T.PAPER_MUTE.darkened(0.65))
		if not owned:
			Kit.lock_icon(self, art_rect.get_center(), 18, T.PAPER_MUTE)
		Frame.draw_frame(self, r.grow(-4.0), rarity, 2.0, _clock if owned else 0.0)
		var f := T.font(&"display")
		var label := Rarity.label(rarity)
		Kit.text_c(self, f, Vector2(size.x * 0.5, size.y - 49.0), label, Kit.fit_px(f, label, mini(28, T.scaled(24)), size.x - 18.0), Kit.rarity_text(rarity, _clock))
		var status := "Equipped" if equipped else ("Owned" if owned else "Not owned")
		var detail := "%s · %s" % [Kit.multiplier_text(rarity), status]
		Kit.text_c(self, T.font(&"num"), Vector2(size.x * 0.5, size.y - 24.0), detail, Kit.fit_px(T.font(&"num"), detail, 20, size.x - 18.0), T.PAPER_DIM)
		if selected:
			draw_rect(Rect2(10, size.y - 9, size.x - 20, 3), T.PAPER)
	else:
		var on := has_focus() or selected
		draw_rect(r, T.INK_4 if on else Color(T.INK_2, 0.9))
		if selected:
			draw_rect(Rect2(0, 0, 8, size.y), T.RED)
		var tex := Kit.portrait(char_id, "icon")
		var pr := Rect2(12, 8, 64, 64)
		if tex != null:
			draw_texture_rect(tex, pr, false, Color.WHITE if owned else Color(0.2, 0.17, 0.19))
		else:
			Kit.bust_figure(self, pr, T.PAPER_MUTE if owned else Color("30262c"))
		if not owned:
			Kit.lock_icon(self, pr.get_center(), 22, T.PAPER_MUTE)
		var f := T.font(&"display")
		var text := Kit.char_name(char_id)
		draw_string(f, Vector2(pr.end.x + 12, 36), text, HORIZONTAL_ALIGNMENT_LEFT, -1, Kit.fit_px(f, text, 32, size.x - pr.end.x - 40), T.PAPER if owned else T.PAPER_MUTE)
		var ids := Kit.variants(char_id)
		var pitch := minf(16.0, (size.x - pr.end.x - 24.0) / float(maxi(1, ids.size())))
		for i in ids.size():
			var c := Vector2(pr.end.x + 12 + (float(i) + 0.5) * pitch, 59)
			var rad := minf(5.0, pitch * 0.34)
			var d := PackedVector2Array([c + Vector2(0, -rad), c + Vector2(rad, 0), c + Vector2(0, rad), c + Vector2(-rad, 0)])
			if owned_list.has(ids[i]):
				draw_colored_polygon(d, Rarity.color(ids[i]))
			d.append(d[0])
			draw_polyline(d, Color(T.PAPER, 0.3), 1.5, true)
	if favorite:
		Stars.star(self, Vector2(size.x - 19, 20), 8, T.GOLD)
	if has_focus():
		T.draw_focus(self, r.grow(-5.0))
