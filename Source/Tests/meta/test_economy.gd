extends SceneTree
## Reward rules, independent fighter and rarity draws, first crate, duplicates.
const Harness = preload("res://Tests/meta/harness.gd")
const SaveScript = preload("res://Scripts/meta/save.gd")
const EconomyScript = preload("res://Scripts/meta/economy.gd")
const Files = preload("res://Scripts/meta/user_files.gd")

const FIGHTERS := {"gavin": 2, "isaiah": 2, "logan": 2, "kyle": 1, "kaden": 1}
## Tenths of a percent, before removing the two lowest rarities on the first crate.
const RARITIES := {"cursed": 30, "weakened": 70, "standard": 650, "uncommon": 120, "rare": 70, "epic": 40, "legendary": 17, "mythical": 3}
const REFUNDS := {"cursed": 40, "weakened": 50, "standard": 60, "uncommon": 80, "rare": 120, "epic": 180, "legendary": 400, "mythical": 1000}


## Keeps the bulk loops off the disk. The disk path is tested separately below.
class MemorySave extends SaveScript:
	func commit() -> bool:
		return true


## Supply the endpoints of every ticket interval and record the order of draws.
class TicketEconomy extends EconomyScript:
	var tickets: Array[int] = []
	var limits: Array[int] = []

	func _random_below(n: int) -> int:
		limits.append(n)
		return tickets.pop_front()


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
	save = SaveScript.new() if on_disk else MemorySave.new()
	save.dir = dir
	if on_disk:
		Files.remove_dir(dir)
		DirAccess.make_dir_recursive_absolute(dir)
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
	if not Files.is_temporary():
		t.check(false, "requires a throwaway test profile")
		t.finish(self)
		return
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
	var before_preview := save.profile.duplicate(true)
	var preview := eco.crate_preview(24)
	var fighters := eco.character_table()
	var first_table := eco.next_crate_table()
	var protected_rarities := RARITIES.duplicate()
	protected_rarities.erase("cursed")
	protected_rarities.erase("weakened")
	t.check(root.get_node("Economy").call("character_table") == fighters, "all five crate fighters are installed")
	t.check(preview["characters"] == fighters and preview["rarities"] == first_table and save.profile == before_preview,
		"the first preview publishes the actual tables without touching the profile")
	var eligible := (preview["cards"] as Array).size() == 24
	for card: Dictionary in preview["cards"]:
		eligible = eligible and FIGHTERS.has(card["char"]) and protected_rarities.has(card["rarity"])
	t.check(eligible, "the idle reel only shows eligible rewards")
	_check_table(fighters, FIGHTERS, 8, "fighter")
	_check_table(first_table, protected_rarities, 900, "first rarity")
	_check_table(eco.drop_table(), RARITIES, 1000, "normal rarity")
	_check_tickets(fighters, first_table)
	_check_tickets(fighters, eco.drop_table())
	_simulate(fighters, first_table, 100_000)
	_simulate(fighters, eco.drop_table(), 500_000)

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
	preview = eco.crate_preview(24)
	t.check(not eco.is_first_crate() and preview["rarities"] == eco.drop_table() and preview["characters"] == fighters,
		"the first crate happens once and only the displayed rarity odds change")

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
	for id: String in FIGHTERS:
		for row: Dictionary in eco.drop_table():
			save.grant(id, row["id"])
	for id: String in REFUNDS:
		t.check(eco.duplicate_refund(id) == REFUNDS[id], "unchanged duplicate compensation for " + id)
	var full_inventory: Dictionary = save.profile["inventory"].duplicate(true)
	save.profile["coins"] = 200
	events.clear()
	var dup := eco.open_crate()
	var refund := int(REFUNDS[dup["result"]["rarity"]])
	t.check(FIGHTERS.has(dup["result"]["char"]) and dup["result"]["duplicate"] and dup["result"]["refund"] == refund
		and eco.coins() == refund and save.profile["inventory"] == full_inventory, "a duplicate becomes coins: %s" % [dup["result"]])
	t.check(events == [[0, -200]], "the refund is not announced early")
	reread = SaveScript.new()
	reread.dir = dir
	reread.load_profile()
	var last: Dictionary = reread.profile["last_crate"]
	t.check(reread.profile["coins"] == refund and reread.profile["inventory"] == full_inventory
		and last["char"] == dup["result"]["char"] and last["rarity"] == dup["result"]["rarity"]
		and last["duplicate"] and int(last["refund"]) == refund, "the refund is saved even if the game closes before reveal")
	reread.free()
	eco.finish_crate()
	eco.finish_crate()
	t.check(events == [[0, -200], [refund, refund]], "the refund is announced exactly once at the reveal")
	t.check((dup["strip"] as Array).size() == 48 and dup["strip"][dup["stop_index"]]["char"] == dup["result"]["char"]
		and dup["strip"][dup["stop_index"]]["rarity"] == dup["result"]["rarity"], "the strip stops on the result")

	# A save that fails must not cost coins.
	save.profile["coins"] = 500
	save.commit()
	var before_failure := save.profile.duplicate(true)
	var blocker := dir + SaveScript.FILE + ".tmp"
	DirAccess.make_dir_absolute(blocker)
	var refused := eco.open_crate()
	DirAccess.remove_absolute(blocker)
	t.check(refused == {"ok": false, "error": "save"} and save.profile == before_failure, "a failed save rolls back all changes")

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
	Files.remove_dir(dir)
	t.finish(self)


