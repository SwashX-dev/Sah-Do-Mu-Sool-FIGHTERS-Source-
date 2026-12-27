extends SceneTree
## Draws every frame of every character through fighter_view and compares the visible bounds with the frame's own
## pixels, read straight from the webp file. Catches stale imports, wrong rects, clipped quads and shader margins.
## Needs a window: Tools/gd.sh run -s res://Tests/match/test_frames.gd

const View = preload("res://Scripts/match/fighter_view.gd")
const Bank = preload("res://Scripts/match/sprite_bank.gd")
const SIZE := 1100
const LANES := 8


func _initialize() -> void:
	_run()


func _run() -> void:
	await process_frame
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(480, 270))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var failed := 0
	var lanes: Array[SubViewport] = []
	for i in LANES:
		var vp := SubViewport.new()
		vp.size = Vector2i(SIZE, SIZE)
		vp.transparent_bg = true
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		root.add_child(vp)
		lanes.append(vp)
	for id: String in root.get_node(^"Content").call(&"character_ids"):
		var bank := Bank.get_bank(id)
		if bank["placeholder"]:
			print("FAIL %s has no sprites" % id)
			failed += 1
			continue
		var raw: Array[Image] = []
		for i in (bank["tex"] as Array).size():
			var tex: Texture2D = bank["tex"][i]
			raw.append(Image.load_from_file(ProjectSettings.globalize_path(tex.resource_path)))
		var views: Array = []
		for vp in lanes:
			var v := View.new()
			vp.add_child(v)
			v.setup(id, "standard")
			v.set_process(false)
			v.show_shadow = false
			v.belt.visible = false
			v.scale = Vector2.ONE * float(bank["ppu"])
			v.position = Vector2(SIZE * 0.5, SIZE * 0.68).round()
			v._mat.set_shader_parameter(&"line_color", Color(0, 0, 0, 0))
			views.append(v)
		var jobs: Array = []
		for a: String in bank["anims"]:
			for i in (bank["anims"][a] as Array).size():
				jobs.append([a, i])
		var bad := 0
		var n := 0
		while n < jobs.size():
			var batch := jobs.slice(n, n + LANES)
			for j in batch.size():
				var v: View = views[j]
				v.anim = batch[j][0]
				v.frame_index = batch[j][1]
				v._present(0.0, v.position, Vector2.ZERO)
				v.belt.visible = false
			await process_frame
			await RenderingServer.frame_post_draw
			for j in batch.size():
				var f: Dictionary = bank["anims"][batch[j][0]][batch[j][1]]
				var k := (bank["tex"] as Array).find(f["tex"])
				var own := raw[k].get_region(Rect2i(f["rect"])).get_used_rect()
				var want := Rect2(Vector2(own.position) - (f["pivot"] as Vector2) + (views[j] as View).position, own.size)
				var got := Rect2(lanes[j].get_texture().get_image().get_used_rect())
				var off := maxf(maxf(absf(got.position.x - want.position.x), absf(got.position.y - want.position.y)), maxf(absf(got.end.x - want.end.x), absf(got.end.y - want.end.y)))
				if off > 2.6:
					bad += 1
					if bad <= 5:
						print("FAIL %s %s/%d drawn %s, sprites.json says %s" % [id, batch[j][0], batch[j][1], got, want])
			n += LANES
		print("%s %s: %d frames drawn, %d out of bounds" % ["PASS" if bad == 0 else "FAIL", id, jobs.size(), bad])
		failed += bad
		for v: View in views:
			v.free()
	quit(1 if failed > 0 else 0)
