extends SceneTree
## Drives select, crates, collection and results with real input events and checks the outcome.

const Fixtures = preload("res://Tests/ui_select/fixtures.gd")

var fails := 0
var checks := 0




func _initialize() -> void:
	create_timer(55.0).timeout.connect(func() -> void:
		print("FAIL timed out")
		quit(1))
	_run()


func n(id: String) -> Node:
	return root.get_node("/root/" + id)


func ok(cond: bool, text: String) -> void:
	checks += 1
	if not cond:
		fails += 1
	print("PASS " if cond else "FAIL ", text)


func key(code: Key) -> void:
	for down: bool in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		Input.parse_input_event(e)
	Input.flush_buffered_events()
	await process_frame


func pad(device: int, b: JoyButton) -> void:
	for down: bool in [true, false]:
		var e := InputEventJoypadButton.new()
		e.device = device
		e.button_index = b
		e.pressed = down
		Input.parse_input_event(e)
	Input.flush_buffered_events()
	await process_frame


func click(c: Control, at: Vector2) -> void:
	var p := c.get_global_transform_with_canvas() * at
	var m := InputEventMouseMotion.new()
	m.position = p
	m.global_position = p
	root.push_input(m, true)
	for down: bool in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.position = p
		e.global_position = p
		e.pressed = down
		root.push_input(e, true)
	await process_frame


func open(id: String, args: Dictionary) -> Control:
	var s := (load("res://UI/Screens/%s.tscn" % id) as PackedScene).instantiate() as Control
	s.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(s)
	s.call("enter", args)
	await process_frame
	await process_frame
	return s


func close(s: Control) -> void:
	s.call("leave")
	s.queue_free()
	await process_frame


func _run() -> void:
	await process_frame
	root.size = Vector2i(1920, 1080)
	Fixtures.fill(n("Content"))
	var save := n("Save")
	await _first_match()
	for item: Array in [["kyle", "standard"], ["kyle", "epic"], ["kaden", "standard"]]:
		save.call("grant", item[0], item[1])
	save.get("profile")["coins"] = 900
	var ids: PackedStringArray = n("Content").call("character_ids")
	await _solo(ids)
	await _mouse()
	await _local(ids)
	await _online()
	await _crates()
	await _collection()
	await _results()
	# Let the mixer release preview sounds before the test process exits.
	n("AudioDirector").queue_free()
	await process_frame
	await create_timer(0.25).timeout
	print("%s %d of %d checks" % ["PASS" if fails == 0 else "FAIL", checks - fails, checks])
	quit(1 if fails > 0 else 0)


## A new player owns only the starter fighter, which is the weakest one.
func _first_match() -> void:
	var s := await open("select", {"mode": "solo"})
	var p: Array = s.get("players")
	ok(p[0]["char"] == "noel" and p[1]["char"] == "noel", "first match: the starter fighter is suggested as the opponent")
	ok(s.get("_setup").call("values")["difficulty"] == "easy", "first match: starts on Easy")
	await close(s)
	n("Save").call("grant", "kyle", "standard")
	var mirrored := false
	for i in 12:
		s = await open("select", {"mode": "solo"})
		p = s.get("players")
		mirrored = mirrored or p[0]["char"] == p[1]["char"]
		if i == 0:
			ok(s.get("_setup").call("values")["difficulty"] == "normal", "later matches: start on Normal")
		await close(s)
	ok(not mirrored, "later matches: another fighter is suggested as the opponent")


func _solo(ids: PackedStringArray) -> void:
	var s := await open("select", {"mode": "solo", "difficulty": "hard"})
	var p: Array = s.get("players")
	var from := int(p[0]["index"])
	await key(KEY_RIGHT)
	ok(int(p[0]["index"]) == (from + 1) % (ids.size() + 1), "solo: right arrow moves the cursor")
	while p[0]["char"] != "kyle":
		await key(KEY_RIGHT)
	await key(KEY_ENTER)
	ok(p[0]["state"] == 2, "solo: a character with several variants opens the variant step")
	var before: String = p[0]["rarity"]
	await pad(0, JOY_BUTTON_DPAD_RIGHT)
	ok(p[0]["rarity"] != before, "solo: gamepad changes the variant")
	await key(KEY_R)
	ok(s.get("_sides")[0].preview._cycle == 0, "solo: preview key plays the combo")
	await pad(0, JOY_BUTTON_A)
	ok(p[0]["state"] == 3 and p[1]["state"] == 1, "solo: ready hands the cursor to the opponent")
	await key(KEY_ESCAPE)
	ok(p[1]["state"] == 0 and p[0]["state"] == 1, "solo: back returns to player 1")
	await key(KEY_ENTER)
	await key(KEY_ENTER)
	await key(KEY_ENTER)
	await create_timer(0.6).timeout
	ok(int(s.get("step")) == 1, "solo: both ready opens arena and rules")
	var setup: Control = s.get("_setup")
	setup.set("focus", 0)
	var arena: String = setup.call("values")["arena"]
	await key(KEY_RIGHT)
	ok(setup.call("values")["arena"] != arena, "solo: arena changes")
	var cfg: Dictionary = s.call("build_config")
	ok(cfg["mode"] == "solo" and cfg["difficulty"] == "hard" and cfg["players"].size() == 2 and cfg["players"][1]["kind"] == "cpu", "solo: match config is complete")
	ok(JSON.parse_string(JSON.stringify(cfg)) is Dictionary, "solo: match config is JSON safe")
	await close(s)


