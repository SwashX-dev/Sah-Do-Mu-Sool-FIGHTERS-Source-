extends RefCounted
## The checks of test_roster200.gd: 15 fighters and 5 creator slots, No George Mode, the seventh star.
const Kit = preload("res://UI/Screens/select_kit.gd")
const Harness = preload("res://Tests/meta/harness.gd")
const Selection = preload("res://UI/Screens/select.gd")
const Collection = preload("res://UI/Screens/collection.gd")
const Roster = preload("res://UI/Screens/select_roster.gd")
const Stars = preload("res://UI/widgets/stars.gd")
const Variants = preload("res://UI/Screens/select_variants.gd")

const NEW: PackedStringArray = ["jovanni", "natalie", "annemarie", "younggeorge", "mastergeorge"]
const PARTS: PackedStringArray = ["kit", "stars", "roster", "rules", "custom", "local", "online", "collection"]
const VIEWS: Array[Vector2i] = [Vector2i(1920, 1080), Vector2i(1920, 1440), Vector2i(2560, 1080)]

var t := Harness.new()
var tree: SceneTree
var root: Window:
	get:
		return tree.root
var save: Node
var settings: Node
var app: Node


func settle() -> void:
	await tree.process_frame
	await tree.process_frame


func open(script: GDScript, args: Dictionary) -> Control:
	var screen: Control = script.new()
	root.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.call("enter", args)
	await settle()
	return screen


func close(screen: Control) -> void:
	screen.call("leave")
	screen.queue_free()
	await settle()


func at(s: Control, key: String) -> int:
	return (s.get("_roster").get("ids") as PackedStringArray).find(key)


func point(s: Control, slot: int, key: String) -> void:
	s.call("_point", slot, at(s, key))
	s.call("_refresh")


func build(base: String, moveset: String, ultimate: String, title: String) -> Dictionary:
	var stats := Kit.Custom.preset("Balanced Fighter")
	stats["jump"] = 6
	stats["agility"] = 3
	stats["weight"] = 3
	return {"name": title, "base": base, "moveset": moveset, "ultimate": ultimate, "stats": stats, "gear": {"weapon": "spear"}}


func run(args: PackedStringArray) -> void:
	await tree.process_frame
	t.check(ProjectSettings.globalize_path("user://").contains("SDMS_QA_111_"), "test profile is isolated")
	if t.failed > 0:
		t.finish(tree)
		return
	root.size = VIEWS[0]
	save = root.get_node("Save")
	settings = root.get_node("Settings")
	app = root.get_node("App")
	settings.call("set_value", "reduce_motion", true)
	var profile: Dictionary = save.get("profile")
	profile["inventory"] = {"noel": ["standard"], "kyle": ["standard", "epic"], "younggeorge": ["standard", "ethereal"], "mastergeorge": ["grandmaster"], "jovanni": Array(Kit.Rarity.ids())}
	profile["equipped"] = {"char": "kyle", "rarity": "epic"}
	profile["custom_fighters"] = {"active": 0, "slots": [build("kaden", "kaden", "owen", "Sora Kim"), null, build("mastergeorge", "natalie", "mastergeorge", "Crimson Wolf X"), null, null]}
	t.check(bool(save.call("commit")), "fixture profile saves in the isolated directory")
	for part in PARTS:
		if args.is_empty() or args.has(part):
			await call("_" + part)
	t.finish(tree)


