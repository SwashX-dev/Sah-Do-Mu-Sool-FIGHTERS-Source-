extends RefCounted
## Stable IDs on disk. Legacy looks keep the base artist's treatment for
## omitted keys. Original fighters have their own complete, independent look.

const MIN_CM := 150
const MAX_CM := 200
const WIDTH := {"natural": 100, "lean": 90, "trim": 95, "athletic": 106, "broad": 112}
const SKIN := {
	"porcelain": "ffe1cd", "sand": "f8c398", "peach": "edaa84", "honey": "d88d55",
	"caramel": "b97548", "umber": "995539", "mahogany": "753f30", "espresso": "54312b",
}
const HAIR := {
	"ink": "26232f", "chestnut": "783a27", "walnut": "4b302a", "copper": "c36239",
	"wheat": "e4b869", "platinum": "e6e1d7", "silver": "9fa9bb", "rose": "c54b6a",
	"indigo": "514890", "ocean": "326589", "jade": "348277", "wine": "872541",
}
const EYES := {
	"onyx": "342531", "hazel": "8d613d", "amber": "cc8425", "green": "458265",
	"blue": "457ec3", "grey": "96a2af", "violet": "9460c3",
}
const DYES := {
	"onyx": "252531", "slate": "51576a", "ivory": "f6e8d0", "snow": "e8efff",
	"crimson": "c32137", "rust": "ae442b", "marigold": "ed9b37", "gold": "e6bb58",
	"pine": "1b5e52", "jade": "21917f", "seafoam": "98d6ba", "teal": "197391",
	"cobalt": "3453b3", "navy": "24365b", "iris": "7352a0", "lilac": "b097d6",
	"plum": "64244d", "sakura": "ef889d",
}
const BELTS := {
	"white": "e3ddd9", "yellow": "f6c54d", "orange": "d45824", "green": "247556",
	"blue": "284986", "purple": "613775", "red": "ad1b2a", "brown": "784530", "black": "181923",
}
const PALETTES := {"skin_tone": SKIN, "hair_color": HAIR, "eye_color": EYES, "belt": BELTS,
	"primary": DYES, "secondary": DYES}
const OPTIONS := {
	"build": ["natural", "lean", "trim", "athletic", "broad"],
	"proportions": ["natural", "long_legs", "long_torso"],
	"face": ["natural", "round", "tapered", "square"],
	"eyes": ["natural", "bright", "focused", "soft"],
	"brows": ["natural", "arched", "straight", "bold"],
	"hair": ["natural", "swept", "spiked", "waves"],
	"hair_length": ["natural", "short", "long"],
	"accessory": ["natural", "cheek_tape", "war_paint", "stud"],
	"uniform": ["natural", "two_tone", "side_panels", "gradient", "pinstripe"],
}


## Shared animation sockets and neutral collision template only. The original
## fighter does not inherit a roster outfit, belt, rank, face or moveset.
const RIG := "noel"
const ORIGINAL_WIDTH := {"balanced": 100, "slim": 90, "lean": 95, "athletic": 103,
	"muscular": 106, "broad": 109, "heavy": 112}

