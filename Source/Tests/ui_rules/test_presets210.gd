extends SceneTree
## Run only through qa111.py PRESETS210 res://Tests/ui_rules/test_presets210.gd.

var checks := 0
var failed := 0


func _initialize() -> void:
	create_timer(40).timeout.connect(func() -> void: quit(2))
	_run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		print("FAIL ", label)
		failed += 1


func _run() -> void:
	await process_frame
	var model: GDScript = load("res://Scripts/meta/match_rules.gd")
	var form_script: GDScript = load("res://UI/widgets/rules_form.gd")
	if not model.can_instantiate() or not form_script.can_instantiate():
		quit(1)
		return
	var save := root.get_node("Save")
	var before: Dictionary = save.profile.duplicate(true)
	save.profile.rule_presets = {}
	var source := {"stocks": 7, "arena": "random", "time": 257, "difficulty": "expert", "weapon_interval": 30,
		"weapons": false, "ultimates": false, "balanced": true, "friendly_fire": true, "bonuses": false,
		"custom_fighters": false, "no_george": 2, "code": "private", "players": [{"device": "kb1"}]}
	var expected: Dictionary = model.normalize(source)
	check(model.save_preset(1, "  Long\nset ", source), "save host rules")
	source.stocks = 1
	check(model.save_preset(8, "", source, true), "save second preset")
	check(not model.save_preset(9, "Out of range", source), "reject invalid slot")
	save.load_profile()
	var record: Dictionary = model.saved_preset(1, true)
	check(record == {"name": "Longset", "rules": expected}, "clean round trip with no private fields")
	record.rules.time = 10
	check(model.saved_preset(1).rules == expected and model.saved_preset(8).rules.stocks == 1, "independent snapshots")
	check(model.saved_preset(8).name == "Preset 8", "controller default name")
	check(save.profile.rules == before.rules, "remembered rules left alone")
	var persisted: Dictionary = save.profile.duplicate(true)
	var dir: String = save.dir
	save.dir = ""
	check(not model.delete_preset(1) and save.profile == persisted, "failed deletion rolls back")
	check(not model.save_preset(8, "replacement", {}) and save.profile == persisted, "failed replace rolls back")
	save.dir = dir
	save.profile.rule_presets["2"] = {"name": [], "rules": {"stocks": 40, "arena": "missing", "time": -1}}
	check(model.saved_preset(2, true).rules == model.normalize({}, true), "invalid data normalized for online")
	save.profile.rule_presets["2"] = 4
	check(model.saved_preset(2).is_empty(), "broken slot hidden")
	check(model.delete_preset(8) and model.saved_preset(8).is_empty(), "delete one preset")
	check(not model.preset("standard", expected, true).custom_fighters and model.preset("standard", expected).custom_fighters, "distinct defaults")
	check(model.preset("no_george").no_george == 2 and not model.preset("no_ultimates").ultimates, "restrictions")
	check(model.preset("training").time == 0 and model.preset("training").difficulty == "easy", "practice conditions")
	var tournament: Dictionary = model.preset("tournament")
	check(tournament.balanced and not tournament.ultimates and not tournament.bonuses and not tournament.weapons and not tournament.custom_fighters, "tournament conditions")
	var form: Control = form_script.new()
	form.set("online", true)
	root.add_child(form)
	form.size = Vector2(500, 400)
	form.call("load_rules", {}, false)
	var events := []
	form.connect("rules_changed", func(settings: Dictionary) -> void: events.append(settings))
	form.call("_apply_preset", "slot_1")
	check(events.is_empty() and not form.get("_actions").visible and form.get("_rows").preset.disabled, "read-only guest")
	form.call("load_rules", {}, true)
	var picker: Control = form.get("_rows").preset
	picker.call("_step", 1)
	check(events.is_empty() and picker.call("value") == "slot_1", "browse without changing live match")
	form.get("_apply").pressed.emit()
	await process_frame
	check(events == [expected] and form.get("_rows").time.call("value") == 257, "apply exactly once with legacy duration")
	check(form.get("_delete").visible and form.get("_actions").size.x <= 500, "saved controls fit narrow panel")
	form.call("_apply_preset", "chaos")
	check(form.get("requested_slots") == 6, "chaos requests six fighters")
	form.call("_apply_preset", "slot_1")
	check(form.get("requested_slots") == 0, "saved rules do not request extra players")
	form.call("_save_preset")
	await process_frame
	var app := root.get_node("App")
	var modal: Control = app.get("_modals").back()
	modal.get("content").get_child(0).call("select", 3)
	modal.get("content").get_child(1).text = "Custom rules"
	modal.call("_answer", true)
	await process_frame
	check(model.saved_preset(3).get("name") == "Custom rules" and picker.call("value") == "slot_3", "name and save from form")
	form.call("_delete_preset")
	app.get("_modals").back().call("_answer", false)
	check(not model.saved_preset(3).is_empty(), "cancel deletion")
	form.call("_delete_preset")
	app.get("_modals").back().call("_answer", true)
	check(model.saved_preset(3).is_empty() and picker.call("value") == "custom", "confirm deletion")
	form.queue_free()
	save.profile = before
	check(save.commit(), "restore isolated fixture")
	root.get_node("AudioDirector").queue_free()
	await process_frame
	print("PRESETS210 %d/%d checks passed" % [checks - failed, checks])
	quit(int(failed > 0))
