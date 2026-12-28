extends RefCounted
## Rarity lookups shared by every screen. Numbers and names come from Content (Data/rarities.json);
## the values here only cover a missing or partial definition.

const ORDER: PackedStringArray = ["shattered", "cursed", "weakened", "worn", "standard", "refined", "uncommon", "enhanced", "rare", "elite", "epic", "exalted", "legendary", "ascendant", "mythical", "divine", "celestial", "ethereal", "transcendent"]
const COLORS := {
	"shattered": Color("85898e"), "worn": Color("9a7960"),
	"cursed": Color("8f1720"), "weakened": Color("77736f"), "standard": Color("f1e9dc"), "uncommon": Color("4fa463"),
	"rare": Color("3f7fd0"), "epic": Color("9a57cf"), "legendary": Color("d9a441"), "mythical": Color("d01c26"),
	"celestial": Color("e9ffff"), "transcendent": Color("ffd267"),
}
const GOLD := Color("ffcf5a")
const RED := Color("e0261f")


static func _content() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("/root/Content") if tree != null else null


static func ids() -> PackedStringArray:
	var c := _content()
	if c != null:
		var got: PackedStringArray = c.call("rarity_ids")
		if not got.is_empty():
			return got
	return ORDER


static func info(id: String) -> Dictionary:
	var c := _content()
	if c != null:
		return c.call("rarity", id)
	return {}


static func label(id: String) -> String:
	return str(info(id).get("name", id.capitalize()))


static func tier(id: String) -> int:
	return ids().size() if id == "grandmaster" else maxi(0, ids().find(id))


static func animated(id: String) -> bool:
	return id in ["exalted", "ascendant", "legendary", "mythical", "celestial", "transcendent", "divine", "ethereal", "grandmaster"]


static func accent(id: String) -> Color:
	var fallback: Color = {"mythical": GOLD, "celestial": Color("45d9f4"), "transcendent": Color("b586ff")}.get(id, color(id))
	return Color.from_string(str(info(id).get("color2", "")), fallback)


## The rarity colour. Mythical moves between lacquer red and gold when a clock is given.
static func color(id: String, clock := -1.0) -> Color:
	var base := Color.from_string(str(info(id).get("color", "")), COLORS.get(id, COLORS["standard"]))
	if id in ["exalted", "ascendant", "mythical", "celestial", "transcendent", "divine", "ethereal", "grandmaster"] and clock >= 0.0:
		var other: Color = {"mythical": GOLD, "celestial": Color("45d9f4"), "transcendent": Color("b586ff")}.get(id, GOLD)
		other = Color.from_string(str(info(id).get("color2", "")), other)
		return base.lerp(other, 0.5 + 0.5 * sin(clock * 1.6))
	return base


## Lift low tiers only for lettering; frames and portraits retain their actual colours.
static func text_color(id: String, clock := -1.0) -> Color:
	var col := color(id, clock)
	return col.lightened(0.42) if tier(id) < tier("standard") else col


static func reveal_sound(id: String) -> StringName:
	match id:
		"mythical", "celestial", "transcendent", "divine", "ethereal", "grandmaster": return &"reveal_mythical"
		"legendary", "ascendant": return &"reveal_legendary"
		"epic", "exalted": return &"reveal_epic"
		"rare", "uncommon", "enhanced", "elite": return &"reveal_rare"
	return &"reveal_common"
