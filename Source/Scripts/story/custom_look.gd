extends RefCounted
## Names are stable IDs on disk and on the wire. The first choice keeps the
## artist's original treatment. No client supplies shader values or asset paths.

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


static func ids(key: String) -> Array:
	return ["natural"] + PALETTES[key].keys() if PALETTES.has(key) else OPTIONS[key]


static func width_pct(look: Dictionary) -> int:
	return WIDTH.get(look.get("build", "natural"), 100)


static func valid_size(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value >= MIN_CM and value <= MAX_CM and value == int(value)


static func valid(look: Variant) -> bool:
	if not look is Dictionary or look.size() > OPTIONS.size() + PALETTES.size():
		return false
	# A GDScript assignment such as look.accessory = "stud" can insert a
	# StringName key. JSON returns String. Normalize both before lookup.
	for raw: Variant in look:
		if not (raw is String or raw is StringName):
			return false
		var key := String(raw)
		if not (OPTIONS.has(key) or PALETTES.has(key)):
			return false
		var choice: Variant = look[raw]
		if not choice is String or choice.length() > 32 or choice not in ids(key):
			return false
	return true
