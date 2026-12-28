extends Control
## A quiet fitting room around the SAME sprite, outfit, skin and rarity renderer as a match.

const T := preload("res://UI/theme/ui_theme.gd")
const Fighter := preload("res://Scripts/match/fighter_view.gd")
const Kit := preload("res://UI/Screens/select_kit.gd")

var fighter: Fighter
var character_id := ""
var rarity_id := "standard"
var gear: Dictionary = {}
var category := "outfit"
var mode := "idle"
var current := false
var _time := 0.0
var _accent := T.PAPER_MUTE
var _title := ""
var _token := false
var _multiplier := 0


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	custom_minimum_size = Vector2(260, 300)
	fighter = Fighter.new()
	fighter.preview_effects = false
	fighter.show_marker = false
	add_child(fighter)
	resized.connect(_layout)


func show_item(char_id: String, rarity: String, equipment: Dictionary, row: Dictionary, show_current: bool) -> void:
	var changed := character_id != char_id or rarity_id != rarity
	character_id = char_id
	rarity_id = rarity
	gear = equipment.duplicate(true)
	category = str(row.get("category", "outfit"))
	current = show_current
	_token = category == "token"
	_title = str(row.get("name", ""))
	_multiplier = int(row.get("token_multiplier", 0))
	_accent = Color(str(row.get("color", "988d82")))
	fighter.visible = not _token and not char_id.is_empty()
	if fighter.visible:
		if changed:
			fighter.setup(char_id, rarity)
		if fighter.has_method("set_gear"):
			fighter.call("set_gear", gear)
		play_mode(mode)
	_layout()
	queue_redraw()


func play_mode(next: String) -> void:
	mode = next
	if character_id.is_empty() or _token:
		return
	match mode:
		"weapon":
			if fighter.has_method("preview_weapon"):
				fighter.call("preview_weapon")
			elif str(gear.get("weapon", "")).is_empty():
				fighter.play("weapon_idle")
			else:
				fighter.play("idle")
				fighter.weapon.visible = true
		"attack": fighter.play("light3")
		"ultimate":
			if fighter.has_method("preview_ultimate"):
				fighter.call("preview_ultimate")
			else:
				fighter.play("special_n")
		_: fighter.play(mode)
	# An accessibility setting also pauses catalog loops, not just background motion.
	fighter.set_process(not T.reduced_motion())
	if T.reduced_motion():
		fighter.call("_process", 0.0)
	_layout()


func _layout() -> void:
	if fighter == null:
		return
	var height := maxf(150.0, fighter.height + 28.0)
	var factor := minf(maxf(100.0, size.y - 86.0) / height, maxf(100.0, size.x - 70.0) / (355.0 if mode in ["weapon", "attack", "ultimate"] or category in ["weapon", "skin"] else 230.0))
	fighter.scale = Vector2.ONE * factor
	fighter.position = Vector2(size.x * 0.48, size.y - 46.0)
	fighter.floor_y = INF
	queue_redraw()


func _process(delta: float) -> void:
	if not is_visible_in_tree() or T.reduced_motion():
		return
	_time += delta
	if _token or category == "effect":
		queue_redraw()


func _draw() -> void:
	var box := Rect2(Vector2.ZERO, size)
	draw_rect(box, T.INK_2)
	draw_rect(Rect2(0, 0, size.x, 3), T.RED)
	T.draw_stitch(self, Vector2(18, size.y - 20), Vector2(size.x - 18, size.y - 20), T.LINE)
	draw_line(Vector2(24, size.y - 45), Vector2(size.x - 24, size.y - 45), T.LINE_SOFT, 1)
	var px := mini(T.scaled(18), 23)
	draw_string(T.font(&"strong"), Vector2(20, 29), "TOKEN INVENTORY" if _token else ("CURRENT EQUIPMENT" if current else "TRY IT ON"), HORIZONTAL_ALIGNMENT_LEFT, size.x - 40, px, T.PAPER_DIM)
	if _token:
		var c := Vector2(size.x * 0.5, size.y * 0.51)
		var r := minf(size.x * 0.19, size.y * 0.28)
		var bob := 0.0 if T.reduced_motion() else sin(_time * 1.5) * 3.0
		c.y += bob
		draw_circle(c + Vector2(0, 5), r, T.INK)
		draw_circle(c, r, _accent.darkened(0.6), true, -1, true)
		draw_arc(c, r - 5, 0, TAU, 64, _accent, 3, true)
		draw_arc(c, r - 14, 0, TAU, 64, Color(_accent, 0.5), 1, true)
		var stamp := "%dx" % _multiplier if _multiplier > 0 else ("GUARD" if "Protection" in _title else ("SWAT" if "SWAT" in _title else "NEW"))
		Kit.text_c(self, T.font(&"display"), c, stamp, int(r * 0.55), T.PAPER)
		Kit.text_c(self, T.font(&"body"), Vector2(size.x * 0.5, size.y - 67), "ONE USE  /  SELECT IN CRATES", px, T.PAPER_DIM)
	else:
		if category == "banner":
			var banner := Rect2(size.x * 0.08, size.y * 0.35, size.x * 0.84, 84)
			draw_rect(banner, Color(_accent.darkened(0.67), 0.8))
			T.draw_stitched_rect(self, banner, _accent, 8)
		elif category == "effect":
			# A restrained color study behind the fighter; actual ultimate accents use shared FX.
			for i in 12:
				var x := size.x * (0.18 + fmod(i * 0.193, 0.64))
				var progress := fmod(float(i) / 12.0 + _time * 0.12, 1.0)
				var y := size.y * (0.88 - progress * 0.66)
				draw_line(Vector2(x, y), Vector2(x + 3, y - 9), Color(_accent, sin(progress * PI) * 0.6), 2, true)
		var name := Kit.char_name(character_id) if not character_id.is_empty() else ""
		draw_string(T.font(&"strong"), Vector2(20, size.y - 27), name.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, size.x * 0.48, px, T.PAPER)
		var rarity_name := rarity_id.capitalize()
		var width := T.font(&"body").get_string_size(rarity_name, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
		draw_string(T.font(&"body"), Vector2(size.x - width - 20, size.y - 27), rarity_name, HORIZONTAL_ALIGNMENT_LEFT, -1, px, T.PAPER_DIM)
