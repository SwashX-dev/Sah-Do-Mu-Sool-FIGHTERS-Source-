extends RefCounted
## Small helpers shared by select, crates, collection, results and the HUD.

const T = preload("res://UI/theme/ui_theme.gd")
const Rarity = preload("res://UI/widgets/rarity.gd")
const Loadout = preload("res://Scripts/sim/loadout.gd")
const Shop = preload("res://Scripts/meta/shop_service.gd")
const Custom = preload("res://Scripts/story/custom_fighter.gd")
const Proto = preload("res://Networking/protocol.gd")

const MASTER := "mastergeorge"
const GRANDMASTER := "grandmaster"
## A roster key is a character id or one of the creator slots, "custom:0" to "custom:4".
## Keys stay inside the menus. Match configs and rooms carry `char` and `custom`.
const CUSTOM_KEY := "custom:"
## no_george: 0 allows everybody, 1 excludes Master George, 2 excludes both.
const GEORGE_RULES: Array = [[0, "Off - all fighters"], [1, "On - no Master George"], [2, "On - no Georges"]]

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
static var _sheets: Dictionary = {}
static var _builds: Dictionary = {}


static func node(n: String) -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node_or_null("/root/" + n)


static func content() -> Node:
	return node("Content")


## The sheet of a character or of a saved custom fighter.
static func character(id: String) -> Dictionary:
	if id == "":
		return {}
	return custom_sheet(custom_data(id)) if custom_slot(id) >= 0 else content().call("character", id)


static func char_name(id: String) -> String:
	return str(character(id).get("name", id.capitalize()))


# ---- Custom fighters ----

static func custom_key(slot: int) -> String:
	return CUSTOM_KEY + str(slot)


## -1 for an ordinary character id.
static func custom_slot(key: String) -> int:
	var n := key.trim_prefix(CUSTOM_KEY)
	if n == key or not n.is_valid_int() or int(n) < 0 or int(n) >= Custom.SLOT_COUNT:
		return -1
	return int(n)


## The checked build in a creator slot, or {}. Shared: treat it as read-only.
static func custom_data(key: String) -> Dictionary:
	var slot := custom_slot(key)
	if slot < 0:
		return {}
	var save := node("Save")
	var state: Variant = (save.get("profile") as Dictionary).get("custom_fighters") if save != null else null
	var slots: Variant = (state as Dictionary).get("slots") if state is Dictionary else null
	var raw: Variant = (slots as Array)[slot] if slots is Array and slot < (slots as Array).size() else null
	if not raw is Dictionary:
		return {}
	# Checking a build walks the whole shop catalog, and the roster asks on every frame it animates.
	var known: Dictionary = _builds.get(slot, {})
	if known.is_empty() or known["raw"] != raw:
		known = {"raw": (raw as Dictionary).duplicate(true), "data": Custom.slot(slot)}
		_builds[slot] = known
	return known["data"]


## Reads like any character: the custom name and stars, the moves of the chosen moveset and the chosen ultimate.
static func custom_sheet(data: Dictionary) -> Dictionary:
	if data.is_empty():
		return {}
	var id := hash(data)
	var known: Dictionary = _sheets.get(id, {})
	if not known.is_empty() and known["custom"] == data:
		return known
	var moveset: Dictionary = content().call("character", str(data.get("moveset", "")))
	var caster: Dictionary = content().call("character", str(data.get("ultimate", "")))
	var out: Dictionary = (content().call("character", str(data.get("base", ""))) as Dictionary).duplicate()
	if out.is_empty() or moveset.is_empty() or caster.is_empty():
		return {}
	var cm := int(data.get("height_cm", out.get("height_cm", 170)))
	if data.has("height_cm"):
		out["height_label"] = height_label(cm)
	out.merge({
		"name": str(data.get("name", "Custom")), "height_cm": cm, "stats": data.get("stats", {}), "rank": "Custom",
		"moves": moveset.get("moves", {}), "combo": moveset.get("combo", []),
		"style": "%s moveset" % str(moveset.get("name", "")),
		"description": "Your own fighter. %d stars, shared out by hand." % Custom.BUDGET,
		"ultimate": str(caster.get("ultimate", "")), "ultimate_description": str(caster.get("ultimate_description", "")),
		"custom": data.duplicate(true),
	}, true)
	if moveset.has("ability_preview"):
		out["ability_preview"] = moveset["ability_preview"]
	else:
		out.erase("ability_preview")
	if _sheets.size() > 24:
		_sheets.clear()
	_sheets[id] = out
	return out


