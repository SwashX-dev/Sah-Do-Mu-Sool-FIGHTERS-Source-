extends SceneTree
## Draws every frame of every character through fighter_view and compares the visible bounds with the frame's own
## pixels, read straight from the webp file. Catches stale imports, wrong rects, clipped quads and shader margins.
## Then draws it facing left: the outline must be the exact mirror image, or a lettering box has cut up the body.
## Needs a window: Tools/gd.sh run -s res://Tests/match/test_frames.gd -- [fighter ids]

const View = preload("res://Scripts/match/fighter_view.gd")
const Bank = preload("res://Scripts/match/sprite_bank.gd")
const SIZE := 1100
const LANES := 8


func _initialize() -> void:
	_run()


## The part of a picture with an alpha above 16 of 255 (6 %).
func _seen_rect(img: Image) -> Rect2i:
	img.convert(Image.FORMAT_RGBA8)
	var data := img.get_data()
	var w := img.get_width()
	var low := Vector2i(w, img.get_height())
	var high := Vector2i(-1, -1)
	for y in img.get_height():
		for x in w:
			if data[(y * w + x) * 4 + 3] > 16:
				low = Vector2i(mini(low.x, x), mini(low.y, y))
				high = Vector2i(maxi(high.x, x), maxi(high.y, y))
	return Rect2i(low, high - low + Vector2i.ONE)


func _outline(img: Image, mirrored: bool) -> Image:
	if mirrored:
		img.flip_x()
	img.convert(Image.FORMAT_RGBA8)
	img.resize(SIZE / 10, SIZE / 10, Image.INTERPOLATE_BILINEAR)
	return img


func _difference(a: Image, b: Image) -> int:
	var one := a.get_data()
	var two := b.get_data()
	var count := 0
	for i in range(3, one.size(), 4):
		if absi(one[i] - two[i]) > 128:
			count += 1
	return count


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
	var only := OS.get_cmdline_user_args()
	for id: String in root.get_node(^"Content").call(&"character_ids"):
		if not only.is_empty() and not only.has(id):
			continue
		var bank := Bank.get_bank(id)
		if bank["placeholder"]:
			print("FAIL %s has no sprites" % id)
			failed += 1
			continue
		for spot: String in Bank.BackPrints.BOXES.get(id, {}):
			var at := spot.split("/")
			var poses: Array = bank["anims"].get(at[0], [])
			var middle: Array = Bank.BackPrints.BOXES[id][spot]
			if int(at[1]) >= poses.size() or not poses[int(at[1])]["back"] or not Rect2(Vector2.ZERO, (poses[int(at[1])]["rect"] as Rect2).size).has_point(Vector2(middle[0], middle[1])):
				print("FAIL %s %s has a back print but no such back-turned pose" % [id, spot])
				failed += 1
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
			# Anne Marie's contact trails extend beyond the painted fan by design.
			# Isolate the source texture for the same silhouette check on every fighter.
			v._reduce_motion = true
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
		var cut := 0
		var n := 0
		while n < jobs.size():
			var batch := jobs.slice(n, n + LANES)
			for j in batch.size():
				var v: View = views[j]
				v.anim = batch[j][0]
				v.frame_index = batch[j][1]
				# Sample each unrotated key of the Grandmaster's timed victory bow.
				# Reduced motion holds the same bow frame regardless of the requested time.
				v._reduce_motion = not (id == "mastergeorge" and v.anim == "victory")
				if not v._reduce_motion:
					v._state_t = [0, 24, 54, 120][v.frame_index]
					v._solo_t = float(v._state_t) / 60.0
				v._present(0.0, v.position, Vector2.ZERO)
				# Measure the painted silhouette without Grandmaster's ambient particles.
				v._aura.visible = false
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
					# Paint this faint cannot be seen, and it is lost when the picture is scaled.
					own = _seen_rect(raw[k].get_region(Rect2i(f["rect"])))
					want = Rect2(Vector2(own.position) - (f["pivot"] as Vector2) + (views[j] as View).position, own.size)
					off = maxf(maxf(absf(got.position.x - want.position.x), absf(got.position.y - want.position.y)), maxf(absf(got.end.x - want.end.x), absf(got.end.y - want.end.y)))
				if off > 2.6:
					bad += 1
					if bad <= 5:
						print("FAIL %s %s/%d drawn %s, sprites.json says %s" % [id, batch[j][0], batch[j][1], got, want])
			var right: Array[Image] = []
			for j in batch.size():
				right.append(_outline(lanes[j].get_texture().get_image(), false))
				views[j].facing = -1.0
				views[j]._present(0.0, views[j].position, Vector2.ZERO)
				views[j]._aura.visible = false
				views[j].belt.visible = false
			await process_frame
			await RenderingServer.frame_post_draw
			for j in batch.size():
				var lost := _difference(right[j], _outline(lanes[j].get_texture().get_image(), true))
				views[j].facing = 1.0
				if lost > 6:
					cut += 1
					if cut <= 5:
						print("FAIL %s %s/%d facing left differs from facing right in %d cells" % [id, batch[j][0], batch[j][1], lost])
			n += LANES
		print("%s %s: %d frames facing left, %d cut up" % ["PASS" if cut == 0 else "FAIL", id, jobs.size(), cut])
		failed += cut
		print("%s %s: %d frames drawn, %d out of bounds" % ["PASS" if bad == 0 else "FAIL", id, jobs.size(), bad])
		failed += bad
		for v: View in views:
			v.free()
	quit(1 if failed > 0 else 0)