func _mouse() -> void:
	var s := await open("select", {"mode": "training"})
	var roster: Control = s.get("_roster")
	var p: Array = s.get("players")
	var i: int = (roster.get("ids") as PackedStringArray).find("kaden")
	await click(roster, (roster.call("rect_of", i) as Rect2).get_center())
	ok(p[0]["char"] == "kaden" and p[0]["state"] == 3, "mouse: one click chooses a character with one variant")
	await click(roster, (roster.call("rect_of", 0) as Rect2).get_center())
	await create_timer(0.9).timeout
	ok(int(s.get("step")) == 1, "mouse: opponent click opens the arena step")
	await close(s)


func _local(ids: PackedStringArray) -> void:
	var s := await open("select", {"mode": "local", "slots": 2})
	var p: Array = s.get("players")
	await key(KEY_SPACE)
	await pad(3, JOY_BUTTON_A)
	ok(p[0]["device"] == "kb1" and p[1]["device"] == "pad3", "local: keyboard and gamepad join separate slots")
	var a := int(p[0]["index"])
	var b := int(p[1]["index"])
	await key(KEY_D)
	ok(int(p[0]["index"]) != a and int(p[1]["index"]) == b, "local: D moves only player 1")
	await pad(3, JOY_BUTTON_DPAD_LEFT)
	await pad(3, JOY_BUTTON_DPAD_LEFT)
	ok(int(p[1]["index"]) == posmod(b - 2, ids.size() + 1), "local: gamepad moves only player 2")
	await key(KEY_LEFT)
	ok(int(p[1]["index"]) == posmod(b - 2, ids.size() + 1), "local: an unjoined keyboard half does nothing")
	await close(s)


func _online() -> void:
	var s := await open("select", {"mode": "online"})
	var p: Array = s.get("players")
	s.call("_on_lobby", {"settings": {"stocks": 4, "time": 300, "arena": "dojo", "balanced": true}, "players": [
		{"slot": 0, "name": "Host", "char": "noel", "rarity": "standard", "ready": false, "connected": true},
		{"slot": 1, "name": "Guest", "char": "kaden", "rarity": "epic", "ready": true, "connected": true}]})
	ok(p[1]["char"] == "kaden" and p[1]["rarity"] == "epic" and p[1]["state"] == 3, "online: the peer's fighter and ready state show")
	ok(int(s.get("_setup").call("values")["stocks"]) == 4, "online: room settings show")
	s.call("_on_lobby", {"settings": {}, "players": [{"slot": 0, "name": "Host", "char": "noel", "rarity": "standard", "ready": false, "connected": true}]})
	ok(p[1]["state"] == 0, "online: a peer who leaves clears the slot")
	await close(s)


func _crates() -> void:
	var s := await open("crates", {})
	var eco := n("Economy")
	var before := int(eco.call("coins"))
	await key(KEY_ENTER)
	ok(int(s.get("phase")) == 1, "crates: accept opens a crate")
	var res: Dictionary = s.get("_result")
	ok(n("Save").call("owns", res["char"], res["rarity"]), "crates: the result is saved before the reel stops")
	ok(int(eco.call("coins")) == before - int(eco.call("crate_price")) + int(res["refund"]), "crates: price and refund are booked")
	var reel: Control = s.get("_reel")
	var last := 0.0
	var steady := true
	for i in 60:
		var v: float = reel.call("curve", 6.0 * float(i) / 59.0)
		steady = steady and v >= last
		last = v
	ok(steady and is_equal_approx(last, 1.0), "crates: the reel curve only moves forward and ends on the target")
	await key(KEY_ENTER)
	await create_timer(2.6).timeout
	ok(int(s.get("phase")) == 3, "crates: skip leads to the reveal")
	ok(roundi(float(reel.get("pos")) / 262.0) == int(reel.get("stop_index")), "crates: the reel stops on the result")
	var card: Dictionary = reel.get("strip")[reel.get("stop_index")]
	ok(card["char"] == res["char"] and card["rarity"] == res["rarity"], "crates: the marked card is the result")
	n("Save").get("profile")["coins"] = 10
	s.call("_go_idle")
	ok((s.get("_open") as Button).disabled, "crates: the button is off without enough coins")
	await close(s)


func _collection() -> void:
	var s := await open("collection", {"char": "kyle"})
	s.call("_pick_variant", "epic")
	s.call("_on_equip")
	ok(n("Save").call("equipped") == {"char": "kyle", "rarity": "epic"}, "collection: equips an owned variant")
	s.call("_pick_variant", "mythical")
	ok((s.get("_equip") as Button).disabled, "collection: a missing variant cannot be equipped")
	await close(s)


func _results() -> void:
	var res := {"mode": "solo", "winner": -1, "local_slot": 0, "duration_ticks": 3600, "reason": "time", "players": [{"name": "A", "char": "kyle"}, {"name": "B", "char": "kaden"}]}
	var s := await open("results", {"result": res, "award": {}, "cfg": {"mode": "solo"}})
	ok((s.get("_title") as Label).text == "DRAW", "results: a draw and missing numbers are handled")
	await close(s)
	s = await open("results", {})
	ok(s.is_inside_tree(), "results: opens without a result")
	await close(s)
