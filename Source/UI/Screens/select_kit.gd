extends RefCounted
## Small helpers shared by select, crates, collection, results and the HUD.

const T = preload("res://UI/theme/ui_theme.gd")
const Rarity = preload("res://UI/widgets/rarity.gd")
const Loadout = preload("res://Scripts/sim/loadout.gd")
const Shop = preload("res://Scripts/meta/shop_service.gd")

## Stat order and labels, the same on every sheet.
const STATS: Array = [
	["speed", "Speed"], ["power", "Power"], ["jump", "Jump"], ["agility", "Agility"], ["weight", "Weight"],
	["defense", "Defense"], ["attack_speed", "Attack speed"], ["recovery", "Recovery"], ["knockback", "Knockback"],
	["stamina", "Stamina"], ["reach", "Reach"],
]
const SPECIALS: PackedStringArray = ["special_n", "special_s", "special_u", "special_d"]
const MOVE_LABELS := {
	"light1": "Light 1", "light2": "Light 2", "light3": "Light 3", "light_side": "Light side", "light_up": "Light up",
	"light_down": "Light down", "heavy_side": "Heavy side", "heavy_up": "Heavy up", "heavy_down": "Heavy down",
	"air_n": "Air neutral", "air_f": "Air forward", "air_b": "Air back", "air_u": "Air up", "air_d": "Air down",
	"special_n": "Special", "special_s": "Side special", "special_u": "Up special", "special_d": "Down special",
	"grab": "Grab", "throw_f": "Forward throw", "throw_b": "Back throw", "throw_u": "Up throw", "throw_d": "Down throw",
}
static var _shop: Shop


static func node(n: String) -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node_or_null("/root/" + n)


static func content() -> Node:
	return node("Content")


static func character(id: String) -> Dictionary:
	return content().call("character", id) if id != "" else {}


static func char_name(id: String) -> String:
	return str(character(id).get("name", id.capitalize()))


static func _catalog() -> Shop:
	if _shop == null or _shop.save != node("Save"):
		_shop = Shop.new()
	return _shop


static func gear_for(id: String) -> Dictionary:
	# Match the fitting room's ownership and character eligibility checks.
	return _catalog().gear_for(id)


static func is_favorite(id: String, rarity: String) -> bool:
	var save := node("Save")
	return save != null and save.has_method("is_favorite") and bool(save.call("is_favorite", id, rarity))


static func favorite_variants(id: String) -> PackedStringArray:
	var out: PackedStringArray = []
	var save := node("Save")
	if save == null:
		return out
	for rarity: String in save.call("owned_rarities", id):
		if is_favorite(id, rarity):
			out.append(rarity)
	return out


## Stable groups keep the familiar roster order within favorites and the remaining fighters.
static func roster_ids() -> PackedStringArray:
	var favorites: PackedStringArray = []
	var rest: PackedStringArray = []
	for id: String in content().call("character_ids"):
		if favorite_variants(id).is_empty():
			rest.append(id)
		else:
			favorites.append(id)
	favorites.append_array(rest)
	return favorites


static func preferred_rarity(id: String) -> String:
	var save := node("Save")
	var have: PackedStringArray = save.call("owned_rarities", id)
	var eq: Dictionary = save.call("equipped")
	var equipped := str(eq.get("rarity", "standard"))
	if str(eq.get("char", "")) == id and have.has(equipped):
		return equipped
	var favorites := favorite_variants(id)
	if not favorites.is_empty():
		return favorites[favorites.size() - 1]
	return "standard" if have.is_empty() or have.has("standard") else have[have.size() - 1]


static func gear_item(category: String, id: String) -> Dictionary:
	return _catalog().item(category, id)


static func weapon_info(fighter: String, gear: Dictionary) -> Dictionary:
	return Loadout.weapon_for(fighter, gear, true, content().get("weapons"))


static func gear_name(category: String, id: String, fighter := "") -> String:
	if id.is_empty():
		if category == "outfit":
			id = "quarter_zip" if fighter == "kyle" else "classic"
			return str(gear_item(category, id).get("name", "Signature outfit"))
		if category == "weapon":
			return str(character(fighter).get("weapon", "Signature weapon"))
		return "Default"
	return str(gear_item(category, id).get("name", id.replace("_", " ").capitalize()))


## This insignia belongs to the fighter. Its color never follows the equipped rarity.
static func set_rank(l: Label, c: Dictionary) -> void:
	var rank := str(c.get("rank", ""))
	var instructor := rank.to_lower() == "swat instructor"
	l.text = rank.to_upper() if instructor else rank
	l.visible = rank != ""
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var f := T.font(&"num")
	l.add_theme_font_override(&"font", f)
	l.add_theme_font_size_override(&"font_size", fit_px(f, l.text, mini(T.scaled(24), 28), 166.0))
	l.add_theme_color_override(&"font_color", T.GOLD.lightened(0.25) if instructor else T.PAPER)
	var plate := T.flat(Color(T.GOLD_DEEP, 0.22) if instructor else T.INK_4, 10, 1)
	plate.border_color = T.GOLD if instructor else T.PAPER_MUTE
	plate.border_width_left = 3
	plate.border_width_right = 3
	l.add_theme_stylebox_override(&"normal", plate)
	l.reset_size()


