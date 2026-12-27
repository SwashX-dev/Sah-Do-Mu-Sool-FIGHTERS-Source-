extends "res://Tests/sim/sim_test.gd"
func run() -> void:
	check(content.character_ids() == PackedStringArray(["noel", "kyle", "kaden"]), "characters %s" % [content.character_ids()])
	check(content.arena_ids().size() == 4, "arenas %s" % [content.arena_ids()])
	print("hash ", content.content_hash())
	var sim := make(["kyle", "kaden"])
	go(sim, C.IN_RIGHT, C.IN_LEFT, 60)
	print(g(sim, 0, C.F.X) / 256.0, " ", g(sim, 1, C.F.X) / 256.0)
	check(g(sim, 0, C.F.X) > -330 * 256, "kyle moved")