static func height_label(cm: int) -> String:
	var inches := roundi(float(cm) / 2.54)
	return "%d'%d\" / %d cm" % [inches / 12, inches % 12, cm]


## The character whose artwork stands for a roster key.
static func art_id(key: String) -> String:
	return str(custom_data(key).get("base", "")) if custom_slot(key) >= 0 else key


## Character folders are not always the capitalized id, for example "younggeorge" lives in YoungGeorge.
static func portrait(key: String, kind := "bust") -> Texture2D:
	if custom_slot(key) >= 0:
		var own := preload("res://Scripts/match/custom_portrait.gd").texture(custom_data(key))
		if own != null:
			return own
	var id := art_id(key)
	var dir := str(content().call("character_dir", id)) if id != "" else ""
	return T.art("%s/portraits/%s.webp" % [dir, kind]) if dir != "" else null


# ---- Roster rules ----

## Every rarity a fighter can have. Master George exists in one form, and custom fighters have none.
static func variants(id: String) -> PackedStringArray:
	if custom_slot(id) >= 0:
		return PackedStringArray(["standard"])
	return PackedStringArray([GRANDMASTER]) if id == MASTER else Rarity.ids()


static func default_rarity(id: String) -> String:
	return GRANDMASTER if id == MASTER else "standard"


static func clean_no_george(v: Variant) -> int:
	return clampi(int(v), 0, 2) if v is int or v is float else 1


static func no_george_text(rule: int) -> String:
	return str(GEORGE_RULES[clean_no_george(rule)][1])


## "" when the fighter may be used, else one sentence that says why not. `custom` is a remote player's build.
## A custom fighter with a George's body counts as that George, so a host can check `char` alone.
static func blocked(key: String, no_george: int, customs := true, custom: Dictionary = {}) -> String:
	var own := custom_slot(key) >= 0
	if (own or not custom.is_empty()) and not customs:
		return "Custom fighters are off in this match."
	var id := str(custom.get("base", key)) if not custom.is_empty() else art_id(key)
	# The same check the host of a room uses.
	if not Proto.character_allowed(id, no_george):
		var who := str((content().call("character", id) as Dictionary).get("name", id.capitalize()))
		return "No George Mode excludes %s." % who if not own and custom.is_empty() else "No George Mode excludes fighters with %s's body." % who
	return ""


## What a match config or a room needs to know about a choice.
static func player_fields(key: String, rarity := "", human := true) -> Dictionary:
	var custom := custom_data(key)
	if not custom.is_empty():
		return {"char": custom["base"], "rarity": "standard", "gear": (custom.get("gear", {}) as Dictionary).duplicate(true), "custom": custom.duplicate(true)}
	var fixed := key == MASTER or rarity == "" or rarity == GRANDMASTER
	return {"char": key, "rarity": default_rarity(key) if fixed else rarity, "gear": gear_for(key) if human else {}}


## Allowed choices for lists and random picks: fighters in roster order, then the saved custom fighters.
static func choices(no_george: int, customs := true, owned_only := false) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var save := node("Save")
	for id in roster_ids():
		if blocked(id, no_george) == "" and (not owned_only or bool(save.call("owns", id))):
			out.append({"key": id, "name": char_name(id), "char": id, "custom": false})
	if customs:
		for i in Custom.SLOT_COUNT:
			var data := custom_data(custom_key(i))
			if not data.is_empty() and blocked(custom_key(i), no_george) == "":
				out.append({"key": custom_key(i), "name": str(data["name"]), "char": str(data["base"]), "custom": true})
	return out


## The slot that holds this build, or "" when it is not one of ours.
static func key_for_custom(data: Dictionary) -> String:
	for i in Custom.SLOT_COUNT:
		if not data.is_empty() and custom_data(custom_key(i)) == data:
			return custom_key(i)
	return ""


