extends VBoxContainer
## The upgrades of one hero with their levels, and the synergies they form. `show_build(ups)`.

const T := preload("res://UI/theme/ui_theme.gd")
const Upgrades := preload("res://Scripts/endless/endless_upgrades.gd")
const Cards := preload("res://UI/widgets/endless_cards.gd")

var empty_text := "No upgrades yet."


func _init() -> void:
	add_theme_constant_override(&"separation", 8)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


## limit: how many upgrades are listed by name before the rest is summed up. 0 lists all.
func show_build(ups: Dictionary, limit := 0) -> void:
	for old in get_children():
		remove_child(old)
		old.queue_free()
	if ups.is_empty():
		add_child(_text(empty_text, T.PAPER_MUTE))
		return
	var found: Array = Upgrades.synergies(ups)
	if not found.is_empty():
		var names := PackedStringArray()
		for id: String in found:
			names.append(Upgrades.SYNERGIES[id][0])
		add_child(_text("Synergies:  " + ",  ".join(names), T.GOLD))
	var ids: Array = ups.keys()
	ids.sort_custom(func(a: String, b: String) -> bool:
		var ra: int = Upgrades.RARITIES.find(Upgrades.CATALOG[a][2])
		var rb: int = Upgrades.RARITIES.find(Upgrades.CATALOG[b][2])
		return ra > rb if ra != rb else a < b)
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override(&"h_separation", 8)
	flow.add_theme_constant_override(&"v_separation", 8)
	flow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(flow)
	for k in ids.size():
		if limit > 0 and k == limit and ids.size() > limit + 1:
			flow.add_child(_chip("+%d more" % (ids.size() - limit), T.PAPER_MUTE))
			break
		var row: Array = Upgrades.CATALOG[ids[k]]
		flow.add_child(_chip(row[0] if int(row[3]) == 1 else "%s  %d" % [row[0], ups[ids[k]]], Cards.COLORS[row[2]]))


func _text(text: String, color: Color) -> Label:
	var l := T.label(text, &"small", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


func _chip(text: String, tint: Color) -> Control:
	var box := PanelContainer.new()
	var style := T.flat(Color(T.INK, 0.86), 12, 5)
	style.border_width_left = 4
	style.border_color = tint
	box.add_theme_stylebox_override(&"panel", style)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(T.label(text, &"small", T.PAPER))
	return box