func _check_table(table: Array[Dictionary], expected: Dictionary, denominator: int, label: String) -> void:
	var total := 0
	var displayed := 0
	for row: Dictionary in table:
		total += int(row["weight"])
		displayed += int(row["basis_points"])
	var seen := {}
	var correct := total > 0 and displayed == 10000
	for row: Dictionary in table:
		var id := str(row["id"])
		var numerator := int(expected.get(id, -1))
		seen[id] = numerator
		# Cross-multiply to verify the exact fraction without any floating-point rounding.
		correct = correct and int(row["weight"]) * denominator == numerator * total
		correct = correct and is_equal_approx(float(row["chance"]), 100.0 * numerator / denominator)
		correct = correct and absi(int(row["basis_points"]) * denominator - 10000 * numerator) < denominator
	t.check(correct and seen == expected and table.size() == expected.size(), label + " weights and labels match and total 100%")


func _check_tickets(fighters: Array[Dictionary], rarities: Array[Dictionary]) -> void:
	var sampler := TicketEconomy.new()
	var total := 0
	for rarity: Dictionary in rarities:
		total += int(rarity["weight"])
	var ticket := 0
	var valid := true
	for fighter: Dictionary in fighters:
		for i: int in int(fighter["weight"]):
			var start := 0
			for rarity: Dictionary in rarities:
				var end := start + int(rarity["weight"])
				for boundary: int in [start, end - 1]:
					sampler.tickets.assign([ticket, boundary])
					sampler.limits.clear()
					var card := sampler._roll(fighters, rarities)
					valid = valid and sampler.limits == [8, total] and card == {"char": fighter["id"], "rarity": rarity["id"]}
				start = end
			ticket += 1
	t.check(valid and ticket == 8, "each of 8 fighter tickets has independent access to all %d rarity ranges" % rarities.size())
	sampler.free()


func _simulate(fighters: Array[Dictionary], rarities: Array[Dictionary], rolls: int) -> void:
	var counts := {}
	var by_fighter := {}
	var by_rarity := {}
	for fighter: Dictionary in fighters:
		counts[fighter["id"]] = {}
	for i: int in rolls:
		var card := eco._roll(fighters, rarities)
		var id := str(card["char"])
		var rarity := str(card["rarity"])
		var row: Dictionary = counts[id]
		row[rarity] = int(row.get(rarity, 0)) + 1
		by_fighter[id] = int(by_fighter.get(id, 0)) + 1
		by_rarity[rarity] = int(by_rarity.get(rarity, 0)) + 1
	for row: Dictionary in fighters + rarities:
		var tally: Dictionary = by_fighter if by_fighter.has(row["id"]) else by_rarity
		print("  %-10s expected %6.3f%%  rolled %6.3f%%" % [row["id"], row["chance"], 100.0 * int(tally.get(row["id"], 0)) / rolls])
	# Check the joint distribution, since correct margins can still hide impossible combinations.
	var chi := 0.0
	var reached := 0
	for fighter: Dictionary in fighters:
		for rarity: Dictionary in rarities:
			var want := rolls * float(fighter["chance"]) * float(rarity["chance"]) / 10000.0
			var got := int(counts[fighter["id"]].get(rarity["id"], 0))
			if got > 0:
				reached += 1
			chi += (got - want) * (got - want) / want
	t.check(reached == fighters.size() * rarities.size() and chi < 120.0,
		"%d rolls reached %d combinations with independent odds, chi-square %.2f" % [rolls, reached, chi])
