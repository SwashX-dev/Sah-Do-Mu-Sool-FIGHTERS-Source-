extends Control
## One key cap or gamepad button for an input action. Follows the last used device.
## Glyph.make(&"ui_accept"). Glyph.text_key("F1") shows a fixed key.

const T := preload("res://UI/theme/ui_theme.gd")

## action -> [keyboard text, gamepad button]
const MAP: Dictionary = {
	&"ui_accept": ["Enter", "south"],
	&"ui_cancel": ["Esc", "east"],
	&"menu_alt": ["R", "west"],
	&"menu_extra": ["F", "north"],
	&"menu_tab_prev": ["Q", "l1"],
	&"menu_tab_next": ["E", "r1"],
	&"menu_pause": ["Esc", "start"],
	&"nav": ["Arrows", "dpad"],
	&"nav_h": ["Left / Right", "dpad"],
}

var action: StringName = &"ui_accept"
var fixed := ""
var local_slot := -1


static func make(for_action: StringName, for_slot: int = -1) -> Control:
	var g: Control = (load("res://UI/widgets/glyph.gd") as GDScript).new()
	g.set(&"action", for_action)
	g.set(&"local_slot", for_slot)
	return g


static func text_key(key: String) -> Control:
	var g: Control = (load("res://UI/widgets/glyph.gd") as GDScript).new()
	g.set(&"fixed", key)
	return g


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER


func _ready() -> void:
	App.device_kind_changed.connect(func(_pad: bool) -> void: _refresh())
	Controls.prompts_changed.connect(_refresh)
	Controls.bindings_changed.connect(_refresh)
	_refresh()


func _binding() -> Dictionary:
	return Controls.prompt_binding(String(action), local_slot) if fixed == "" else {}


func _family() -> String:
	return str(Controls.prompt_device(local_slot).get("family", "keyboard"))


func _key_text() -> String:
	if fixed != "":
		return fixed
	var binding := _binding()
	if not binding.is_empty():
		return str(binding["label"])
	var fallback := String((MAP.get(action, [String(action), ""]) as Array)[0])
	var position := String((MAP.get(action, ["", ""]) as Array)[1])
	if _family() != "keyboard" and position in ["south", "east", "west", "north", "l1", "r1", "start"]:
		var button: int = {"south": 0, "east": 1, "west": 2, "north": 3, "l1": 9, "r1": 10, "start": 6}[position]
		return Controls.event_label({"t": "btn", "b": button}, _family())
	return fallback


func _pad() -> String:
	if fixed != "" or _family() == "keyboard":
		return ""
	var binding := _binding()
	if not binding.is_empty():
		var entry: Dictionary = binding["event"]
		if entry["t"] == "btn":
			return {0: "south", 1: "east", 2: "west", 3: "north"}.get(int(entry["b"]), "label")
		return "label"
	return String((MAP.get(action, ["", "label"]) as Array)[1])


func _refresh() -> void:
	var h := T.scaled(36)
	if _pad() == "" or _pad() not in ["south", "east", "west", "north", "dpad"] or _family() == "generic":
		var w := T.font(&"strong").get_string_size(_key_text(), HORIZONTAL_ALIGNMENT_LEFT, -1, T.scaled(20)).x
		custom_minimum_size = Vector2(maxf(h, w + 22), h)
	else:
		custom_minimum_size = Vector2(h, h)
	queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, custom_minimum_size)
	var pad := _pad()
	if pad == "":
		draw_rect(r, T.PAPER_DIM)
		draw_rect(Rect2(0, r.size.y - 4, r.size.x, 4), T.PAPER_MUTE)
		_centre(_key_text(), r.grow_individual(0, 0, 0, -3), T.INK, 20)
		return
	var c := r.get_center()
	var rad := r.size.y * 0.5 - 1.0
	var ps := _family() in ["ps4", "ps5"]
	match pad:
		"south", "east", "west", "north":
			if _family() == "generic":
				draw_rect(r, T.PAPER_DIM)
				_centre(_key_text(), r, T.INK, 20)
				return
			draw_circle(c, rad, T.PAPER_DIM, true, -1.0, true)
			if ps:
				var k := rad * 0.45
				match pad:
					"south":
						draw_line(c - Vector2(k, k), c + Vector2(k, k), T.INK, 3.0, true)
						draw_line(c + Vector2(k, -k), c + Vector2(-k, k), T.INK, 3.0, true)
					"east": draw_arc(c, k * 1.15, 0, TAU, 32, T.INK, 3.0, true)
					"west": draw_rect(Rect2(c - Vector2(k, k), Vector2(k, k) * 2.0), T.INK, false, 3.0)
					"north": draw_polyline(PackedVector2Array([c + Vector2(0, -k * 1.2), c + Vector2(k * 1.2, k * 0.8), c + Vector2(-k * 1.2, k * 0.8), c + Vector2(0, -k * 1.2)]), T.INK, 3.0, true)
			else:
				_centre(_key_text(), r, T.INK, 22)
		"dpad":
			var a := rad * 0.36
			draw_rect(Rect2(c.x - rad, c.y - a, rad * 2, a * 2), T.PAPER_DIM)
			draw_rect(Rect2(c.x - a, c.y - rad, a * 2, rad * 2), T.PAPER_DIM)
		_:
			draw_rect(r, T.PAPER_DIM)
			_centre(_key_text(), r, T.INK, 18)


func _centre(text: String, r: Rect2, col: Color, px: int) -> void:
	var f := T.font(&"strong")
	px = T.scaled(px)
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	draw_string(f, Vector2(r.position.x + (r.size.x - w) * 0.5, r.get_center().y + (f.get_ascent(px) - f.get_descent(px)) * 0.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)
