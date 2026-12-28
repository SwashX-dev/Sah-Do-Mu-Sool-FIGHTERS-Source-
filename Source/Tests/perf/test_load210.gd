extends SceneTree
## Fighter sheets load on worker threads, the cache stays bounded, a six-player match builds, and menus stay responsive.
## Time limits are wide on purpose: they catch a stall, not a slow computer. bench210.gd prints exact numbers.
const Bank := preload("res://Scripts/match/sprite_bank.gd")
const SIX := ["annemarie", "kaden", "jovanni", "mastergeorge", "jonathan", "natalie"]
const MENU_FRAME_LIMIT_MS := 1500
var passed := 0
var failed := 0
var longest := 0
var last := 0


func _initialize() -> void:
	call_deferred("run")


func check(ok: bool, what: String) -> void:
	passed += int(ok)
	failed += int(not ok)
	print("PASS " if ok else "FAIL ", what)


func run() -> void:
	await process_frame
	if not str(ProjectSettings.get_setting("application/config/custom_user_dir_name")).begins_with("SDMS_QA_"):
		push_error("Only for the isolated QA project")
		quit(1)
		return
	print("INFO sheets decode ", "on worker threads" if Bank.threaded else "one by one (headless)")
	check(Bank.threaded == (DisplayServer.get_name() != "headless"), "only a real renderer gets textures from threads")
	same_art()
	background()
	bounded()
	await six_players()
	await menus()
	Bank.clear()
	print("test_load210.gd: %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


## Every bank must hold exactly what loading the files one after another gives, in the same order.
func same_art() -> void:
	var content := root.get_node("Content")
	for id: String in content.character_ids():
		var bank := Bank.get_bank(id)
		var dir := Bank.directory(id) + "/sprites"
		var expected: Array[Texture2D] = []
		while ResourceLoader.exists("%s/atlas_%d.webp" % [dir, expected.size()]):
			expected.append(load("%s/atlas_%d.webp" % [dir, expected.size()]))
		var sheets := expected.size()
		if FileAccess.file_exists(dir + "/weapon.json"):
			expected.append(load(dir + "/weapon.webp"))
		var frames_ok := true
		for anim: String in bank.anims:
			for frame: Dictionary in bank.anims[anim]:
				var painted: bool = str(frame.source_path).ends_with("weapon.webp")
				var want: Texture2D = expected[sheets] if painted else expected[frame.atlas_index]
				if frame.tex != want or not Rect2(Vector2.ZERO, want.get_size()).encloses(frame.source_rect):
					frames_ok = false
		check(not bank.placeholder and sheets > 0 and bank.tex == expected and frames_ok, "%s: %d sheets and every frame match the files" % [id, expected.size()])
	Bank.clear()


func background() -> void:
	var sheet: String = Bank.directory("kaden") + "/sprites/atlas_0.webp"
	check(not ResourceLoader.has_cached(sheet), "clear() releases the sheets")
	Bank.prepare(SIX)
	Bank.prepare(SIX) # a repeated request must not start a second job
	check(root.get_meta(&"sprite_pending").size() == 6, "six fighters are prepared once each")
	var limit := Time.get_ticks_msec() + 30000
	while not Bank.is_prepared(SIX) and Time.get_ticks_msec() < limit:
		OS.delay_msec(5)
	check(Bank.is_prepared(SIX), "prepared sheets finish without the main thread")
	var t := Time.get_ticks_usec()
	var left := SIX.size()
	var kept := true
	for id: String in SIX:
		Bank.get_bank(id)
		left -= 1
		kept = kept and root.get_meta(&"sprite_pending").size() == left
	check(kept, "taking one bank leaves the other prepared fighters alone")
	print("INFO six prepared banks took %.1f ms on the main thread" % ((Time.get_ticks_usec() - t) / 1000.0))
	check(root.get_meta(&"sprite_pending").is_empty(), "every prepared sheet was collected")
	Bank.clear()
	# An abandoned start: the next request releases it.
	Bank.prepare(["noel"])
	while not Bank.is_prepared(["noel"]):
		OS.delay_msec(5)
	Bank.prepare(["kyle"])
	check(root.get_meta(&"sprite_pending").keys() == ["kyle"], "an abandoned request is released by the next one")
	Bank.prepare(["no_such_fighter"])
	check(not root.get_meta(&"sprite_pending").has("no_such_fighter"), "an unknown fighter starts no work")
	Bank.clear()
	check(root.get_meta(&"sprite_pending").is_empty(), "clear() also ends unfinished work")


func bounded() -> void:
	var ids: PackedStringArray = root.get_node("Content").character_ids()
	var held := Bank.get_bank(ids[0])
	for id in ids:
		Bank.get_bank(id)
		Bank.get_bank(ids[1]) # used all the time, so it must stay
	var cache: Dictionary = root.get_meta(&"sprite_banks")
	check(cache.size() == Bank.BANK_LIMIT and Bank.BANK_LIMIT >= 6, "%d fighters viewed, %d banks kept" % [ids.size(), cache.size()])
	check(cache.has(ids[1]) and not cache.has(ids[0]), "the bank unused for longest goes first")
	check(held.tex[0] is Texture2D and Bank.get_bank(ids[0]).tex == held.tex, "a fighter on screen keeps its sheets and they are shared again")
	held = {}
	Bank.clear()


func six_players() -> void:
	var players := []
	for id: String in SIX:
		players.append({"name": id, "char": id, "rarity": "standard", "kind": "cpu", "team": players.size()})
	var view: Node = load("res://Scripts/match/match_view.tscn").instantiate()
	if not view.has_method(&"setup"):
		check(false, "the match scene compiles")
		view.free()
		return
	Bank.prepare(SIX)
	view.setup({"seed": 7, "arena": "dojo", "stocks": 3, "time": 0, "balanced": false, "mode": "local", "players": players}, null)
	var t := Time.get_ticks_usec()
	root.add_child(view)
	var took := (Time.get_ticks_usec() - t) / 1000.0
	var good: bool = view.fighters.size() == 6
	for f: Node in view.fighters:
		good = good and not f.bank.is_empty() and not f.bank.placeholder
	check(good, "six different fighters are built with their own art (%.1f ms)" % took)
	check(took < 15000.0, "the six-player match builds without a stall")
	for i in 60:
		await process_frame
	check(is_instance_valid(view) and view.sim != null and view.sim.S.size() > 0, "it runs for 60 frames")
	root.remove_child(view)
	view.free()
	await process_frame


func _tick() -> void:
	var now := Time.get_ticks_usec()
	longest = maxi(longest, now - last)
	last = now


func menus() -> void:
	Bank.clear()
	var app := root.get_node("App")
	await app.goto(&"title")
	process_frame.connect(_tick)
	for id: StringName in [&"menu", &"select", &"collection", &"mastery", &"shop", &"crates", &"settings", &"stats", &"menu"]:
		longest = 0
		last = Time.get_ticks_usec()
		await app.goto(id, {"char": "kaden", "mode": "solo", "slots": 1} if id in [&"select", &"collection", &"mastery"] else {})
		for i in 5:
			await process_frame
		check(app.current == id and longest < MENU_FRAME_LIMIT_MS * 1000, "%s opens, longest frame %.1f ms" % [id, longest / 1000.0])
	process_frame.disconnect(_tick)
	check(root.get_meta(&"sprite_banks", {}).size() <= Bank.BANK_LIMIT, "menus keep the cache bounded")
