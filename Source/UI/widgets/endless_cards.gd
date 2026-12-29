extends VBoxContainer
## Three upgrade cards and the reroll button. Fill it with `show_offers`, it answers with `picked` or `rerolled`.
## Works with keyboard, controller and mouse. The first half second is ignored, so a button that was still being
## pressed in the fight never chooses.

signal picked(id: String)
signal rerolled()

const T := preload("res://UI/theme/ui_theme.gd")
const Btn := preload("res://UI/widgets/button.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")
const Upgrades := preload("res://Scripts/endless/endless_upgrades.gd")
const GUARD_MS := 450
const COLORS := {"common": Color("b9b0a4"), "uncommon": Color("5fc27f"), "rare": Color("5a9df2"), "epic": Color("b884f7"),
	"legendary": Color("e2ab43"), "mythical": Color("ef5a52"), "transcendent": Color("8ef0ea")}


class Card:
	extends Button

	var offer := {}
	var _hot := 0.0

	func _init(data: Dictionary) -> void:
		offer = data
		focus_mode = Control.FOCUS_ALL
		custom_minimum_size = Vector2(380, 404)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tooltip_text = ""
		accessibility_name = "%s, %s. %s" % [data.name, Upgrades.RARITY_NAMES[data.rarity], data.text]
		for style: StringName in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]:
			add_theme_stylebox_override(style, StyleBoxEmpty.new())
		for s: Signal in [focus_entered, focus_exited, mouse_exited, resized]:
			s.connect(queue_redraw)
		mouse_entered.connect(func() -> void:
			if not disabled:
				grab_focus())

	func _process(delta: float) -> void:
		var goal := 1.0 if has_focus() else 0.0
		if _hot != goal:
			_hot = goal if T.reduced_motion() else move_toward(_hot, goal, delta * 8.0)
			queue_redraw()

	func _draw() -> void:
		var tint: Color = COLORS[offer.rarity]
		var area := Rect2(Vector2(0, 10.0 - 10.0 * _hot), size - Vector2(0, 10))
		draw_rect(area, T.INK_2.lerp(T.INK_4, _hot * 0.8))
		draw_polygon(PackedVector2Array([area.position, Vector2(area.end.x, area.position.y), Vector2(area.end.x, area.position.y + 128), Vector2(area.position.x, area.position.y + 128)]),
			PackedColorArray([Color(tint, 0.34), Color(tint, 0.34), Color(tint, 0.0), Color(tint, 0.0)]))
		draw_rect(Rect2(area.position, Vector2(area.size.x, 7)), tint)
		var strong := T.font(&"strong")
		var display := T.font(&"display")
		var inner := area.size.x - 56.0
		var left := area.position.x + 28.0
		var y := area.position.y
		# The name of the rarity stands beside its colour, for players who cannot tell the colours apart.
		_line(strong, Vector2(left, y + 48), Upgrades.RARITY_NAMES[offer.rarity].to_upper(), 22, inner * 0.55, tint)
		var kind: String = Upgrades.CATEGORIES[offer.category].to_upper()
		var width := strong.get_string_size(kind, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
		_line(strong, Vector2(area.end.x - 28.0 - width, y + 48), kind, 20, inner * 0.45, T.PAPER_MUTE)
		_icon(Vector2(left + 34, y + 108), offer.category, tint)
		var px := Kit.fit_px(display, offer.name, T.fs(&"h2"), inner - 86.0)
		draw_string(display, Vector2(left + 84, y + 108 + px * 0.34), offer.name, HORIZONTAL_ALIGNMENT_LEFT, -1, px, T.PAPER)
		draw_line(Vector2(left, y + 158), Vector2(area.end.x - 28, y + 158), T.LINE, 2.0)
		var body := T.font(&"body")
		var size_text := mini(T.fs(&"body"), 32)
		while size_text > 18 and body.get_multiline_string_size(offer.text, HORIZONTAL_ALIGNMENT_LEFT, inner, size_text).y > 118.0:
			size_text -= 1
		draw_multiline_string(body, Vector2(left, y + 192), offer.text, HORIZONTAL_ALIGNMENT_LEFT, inner, size_text, -1, T.PAPER)
		if int(offer.levels) > 0:
			for k in int(offer.levels):
				var dot := Rect2(left + k * 30.0, area.end.y - 40.0, 22, 10)
				var owned: bool = k < int(offer.level) - 1
				draw_rect(dot, T.PAPER_DIM if owned else (tint if k == int(offer.level) - 1 else T.INK))
				draw_rect(dot, T.LINE if not owned else T.PAPER_DIM, false, 1.0)
			var level := "Level %d of %d" % [offer.level, offer.levels]
			var w := strong.get_string_size(level, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
			_line(strong, Vector2(area.end.x - 28.0 - w, area.end.y - 29.0), level, 20, inner * 0.5, T.PAPER_DIM)
		if offer.synergy != "":
			var bar := Rect2(area.position.x + 14, area.end.y - 116.0, area.size.x - 28, 56)
			draw_rect(bar, Color(T.GOLD, 0.16))
			draw_rect(Rect2(bar.position, Vector2(4, bar.size.y)), T.GOLD)
			_line(strong, bar.position + Vector2(16, 23), "SYNERGY   " + offer.synergy, 20, bar.size.x - 28, T.GOLD)
			_line(body, bar.position + Vector2(16, 46), offer.synergy_text, 19, bar.size.x - 28, T.PAPER)
		if has_focus():
			T.draw_focus(self, area)

	func _line(font: Font, at: Vector2, text: String, px: int, width: float, color: Color) -> void:
		draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, Kit.fit_px(font, text, px, width), color)

	## One simple mark for each category.
	func _icon(c: Vector2, category: String, tint: Color) -> void:
		draw_circle(c, 34, Color(T.INK, 0.85))
		draw_arc(c, 34, 0, TAU, 40, tint, 2.5, true)
		match category:
			"offensive":
				draw_colored_polygon(PackedVector2Array([c + Vector2(-15, 9), c + Vector2(-4, -17), c + Vector2(1, -4), c + Vector2(15, -11), c + Vector2(4, 16), c + Vector2(-1, 3)]), tint)
			"defensive":
				draw_colored_polygon(PackedVector2Array([c + Vector2(-15, -14), c + Vector2(15, -14), c + Vector2(13, 5), c + Vector2(0, 18), c + Vector2(-13, 5)]), tint)
			"movement":
				for k in 2:
					draw_polyline(PackedVector2Array([c + Vector2(-13 + k * 13, -13), c + Vector2(0 + k * 13, 0), c + Vector2(-13 + k * 13, 13)]), tint, 5.0, true)
			"weapon":
				draw_line(c + Vector2(-15, 15), c + Vector2(15, -15), tint, 5.0, true)
				draw_line(c + Vector2(-13, 1), c + Vector2(-1, 13), tint, 4.0, true)
			"ultimate":
				draw_circle(c, 8, tint)
				draw_arc(c, 17, -2.3, 0.9, 24, tint, 4.0, true)
				draw_arc(c, 17, 0.9 + 0.5, TAU - 2.3 - 0.5, 24, Color(tint, 0.5), 4.0, true)
			_:
				draw_colored_polygon(PackedVector2Array([c + Vector2(0, -18), c + Vector2(13, 0), c + Vector2(0, 18), c + Vector2(-13, 0)]), tint)


var row: HBoxContainer
var reroll: Button
var _opened := 0


func _init() -> void:
	add_theme_constant_override(&"separation", 14)
	row = HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 24)
	add_child(row)
	reroll = Btn.make("", &"secondary", _on_reroll)
	reroll.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	reroll.custom_minimum_size.x = 360
	add_child(reroll)