static func ui_sound(id: StringName) -> void:
	node("AudioDirector").call("play_ui", id)


static func reduced_motion() -> bool:
	return bool(T.setting("reduce_motion", false)) or T.reduced_motion()


static func particles() -> float:
	var s := node("Settings")
	return float(s.call("particle_scale")) if s != null and s.has_method("particle_scale") else 1.0


static func player_color(slot: int) -> Color:
	if bool(T.setting("colorblind_colors", false)):
		var s := node("Settings")
		if s.has_method("player_color"):
			return s.call("player_color", slot)
	return T.PLAYER[posmod(slot, T.PLAYER.size())]


## Rows for the star widget. Stars are the character's own rating. With compare_rarity each row also
## states how much that rarity changes the stat against Standard.
static func star_rows(c: Dictionary, compare_rarity := "") -> Array:
	var out: Array = []
	var stats: Dictionary = c.get("stats", {})
	for s: Array in STATS:
		var row := {"label": s[1], "value": int(stats.get(s[0], 0))}
		if compare_rarity != "":
			var d := stat_delta(s[0], compare_rarity)
			row["note"] = "0%" if absf(d) < 0.05 else "%+.1f%%" % d
			row["good"] = signf(d)
		out.append(row)
	return out


static func multiplier(rarity: String) -> float:
	return float(Rarity.info(rarity).get("multiplier", 1.0))


## The real change of one stat in percent. Rarity reaches each stat with its own damping.
static func stat_delta(stat: String, rarity: String) -> float:
	var damping: Dictionary = content().get("damping") if content().get("damping") is Dictionary else {}
	return (multiplier(rarity) - 1.0) * float(damping.get(stat, 100))


static func rarity_effect(rarity: String, balanced := false) -> String:
	if balanced:
		return "Base stats (balanced)"
	var m := multiplier(rarity)
	return "Base stats" if is_equal_approx(m, 1.0) else "%.2fx rarity" % m


## Shrinks a label's font until the text fits the width. Never clips, never wraps.
static func fit(l: Label, text: String, style: StringName, max_w: float, min_px := 20) -> void:
	l.text = text
	var f := T.style_font(style)
	var px := T.fs(style)
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	if w > max_w and w > 0.0:
		px = maxi(min_px, floori(float(px) * max_w / w))
	l.add_theme_font_override(&"font", f)
	l.add_theme_font_size_override(&"font_size", px)


static func fit_px(f: Font, text: String, px: int, max_w: float) -> int:
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	return px if w <= max_w or w <= 0.0 else maxi(12, floori(float(px) * max_w / w))