# Wire version 1 uses declaration order for fields and choices, including
# swatches above. Append choices only. Change version for a layout change.
const ORIGINAL_OPTIONS := {
	"body": ["neutral", "masculine", "feminine"],
	"build": ["balanced", "slim", "lean", "athletic", "muscular", "broad", "heavy"],
	"stance": ["orthodox", "low", "high", "relaxed"],
	"hand": ["right", "left"],
	"face": ["oval", "round", "tapered", "square", "long"],
	"jaw": ["soft", "pointed", "angular", "wide"],
	"eyes": ["almond", "bright", "focused", "soft", "narrow"],
	"brows": ["straight", "arched", "bold", "angled", "thin"],
	"nose": ["straight", "button", "broad", "angular"],
	"mouth": ["neutral", "smile", "determined", "smirk"],
	"freckles": ["none", "light", "dense"],
	"detail": ["none", "cheek_tape", "scar", "war_paint", "beauty_mark"],
	"beard": ["none", "stubble", "goatee", "mustache", "short_beard", "full_beard"],
	"hair": ["short_straight", "short_messy", "medium_messy", "long_straight", "long_wavy",
		"curly", "short_curly", "long_curly", "afro", "small_afro", "buzz_cut", "crew_cut",
		"side_part", "middle_part", "side_swept", "textured_fringe", "mullet", "shaggy",
		"spiked", "slicked_back", "ponytail", "high_ponytail", "bun", "braided", "bald"],
	"highlights": ["off", "streaks", "tips"],
	"brow_sync": ["on", "off"],
	"uniform": ["traditional", "tank_top", "sleeveless", "hoodie", "training_shirt", "athletic_jacket"],
	"belt": ["white", "yellow", "orange", "green", "blue", "purple", "red", "brown", "black"],
	"logo": ["chest", "back", "sleeve", "none"],
	"glasses": ["none", "round", "square", "sport"],
	"headband": ["none", "narrow", "wide", "tied"],
	"wraps": ["none", "short", "long"],
	"sleeves": ["none", "left", "right", "both"],
	"necklace": ["none", "cord", "pendant"],
	"gloves": ["none", "training", "padded"],
}
const ORIGINAL_PALETTES := {
	"skin_tone": SKIN, "eye_color": EYES, "hair_color": HAIR, "hair_secondary": HAIR, "brow_color": HAIR,
	"primary": DYES, "secondary": DYES, "trim": DYES, "pants": DYES, "shoes": DYES,
}
const DEFAULT_COLORS := {
	"skin_tone": "sand", "eye_color": "hazel", "hair_color": "ink", "hair_secondary": "chestnut",
	"brow_color": "ink", "primary": "navy", "secondary": "ivory", "trim": "gold", "pants": "onyx", "shoes": "snow",
}
const PRESETS := {
	"Harbor": {"height_cm": 173, "look": {}},
	"Ember": {"height_cm": 168, "look": {
		"body": "feminine", "build": "athletic", "stance": "high", "face": "tapered", "brows": "angled",
		"eyes": "focused", "eye_color": "amber", "freckles": "light", "skin_tone": "caramel",
		"hair": "high_ponytail", "hair_color": "walnut", "hair_secondary": "copper", "highlights": "tips",
		"uniform": "sleeveless", "primary": "crimson", "secondary": "onyx", "trim": "marigold",
		"wraps": "long", "belt": "red", "shoes": "onyx"}},
	"Summit": {"height_cm": 188, "look": {
		"body": "masculine", "build": "broad", "stance": "low", "face": "square", "jaw": "wide",
		"brows": "bold", "nose": "broad", "mouth": "determined", "skin_tone": "mahogany",
		"hair": "short_curly", "beard": "short_beard", "uniform": "athletic_jacket", "logo": "sleeve",
		"primary": "ivory", "secondary": "pine", "trim": "gold", "pants": "pine", "gloves": "padded"}},
	"Orchid": {"height_cm": 160, "look": {
		"body": "feminine", "build": "slim", "stance": "relaxed", "hand": "left", "face": "round",
		"eyes": "bright", "eye_color": "green", "brows": "arched", "nose": "button", "mouth": "smile",
		"skin_tone": "peach", "hair": "bun", "hair_color": "indigo", "hair_secondary": "rose",
		"highlights": "streaks", "glasses": "round", "uniform": "hoodie", "primary": "iris",
		"secondary": "lilac", "trim": "sakura", "pants": "plum"}},
	"Jet": {"height_cm": 178, "look": {
		"build": "lean", "jaw": "angular", "eyes": "narrow", "eye_color": "blue", "brows": "thin",
		"detail": "cheek_tape", "mouth": "smirk", "skin_tone": "honey", "hair": "textured_fringe",
		"hair_color": "chestnut", "uniform": "sleeveless", "primary": "onyx", "secondary": "slate",
		"trim": "seafoam", "headband": "tied", "belt": "blue", "sleeves": "left", "shoes": "teal"}},
	"Grove": {"height_cm": 181, "look": {
		"body": "masculine", "build": "heavy", "hand": "left", "face": "long", "eyes": "soft",
		"mouth": "smile", "nose": "angular", "skin_tone": "umber", "hair": "afro", "beard": "goatee",
		"uniform": "tank_top", "primary": "pine", "secondary": "jade", "trim": "ivory",
		"pants": "navy", "necklace": "pendant", "gloves": "training"}},
}


static func original(preset := "Harbor") -> Dictionary:
	var out := {"kind": "original"}
	for key: String in ORIGINAL_OPTIONS:
		out[key] = ORIGINAL_OPTIONS[key][0]
	out.merge(DEFAULT_COLORS)
	out.merge(PRESETS.get(preset, PRESETS.Harbor).look, true)
	return out


static func is_original(look: Variant) -> bool:
	return look is Dictionary and look.get("kind") is String and look.kind == "original"