## offers from EndlessRun.offers. Focus goes to the card that had it before, or to the first one.
func show_offers(offers: Array, rerolls_left: int, take_focus := true) -> void:
	_opened = Time.get_ticks_msec()
	var at := 0
	for k in row.get_child_count():
		if (row.get_child(k) as Control).has_focus():
			at = k
	for old in row.get_children():
		row.remove_child(old)
		old.queue_free()
	for data: Dictionary in offers:
		var card := Card.new(data)
		card.pressed.connect(_on_card.bind(card))
		row.add_child(card)
	reroll.text = "Reroll   ·   %d left" % rerolls_left if rerolls_left > 0 else "No rerolls left"
	reroll.disabled = rerolls_left <= 0
	reroll.focus_mode = Control.FOCUS_ALL if rerolls_left > 0 else Control.FOCUS_NONE
	if not is_inside_tree():
		return
	for card: Control in row.get_children():
		card.focus_neighbor_bottom = card.get_path_to(reroll) if rerolls_left > 0 else NodePath()
	if row.get_child_count() > 0:
		reroll.focus_neighbor_top = reroll.get_path_to(row.get_child(mini(1, row.get_child_count() - 1)))
		if take_focus:
			(row.get_child(mini(at, row.get_child_count() - 1)) as Control).grab_focus()


func first_focus() -> Control:
	return row.get_child(0) as Control if row.get_child_count() > 0 else null


func _early() -> bool:
	return Time.get_ticks_msec() - _opened < GUARD_MS


func _on_card(card: Card) -> void:
	if _early() or card.disabled:
		return
	for other: Card in row.get_children():
		other.disabled = true
	AudioDirector.play_ui(&"confirm")
	picked.emit(card.offer.id)


func _on_reroll() -> void:
	if not _early():
		rerolled.emit()
