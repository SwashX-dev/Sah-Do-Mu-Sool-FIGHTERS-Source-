extends SceneTree
## Drives select, crates, collection and results with real input events and checks the outcome.

const RANKS := {
	"noel": "Default", "kyle": "SWAT INSTRUCTOR", "kaden": "SWAT INSTRUCTOR",
	"gavin": "Donbow Nim", "isaiah": "Donbow Nim", "logan": "Black Belt",
	"nolan": "Black Belt", "mason": "SWAT INSTRUCTOR", "owen": "SWAT INSTRUCTOR", "jonathan": "SWAT INSTRUCTOR",
	"jovanni": "SWAT INSTRUCTOR", "natalie": "HIGH HONOR SWAT INSTRUCTOR", "annemarie": "SWAT INSTRUCTOR",
	"younggeorge": "SWAT INSTRUCTOR", "mastergeorge": "Grandmaster",
}
const NAMES := {"annemarie": "Anne Marie", "younggeorge": "Young George", "mastergeorge": "Master George"}
const RATINGS := {
	"noel": [4, 4, 3, 4, 4, 4, 4, 4, 4, 4, 4],
	"kyle": [4, 3, 4, 5, 2, 3, 6, 4, 3, 4, 2],
	"kaden": [5, 5, 6, 4, 4, 4, 4, 5, 5, 4, 4],
	"gavin": [4, 4, 3, 5, 3, 4, 4, 4, 4, 4, 3],
	"isaiah": [3, 4, 3, 4, 4, 4, 3, 4, 6, 4, 4],
	"logan": [4, 4, 5, 4, 3, 4, 5, 5, 4, 4, 4],
	"nolan": [5, 4, 4, 5, 3, 4, 5, 4, 4, 5, 3],
	"mason": [4, 4, 4, 5, 3, 5, 4, 5, 4, 5, 3],
	"owen": [4, 5, 3, 3, 5, 4, 3, 3, 5, 4, 3],
	"jonathan": [4, 4, 5, 4, 3, 3, 4, 4, 4, 4, 6],
	"jovanni": [5, 4, 5, 6, 3, 4, 4, 5, 4, 4, 5],
	"natalie": [5, 5, 4, 5, 3, 5, 5, 5, 4, 5, 5],
	"annemarie": [4, 4, 4, 5, 3, 5, 5, 5, 4, 5, 5],
	"younggeorge": [4, 6, 4, 4, 4, 4, 3, 4, 4, 5, 4],
	"mastergeorge": [6, 7, 6, 6, 6, 6, 6, 6, 6, 6, 6],
}
const NEW_ARENAS := ["blossoms", "caldera", "glacier", "reeds", "tide", "aurora", "mist", "canyon", "bridge", "citadel", "harbor", "palace", "market", "observatory", "skyline"]

var fails := 0
var checks := 0




