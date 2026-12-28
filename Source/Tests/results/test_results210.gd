extends "res://Tests/results/test_results.gd"
## qa111.py RESULTS210 res://Tests/results/test_results210.gd
## Retain the regression suite's rematch, local, six-player and navigation checks.

const Achievements := preload("res://Scripts/meta/achievements.gd")
const Mastery := preload("res://Scripts/mastery/mastery.gd")


func _models() -> void:
	super()
	var f := fixture()
	f.result.players[0].recoveries = 2
	f.result.players[1].dodges = 5
	f.result.players[2].dodges = 5
	var data := Data.new(f.result, f.cfg)
	check(data.leaders == {"damage": 128.4, "kos": 6.0, "recoveries": 2.0, "max_combo": 7.0, "dodges": 5.0}, "all five leaders across teams")
	check(data.mvps == [4], "MVP remains on winning team")
	for reason: String in ["disconnect", "no_contest", "forfeit"]:
		f.result.reason = reason
		check(Data.new(f.result, f.cfg).leaders.is_empty(), "no highlights on " + reason)
	check(Data.new({"players": [{"dodges": -1}, {"recoveries": NAN}]}).leaders.is_empty(), "no leaders for zero and invalid stats")
	var rows := [{"name": "Challenge", "id": "test", "progress": 5, "goal": 10, "unlocked": false, "items": []}]
	data.collect_progress({"paid": true, "achievement_before": rows}, rows)
	check(data.progress.size() == 1 and data.progress[0].value == "0 / 1", "unchanged achievements only show total")
	for invalid: Dictionary in [{"paid": false}, {"paid": true, "replayed": true}]:
		invalid["achievement_before"] = [{"id": "test", "progress": 1}]
		data.collect_progress(invalid, rows)
		check(data.progress.is_empty() and data.cosmetics.is_empty(), "no unpaid or replayed unlocks")


func _layouts_and_input() -> void:
	await super()
	var save := root.get_node("Save")
	var economy := root.get_node("Economy")
	var original: Dictionary = save.profile.duplicate(true)
	save.profile.achievements = {"imported": true}
	save.profile.match_awards = {}
	save.profile.mastery = {"xp": {"kyle": Mastery.Catalog.xp_for(5) - 1}}
	save.profile.owned_items = {}
	var f := fixture(2)
	f.result.match_id = "results-210"
	f.result.players[0].merge({"char": "kyle", "falls": 0, "aerial_kos": 1, "recoveries": 2, "dodges": 5}, true)
	var previous := Achievements.collection()
	f.award = economy.award_match(f.result)
	f.award.achievement_before = previous
	f.award.mastery = Mastery.award_match(f.result, f.award)
	check("perfect_discipline" in f.award.get("unlocked", []), "receipt includes flawless match")
	check(not f.award.mastery.get("rewards", []).is_empty(), "mastery milestone on same match")
	var settled: Dictionary = save.profile.duplicate(true)
	for dimensions: Vector2 in [Vector2(1280, 720), Vector2(1920, 1080)]:
		root.get_node("Settings").call("set_value", "ui_text_scale", 1.5)
		var screen := await open_screen(f)
		screen.size = dimensions
		screen.call("_layout")
		await process_frame
		var table: Control = screen.get("_table")
		var data: Data = screen.get("_data")
		check(data.progress.any(func(row: Dictionary) -> bool: return row.name == "Perfect Discipline" and row.value == "Unlocked"), "new achievement")
		check(data.progress.any(func(row: Dictionary) -> bool: return row.name == "Skybreaker" and row.value == "0 → 1 / 100"), "achievement delta and goal")
		check(data.progress.any(func(row: Dictionary) -> bool: return row.type == "Mastery"), "mastery progress")
		check(data.cosmetics.size() == 1 + f.award.mastery.rewards.size(), "combined new cosmetics")
		check(table.get("tabs").size() == 5 and table.get("tabs")[0] == "Highlights", "highlights first with progress and new cosmetics")
		var tabs: Control = screen.get("_tabs")
		check(tabs.size.x * tabs.scale.x <= table.size.x + 1, "tabs fit available area")
		for i in table.get("tabs").size():
			tabs.call("select", i)
			await process_frame
			check(table.get("page") == i, "tab reaches page %d" % i)
		var many := Data.new(f.result, f.cfg)
		for i in 15:
			many.cosmetics.append({"category": "outfit", "id": "item_%d" % i})
		table.call("setup", many)
		var shown := 0
		for index in table.get("_pages").size():
			table.call("select_page", index)
			shown += table.get("_pages")[index].get("details", []).size()
			await process_frame
		check(shown == 15, "large unlock lists retain every cosmetic across pages")
		var strip: Control = screen.get("_mastery")
		var coins: Label = screen.get("_coin_lines")
		check(coins.get_rect().end.x <= strip.position.x and strip.size.y * strip.scale.y <= screen.get("_coin_box").size.y + 1, "mastery stays clear of coins and votes")
		await close_screen(screen)
	check(save.profile == settled, "results never modify settled profile")
	root.get_node("Settings").call("set_value", "ui_text_scale", 1.0)
	save.profile = original
	check(save.commit(), "restore isolated profile")
	Results = null
	await create_timer(0.6).timeout
	print("RESULTS210 integration complete")