static func _catalog() -> Shop:
	if _shop == null or _shop.save != node("Save"):
		_shop = Shop.new()
	return _shop


static func gear_for(id: String) -> Dictionary:
	if custom_slot(id) >= 0:
		return (custom_data(id).get("gear", {}) as Dictionary).duplicate(true)
	# Match the fitting room's ownership and character eligibility checks.
	return _catalog().gear_for(id)


static func is_favorite(id: String, rarity: String) -> bool:
	var save := node("Save")
	return save != null and save.has_method("is_favorite") and bool(save.call("is_favorite", id, rarity))


static func favorite_variants(id: String) -> PackedStringArray:
	var out: PackedStringArray = []
	var save := node("Save")
	if save == null or custom_slot(id) >= 0:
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
	if id == MASTER or custom_slot(id) >= 0:
		return default_rarity(id)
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
	return Loadout.weapon_for(art_id(fighter), gear, true, content().get("weapons"))


## What the shop sells for fighters, in its own order and words: [[id, name], ...]. Tokens are not worn.
static func gear_categories() -> Array:
	var out: Array = []
	for row in _catalog().categories():
		if str(row.get("id", "")) != "token":
			out.append([str(row["id"]), str(row.get("name", row["id"]))])
	return out


## How a missing fighter can be found. Master George's exact chance stands wherever he can be won.
static func odds_text(id: String) -> String:
	if id != MASTER:
		return "Not owned · found in crates"
	var quote: Dictionary = node("Economy").call("crate_quote", "standard")
	var special: Dictionary = quote.get("exclusive", {})
	if special.is_empty():
		return "Not owned"
	return "Not owned · %s%% per crate (%s)" % [String.num(float(special.get("chance", 0.0)), 6), str(special.get("fraction", ""))]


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
	var instructor := rank.to_lower().ends_with("swat instructor")
	var grand := rank.to_lower() == GRANDMASTER
	l.text = rank.to_upper() if instructor else rank
	l.visible = rank != ""
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var f := T.font(&"num")
	l.add_theme_font_override(&"font", f)
	l.add_theme_font_size_override(&"font_size", fit_px(f, l.text, mini(T.scaled(24), 28), 188.0 if l.text.length() > 16 else 166.0))
	l.add_theme_color_override(&"font_color", T.GOLD.lightened(0.25) if instructor or grand else T.PAPER)
	var plate := T.flat(Color(T.RED_DEEP, 0.75) if grand else (Color(T.GOLD_DEEP, 0.22) if instructor else T.INK_4), 10, 1)
	plate.border_color = T.GOLD if instructor or grand else T.PAPER_MUTE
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


## Lettering for any rarity. Grandmaster moves between crimson and gold like its star.
static func rarity_text(rarity: String, clock := -1.0) -> Color:
	if rarity != GRANDMASTER:
		return Rarity.text_color(rarity, clock)
	var info := Rarity.info(rarity)
	var a := Color.from_string(str(info.get("color", "")), Color("ef2648")).lightened(0.2)
	var b := Color.from_string(str(info.get("color2", "")), Color("ffd873"))
	return a.lerp(b, 0.5 + 0.5 * sin(clock * 1.6)) if clock >= 0.0 and not reduced_motion() else a


static func multiplier(rarity: String) -> float:
	return float(Rarity.info(rarity).get("multiplier", 1.0))


## The real change of one stat in percent. Rarity reaches each stat with its own damping.
static func stat_delta(stat: String, rarity: String) -> float:
	var damping: Dictionary = content().get("damping") if content().get("damping") is Dictionary else {}
	return (multiplier(rarity) - 1.0) * float(damping.get(stat, 100))


## "1.35x", with a third digit only for the steps that need it, like 1.025x.
static func multiplier_text(rarity: String) -> String:
	return ("%.3f" % multiplier(rarity)).trim_suffix("0") + "x"


static func rarity_effect(rarity: String, balanced := false) -> String:
	if balanced:
		return "Base stats (balanced)"
	var m := multiplier(rarity)
	return "Base stats" if is_equal_approx(m, 1.0) else multiplier_text(rarity) + " rarity"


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
