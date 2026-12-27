extends SceneTree
## Reward rules, crate odds over 200,000 rolls, first crate, duplicates.
const Harness = preload("res://Tests/meta/harness.gd")
const SaveScript = preload("res://Scripts/meta/save.gd")
const EconomyScript = preload("res://Scripts/meta/economy.gd")
const Files = preload("res://Scripts/meta/user_files.gd")

const ROLLS := 200_000


## Keeps the bulk loops off the disk. The disk path is tested separately below.
class MemorySave extends SaveScript:
	func commit() -> bool:
		return true


var t := Harness.new()
var dir := ""
var save: SaveScript
var eco: EconomyScript


func _initialize() -> void:
	run.call_deferred()


func fresh(on_disk: bool = true) -> void:
	if save != null:
		save.free()
		eco.free()
	Files.remove_dir(dir)
	DirAccess.make_dir_recursive_absolute(dir)
	save = SaveScript.new() if on_disk else MemorySave.new()
	save.dir = dir
	if on_disk:
		save.load_profile()
	eco = EconomyScript.new()
	eco.save = save
	eco.today_override = "2026-03-10"


func result(mode: String, winner: int, why: String = "stocks", ticks: int = 5400) -> Dictionary:
	return {"mode": mode, "winner": winner, "local_slot": 0, "duration_ticks": ticks, "reason": why, "difficulty": "hard", "players": [
		{"name": "A", "char": "noel", "rarity": "standard", "kos": 3, "falls": 1, "damage": 210, "hits": 40, "max_combo": 5, "stocks": 2},
		{"name": "B", "char": "kyle", "rarity": "standard", "kos": 1, "falls": 3, "damage": 90, "hits": 20, "max_combo": 3, "stocks": 0}]}


