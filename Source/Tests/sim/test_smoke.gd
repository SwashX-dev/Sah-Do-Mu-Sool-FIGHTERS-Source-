extends "res://Tests/sim/sim_test.gd"
func run() -> void:
	var ids: PackedStringArray = content.character_ids().duplicate()
	ids.sort()
	check(ids == PackedStringArray(["annemarie", "gavin", "isaiah", "jonathan", "jovanni", "kaden", "kyle", "logan", "mason", "mastergeorge", "natalie", "noel", "nolan", "owen", "younggeorge"]), "characters %s" % [content.character_ids()])
	var arenas: PackedStringArray = content.arena_ids().duplicate()
	arenas.sort()
	var original := ["courtyard", "dojo", "falls", "forest", "rooftop", "summit", "temple"]
	check(original.all(func(id: String) -> bool: return arenas.has(id)),
		"all original arenas retained among %d arenas %s" % [arenas.size(), arenas])
	print("hash ", content.content_hash())
	var sim := make(["kyle", "kaden"])
	go(sim, C.IN_RIGHT, C.IN_LEFT, 60)
	print(g(sim, 0, C.F.X) / 256.0, " ", g(sim, 1, C.F.X) / 256.0)
	check(g(sim, 0, C.F.X) > -330 * 256, "kyle moved")
