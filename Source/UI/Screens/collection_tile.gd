extends Button
## A focusable card. kind "char": a roster row with name and owned variants. kind "variant": one framed rarity card.

const T = preload("res://UI/theme/ui_theme.gd")
const Kit = preload("res://UI/Screens/select_kit.gd")
const Rarity = preload("res://UI/widgets/rarity.gd")
const Reel = preload("res://UI/Screens/crates_reel.gd")

var kind := "variant"
var char_id := ""
var rarity := "standard"
var owned := true
var owned_list: PackedStringArray = []
var selected := false: set = set_selected
var equipped := false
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
	_clock += delta
	if kind == "variant" and owned and rarity in ["mythical", "legendary"] and is_visible_in_tree():
		queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	if kind == "variant":
		if selected:
			draw_rect(r.grow(7.0), Color(T.PAPER, 0.16))
		Reel.draw_card(self, r, char_id, rarity, _clock, owned)
		if equipped:
			draw_rect(Rect2(0, 8, 34, 34), T.RED)
			draw_polyline(PackedVector2Array([Vector2(8, 25), Vector2(15, 32), Vector2(27, 17)]), T.PAPER, 4.0, true)
	else:
		var on := has_focus() or selected
		draw_rect(r, T.INK_4 if on else Color(T.INK_2, 0.9))
		if selected:
			draw_rect(Rect2(0, 0, 8, size.y), T.RED)
		var tex := T.portrait(char_id, "icon")
		var pr := Rect2(18, 6, size.y - 12, size.y - 12)
		if tex != null:
			draw_texture_rect(tex, pr, false, Color.WHITE if owned else Color(0.2, 0.17, 0.19))
		else:
			Kit.bust_figure(self, pr, T.PAPER_MUTE if owned else Color("30262c"))
		if not owned:
			Kit.lock_icon(self, pr.get_center(), 22, T.PAPER_MUTE)
		var f := T.font(&"display")
		var text := Kit.char_name(char_id)
		draw_string(f, Vector2(pr.end.x + 18, size.y * 0.5 + 2), text, HORIZONTAL_ALIGNMENT_LEFT, -1, Kit.fit_px(f, text, 38, size.x - pr.end.x - 34), T.PAPER if owned else T.PAPER_MUTE)
		var ids := Rarity.ids()
		for i in ids.size():
			var c := Vector2(pr.end.x + 27 + float(i) * 21.0, size.y * 0.5 + 24)
			var d := PackedVector2Array([c + Vector2(0, -7), c + Vector2(7, 0), c + Vector2(0, 7), c + Vector2(-7, 0)])
			if owned_list.has(ids[i]):
				draw_colored_polygon(d, Rarity.color(ids[i]))
			d.append(d[0])
			draw_polyline(d, Color(T.PAPER, 0.3), 1.5, true)
	if has_focus():
		T.draw_focus(self, r)
