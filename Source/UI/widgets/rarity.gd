extends RefCounted
## Rarity lookups shared by every screen. Numbers and names come from Content (Data/rarities.json);
## the values here only cover a missing or partial definition.

const ORDER: PackedStringArray = ["cursed", "weakened", "standard", "uncommon", "rare", "epic", "legendary", "mythical"]
const COLORS := {
	"cursed": Color("8f1720"), "weakened": Color("77736f"), "standard": Color("f1e9dc"), "uncommon": Color("4fa463"),
	"rare": Color("3f7fd0"), "epic": Color("9a57cf"), "legendary": Color("d9a441"), "mythical": Color("d01c26"),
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
	return maxi(0, ORDER.find(id))


## The rarity colour. Mythical moves between lacquer red and gold when a clock is given.
static func color(id: String, clock := -1.0) -> Color:
	if id == "mythical" and clock >= 0.0:
		return RED.lerp(GOLD, 0.5 + 0.5 * sin(clock * 2.4))
	return COLORS.get(id, COLORS["standard"])


static func reveal_sound(id: String) -> StringName:
	match id:
		"mythical": return &"reveal_mythical"
		"legendary": return &"reveal_legendary"
		"epic": return &"reveal_epic"
		"rare", "uncommon": return &"reveal_rare"
	return &"reveal_common"
