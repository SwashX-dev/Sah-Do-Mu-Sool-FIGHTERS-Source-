extends SceneTree
## Pictures of the mastery screen and strip. Needs a window: python render111.py KEY res://Tests/mastery/shots.gd
## Output: user://mastery_shots/*.png
var _n := 0


func _initialize() -> void:
	run.call_deferred()


func shot(name: String) -> void:
	for i in 24:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("user://mastery_shots/%s.png" % name)
	print("SHOT ", ProjectSettings.globalize_path("user://mastery_shots/%s.png" % name))


func run() -> void:
	await process_frame
	DirAccess.make_dir_recursive_absolute("user://mastery_shots")
	var app := root.get_node("/root/App")
	app.set_meta(&"hold_boot", true)
	var save := root.get_node("/root/Save")
	var xp := {"noel": 700, "kyle": 9300, "kaden": 6400, "gavin": 2000, "owen": 160, "natalie": 3800, "mastergeorge": 9300, "logan": 420}
	save.profile["mastery"] = {"xp": xp, "progress": {"kyle": {"rapid_hands": 212}, "natalie": {"discipline": 9}}, "done": {"kyle": {"blink": true}}}
	for id: String in xp:
		save.grant(id, "grandmaster" if id == "mastergeorge" else "epic")
		for category: String in ["icon", "victory", "skin", "outfit", "frame", "title"]:
			save.profile["owned_items"][category + ":mastery_" + id] = true
	save.commit()
	await app.goto(&"mastery", {"char": "kyle"})
	await shot("kyle_25")
	var screen: Control = app.screen
	for i in [1, 2, 3]:
		screen._cards[i].grab_focus()
		await create_timer(1.6).timeout
		await shot("kyle_reward_%d" % i)
	for id: String in ["natalie", "mastergeorge", "owen"]:
		screen._rows[id].grab_focus()
		await create_timer(0.7).timeout
		await shot(id)
	var strip: Control = load("res://UI/widgets/mastery_strip.gd").make()
	strip.position = Vector2(740, 500)
	strip.size = Vector2(440, 84)
	var back := ColorRect.new()
	back.color = Color("0e0b0e")
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	screen.add_child(back)
	screen.add_child(strip)
	strip.show_gain(load("res://Scripts/mastery/mastery.gd").award_match({"mode": "solo", "match_id": "shot", "local_slot": 0, "difficulty": "normal",
		"players": [{"char": "logan", "hits": 5, "combos": 3, "signatures": 9, "ult_uses": 1, "ult_hits": 1}]}, {"paid": true, "won": true}))
	await create_timer(2.4).timeout
	await shot("strip")
	quit()
