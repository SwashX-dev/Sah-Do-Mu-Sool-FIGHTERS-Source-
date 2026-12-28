extends SceneTree
## Mastery rules: levels, XP sources, challenges, rewards, exactly-once settlement and failed saves.
const Harness = preload("res://Tests/meta/harness.gd")
const SaveScript = preload("res://Scripts/meta/save.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
const Mastery = preload("res://Scripts/mastery/mastery.gd")
const Catalog = preload("res://Scripts/mastery/mastery_catalog.gd")
const ROSTER := ["noel", "kyle", "kaden", "gavin", "isaiah", "logan", "nolan", "mason", "owen", "jonathan",
	"jovanni", "natalie", "annemarie", "younggeorge", "mastergeorge"]
const PAID := {"paid": true, "won": true, "reason": "win"}

class FailingSave extends SaveScript:
	var fail := false
	func commit() -> bool:
		return false if fail else super.commit()

var t := Harness.new()
var save: FailingSave
var dir := ""


func _initialize() -> void:
	run.call_deferred()


func fresh() -> void:
	if save != null:
		save.free()
		Files.remove_dir(dir)
	open()


func open() -> void:
	save = FailingSave.new()
	save.dir = dir
	save.load_profile()
	Mastery.save_override = save


func restart() -> void:
	save.free()
	open()


func result(id: String, char_id: String, stats: Dictionary = {}, extra: Dictionary = {}) -> Dictionary:
	var me := {"char": char_id, "kos": 0, "falls": 1, "damage": 0, "hits": 0, "damage_taken": 200, "combos": 0}
	me.merge(stats, true)
	var out := {"mode": "solo", "match_id": id, "local_slot": 1, "difficulty": "normal", "players": [{"char": "noel", "kos": 99}, me]}
	out.merge(extra, true)
	return out


func run() -> void:
	await process_frame
	t.check(Files.is_temporary(), "tests use a throwaway directory")
	if not Files.is_temporary():
		t.finish(self)
		return
	dir = Files.base() + "mastery/"
	_catalog()
	_levels()
	_matches()
	_once()
	_story()
	_challenges()
	_rewards()
	_failures()
	Mastery.save_override = null
	save.free()
	Files.remove_dir(dir)
	t.finish(self)


func _catalog() -> void:
	t.check(Array(Catalog.fighters()) == ROSTER, "all fifteen fighters have mastery data")
	var titles := {}
	var looks := {}
	var poses := {}
	var complete := true
	for id: String in ROSTER:
		var rewards := Catalog.rewards(id)
		var levels := rewards.map(func(r: Dictionary) -> int: return r["level"])
		var kinds := rewards.map(func(r: Dictionary) -> String: return r["category"])
		complete = complete and levels == [5, 10, 15, 20, 25, 25] and kinds == ["icon", "victory", "skin", "outfit", "frame", "title"]
		for reward in rewards:
			complete = complete and str(reward["name"]) != "" and reward["id"] == "mastery_" + id
		var palette := Catalog.skin_palette("mastery_" + id)
		complete = complete and palette.size() == 5 and palette.all(func(c: String) -> bool: return c.is_valid_html_color())
		complete = complete and Catalog.outfit_colors("mastery_" + id).size() == 3 and Catalog.frame_colors("mastery_" + id).size() == 3
		titles[Catalog.title("mastery_" + id)] = true
		looks[str(palette)] = true
		poses[str(Catalog.fighter(id)["victory"]["beats"])] = true
		var seen := {}
		for row: Dictionary in Catalog.fighter(id)["challenges"]:
			seen[row["id"]] = true
			complete = complete and int(row["target"]) > 0 and int(row["xp"]) > 0 and row["scope"] in ["match", "total"] \
				and (row["stat"] in Mastery.STATS or row["stat"] in ["matches", "wins", "win"])
			for key: String in row.get("need", {}):
				complete = complete and (key == "difficulty_min" or key.trim_suffix("_min").trim_suffix("_max") in Mastery.STATS)
		complete = complete and seen.size() == 3
	t.check(complete, "every fighter has all six rewards, valid colours and three usable challenges")
	t.check(titles.size() == 15 and looks.size() == 15 and poses.size() == 15, "titles, weapon finishes and victory forms are all different")
	t.check(Catalog.char_of("mastery_nobody") == "" and Catalog.char_of("gold") == "" and Catalog.skin_palette("gold").is_empty()
		and Catalog.title("x") == "" and Catalog.victory_pose("nobody", 1.0).is_empty(), "unknown ids give empty values")
	var first := Catalog.victory_pose("kyle", 0.0)
	var last := Catalog.victory_pose("kyle", 9.0)
	t.check(first["anim"] == "light1" and last["anim"] == "victory" and Catalog.victory_pose("kyle", 0.0, true)["anim"] == "victory", "a form plays and holds, or shows only the finish with reduced motion")
	var content := root.get_node_or_null("/root/Content")
	var missing := PackedStringArray()
	for id: String in ROSTER:
		if content == null or (content.call("character", id) as Dictionary).is_empty():
			missing.append(id)
	print("NOTE fighters without a character sheet yet: ", missing)
	# SHOP owns the catalog. Every reward must be there, free of charge, and only for its own fighter.
	var shop: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://Data/shop.json"))
	var rows := {}
	for row: Dictionary in shop["items"]:
		rows[str(row["category"]) + ":" + str(row["id"])] = row
	var listed := 0
	for id: String in ROSTER:
		for reward in Catalog.rewards(id):
			var row: Dictionary = rows.get("%s:%s" % [reward["category"], reward["id"]], {})
			listed += int(not row.is_empty() and int(row["price"]) == 0 and row.get("eligible") == [id])
	t.check(listed == 90, "all 90 rewards are in the shop catalog, not for sale (%d)" % listed)


func _levels() -> void:
	t.check(Catalog.level_of(0) == 1 and Catalog.level_of(99) == 1 and Catalog.level_of(100) == 2, "level 2 needs 100 XP")
	t.check(Catalog.xp_for(5) == 550 and Catalog.level_of(549) == 4 and Catalog.level_of(550) == 5, "level 5 needs 550 XP")
	t.check(Catalog.xp_for(25) == 9300 and Catalog.level_of(9299) == 24 and Catalog.level_of(9300) == 25 and Catalog.level_of(999999999) == 25, "level 25 is the last")
	var steady := true
	for n in range(1, 26):
		steady = steady and Catalog.level_of(Catalog.xp_for(n)) == n
	t.check(steady, "every level starts exactly at its threshold")
	t.check(Catalog.progress(9300)["ratio"] == 1.0 and Catalog.progress(160) == {"level": 2, "xp": 160, "into": 60, "needed": 125, "ratio": 0.48}, "progress inside a level")


func _matches() -> void:
	fresh()
	var gain := Mastery.award_match(result("a", "kyle"), {"paid": true, "won": false})
	t.check(gain["ok"] and gain["xp"] == 60 and gain["char"] == "kyle", "a completed match pays 60 XP to the fighter who played")
	gain = Mastery.award_match(result("b", "kyle"), PAID)
	t.check(gain["xp"] == 100 and gain["levels"] == [2] and gain["before"]["level"] == 1 and gain["after"]["xp"] == 160, "a victory pays 40 more and reports the new level")
	gain = Mastery.award_match(result("c", "kyle", {"signatures": 5, "ult_uses": 2, "ult_hits": 9, "combos": 2}), {"paid": true, "won": false})
	t.check(gain["xp"] == 60 + 10 + 16 + 24 + 6, "techniques, ultimates used and landed, and combos each pay (%d)" % gain["xp"])
	gain = Mastery.award_match(result("d", "kyle", {"signatures": 900, "ult_uses": 900, "ult_hits": 900, "combos": 900}), {"paid": true, "won": false})
	t.check(gain["xp"] == 60 + 30 + 24 + 36 + 18, "every technique source has a limit (%d)" % gain["xp"])
	t.check(Mastery.level("kyle") > 1 and Mastery.level("noel") == 1 and Mastery.level("kaden") == 1, "levels belong to one fighter only")
	var before := save.profile.duplicate(true)
	for reason: String in ["mode", "forfeit", "short", "left", "no_contest", "save"]:
		t.check(Mastery.award_match(result("x" + reason, "kyle"), {"paid": false, "reason": reason})["reason"] == reason, "an unpaid match earns nothing: " + reason)
	t.check(not Mastery.award_match(result("y", "kyle"), {})["ok"] and not Mastery.award_match({"players": 5}, PAID)["ok"]
		and not Mastery.award_match(result("z", "nobody"), PAID)["ok"], "damaged results earn nothing")
	t.check(save.profile == before, "refused results leave the profile alone")
	gain = Mastery.award_match(result("custom", "noel", {"custom": {"base": "noel", "moveset": "kaden"}}), PAID)
	t.check(gain["char"] == "kaden" and Mastery.level("noel") == 1, "a custom fighter trains the moveset it uses")
	gain = Mastery.award_match(result("bad", "gavin", {"signatures": -5, "combos": NAN, "ult_uses": "9", "hits": INF}), {"paid": true, "won": false})
	t.check(gain["xp"] == 60, "damaged counters count as zero")
	t.check(save.profile["coins"] == 0, "mastery never pays coins")


func _once() -> void:
	fresh()
	var match_result := result("same", "owen", {"hits": 10})
	Mastery.award_match(match_result, PAID)
	var before := save.profile.duplicate(true)
	var again := Mastery.award_match(match_result, PAID)
	t.check(again["replayed"] and again["xp"] == 100 and again["levels"].is_empty() and save.profile == before, "the same match never pays twice")
	restart()
	again = Mastery.award_match(match_result, {"paid": true, "won": true, "replayed": true})
	t.check(again["replayed"] and save.profile == before, "also after a restart")
	for n in Mastery.RECEIPTS_KEPT + 20:
		save.profile["mastery"]["receipts"]["old%d" % n] = {"char": "owen", "xp": 1, "sequence": n + 2}
	save.profile["mastery"]["sequence"] = Mastery.RECEIPTS_KEPT + 21
	Mastery.award_match(result("newest", "owen"), PAID)
	var receipts: Dictionary = save.profile["mastery"]["receipts"]
	t.check(receipts.size() == Mastery.RECEIPTS_KEPT and receipts.has("newest") and not receipts.has("same"), "only the oldest receipts are dropped (%d)" % receipts.size())


func _story() -> void:
	fresh()
	var me := {"char": "mason"}
	t.check(not Mastery.award_story("c1_m01", 0, me, "r0")["ok"], "a lost mission earns nothing")
	var gain := Mastery.award_story("c1_m01", 1, me, "r1")
	t.check(gain["xp"] == 160, "the first clear pays 120 and 40 for the star")
	t.check(Mastery.award_story("c1_m01", 1, me, "r1")["replayed"], "a repeated save pays nothing")
	t.check(Mastery.award_story("c1_m01", 3, me, "r2")["xp"] == 60 + 80, "a better replay pays the new stars")
	t.check(Mastery.award_story("c1_m01", 2, me, "r3")["xp"] == 60, "a worse replay pays only the replay")
	t.check(Mastery.award_story("c1_m01", 3, me)["reason"] == "replay" and Mastery.award_story("c1_m02", 3, me)["xp"] == 240, "without a run id only new results pay")
	t.check(save.profile["mastery"]["story"] == {"c1_m01": 3, "c1_m02": 3}, "the best stars are remembered")
	gain = Mastery.award_story("c1_m03", 9, {"char": "x", "custom": {"moveset": "natalie"}, "signatures": 3, "ult_uses": 1, "ult_hits": 1}, "r4")
	t.check(gain["char"] == "natalie" and gain["xp"] == 240 + 6 + 8 + 12, "a custom protagonist trains the chosen moveset, stars are limited to 3")


func _challenges() -> void:
	fresh()
	var row := func(char_id: String, id: String) -> Dictionary:
		for c: Dictionary in Mastery.status(char_id)["challenges"]:
			if c["id"] == id:
				return c
		return {}
	var gain := Mastery.award_match(result("1", "noel", {"hits": 100}), {"paid": true, "won": false})
	t.check(gain["challenges"].is_empty() and row.call("noel", "fundamentals")["have"] == 100, "a running total grows")
	gain = Mastery.award_match(result("2", "noel", {"hits": 70}), {"paid": true, "won": false})
	t.check(gain["challenges"].size() == 1 and gain["xp"] == 60 + 150 and row.call("noel", "fundamentals")["done"], "reaching the total completes it and pays once")
	gain = Mastery.award_match(result("3", "noel", {"hits": 500}), {"paid": true, "won": false})
	t.check(gain["challenges"].is_empty() and gain["xp"] == 60 and row.call("noel", "fundamentals")["have"] == 150, "a finished challenge never pays again")
	gain = Mastery.award_match(result("4", "noel", {"falls": 0}), {"paid": true, "won": false})
	t.check(gain["challenges"].is_empty(), "a flawless loss is not a flawless win")
	gain = Mastery.award_match(result("5", "noel", {"falls": 0}), PAID)
	t.check(gain["challenges"].size() == 1 and gain["challenges"][0]["id"] == "steady_ground", "a win without falling completes the single-match challenge")
	Mastery.award_match(result("6", "kyle", {"max_combo": 4}), PAID)
	Mastery.award_match(result("7", "kyle", {"max_combo": 3}), PAID)
	t.check(row.call("kyle", "blink")["have"] == 4, "single-match challenges keep the best match, they do not add up")
	for n in 5:
		Mastery.award_match(result("g%d" % n, "gavin", {}, {"difficulty": "normal"}), PAID)
	t.check(row.call("gavin", "decision")["have"] == 0, "easier wins do not count for a difficulty challenge")
	Mastery.award_match(result("g9", "gavin", {}, {"difficulty": "nightmare"}), PAID)
	Mastery.award_match(result("g10", "gavin", {}, {"difficulty": "nightmare", "mode": "online"}), PAID)
	t.check(row.call("gavin", "decision")["have"] == 1, "a harder level counts, an online match has no level")
	gain = Mastery.award_match(result("i", "isaiah", {"falls": 0, "pickups": 1}), PAID)
	t.check(gain["challenges"].is_empty(), "every condition must hold")
	gain = Mastery.award_story("c1_m01", 3, {"char": "isaiah", "falls": 0}, "s1")
	t.check(gain["challenges"].is_empty(), "a mission does not complete a single-match challenge")
	# Everything in the data can be finished.
	var stuck := PackedStringArray()
	for id: String in ROSTER:
		for n in 60:
			var great := {"falls": 0, "kos": 9, "damage": 900, "hits": 200, "damage_taken": 0, "damage_avoided": 500, "combos": 9, "max_combo": 20,
				"ult_uses": 5, "ult_hits": 5, "signatures": 40, "pickups": 0 if n % 2 == 0 else 5}
			Mastery.award_match(result("%s-%d" % [id, n], id, great, {"difficulty": "nightmare"}), PAID)
			if Mastery.status(id)["challenges"].all(func(c: Dictionary) -> bool: return c["done"]):
				break
		for c: Dictionary in Mastery.status(id)["challenges"]:
			if not c["done"]:
				stuck.append(id + ":" + c["id"])
	t.check(stuck.is_empty(), "every challenge can be completed %s" % [stuck])


func _rewards() -> void:
	fresh()
	save.profile["owned_items"] = {"outfit:tank": true}
	save.profile["mastery"] = {"xp": {"kaden": 549}}
	t.check(not Mastery.unlocked("icon", "mastery_kaden"), "level 4 has no icon")
	var gain := Mastery.award_match(result("1", "kaden"), PAID)
	t.check(gain["rewards"].size() == 1 and gain["rewards"][0]["category"] == "icon" and gain["after"]["level"] == 5, "level 5 gives the icon")
	t.check(save.profile["owned_items"] == {"outfit:tank": true, "icon:mastery_kaden": true}, "rewards join the owned items and purchases stay")
	save.profile["mastery"]["xp"]["kaden"] = 9290
	gain = Mastery.award_match(result("2", "kaden"), PAID)
	var kinds: Array = gain["rewards"].map(func(r: Dictionary) -> String: return r["category"])
	t.check(gain["after"]["level"] == 25 and kinds == ["victory", "skin", "outfit", "frame", "title"], "several milestones at once give every reward, including the title and frame")
	restart()
	var status := Mastery.status("kaden")
	t.check(status["level"] == 25 and status["needed"] == 0 and status["rewards"].all(func(r: Dictionary) -> bool: return r["unlocked"])
		and save.profile["owned_items"].size() == 7 and Mastery.unlocked("title", "mastery_kaden") and not Mastery.unlocked("title", "mastery_kyle"), "levels and rewards survive a restart")
	gain = Mastery.award_match(result("3", "kaden"), PAID)
	t.check(gain["ok"] and gain["after"]["level"] == 25 and gain["rewards"].is_empty() and gain["levels"].is_empty(), "matches after level 25 still count and give nothing twice")
	save.profile["owned_items"].erase("skin:mastery_kaden")
	gain = Mastery.award_match(result("4", "kaden"), PAID)
	t.check(gain["rewards"].size() == 1 and save.profile["owned_items"].has("skin:mastery_kaden"), "a missing reward is repaired")


func _failures() -> void:
	fresh()
	save.profile["mastery"] = {"xp": {"logan": 549}}
	t.check(save.commit(), "fixture saves")
	var before := save.profile.duplicate(true)
	save.fail = true
	var gain := Mastery.award_match(result("1", "logan", {"damage_avoided": 200}), PAID)
	t.check(not gain["ok"] and gain["reason"] == "save" and save.profile == before, "a failed save changes nothing")
	save.fail = false
	gain = Mastery.award_match(result("1", "logan", {"damage_avoided": 200}), PAID)
	t.check(gain["ok"] and not gain["replayed"] and gain["xp"] == 250, "the same result can then be saved")
	restart()
	t.check(Mastery.status("logan")["xp"] == 799, "and is there after a restart")
	save.profile["mastery"] = {"xp": "broken", "progress": [], "done": 3, "receipts": {"r": 5}, "story": null, "sequence": -4}
	gain = Mastery.award_match(result("9", "logan"), PAID)
	t.check(gain["ok"] and gain["after"]["xp"] == 100, "a damaged section starts again instead of stopping the game")
