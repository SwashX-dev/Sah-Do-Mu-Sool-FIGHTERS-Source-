extends SceneTree
## Prints timings for loading and menus. It asserts nothing: see test_load210.gd for the regression test.
## Headless: decoding and scene building are real, uploading to the graphics card is not measured.
const SIX := ["annemarie", "kaden", "jovanni", "mastergeorge", "jonathan", "natalie"]
const SCREENS: Array[StringName] = [&"title", &"menu", &"select", &"collection", &"mastery", &"shop", &"crates", &"settings", &"story", &"creator", &"stats", &"menu"]
var Bank: GDScript
var app: Node
var content: Node
var gap := 0
var last := 0

func _initialize() -> void:
	call_deferred("go")

func ms(us: int) -> String: return "%.1f" % (us / 1000.0)

func tick() -> void:
	var now := Time.get_ticks_usec()
	gap = maxi(gap, now - last)
	last = now

func med(a: Array) -> int:
	a.sort()
	return a[a.size() / 2]

func go() -> void:
	await process_frame
	assert(str(ProjectSettings.get_setting("application/config/custom_user_dir_name")).begins_with("SDMS_QA_111_"))
	Bank = load("res://Scripts/match/sprite_bank.gd")
	# Forced on to time what the game does. The headless renderer may rarely print 'Parameter "t" is null' for it.
	Bank.threaded = true
	app = root.get_node("App")
	content = root.get_node("Content")
	print("BENCH cores ", OS.get_processor_count(), " renderer ", RenderingServer.get_current_rendering_method())
	var parts := OS.get_cmdline_user_args()
	if parts.is_empty(): parts = PackedStringArray(["content", "banks", "modes", "match", "menus"])
	for p in parts: await call("part_" + p)
	Bank.clear()
	quit()

func part_content() -> void:
	var a := []
	for i in 7:
		var t := Time.get_ticks_usec()
		content.reload()
		a.append(Time.get_ticks_usec() - t)
	print("BENCH content.reload ms median ", ms(med(a)), " worst ", ms(a[-1]))
	var t0 := Time.get_ticks_usec()
	content.content_hash()
	print("BENCH content_hash first ms ", ms(Time.get_ticks_usec() - t0))
	t0 = Time.get_ticks_usec()
	for id: String in SIX: content.loadout(id, "standard", false)
	print("BENCH six loadouts cold ms ", ms(Time.get_ticks_usec() - t0))
	t0 = Time.get_ticks_usec()
	for i in 1000: content.loadout("kaden", "standard", false)
	print("BENCH loadout cached us/call ", (Time.get_ticks_usec() - t0) / 1000.0)

func part_banks() -> void:
	for id: String in SIX:
		var a := []
		for i in 3:
			Bank.clear()
			var t := Time.get_ticks_usec()
			Bank.get_bank(id)
			a.append(Time.get_ticks_usec() - t)
		var size := 0
		var n := 0
		for x: Texture2D in Bank.get_bank(id).tex:
			n += 1
			size += x.get_width() * x.get_height() * 4 * 4 / 3
		print("BENCH bank %s cold ms median %s, %d textures, about %.0f MB with mipmaps" % [id, ms(med(a)), n, size / 1048576.0])
	var every := 0
	Bank.clear()
	for id: String in content.character_ids():
		for x: Texture2D in Bank.get_bank(id).tex:
			every += x.get_width() * x.get_height() * 4 * 4 / 3
	print("BENCH all %d characters held at once: %.0f MB, cached banks %d" % [content.character_ids().size(), every / 1048576.0, root.get_meta(&"sprite_banks").size()])
	Bank.clear()

func paths() -> Array[String]:
	var out: Array[String] = []
	for id: String in SIX:
		for f in DirAccess.get_files_at(Bank.directory(id) + "/sprites"):
			if f.ends_with(".webp"): out.append(Bank.directory(id) + "/sprites/" + f)
	return out

## The same files, three ways. Every round starts with none of them in memory.
func part_modes() -> void:
	Bank.clear()
	var list := paths()
	var r := {"serial": [], "threaded_request": [], "group_task": []}
	for i in 3:
		for mode: String in r:
			for p in list: assert(not ResourceLoader.has_cached(p))
			var t := Time.get_ticks_usec()
			var n := by_mode(mode, list)
			r[mode].append(Time.get_ticks_usec() - t)
			assert(n == list.size())
			await process_frame
	for k: String in r: print("BENCH %d textures by %s ms median %s %s" % [list.size(), k, ms(med(r[k])), r[k]])

func by_mode(mode: String, list: Array[String]) -> int:
	var keep := []
	keep.resize(list.size())
	match mode:
		"serial":
			for k in list.size(): keep[k] = load(list[k])
		"threaded_request":
			for p in list: ResourceLoader.load_threaded_request(p)
			for k in list.size(): keep[k] = ResourceLoader.load_threaded_get(list[k])
		"group_task":
			var g := WorkerThreadPool.add_group_task(_one.bind(list, keep), list.size(), -1, true)
			WorkerThreadPool.wait_for_group_task_completion(g)
	var n := keep.size() - keep.count(null)
	keep.clear()
	return n

func _one(k: int, list: Array, keep: Array) -> void:
	keep[k] = load(list[k])

func part_match() -> void:
	# "serial" loads the way 2.0 did.
	for step: Array in [[["kyle", "kaden"], "serial"], [["kyle", "kaden"], "threads"], [SIX, "serial"], [SIX, "threads"], [SIX, "prepared"]]:
		Bank.threaded = step[1] != "serial"
		var ids: Array = step[0]
		var prepared: bool = step[1] == "prepared"
		var a := []
		for i in 3:
			Bank.clear()
			var players := []
			for id: String in ids:
				players.append({"name": id, "char": id, "rarity": "standard", "kind": "cpu", "team": players.size()})
			var view: Node = load("res://Scripts/match/match_view.tscn").instantiate()
			assert(view.has_method(&"setup") and view.get_script().can_instantiate())
			if prepared:
				Bank.prepare(ids)
				while not Bank.is_prepared(ids): await process_frame
			view.setup({"seed": 7, "arena": "dojo", "stocks": 3, "time": 0, "balanced": false, "mode": "local", "players": players}, null)
			var t := Time.get_ticks_usec()
			root.add_child(view)
			a.append(Time.get_ticks_usec() - t)
			assert(view.fighters.size() == ids.size())
			await process_frame
			root.remove_child(view)
			view.free()
			await process_frame
		var first: int = a[0]
		print("BENCH match build, %d fighters, sprites %s: ms first %s median %s" % [ids.size(), step[1], ms(first), ms(med(a))])

func part_menus() -> void:
	Bank.clear()
	process_frame.connect(tick)
	for pass_ in 2:
		for id in SCREENS:
			gap = 0
			last = Time.get_ticks_usec()
			var t := last
			await app.goto(id, {"char": "kaden", "mode": "solo", "slots": 1} if id in [&"select", &"collection", &"mastery"] else {})
			for i in 10: await process_frame
			print("BENCH menu pass %d %s: longest frame ms %s, total ms %s, ok %s, banks %d" % [pass_ + 1, id, ms(gap), ms(Time.get_ticks_usec() - t), app.current == id, Bank._store(&"sprite_banks").size()])
	process_frame.disconnect(tick)
