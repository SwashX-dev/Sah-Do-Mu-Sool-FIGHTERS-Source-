extends SceneTree
## Prints what the computer players believe about every move.
const Moves = preload("res://Scripts/ai/ai_moves.gd")


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	await process_frame
	var content := root.get_node("/root/Content")
	for id: String in content.call("character_ids"):
		var l: Dictionary = content.call("loadout", id, "standard", false)
		var book := Moves.read(l)
		print("== %s light %d long %d armed %d/%d rise %d travel %d jump %d+%d roll %s ai %s" % [id, book.unarmed.light_reach, book.unarmed.long_reach, book.armed.light_reach, book.armed.long_reach, book.rec_rise, book.rec_travel, book.jump_height, book.djump_height, book.landing_roll, l["ai"]])
		for m: Moves.Move in book.moves:
			print("%-11s first %3d last %3d free %3d dmg %4d kb %4d+%4d@%3d reach %4d..%4d y %4d..%4d travel %4d rise %3d cd%s%s%s%s c@%d%s h@%d%s" % [m.id, m.first, m.last, m.free_at, m.dmg, m.kb, m.growth, m.angle, m.back, m.reach, m.top, m.bottom, m.travel, m.rise, m.slot,
				" REC" if m.recovery else "", " HELP" if m.helpless else "", " CTR" if m.counter else "", m.cancel_from, m.cancel_into, m.hit_cancel_from, m.hit_cancel_into])
	quit()