func _kit() -> void:
	var ids: PackedStringArray = Kit.content().call("character_ids")
	t.check(ids.size() == 15 and Array(NEW).all(func(id: String) -> bool: return ids.has(id)), "fifteen fighters are installed")
	t.check(Kit.Rarity.ids().size() == 19 and not Kit.Rarity.ids().has(Kit.GRANDMASTER), "nineteen ordinary rarities, Grandmaster apart")
	t.check(Kit.variants("noel").size() == 19 and Kit.variants(Kit.MASTER) == PackedStringArray([Kit.GRANDMASTER]) and Kit.variants("custom:0") == PackedStringArray(["standard"]), "variant lists per fighter")
	t.check(Kit.default_rarity(Kit.MASTER) == Kit.GRANDMASTER and Kit.preferred_rarity(Kit.MASTER) == Kit.GRANDMASTER, "Master George always has his own rarity")
	for id in ids:
		for kind: String in ["icon", "bust", "select"]:
			t.check(Kit.portrait(id, kind) != null, "%s has an imported %s portrait" % [id, kind])
	var bans := {"noel": [false, false, false], Kit.MASTER: [false, true, true], "younggeorge": [false, false, true]}
	for id: String in bans:
		for rule in 3:
			t.check((Kit.blocked(id, rule) != "") == bans[id][rule], "No George Mode %d, %s" % [rule, id])
	t.check(Kit.blocked("custom:2", 1) != "" and Kit.blocked("custom:2", 0) == "" and Kit.blocked("custom:0", 2) == "", "a build with a George's body follows the same rule")
	t.check(Kit.blocked("custom:0", 0, false) != "" and Kit.blocked("noel", 1, false) == "", "custom fighters can be switched off")
	t.check(Kit.custom_slot("custom:4") == 4 and Kit.custom_slot("custom:5") == -1 and Kit.custom_slot("custom:x") == -1 and Kit.custom_slot("kyle") == -1, "creator keys are bounded")
	var sheet := Kit.character("custom:0")
	t.check(sheet["name"] == "Sora Kim" and sheet["stats"]["jump"] == 6 and sheet["moves"] == Kit.character("kaden")["moves"], "a custom fighter reads like a character")
	t.check(sheet["ultimate"] == Kit.character("owen")["ultimate"] and Kit.character("kaden")["name"] == "Kaden", "the ultimate is independent and the base stays untouched")
	var fields := Kit.player_fields("custom:0", "transcendent")
	t.check(fields["char"] == "kaden" and fields["rarity"] == "standard" and fields["custom"]["name"] == "Sora Kim" and fields["gear"].get("weapon") == "spear", "custom config fields")
	fields["custom"]["stats"]["jump"] = 1
	t.check(Kit.character("custom:0")["stats"]["jump"] == 6, "a config never shares data with the profile")
	t.check(Kit.player_fields(Kit.MASTER, "standard", false)["rarity"] == Kit.GRANDMASTER and Kit.player_fields("noel", Kit.GRANDMASTER)["rarity"] == "standard", "Grandmaster and Master George only exist together")
	t.check(Kit.choices(1).size() == 14 + 1 and Kit.choices(2).size() == 13 + 1 and Kit.choices(0).size() == 15 + 2 and Kit.choices(0, false).size() == 15, "allowed choices follow the rules")
	t.check(Kit.multiplier_text("refined") == "1.025x" and Kit.multiplier_text("mythical") == "1.35x" and Kit.multiplier_text("rare") == "1.10x", "small steps keep their third digit")
	t.check(Kit.odds_text(Kit.MASTER).contains("0.01%"), "Master George's chance is on show: " + Kit.odds_text(Kit.MASTER))