static func ids(key: String, custom_base := false) -> Array:
	if custom_base:
		return ORIGINAL_PALETTES[key].keys() if ORIGINAL_PALETTES.has(key) else ORIGINAL_OPTIONS[key]
	return ["natural"] + PALETTES[key].keys() if PALETTES.has(key) else OPTIONS[key]


static func width_pct(look: Dictionary) -> int:
	if is_original(look):
		return ORIGINAL_WIDTH.get(look.get("build", "balanced"), 100)
	return WIDTH.get(look.get("build", "natural"), 100)


static func _rgb(value: String) -> bool:
	return value.length() == 7 and value.begins_with("#") and Color.html_is_valid(value)


static func color(look: Dictionary, key: String) -> Color:
	var custom_base := is_original(look)
	if custom_base and key == "brow_color" and look.get("brow_sync", "on") == "on":
		key = "hair_color"
	var palette: Dictionary = ORIGINAL_PALETTES.get(key, {}) if custom_base else PALETTES.get(key, {})
	var fallback: String = DEFAULT_COLORS.get(key, "") if custom_base else ""
	if key == "belt":
		palette = BELTS
		fallback = "white" if custom_base else ""
	var value: Variant = look.get(key, fallback)
	if value is String and palette.has(value):
		return Color.html(palette[value])
	if custom_base and ORIGINAL_PALETTES.has(key) and value is String and _rgb(value):
		return Color.html(value)
	return Color.html(palette[fallback]) if palette.has(fallback) else Color.TRANSPARENT


static func valid_size(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value >= MIN_CM and value <= MAX_CM and value == int(value)


static func valid(look: Variant) -> bool:
	if not look is Dictionary:
		return false
	var custom_base := is_original(look)
	var palettes := ORIGINAL_PALETTES if custom_base else PALETTES
	var options := ORIGINAL_OPTIONS if custom_base else OPTIONS
	if look.size() > options.size() + palettes.size() + int(custom_base):
		return false
	# A GDScript assignment such as look.accessory = "stud" can insert a
	# StringName key. JSON returns String. Normalize both before lookup.
	for raw: Variant in look:
		if not (raw is String or raw is StringName):
			return false
		var key := String(raw)
		if custom_base and key == "kind":
			continue
		var choice: Variant = look[raw]
		if not choice is String or choice.length() > 32:
			return false
		if not (options.has(key) or palettes.has(key)):
			return false
		if not custom_base and choice == "natural":
			continue
		if custom_base and palettes.has(key) and _rgb(choice):
			continue
		if choice not in options.get(key, palettes.get(key)):
			return false
	return true


## Normalize StringName keys, supply missing defaults and preserve the hidden
## brow swatch when synchronization is on, so toggling it is reversible.
static func normalized(look: Dictionary) -> Dictionary:
	var out := original() if is_original(look) else {}
	for raw: Variant in look:
		var value: String = look[raw]
		if value != "natural":
			out[String(raw)] = value.to_lower() if value.begins_with("#") else value
	return out


## One printable byte per choice and named swatch, seven per custom dye.
## Never serialize asset paths, rendered pixels or gameplay values here.
const WIRE_VERSION := "1"
const INDEX := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"


static func pack(look: Dictionary) -> String:
	if not is_original(look) or not valid(look):
		return ""
	var data := normalized(look)
	var out := WIRE_VERSION
	for key: String in ORIGINAL_OPTIONS.keys() + ORIGINAL_PALETTES.keys():
		var value: String = data[key]
		out += value if value.begins_with("#") else INDEX[ids(key, true).find(value)]
	return out


static func unpack(encoded: String) -> Dictionary:
	if encoded.length() > 128 or not encoded.begins_with(WIRE_VERSION):
		return {}
	var out := {"kind": "original"}
	var pos := WIRE_VERSION.length()
	for key: String in ORIGINAL_OPTIONS.keys() + ORIGINAL_PALETTES.keys():
		if pos >= encoded.length():
			return {}
		if encoded[pos] == "#" and ORIGINAL_PALETTES.has(key):
			var rgb := encoded.substr(pos, 7)
			if not _rgb(rgb):
				return {}
			out[key] = rgb.to_lower()
			pos += 7
		else:
			var index := INDEX.find(encoded[pos])
			var choices := ids(key, true)
			if index < 0 or index >= choices.size():
				return {}
			out[key] = choices[index]
			pos += 1
	return out if pos == encoded.length() else {}