func _initialize() -> void:
	create_timer(300.0).timeout.connect(func() -> void:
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
	var ids: PackedStringArray = n("Content").call("character_ids")
	ok(ids.size() == RANKS.size() and RANKS.keys().all(func(id: String) -> bool: return ids.has(id)), "all fifteen fighters are installed without fixtures")
	if fails:
		quit(1)
		return
	var save := n("Save")
	await _first_match()
	for item: Array in [["kyle", "standard"], ["kyle", "epic"], ["kaden", "standard"]]:
		save.call("grant", item[0], item[1])
	save.get("profile")["coins"] = 900
	await _roster(ids)
	await _solo(ids)
	await _mouse()
	await _local(ids)
	await _online()
	await _collection()
	# A random reward could otherwise grant the variant used by the missing-item check.
	await _crates()
	await _stats()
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


func _roster(ids: PackedStringArray) -> void:
	var s := await open("select", {"mode": "solo"})
	var belt: Control = s.get("_roster")
	var side: Control = s.get("_sides")[0]
	var sheet: Control = side.get("stars")
	ok(belt.get("ids").size() == 21 and belt.get("ids")[15] == "?", "select: fifteen fighters, Random and five creator slots")
	for id in ids:
		var i := ids.find(id)
		var tile: Rect2 = belt.call("rect_of", i)
		ok(belt.call("index_at", tile.get_center()) == i and tile.end.x <= belt.size.x, "select: %s has a reachable tile" % id)
		s.call("_point", 0, i)
		s.call("_refresh")
		await process_frame
		var c: Dictionary = n("Content").call("character", id)
		var rank: Label = side.get("_rank")
		ok(rank.text == RANKS[id] and rank.visible, "select: %s rank" % id)
		var ratings: Array = sheet.get("rows").map(func(r: Dictionary) -> int: return int(r["value"]))
		ok(ratings == RATINGS[id] and sheet.get("has_reality") == (id == "gavin"), "select: %s ratings and secret row" % id)
		ok(side.get("_weapon").text == c["weapon"] and side.get("_ultimate").text == c["ultimate"] and side.get("_effect").text == c["ultimate_description"], "select: %s weapon and ultimate" % id)
		ok(not rank.get_rect().intersects(side.get("_meta").get_rect()) and side.get("_effect").get_rect().end.y <= side.size.y, "select: %s sheet fits" % id)
	s.call("_point", 0, ids.size())
	s.call("_refresh")
	ok(not side.get("_rank").visible and not side.get("_sheet").visible, "select: Random does not retain the last fighter's details")
	await close(s)


func _solo(ids: PackedStringArray) -> void:
	var s := await open("select", {"mode": "solo", "difficulty": "hard"})
	var p: Array = s.get("players")
	var from := int(p[0]["index"])
	await key(KEY_RIGHT)
	ok(int(p[0]["index"]) == (from + 1) % (ids.size() + 6), "solo: right arrow moves the cursor")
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
	ok(setup.get("_rows")[int(setup.get("focus"))] == "weapons", "solo: the weapons switch is the first rule")
	await key(KEY_RIGHT)
	ok(not s.call("build_config")["weapons"], "solo: one press turns weapons off")
	await key(KEY_RIGHT)
	setup.set("focus", setup.get("_rows").find("weapon_interval"))
	for seconds: int in [20, 30, 10]:
		var current: Dictionary = s.call("build_config")
		ok(current["weapons"] and current["weapon_interval"] == seconds, "solo: weapons spawn every %d s" % seconds)
		await key(KEY_RIGHT)
	setup.set("focus", 0)
	await key(KEY_DOWN)
	var arena: String = setup.call("values")["arena"]
	await key(KEY_RIGHT)
	ok(setup.call("values")["arena"] != arena, "solo: arena changes")
	var arenas: PackedStringArray = n("Content").call("arena_ids")
	var seen := {}
	for i in arenas.size() + 1: # one more step for Random
		var selected: String = s.call("build_config")["arena"]
		seen[selected] = true
		if selected in NEW_ARENAS or selected in preload("res://Scripts/match/arena_catalog.gd").NEW:
			var data: Dictionary = n("Content").call("arena", selected)
			var dir: String = n("Content").call("arena_dir", selected)
			ok(data.has("thumbnail") and setup.call("_arena_art", dir.path_join(data["thumbnail"])) is Texture2D, "solo: %s has a stage preview" % selected)
		await key(KEY_RIGHT)
	ok(arenas.size() == 40 and Array(arenas).all(func(id: String) -> bool: return seen.has(id)) and NEW_ARENAS.all(func(id: String) -> bool: return seen.has(id)), "solo: all 40 arenas are selectable")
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
	var setup: Control = s.get("_setup")
	var furthest: String = n("Content").call("arena_ids")[-1]
	var last: int = (setup.get("_arenas") as PackedStringArray).find(furthest)
	for page in setup.call("page_count"):
		if (setup.call("_arena_rect", last) as Rect2).has_area():
			break
		await click(setup, (setup.call("_page_rect", true) as Rect2).get_center())
	await click(setup, (setup.call("_arena_rect", last) as Rect2).get_center())
	ok(s.call("build_config")["arena"] == furthest, "mouse: the last arena can be reached by paging")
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
	ok(int(p[1]["index"]) == posmod(b - 2, ids.size() + 6), "local: gamepad moves only player 2")
	await key(KEY_LEFT)
	ok(int(p[1]["index"]) == posmod(b - 2, ids.size() + 6), "local: an unjoined keyboard half does nothing")
	await close(s)


func _online() -> void:
	var s := await open("select", {"mode": "online"})
	var p: Array = s.get("players")
	s.call("_on_lobby", {"settings": {"stocks": 4, "time": 300, "arena": "falls", "balanced": true, "weapons": false, "weapon_interval": 30}, "players": [
		{"slot": 0, "name": "Host", "char": "noel", "rarity": "standard", "ready": false, "connected": true},
		{"slot": 1, "name": "Guest", "char": "gavin", "rarity": "epic", "ready": true, "connected": true}]})
	ok(p[1]["char"] == "gavin" and p[1]["rarity"] == "epic" and p[1]["state"] == 3, "online: the peer's fighter and ready state show")
	var other: Control = s.get("_sides")[1]
	ok(other.get("picker").visible and other.get("stars").get("has_reality"), "online: remote fighter is independent of local inventory")
	ok(int(s.get("_setup").call("values")["stocks"]) == 4, "online: room settings show")
	var cfg: Dictionary = s.call("build_config")
	ok(not cfg["weapons"] and cfg["weapon_interval"] == 30 and cfg["arena"] == "falls", "online: lobby weapon and arena rules are preserved")
	ok(not s.get("_setup").get("_rows").has("weapons"), "online: weapon settings belong to the room")
	s.call("_on_lobby", {"settings": {}, "players": [{"slot": 0, "name": "Host", "char": "noel", "rarity": "standard", "ready": false, "connected": true}]})
	ok(p[1]["state"] == 0, "online: a peer who leaves clears the slot")
	await close(s)


func _crates() -> void:
	var s := await open("crates", {})
	var eco := n("Economy")
	var before := int(eco.call("coins"))
	(s.get("_open") as Button).grab_focus()
	await key(KEY_ENTER)
	await process_frame
	await process_frame
	var phases: Dictionary = (s.get_script() as Script).get_script_constant_map()["Phase"]
	ok(int(s.get("phase")) == phases["CONFIRM"] and int(eco.call("coins")) == before, "crates: accept asks before anything is paid")
	await key(KEY_ENTER)
	await process_frame
	ok(int(s.get("phase")) == phases["OPENING"], "crates: confirming opens the crate")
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
	await create_timer(1.3).timeout
	ok(int(s.get("phase")) == phases["SPIN"], "crates: the reel starts after the crate opens")
	await key(KEY_ENTER)
	await create_timer(2.6).timeout
	ok(int(s.get("phase")) == phases["REVEAL"], "crates: skip leads to the reveal")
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
	ok(s.get("_rank").text == "SWAT INSTRUCTOR" and s.get("_stat_note").text.contains("Mythical"), "collection: instructor designation survives rarity changes")
	for id: String in RANKS:
		s.call("_pick", id)
		var stars: Control = s.get("_stars")
		ok(s.get("_rank").text == RANKS[id] and stars.call("row_count") == (12 if id == "gavin" else 11), "collection: %s rank and stat count" % id)
		s.get("_tabs").call("select", 2)
		var c: Dictionary = n("Content").call("character", id)
		var titles: Dictionary = s.get("_skill_titles")
		var details: Dictionary = s.get("_skill_details")
		ok(titles["ultimate"].is_visible_in_tree() and titles["ultimate"].text == c["ultimate"] and details["ultimate"].text == c["ultimate_description"], "collection: %s ultimate guide" % id)
		ok(titles["weapon"].text == c["weapon"] and not details["weapon"].text.is_empty(), "collection: %s weapon guide" % id)
		s.get("_tabs").call("select", 0)
	for action: String in ["ultimate", "weapon"]:
		ok(s.get("_bindings")[action].text == n("Controls").call("glyph_for_slot", 0, action), "collection: %s displays the current binding" % action)
	await close(s)


func _stats() -> void:
	var before: Dictionary = n("Save").call("stats")
	var s := await open("stats", {})
	var labels := PackedStringArray()
	for l: Label in s.find_children("*", "Label", true, false):
		labels.append(l.text)
	ok(RANKS.keys().all(func(id: String) -> bool: return labels.has(NAMES.get(id, id.capitalize()))), "stats: all fighters appear, including unplayed ones")
	ok(before == n("Save").call("stats"), "stats: browsing does not change saved results")
	await close(s)


func _results() -> void:
	var res := {"mode": "solo", "winner": -1, "local_slot": 0, "duration_ticks": 3600, "reason": "time", "players": [{"name": "A", "char": "kyle"}, {"name": "B", "char": "kaden"}]}
	var s := await open("results", {"result": res, "award": {}, "cfg": {"mode": "solo"}})
	ok((s.get("_title") as Label).text == "DRAW", "results: a draw and missing numbers are handled")
	await close(s)
	s = await open("results", {})
	ok(s.is_inside_tree(), "results: opens without a result")
	await close(s)