func _stars() -> void:
	var rows := Kit.star_rows(Kit.character(Kit.MASTER))
	t.check(rows.filter(func(r: Dictionary) -> bool: return r["value"] == 7).size() == 1 and rows.filter(func(r: Dictionary) -> bool: return r["value"] == 6).size() == 10, "Master George: one seventh star and ten sixes")
	for id: String in Kit.content().call("character_ids"):
		t.check(id == Kit.MASTER or Kit.star_rows(Kit.character(id)).all(func(r: Dictionary) -> bool: return r["value"] <= 6), "no seventh star on " + id)
	var c := Stars.new()
	root.add_child(c)
	c.font = Kit.T.font(&"num")
	c.label_width = 142.0
	c.star_radius = 10.0
	for width: float in [292.0, 380.0, 529.0]:
		for note: String in ["", Kit.GRANDMASTER]:
			if note != "" and width < 380.0:
				continue
			c.size = Vector2(width, 320)
			c.set_rows(Kit.star_rows(Kit.character(Kit.MASTER), note), false)
			var end: float = c.label_width + c.step_size() * c.row_steps()
			var words := 0.0
			for r: Dictionary in c.rows:
				words = maxf(words, c.font.get_string_size(str(r.get("note", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, c.font_size).x + 12.0 if r.has("note") else 0.0)
			t.check(c.slots == 7 and end + words <= width + 0.5 and c.step_size() >= 14.0, "seven stars fit %d px%s" % [int(width), " with changes" if note != "" else ""])
	c.set_rows(Kit.star_rows(Kit.character("jovanni")), false)
	t.check(c.slots == 6 and is_equal_approx(c.step_size(), 25.0), "ordinary sheets keep their spacing")
	for calm: bool in [false, true]:
		c.reduced_motion = calm
		c.set_rows(rows)
		await settle()
	t.check(is_instance_valid(c), "the seventh star draws moving and still")
	c.queue_free()


func _roster() -> void:
	for scale: float in [1.0, 1.5]:
		settings.call("set_value", "ui_text_scale", scale)
		for view in VIEWS:
			root.size = view
			await settle()
			var s := await open(Selection, {"mode": "solo", "difficulty": "hard"})
			var where := "%d x %d, text %.1f" % [view.x, view.y, scale]
			var belt: Roster = s.get("_roster")
			t.check(belt.ids.size() == 21 and belt.ids[15] == Roster.RANDOM and belt.ids[16] == "custom:0", "15 fighters, Random and 5 creator slots: " + where)
			_check_belt(belt, where)
			_check_header(s, where)
			for key in belt.ids:
				if key == Roster.RANDOM:
					continue
				for slot in 2:
					point(s, slot, key)
				await tree.process_frame
				_check_sides(s, key, where)
			await close(s)
	settings.call("set_value", "ui_text_scale", 1.0)
	root.size = VIEWS[0]
	await settle()


func _check_belt(belt: Roster, where: String) -> void:
	var inside := true
	var apart := true
	var hit := true
	for i in belt.ids.size():
		var r := belt.rect_of(i)
		var lean := r.size.y * Roster.SLANT * 0.5
		inside = inside and Rect2(Vector2.ZERO, belt.size).encloses(r.grow_individual(lean + 9.0, 9.0, lean + 9.0, 9.0))
		hit = hit and belt.index_at(r.get_center()) == i
		for j in i:
			apart = apart and not r.intersects(belt.rect_of(j))
	t.check(inside and apart and hit, "every patch is whole, separate and clickable: " + where)
	t.check(belt.rect_of(0).size.y >= Roster.NAMED_FROM, "patches are large enough for names: " + where)
	var f := Kit.T.font(&"display")
	var names := true
	for id in belt.ids:
		var r := belt.rect_of(0)
		var text := Kit.char_name(id) if id != Roster.RANDOM else "Random"
		var px := Kit.fit_px(f, text, clampi(roundi(r.size.y * 0.21), 18, 30), r.size.x * 0.88)
		names = names and px >= 14 and f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x <= r.size.x * 0.9
	t.check(names, "names fit their patch: " + where)
	var seen := {0: true}
	var open_list := [0]
	while not open_list.is_empty():
		var i: int = open_list.pop_back()
		for dir: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next := belt.step(i, dir)
			if not seen.has(next):
				seen[next] = true
				open_list.append(next)
	t.check(seen.size() == belt.ids.size(), "arrow keys reach every patch: " + where)


func _check_header(s: Control, where: String) -> void:
	var title: Label = s.get("_title")
	var summary: Label = s.get("_summary")
	var rule: Control = s.get("_rule")
	t.check(title.get_rect().end.x <= summary.position.x and summary.get_rect().end.x <= rule.position.x and rule.get_rect().end.x <= s.size.x - 40.0, "header parts stand side by side: " + where)
	for l: Label in [title, summary]:
		var w := l.get_theme_font(&"font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size(&"font_size")).x
		t.check(w <= l.size.x + 1.0, "header text is not cut: %s, %s" % [l.text, where])
	var bar: Control = s.get("_prompts")
	t.check(bar.get_combined_minimum_size().x <= s.size.x - 96.0, "prompts fit in one line: %d of %d, %s" % [int(bar.get_combined_minimum_size().x), int(s.size.x - 96.0), where])


func _check_sides(s: Control, key: String, where: String) -> void:
	var empty := Kit.custom_slot(key) >= 0 and Kit.custom_data(key).is_empty()
	for i in 2:
		var side: Control = s.get("_sides")[i]
		if empty:
			if i == 0:
				t.check(not side.get("_sheet").visible and side.get("_empty").text.contains("create"), "an empty slot invites to create a fighter: %s, %s" % [key, where])
			continue
		var stars: Stars = side.get("stars")
		var effect: Label = side.get("_effect")
		var texts := true
		for l: Label in [side.get("_name"), side.get("_meta"), side.get("_weapon"), side.get("_ultimate")]:
			var w := l.get_theme_font(&"font").get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size(&"font_size")).x
			texts = texts and l.text != "" and w <= l.size.x + 1.0
		var desc: Label = side.get("_desc")
		var fits: bool = effect.position.y + effect.size.y <= side.size.y + 1.0 and desc.position.y + desc.size.y <= side.size.y + 1.0 and side.get("_name").position.y >= 0.0
		var sheet: Rect2 = side.get("_sheet").get_rect()
		var whole: bool = stars.label_width + stars.step_size() * stars.row_steps() <= stars.size.x + 0.5 and sheet.position.x >= 0.0 and sheet.end.x <= side.size.x
		if not (texts and fits and whole and stars.rows.size() == 11):
			t.check(false, "%s sheet, side %d is cut (texts %s, height %s, stars %s, effect ends %d of %d): %s" % [key, i, texts, fits, whole, int(effect.position.y + effect.size.y), int(side.size.y), where])
	t.check(true, "sheets checked: %s, %s" % [key, where])


func _rules() -> void:
	var s := await open(Selection, {"mode": "solo", "difficulty": "hard"})
	var p: Array = s.get("players")
	var setup: Control = s.get("_setup")
	t.check(int(setup.call("values")["no_george"]) == 1, "Master George is excluded by default")
	t.check((setup.get("_rows") as Array).has("no_george"), "the rule is also a row of the match rules")
	point(s, 0, Kit.MASTER)
	s.call("_accept", 0)
	t.check(p[0]["state"] == 1 and s.get("_roster").get("barred")[Kit.MASTER], "an excluded fighter cannot be chosen and is marked")
	t.check(s.get("_sides")[0].get("_lock_text").visible and s.get("_sides")[0].get("_lock_text").text.contains("No George"), "the sheet says why")
	var drawn := {}
	for i in 60:
		p[1]["state"] = 1
		point(s, 1, Roster.RANDOM)
		s.call("_accept", 1)
		drawn[p[1]["char"]] = true
	t.check(not drawn.has(Kit.MASTER) and drawn.size() > 5, "Random never draws Master George")
	s.call("_step_george", 1)
	t.check(int(setup.call("values")["no_george"]) == 2, "the shortcut moves to both Georges")
	drawn.clear()
	for i in 60:
		p[1]["state"] = 1
		point(s, 1, Roster.RANDOM)
		s.call("_accept", 1)
		drawn[p[1]["char"]] = true
	t.check(not drawn.has(Kit.MASTER) and not drawn.has("younggeorge"), "Random never draws either George")
	s.call("_step_george", 1)
	t.check(int(setup.call("values")["no_george"]) == 0, "and then allows everybody")
	p[0]["state"] = 1
	p[1]["state"] = 0
	point(s, 0, Kit.MASTER)
	s.call("_accept", 0)
	t.check(p[0]["state"] == 3 and p[0]["rarity"] == Kit.GRANDMASTER, "an owned Master George is one press away, without a variant step")
	t.check(p[1]["char"] != Kit.MASTER, "the suggested opponent is never Master George")
	point(s, 1, Kit.MASTER)
	s.call("_accept", 1)
	await tree.create_timer(0.7).timeout
	t.check(int(s.get("step")) == 1, "both choices open the rules")
	var cfg: Dictionary = s.call("build_config")
	t.check(cfg["no_george"] == 0 and cfg["custom_fighters"] and cfg["players"][0]["rarity"] == Kit.GRANDMASTER and cfg["players"][1]["rarity"] == Kit.GRANDMASTER, "the match config carries the rules and his rarity")
	setup.set("focus", (setup.get("_rows") as Array).find("no_george"))
	setup.call("command", "right")
	t.check(int(s.get("step")) == 0 and p[0]["state"] == 1 and p[1]["state"] == 1, "a later rule takes both choices back")
	# A stale choice must not slip through even when the screen is already at the start button.
	p[0]["state"] = 3
	s.set("step", 1)
	s.call("_start")
	t.check(int(s.get("step")) == 0 and p[0]["state"] == 1, "Start checks the rules again")
	var rows_ok := true
	for i in (setup.get("_rows") as Array).size():
		var r: Rect2 = setup.call("_row_rect", i)
		rows_ok = rows_ok and r.size.y >= 28.0 and Rect2(Vector2.ZERO, setup.size).encloses(r)
	t.check(rows_ok, "all rule rows are on screen and readable")
	await close(s)
	save.call("equip", Kit.MASTER, Kit.GRANDMASTER)
	s = await open(Selection, {"mode": "solo", "difficulty": "hard"})
	t.check(s.get("players")[0]["char"] != Kit.MASTER and s.call("_can_use", 0, s.get("players")[0]["char"]), "an equipped Master George is replaced while he is excluded")
	await close(s)
	save.call("equip", "kyle", "epic")


func _custom() -> void:
	for mode: String in ["solo", "training"]:
		var s := await open(Selection, {"mode": mode, "difficulty": "hard"})
		var p: Array = s.get("players")
		point(s, 0, "custom:0")
		var side: Control = s.get("_sides")[0]
		t.check(side.get("_name").text == "SORA KIM" and side.get("_rank").text == "Custom" and side.get("_ultimate").text == Kit.character("owen")["ultimate"], "%s: the sheet shows the build" % mode)
		t.check(side.get("picker").get("fixed_title") == "Custom fighter" and side.get("_weapon").text == Kit.gear_name("weapon", "spear"), "%s: no variants, own weapon" % mode)
		var before: Dictionary = save.call("equipped")
		s.call("_accept", 0)
		t.check(p[0]["state"] == 3 and save.call("equipped") == before, "%s: ready at once, and the equipped fighter stays" % mode)
		point(s, 1, "custom:0")
		s.call("_accept", 1)
		var cfg: Dictionary = s.call("build_config")
		var ok := true
		for row: Dictionary in cfg["players"]:
			ok = ok and row["char"] == "kaden" and row["rarity"] == "standard" and row["custom"]["ultimate"] == "owen" and row["gear"].get("weapon") == "spear"
		t.check(ok and JSON.parse_string(JSON.stringify(cfg)) is Dictionary, "%s: player and CPU carry the build" % mode)
		var loadouts: Array = Kit.content().call("loadouts_for", cfg)
		t.check(loadouts.size() == 2 and loadouts.all(func(l: Dictionary) -> bool: return l.get("ultimate_id") == "owen"), "%s: the build compiles for the match" % mode)
		await close(s)
	var s := await open(Selection, {"mode": "solo", "difficulty": "hard"})
	t.check(s.get("players")[0]["char"] == "custom:0", "the own fighter is remembered for the next match")
	s.get("players")[0]["state"] = 1
	point(s, 0, "custom:2")
	s.call("_accept", 0)
	t.check(s.get("players")[0]["state"] == 1, "a build with Master George's body is excluded with him")
	s.call("_step_george", -1)
	s.call("_accept", 0)
	t.check(s.get("players")[0]["state"] == 3 and s.call("build_config")["players"][0]["rarity"] == "standard", "without the rule it plays, but never as Grandmaster")
	await close(s)
	# Leave the static memory on an ordinary fighter for the parts after this one.
	s = await open(Selection, {"mode": "solo", "difficulty": "hard"})
	s.get("players")[0]["state"] = 1
	point(s, 0, "noel")
	s.call("_accept", 0)
	await close(s)
	save.call("equip", "kyle", "epic")


func _local() -> void:
	var s := await open(Selection, {"mode": "local"})
	s.call("_join", "kb1")
	s.call("_join", "pad3")
	var p: Array = s.get("players")
	point(s, 0, "custom:0")
	point(s, 1, "natalie")
	s.call("_accept", 0)
	s.call("_accept", 1)
	t.check(p[0]["state"] == 3 and p[1]["state"] == 1, "local: own fighters play, fighters nobody owns stay locked")
	point(s, 1, "custom:0")
	s.call("_accept", 1)
	var cfg: Dictionary = s.call("build_config")
	t.check(cfg["players"][0]["custom"] == cfg["players"][1]["custom"] and cfg["players"][1]["local_slot"] == 1, "local: both players may take the same build")
	var setup: Control = s.get("_setup")
	t.check((setup.get("_rows") as Array).has("custom_fighters"), "local: custom fighters can be switched off")
	setup.call("step_rule", "custom_fighters", 1)
	t.check(p[0]["state"] == 1 and p[1]["state"] == 1 and s.get("_roster").get("barred")["custom:0"], "local: switching them off takes the choices back")
	var e := InputEventJoypadButton.new()
	e.device = 3
	e.button_index = JOY_BUTTON_RIGHT_SHOULDER
	e.pressed = true
	var rule := int(setup.call("values")["no_george"])
	s.call("_input", e)
	t.check(int(setup.call("values")["no_george"]) == (rule + 1) % 3, "local: a shoulder button changes No George Mode")
	await close(s)


func _online() -> void:
	var s := await open(Selection, {"mode": "online"})
	var p: Array = s.get("players")
	var me := {"slot": 0, "name": "Host", "char": "noel", "rarity": "standard", "ready": false, "connected": true}
	var sent := Kit.Custom.slot(0)
	var peer := {"slot": 1, "name": "Guest", "char": "kaden", "rarity": "standard", "gear": sent["gear"], "custom": sent, "ready": true, "connected": true}
	s.call("_on_lobby", {"settings": {"no_george": 1, "custom_fighters": true}, "players": [me, peer]})
	var side: Control = s.get("_sides")[1]
	t.check(p[1]["char"] == "kaden" and p[1]["custom"]["name"] == "Sora Kim" and side.get("_name").text == "SORA KIM", "online: the other player's build shows")
	t.check(side.get("stars").get("rows")[2]["value"] == 6 and side.get("_ultimate").text == Kit.character("owen")["ultimate"], "online: with its own stars and ultimate")
	s.call("_on_lobby", {"settings": {"no_george": 1, "custom_fighters": false}, "players": [me, {"slot": 1, "name": "Guest", "char": "kaden", "rarity": "standard", "ready": false, "connected": true}]})
	t.check(not p[1].has("custom") and side.get("_name").text == "KADEN", "online: and goes when the player changes back")
	t.check(s.get("_roster").get("barred")["custom:0"] and s.get("_roster").get("barred")[Kit.MASTER], "online: the room rules mark the roster")
	point(s, 0, "custom:0")
	s.call("_accept", 0)
	t.check(p[0]["state"] == 1, "online: custom fighters need the host's consent")
	s.call("_on_lobby", {"settings": {"no_george": 0, "custom_fighters": true}, "players": [me, peer]})
	# The network checks a build once more. A refusal must not leave the player ready, and only App reports it.
	point(s, 0, "custom:0")
	p[0]["state"] = 1
	var toasts: Node = app.get("_toasts")
	for old in toasts.get_children():
		old.free()
	Kit.custom_data("custom:0")["moveset"] = "nobody"
	s.call("_accept", 0)
	t.check(p[0]["state"] == 1 and toasts.get_child_count() == 1, "online: a refused build leaves the player choosing, with one message (%d)" % toasts.get_child_count())
	Kit._builds.clear()
	s.call("_accept", 0)
	t.check(p[0]["state"] == 3 and toasts.get_child_count() == 1, "online: the repaired build is accepted")
	point(s, 0, Kit.MASTER)
	s.call("_on_lobby", {"settings": {"no_george": 1, "custom_fighters": true}, "players": [me, peer]})
	t.check(p[0]["char"] == "noel" and p[0]["state"] == 1, "online: a new rule moves back to the fighter that the room holds")
	var rule := int(s.get("_setup").call("values")["no_george"])
	if not bool(root.get_node("Net").call("is_host")):
		s.call("_step_george", 1)
		t.check(int(s.get("_setup").call("values")["no_george"]) == rule and s.get("_rule").disabled, "online: a guest cannot change the rule")
	await close(s)


func _collection() -> void:
	for scale: float in [1.0, 1.5]:
		settings.call("set_value", "ui_text_scale", scale)
		var s := await open(Collection, {"char": "jovanni"})
		t.check(s.get("_chars").size() == 15 and s.get("_variants").size() == 19, "collection: fifteen fighters, nineteen cards, text %.1f" % scale)
		s.call("_pick", Kit.MASTER)
		await settle()
		var cards: Array = s.get("_variants")
		t.check(cards.size() == 1 and cards[0].visible and cards[0].get("rarity") == Kit.GRANDMASTER and not s.get("_page_next").visible, "collection: Master George has one card and no pages")
		var others := 0
		for key: String in s.get("_tiles"):
			others += int(s.get("_tiles")[key].visible)
		t.check(others == 1, "collection: no ordinary rarity is offered for him")
		s.call("_pick_variant", "transcendent")
		t.check(s.get("rarity") == Kit.GRANDMASTER, "collection: an ordinary rarity cannot be picked for him")
		var stars: Stars = s.get("_stars")
		var note := 0.0
		for r: Dictionary in stars.rows:
			note = maxf(note, stars.font.get_string_size(str(r.get("note", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, stars.font_size).x)
		t.check(stars.slots == 7 and stars.label_width + stars.step_size() * stars.row_steps() + 12.0 + note <= stars.size.x + 0.5, "collection: seven stars and the changes fit, text %.1f" % scale)
		var strip: Control = s.get("_mastery")
		var box: ScrollContainer = s.get("_stats_scroll")
		t.check(strip.get("char_id") == Kit.MASTER and strip.size.x >= 300.0 and strip.get_global_rect().end.x <= box.get_global_rect().end.x + 0.5 and s.get("_rewards").size.x <= box.size.x, "collection: the mastery line belongs to him and fits, text %.1f" % scale)
		s.call("_on_equip")
		t.check(save.call("equipped") == {"char": Kit.MASTER, "rarity": Kit.GRANDMASTER}, "collection: he can be equipped as Grandmaster")
		for id in NEW:
			s.call("_pick", id)
			for tab in 4:
				s.get("_tabs").call("select", tab)
				await tree.process_frame
			var name_label: Label = s.get("_name")
			var w := name_label.get_theme_font(&"font").get_string_size(name_label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, name_label.get_theme_font_size(&"font_size")).x
			t.check(w <= name_label.size.x + 1.0 and s.get("_skill_details")["weapon"].text.contains("Specialty"), "collection: %s fits and names a specialty" % id)
		# Equip another fighter first, an equipped one cannot be missing from the inventory.
		save.call("equip", "kyle", "epic")
		save.get("profile")["inventory"].erase(Kit.MASTER)
		s.call("_pick", "noel")
		s.call("_pick", Kit.MASTER)
		var button: Button = s.get("_equip")
		var bw := Kit.T.font(&"display").get_string_size(button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, button.get_theme_font_size(&"font_size")).x
		t.check(button.disabled and button.text.contains("0.01%") and bw <= button.size.x, "collection: his real chance stands on the button: " + button.text)
		save.get("profile")["inventory"][Kit.MASTER] = [Kit.GRANDMASTER]
		await close(s)
	settings.call("set_value", "ui_text_scale", 1.0)