func run() -> void:
	await process_frame
	dir = Files.base() + "eco/"
	fresh()
	t.check(eco.award_match(result("solo", 1))["coins"] == 50, "solo defeat pays 50")
	t.check(eco.award_match(result("online", 1))["coins"] == 50, "online defeat pays 50")
	t.check(eco.award_match(result("solo", -1))["coins"] == 50, "a draw pays the defeat amount")
	var first := eco.award_match(result("solo", 0))
	t.check(first["coins"] == 300 and first["daily_bonus"] == 200, "first solo win of the day pays 100 + 200")
	t.check(eco.award_match(result("solo", 0))["coins"] == 100, "second solo win pays 100")
	t.check(eco.award_match(result("online", 0))["coins"] == 150, "online win pays 150")
	eco.today_override = "2026-03-09"
	t.check(eco.award_match(result("online", 0))["coins"] == 150, "turning the clock back does not pay the bonus again")
	eco.today_override = "2026-03-11"
	t.check(eco.award_match(result("online", 0))["coins"] == 350, "the bonus returns the next day")
	var before := eco.coins()
	t.check(before == 1200, "the balance adds up: %d" % before)
	t.check(eco.award_match(result("training", 0))["coins"] == 0 and eco.award_match(result("local", 0))["coins"] == 0, "training and local pay nothing")
	t.check(eco.award_match(result("online", 0, "forfeit"))["coins"] == 150, "the player who stayed after a forfeit is paid")
	t.check(eco.award_match(result("online", 1, "forfeit"))["coins"] == 0, "the player who gives up gets nothing")
	t.check(eco.award_match(result("online", -1, "no_contest"))["reason"] == "no_contest", "a no contest is neither paid nor counted")
	t.check(eco.award_match(result("solo", 0, "stocks", 600))["reason"] == "short", "a very short match pays nothing")
	t.check(eco.award_match(result("online", 1, "disconnect"))["coins"] == 0, "leaving pays nothing")
	t.check(eco.award_match(result("online", 0, "disconnect"))["coins"] == 150, "the player who stayed is paid")
	var stats := save.stats()
	t.check(stats["total"]["matches"] == 13 and stats["solo"]["matches"] == 5 and stats["online"]["matches"] == 8, "statistics count online and solo only: %s" % [stats["total"]["matches"]])
	t.check(stats["total"]["best_streak"] == 6 and stats["chars"]["noel"]["kos"] == 39 and stats["difficulty_wins"]["hard"] == 3, "streaks, knockouts and difficulty are tracked: %s" % [stats["total"]])

	fresh()
	t.check(eco.open_crate() == {"ok": false, "error": "coins"}, "no crate without coins")
	eco.award_match(result("solo", 0))
	t.check(eco.can_afford_crate(), "one win on day one affords the first crate")

	# First crate, many times.
	var counts := {}
	var bad := 0
	for i: int in 300:
		fresh(false)
		save.profile["coins"] = 200
		var opened := eco.open_crate()
		var got: Dictionary = opened["result"]
		if got["char"] == "noel" or got["rarity"] in ["cursed", "weakened"] or got["duplicate"] or eco.coins() != 0 or not opened["first"]:
			bad += 1
		for entry: Dictionary in opened["strip"]:
			if entry["char"] == "noel" or entry["rarity"] in ["cursed", "weakened"]:
				bad += 1
		counts[got["char"]] = int(counts.get(got["char"], 0)) + 1
	t.check(bad == 0, "300 first crates: never Noel, never below Standard, strip matches: %s" % [counts])
	t.check(not eco.is_first_crate(), "the first crate happens once")

	# The result is on disk before the animation could start.
	fresh()
	save.profile["coins"] = 200
	var events: Array = []
	eco.coins_changed.connect(func(balance: int, delta: int) -> void: events.append([balance, delta]))
	var opened_now := eco.open_crate()
	var reread := SaveScript.new()
	reread.dir = dir
	reread.load_profile()
	t.check(reread.owns(opened_now["result"]["char"], opened_now["result"]["rarity"]) and int(reread.profile["coins"]) == 0, "the result is saved before open_crate returns")
	reread.free()
	t.check(events == [[0, -200]], "the price is announced")

	# Duplicates.
	for id: String in ["kyle", "kaden", "noel"]:
		for row: Dictionary in eco.drop_table():
			save.grant(id, row["id"])
	save.profile["coins"] = 200
	events.clear()
	var dup := eco.open_crate()
	var refund := eco.duplicate_refund(dup["result"]["rarity"])
	var known: bool = dup["result"]["char"] in ["kyle", "kaden", "noel"]
	t.check(not known or (dup["result"]["duplicate"] and dup["result"]["refund"] == refund and eco.coins() == refund), "a duplicate becomes coins: %s" % [dup["result"]])
	eco.finish_crate()
	t.check(not known or events == [[0, -200], [refund, refund]], "the refund is announced at the reveal")
	t.check((dup["strip"] as Array).size() == 48 and dup["strip"][dup["stop_index"]]["char"] == dup["result"]["char"]
		and dup["strip"][dup["stop_index"]]["rarity"] == dup["result"]["rarity"], "the strip stops on the result")

	# A save that fails must not cost coins.
	save.profile["coins"] = 500
	save.commit()
	var good_dir := dir
	save.dir = good_dir + "blocked"
	var blocker := FileAccess.open(good_dir + "blocked", FileAccess.WRITE)
	blocker.close()
	save.dir = good_dir + "blocked/x/"
	var refused := eco.open_crate()
	t.check(refused == {"ok": false, "error": "save"} and eco.coins() == 500, "when saving fails nothing is spent")
	save.dir = good_dir

	# Distribution.
	var table := eco.drop_table()
	var expected := {"cursed": 3.0, "weakened": 7.0, "standard": 65.0, "uncommon": 12.0, "rare": 7.0, "epic": 4.0, "legendary": 1.7, "mythical": 0.3}
	var matches_brief := table.size() == 8
	for row: Dictionary in table:
		matches_brief = matches_brief and is_equal_approx(float(row["chance"]), expected[row["id"]])
	t.check(matches_brief, "the published table matches the brief")
	var tally := {}
	var chars := {}
	var pool := PackedStringArray(["kyle", "kaden", "noel"])
	for i: int in ROLLS:
		var roll := eco._roll(table, pool)
		tally[roll["rarity"]] = int(tally.get(roll["rarity"], 0)) + 1
		chars[roll["char"]] = int(chars.get(roll["char"], 0)) + 1
	var chi := 0.0
	for row: Dictionary in table:
		var want := ROLLS * float(row["chance"]) / 100.0
		var got := float(tally.get(row["id"], 0))
		chi += (got - want) * (got - want) / want
		print("  %-10s expected %6.3f%%  rolled %6.3f%%" % [row["id"], row["chance"], 100.0 * got / ROLLS])
	# 7 degrees of freedom: a fair table passes 29.9 once in 10,000 runs.
	t.check(chi < 29.9, "200,000 rolls match the table, chi-square %.2f" % chi)
	var chi_chars := 0.0
	for id: String in pool:
		chi_chars += pow(float(chars[id]) - ROLLS / 3.0, 2.0) / (ROLLS / 3.0)
	t.check(chi_chars < 18.4, "characters are equally likely, chi-square %.2f" % chi_chars)

	# The strip next to the marker must not be richer than the table.
	var near_rare := 0
	var near_total := 0
	fresh(false)
	for i: int in 1500:
		save.profile["coins"] = 100000
		save.profile["first_crate_opened"] = true
		var crate := eco.open_crate()
		for offset: int in [-1, 1]:
			near_total += 1
			if crate["strip"][int(crate["stop_index"]) + offset]["rarity"] in ["legendary", "mythical"]:
				near_rare += 1
	var share := 100.0 * near_rare / near_total
	t.check(absf(share - 2.0) < 1.1, "neighbours of the result are Legendary or better %.2f%% of the time, table says 2.00%%" % share)
	save.free()
	eco.free()
	DirAccess.remove_absolute(good_dir + "blocked")
	Files.remove_dir(dir)
	t.finish(self)
