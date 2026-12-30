extends Control
## Base for shell screens: safe margins, header, body, prompt bar. A screen may ignore any part of it.
## extends "res://UI/widgets/screen.gd"

const T := preload("res://UI/theme/ui_theme.gd")
const Btn := preload("res://UI/widgets/button.gd")
const MenuItem := preload("res://UI/widgets/menu_item.gd")
const Prompts := preload("res://UI/widgets/prompt_bar.gd")
const Patch := preload("res://UI/widgets/hangul_patch.gd")
const Belt := preload("res://UI/widgets/belt_divider.gd")
const Panel2 := preload("res://UI/widgets/panel.gd")
const Coins := preload("res://UI/widgets/coin_counter.gd")

var bg: StringName = &"menu"
var prompts: Prompts = null


func enter(_args: Dictionary) -> void:
	pass


func leave() -> void:
	pass


## Patch, title and optional coin balance. Returns the header row.
func header(title: String, show_coins: bool = false) -> HBoxContainer:
	var patch: Control = Patch.make(26, "사도무술", 30.0)
	patch.position = Vector2(T.MARGIN_X, -10)
	add_child(patch)
	var h := T.hbox(24)
	h.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	h.offset_left = T.MARGIN_X + 68
	h.offset_right = -T.MARGIN_X
	h.offset_top = 40
	h.offset_bottom = 140
	var l := T.label(title.to_upper(), &"title")
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(l)
	h.add_child(T.grow())
	if show_coins:
		h.add_child(Coins.make())
	add_child(h)
	return h


## Content area between header and prompt bar. width 0 = up to the right margin.
func body(width: float = 0.0, top: float = 184.0) -> MarginContainer:
	var m := MarginContainer.new()
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if width > 0.0:
		m.set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
		m.offset_right = T.MARGIN_X + width
	else:
		m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		m.offset_right = -T.MARGIN_X
	m.offset_left = T.MARGIN_X
	m.offset_top = top
	m.offset_bottom = -(T.MARGIN_BOTTOM + 24)
	add_child(m)
	return m


func footer(list: Array) -> void:
	if prompts == null:
		var line := Control.new()
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		line.offset_left = T.MARGIN_X
		line.offset_right = -T.MARGIN_X
		line.offset_top = -T.MARGIN_BOTTOM + 8
		line.offset_bottom = -T.MARGIN_BOTTOM + 20
		line.draw.connect(func() -> void:
			# A consistent dark band keeps bindings readable over lit floorboards.
			line.draw_rect(Rect2(-T.MARGIN_X, 1, line.size.x + 2 * T.MARGIN_X, T.MARGIN_BOTTOM), Color(T.INK, 0.78))
			T.draw_double(line, Vector2(0, 2), Vector2(line.size.x, 2), Color(T.PAPER_MUTE, 0.45), -6.0))
		add_child(line)
		prompts = Prompts.new()
		prompts.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
		prompts.offset_left = T.MARGIN_X
		prompts.offset_top = -83 if T.mobile else -72
		prompts.offset_bottom = -9 if T.mobile else -32
		add_child(prompts)
	prompts.set_prompts(list)