## Text centred on a point.
static func text_c(ci: CanvasItem, f: Font, at: Vector2, text: String, px: int, col: Color) -> void:
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	ci.draw_string(f, at + Vector2(-w * 0.5, (f.get_ascent(px) - f.get_descent(px)) * 0.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, px, col)


static func comma(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.right(3) + out
		s = s.left(-3)
	return ("-" if n < 0 else "") + s + out


static func clock(seconds: int) -> String:
	return "%d:%02d" % [seconds / 60, seconds % 60]


## The coin: a gold disc with a square hole, like an old Korean coin.
static func coin(ci: CanvasItem, c: Vector2, r: float, squash := 1.0) -> void:
	ci.draw_set_transform(c, 0.0, Vector2(maxf(0.06, absf(squash)), 1.0))
	ci.draw_circle(Vector2.ZERO, r, T.GOLD_DEEP, true, -1.0, true)
	ci.draw_circle(Vector2.ZERO, r * 0.9, T.GOLD, true, -1.0, true)
	ci.draw_arc(Vector2.ZERO, r * 0.74, 0.0, TAU, 28, T.GOLD_DEEP, maxf(1.0, r * 0.08), true)
	var h := r * 0.27
	ci.draw_rect(Rect2(-h, -h, h * 2.0, h * 2.0), T.GOLD_DEEP)
	ci.draw_rect(Rect2(-h * 0.7, -h * 0.7, h * 1.4, h * 1.4), T.INK)
	ci.draw_set_transform(Vector2.ZERO)


## Vertical lacquer patch with white Hangul, one syllable per line.
static func patch(ci: CanvasItem, r: Rect2, text: String, bg := T.RED) -> void:
	ci.draw_rect(r, bg, true, -1.0, true)
	T.draw_stitched_rect(ci, r, Color(T.PAPER, 0.55), minf(7.0, r.size.x * 0.12))
	var f := T.font(&"hangul")
	var step := (r.size.y - r.size.x * 0.35) / float(maxi(1, text.length()))
	var px := floori(minf(r.size.x * 0.66, step * 0.92))
	for i in text.length():
		text_c(ci, f, Vector2(r.get_center().x, r.position.y + r.size.x * 0.175 + step * (float(i) + 0.5)), text[i], px, T.PAPER)


## A character without artwork: head and shoulders of the ink figure, never a letter.
static func bust_figure(ci: CanvasItem, r: Rect2, col: Color) -> void:
	var c := Vector2(r.get_center().x, r.position.y)
	var u := minf(r.size.x, r.size.y)
	ci.draw_circle(c + Vector2(0, r.size.y * 0.36), u * 0.19, col, true, -1.0, true)
	ci.draw_colored_polygon(PackedVector2Array([c + Vector2(-u * 0.1, r.size.y * 0.52), c + Vector2(u * 0.1, r.size.y * 0.52), c + Vector2(u * 0.36, r.size.y * 0.72),
		Vector2(c.x + u * 0.4, r.end.y), Vector2(c.x - u * 0.4, r.end.y), c + Vector2(-u * 0.36, r.size.y * 0.72)]), col)


static func lock_icon(ci: CanvasItem, c: Vector2, s: float, col: Color) -> void:
	ci.draw_rect(Rect2(c.x - s * 0.5, c.y - s * 0.08, s, s * 0.72), col)
	ci.draw_arc(c + Vector2(0, -s * 0.1), s * 0.31, PI, TAU, 16, col, s * 0.15, true)


## A fighter in guard, drawn from capsules. Stands in for artwork that is not installed.
## `h` is the figure height, `at` the feet centre, `pose` one of guard, punch, kick, rise.
static func figure(ci: CanvasItem, at: Vector2, h: float, facing: float, col: Color, belt: Color, pose := "guard", breath := 0.0) -> void:
	var p := {
		"head": Vector2(0.02, -0.90), "neck": Vector2(0.0, -0.80), "hip": Vector2(-0.03, -0.47),
		"kf": Vector2(0.15, -0.26), "ff": Vector2(0.15, 0.0), "kb": Vector2(-0.13, -0.24), "fb": Vector2(-0.21, 0.0),
		"ef": Vector2(0.13, -0.63), "hf": Vector2(0.23, -0.77), "eb": Vector2(-0.06, -0.60), "hb": Vector2(0.10, -0.70),
	}
	match pose:
		"punch":
			p.merge({"ef": Vector2(0.18, -0.74), "hf": Vector2(0.40, -0.76), "head": Vector2(0.06, -0.89), "neck": Vector2(0.04, -0.79)}, true)
		"kick":
			p.merge({"kf": Vector2(0.20, -0.56), "ff": Vector2(0.46, -0.72), "head": Vector2(-0.10, -0.88), "neck": Vector2(-0.08, -0.78), "kb": Vector2(-0.04, -0.24), "fb": Vector2(-0.07, 0.0)}, true)
		"rise":
			p.merge({"kf": Vector2(0.13, -0.38), "ff": Vector2(0.03, -0.20), "kb": Vector2(-0.12, -0.22), "fb": Vector2(-0.22, -0.08), "hf": Vector2(0.17, -0.98), "ef": Vector2(0.14, -0.84)}, true)
	var q := {}
	for k: String in p:
		var v: Vector2 = p[k]
		var lift := breath * 0.008 if v.y < -0.4 else 0.0
		q[k] = at + Vector2(v.x * facing, v.y + lift) * h
	var limb := func(a: String, b: String, w: float, c: Color) -> void:
		ci.draw_line(q[a], q[b], c, w * h, true)
		ci.draw_circle(q[a], w * h * 0.5, c, true, -1.0, true)
		ci.draw_circle(q[b], w * h * 0.5, c, true, -1.0, true)
	var back := col.darkened(0.28)
	limb.call("neck", "eb", 0.075, back)
	limb.call("eb", "hb", 0.06, back)
	limb.call("hip", "kb", 0.115, back)
	limb.call("kb", "fb", 0.095, back)
	limb.call("hip", "kf", 0.12, col)
	limb.call("kf", "ff", 0.10, col)
	limb.call("neck", "hip", 0.17, col)
	ci.draw_line(q["hip"] + Vector2(-0.085, -0.03) * h, q["hip"] + Vector2(0.085, -0.03) * h, belt, 0.035 * h)
	limb.call("neck", "ef", 0.08, col)
	limb.call("ef", "hf", 0.065, col)
	ci.draw_circle(q["head"], 0.066 * h, col, true, -1.0, true)
