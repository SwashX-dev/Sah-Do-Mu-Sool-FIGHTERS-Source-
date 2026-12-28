extends SceneTree
## Exact tickets, all seven simulated distributions, token eligibility, pity and atomic persistence.
const Harness = preload("res://Tests/meta/harness.gd")
const SaveScript = preload("res://Scripts/meta/save.gd")
const EconomyScript = preload("res://Scripts/meta/economy.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
const SWAT := ["kyle", "kaden", "mason", "owen", "jonathan", "jovanni", "natalie", "annemarie", "younggeorge"]
const ORDER := ["shattered", "cursed", "weakened", "worn", "standard", "refined", "uncommon", "enhanced", "rare", "elite", "epic", "exalted", "legendary", "ascendant", "mythical", "divine", "celestial", "ethereal", "transcendent"]
## Tickets out of 10000 without a token or guarantee. Master George holds the one that Shattered gave up.
const STANDARD := [49, 150, 300, 500, 1650, 1350, 1300, 1200, 1000, 800, 550, 450, 300, 200, 90, 60, 25, 15, 10]
## Fighter weights before Master George's share: 40 for the four others, 44 for the nine instructors.
const FIGHTERS := {"gavin": 10, "isaiah": 10, "logan": 10, "nolan": 10, "kyle": 5, "kaden": 5, "mason": 5, "owen": 5, "jonathan": 5, "jovanni": 5, "natalie": 5, "annemarie": 5, "younggeorge": 4}
const GOLD_PAIR := {"character_token": "char_gold", "character": "jonathan", "rarity_token": "rarity_gold", "rarity": "celestial"}

class MemorySave extends SaveScript:
	var fail := false
	func commit() -> bool:
		return not fail

class ForcedEconomy extends EconomyScript:
	var wanted := "standard"
	var broken := false
	func _roll(characters: Array[Dictionary], rarities: Array[Dictionary]) -> Dictionary:
		if broken:
			return {"char": "mastergeorge", "rarity": "standard"}
		for row: Dictionary in rarities:
			if str(row["id"]) == wanted:
				return {"char": "mastergeorge" if wanted == "grandmaster" else str(characters[0]["id"]), "rarity": wanted}
		return {"char": str(characters[0]["id"]), "rarity": str(rarities[0]["id"])}

class TicketEconomy extends EconomyScript:
	var ticket := 0
	func _random_below(_n: int) -> int:
		return ticket

class SeedEconomy extends EconomyScript:
	var rng := RandomNumberGenerator.new()
	func _init() -> void:
		super() # reads the published tables
		rng.seed = 111111
	func _random_below(n: int) -> int:
		return rng.randi_range(0, n - 1)

var t := Harness.new()
var save: SaveScript
var eco: EconomyScript
var dir := ""
var draws: Array[Dictionary] = []

func _initialize() -> void:
	run.call_deferred()

func fresh(disk: bool = false, forced: bool = false) -> void:
	if eco != null:
		eco.free()
	if save != null:
		save.free()
	save = SaveScript.new() if disk else MemorySave.new()
	save.dir = dir
	if disk:
		Files.remove_dir(dir)
		DirAccess.make_dir_recursive_absolute(dir)
		save.load_profile()
	eco = ForcedEconomy.new() if forced else SeedEconomy.new()
	eco.save = save
	eco.today_override = "2026-12-27"
	save.profile["coins"] = 1000000
	save.profile["first_crate_opened"] = true
	save.profile["pity"] = {"rare": 0, "epic": 0}
	save.profile["tokens"] = {}
	for id: String in eco.token_catalog():
		save.profile["tokens"][id] = 20

func match_result(mode: String = "solo", winner: int = 0, reason: String = "stocks") -> Dictionary:
	return {"match_id": "test:one", "mode": mode, "winner": winner, "local_slot": 0, "duration_ticks": 5400, "reason": reason, "difficulty": "hard", "players": [
		{"name": "A", "char": "noel", "rarity": "standard", "team": 1, "kos": 3, "falls": 1, "damage": 210, "hits": 40, "stocks": 2},
		{"name": "B", "char": "kyle", "rarity": "standard", "team": 1, "kos": 1, "falls": 3, "damage": 90, "hits": 20, "stocks": 0}]}

func run() -> void:
	await process_frame
	if not Files.is_temporary():
		t.check(false, "requires throwaway test data")
		t.finish(self)
		return
	dir = Files.base() + "crates111/"
	fresh()
	var catalog := eco.crate_catalog()
	var ordinary := eco.drop_table()
	t.check(catalog.size() == 7 and ordinary.size() == 19 and not ordinary.any(func(row: Dictionary) -> bool: return row["id"] == "grandmaster"), "seven crates, nineteen ordinary rarities, Grandmaster apart")
	# JSON reads whole numbers as floats, so both sides take the same way through JSON before they are compared.
	var published: Array = JSON.parse_string(JSON.stringify(ordinary))
	var fallback: Array = JSON.parse_string(JSON.stringify(EconomyScript._normalise(EconomyScript.FALLBACK_TABLE.duplicate(true))))
	for i: int in published.size():
		if published[i] != fallback[i]:
			print("published ", published[i], "\nfallback  ", fallback[i])
	t.check(published == fallback, "the built-in fallback equals the published table")
	var rows := eco.next_crate_table()
	var exact := rows.size() == 20 and str(rows[19]["id"]) == "grandmaster" and int(rows[19]["weight"]) == 1
	for i: int in ORDER.size():
		exact = exact and str(rows[i]["id"]) == ORDER[i] and int(rows[i]["weight"]) == STANDARD[i] and int(rows[i]["total_weight"]) == 10000
	t.check(exact, "standard odds match all published probabilities exactly")
	var fighters := eco.character_table()
	t.check(fighters.size() == 14 and not fighters.any(func(row: Dictionary) -> bool: return row["id"] == "noel"), "thirteen ordinary fighters and Master George; Noel remains free")
	for id: String in FIGHTERS:
		t.check(_is_share(fighters, id, FIGHTERS[id] * 9999, 84 * 10000), "fighter probability independent of rarity: " + id)
	t.check(_is_share(fighters, "mastergeorge", 1, 10000), "Master George is exactly 0.01%")
	t.check(FIGHTERS["younggeorge"] < FIGHTERS["jonathan"], "Young George is slightly rarer than an ordinary instructor")
	var before := save.profile.duplicate(true)
	var preview := eco.crate_preview(48)
	t.check(save.profile == before and preview["cards"].size() == 48, "previews never mutate the profile")
	for crate: Dictionary in catalog:
		var id := str(crate["id"])
		var q := eco.crate_quote(id)
		_check_table(q["characters"], id + " fighters")
		_check_table(q["rarities"], id + " rarities")
		var minimum := ORDER.find(str(crate["minimum"]))
		var eligible := true
		for row: Dictionary in q["rarities"]:
			eligible = eligible and (row.get("exclusive", false) or ORDER.find(str(row["id"])) >= minimum)
			eligible = eligible and int(row["refund"]) < int(q["price"]) and int(row["refund"]) > 0
		t.check(eligible, id + " guarantees and refunds below price")
		_simulate(q["characters"], q["rarities"], 500000 if id == "standard" else 100000, id)
		_check_boundaries(q["characters"])
		_check_boundaries(q["rarities"])
	var both := eco.crate_quote("standard", GOLD_PAIR)
	_simulate(both["characters"], both["rarities"], 150000, "two simultaneous Gold tokens")
	# The draws use their own services and run while the other checks wait for the disk.
	var group := WorkerThreadPool.add_group_task(_draw_part, draws.size(), -1, true)
	var instructors := eco.character_table("swat")
	t.check(instructors.size() == 9 and instructors.all(func(row: Dictionary) -> bool: return row["id"] in SWAT and int(row["weight"]) == FIGHTERS[row["id"]] and int(row["total_weight"]) == 44), "SWAT crate contains only the nine instructors")
	var swat_odds := _weights(eco.next_crate_table("swat"))
	var usual := _weights(eco.next_crate_table())
	usual["shattered"] += usual["grandmaster"]
	usual.erase("grandmaster")
	t.check(swat_odds == usual, "SWAT restriction leaves ordinary rarities independent and never holds Master George")
	_test_tokens()
	_test_pity()
	_test_exclusive()
	_test_transactions()
	_test_rewards()
	await _check_draws(group)
	if eco != null:
		eco.free()
	if save != null:
		save.free()
	Files.remove_dir(dir)
	t.finish(self)

func _weights(rows: Array) -> Dictionary:
	var out := {}
	for row: Dictionary in rows:
		out[row["id"]] = row["weight"]
	return out

## Exact comparison without rounding: is the chance of `id` part / whole?
func _is_share(rows: Array, id: String, part: int, whole: int) -> bool:
	for row: Dictionary in rows:
		if str(row["id"]) == id:
			return int(row["weight"]) * whole == part * int(row["total_weight"])
	return part == 0

func _check_table(rows: Array, label: String) -> void:
	var total := 0
	var basis := 0
	var chance := 0.0
	var valid := not rows.is_empty()
	for row: Dictionary in rows:
		total += int(row["weight"])
		basis += int(row["basis_points"])
		chance += float(row["chance"])
	for row: Dictionary in rows:
		valid = valid and total == int(row["total_weight"]) and is_equal_approx(float(row["chance"]), float(row["weight"]) * 100.0 / total)
		var parts := str(row["fraction"]).split("/")
		valid = valid and parts.size() == 2 and int(parts[0]) * total == int(parts[1]) * int(row["weight"])
	t.check(valid and basis == 10000 and is_equal_approx(chance, 100.0), label + " exact fractions and rounded labels normalize to 100%")

func _check_boundaries(rows: Array) -> void:
	var sampler := TicketEconomy.new()
	var typed: Array[Dictionary] = []
	typed.assign(rows)
	var start := 0
	var valid := true
	for row: Dictionary in rows:
		for ticket: int in [start, start + int(row["weight"]) - 1]:
			sampler.ticket = ticket
			valid = valid and sampler._roll_id(typed) == str(row["id"])
		start += int(row["weight"])
	t.check(valid, "every exact ticket boundary selects the advertised outcome")
	sampler.free()

## Draws are independent, so they run in worker threads: 50000 at a time, each part with its own seed.
func _simulate(characters: Array[Dictionary], rarities: Array[Dictionary], rolls: int, label: String) -> void:
	for part: int in rolls / 50000:
		draws.append({"characters": characters, "rarities": rarities, "label": label, "counts": {}})

func _draw_part(index: int) -> void:
	var sampler := SeedEconomy.new()
	sampler.rng.seed = 111111 + index
	var counts := {}
	for i: int in 50000:
		var card := sampler._roll(draws[index]["characters"], draws[index]["rarities"])
		var key := str(card["char"]) + ":" + str(card["rarity"])
		counts[key] = int(counts.get(key, 0)) + 1
	draws[index]["counts"] = counts
	sampler.free()

func _check_draws(group: int) -> void:
	while not WorkerThreadPool.is_group_task_completed(group):
		await process_frame
	WorkerThreadPool.wait_for_group_task_completion(group)
	var merged := {}
	for part: Dictionary in draws:
		if not merged.has(part["label"]):
			merged[part["label"]] = {"characters": part["characters"], "rarities": part["rarities"], "counts": {}, "rolls": 0}
		var all: Dictionary = merged[part["label"]]
		for key: String in part["counts"]:
			all["counts"][key] = int(all["counts"].get(key, 0)) + int(part["counts"][key])
			all["rolls"] += int(part["counts"][key])
	for label: String in merged:
		_check_counts(merged[label]["characters"], merged[label]["rarities"], merged[label]["counts"], merged[label]["rolls"], label)

func _check_counts(characters: Array[Dictionary], rarities: Array[Dictionary], counts: Dictionary, rolls: int, label: String) -> void:
	var chi := 0.0
	var cells := 0
	var valid := true
	var special := float(characters.back()["chance"]) / 100.0 if characters.back().get("exclusive", false) else 0.0
	for fighter: Dictionary in characters:
		for rarity: Dictionary in rarities:
			var want := rolls * float(fighter["chance"]) * float(rarity["chance"]) / 10000.0 / (1.0 - special)
			if fighter.get("exclusive", false) or rarity.get("exclusive", false):
				# Master George and Grandmaster only ever come together.
				want = rolls * special if fighter.get("exclusive", false) and rarity.get("exclusive", false) else 0.0
				valid = valid and (want > 0.0 or not counts.has(str(fighter["id"]) + ":" + str(rarity["id"])))
			var got := int(counts.get(str(fighter["id"]) + ":" + str(rarity["id"]), 0))
			if want >= 5.0:
				chi += (got - want) * (got - want) / want
				cells += 1
			valid = valid and absf(got - want) <= 8.0 * sqrt(want) + 5.0
	t.check(valid and chi < cells + 8.0 * sqrt(2.0 * cells), "%s: %d independent draws, joint chi-square %.2f / %d cells" % [label, rolls, chi, cells])

func _test_tokens() -> void:
	fresh()
	for axis: String in ["character", "rarity"]:
		for i: int in 3:
			var id: String = ("char_" if axis == "character" else "rarity_") + ["bronze", "silver", "gold"][i]
			var options := {axis + "_token": id, axis: "kyle" if axis == "character" else "transcendent"}
			var q := eco.crate_quote("standard", options)
			var rows: Array = q["characters" if axis == "character" else "rarities"]
			var factor: int = [2, 4, 8][i]
			var expected := _is_share(rows, "kyle", 5 * factor * 9999, (84 + 5 * (factor - 1)) * 10000) if axis == "character" else _is_share(rows, "transcendent", 10 * factor, 10000 + 10 * (factor - 1))
			t.check(bool(q["ok"]) and expected, id + " modifies relative weight exactly")
			_check_table(rows, id)
	var protected := eco.crate_quote("standard", {"rarity_token": "protection"})
	t.check(bool(protected["ok"]) and str(protected["minimum"]) == "standard", "Protection removes all negative tiers")
	t.check(not bool(eco.crate_quote("celestial", {"rarity_token": "protection"})["ok"]), "ineffectual protection rejected on guaranteed crates")
	t.check(not bool(eco.crate_quote("swat", {"character_token": "char_gold", "character": "nolan"})["ok"]), "tokens cannot override instructor eligibility")
	t.check(not bool(eco.crate_quote("celestial", {"rarity_token": "rarity_gold", "rarity": "rare"})["ok"]), "tokens cannot override rarity floors")
	t.check(not bool(eco.crate_quote("standard", {"character_token": "rarity_gold", "character": "nolan"})["ok"]), "wrong-axis token rejected")
	var swat := eco.crate_quote("standard", {"character_token": "swat"})
	var total := 0
	for row: Dictionary in swat["characters"]:
		if bool(row["swat"]):
			total += int(row["weight"])
	t.check(total * 216 * 10000 == 176 * 9999 * int(swat["characters"][0]["total_weight"]), "SWAT token yields exactly 176/216 combined instructor probability among ordinary fighters")
	t.check(not bool(eco.crate_quote("swat", {"character_token": "swat"})["ok"]), "ineffectual SWAT token rejected")
	save.grant("kyle", "standard")
	var discovery := eco.crate_quote("standard", {"character_token": "discovery"})
	var weights := _weights(discovery["characters"])
	t.check(weights["kaden"] == 4 * weights["kyle"] and weights["gavin"] == 8 * weights["kyle"] and _is_share(discovery["characters"], "mastergeorge", 1, 10000), "Discovery gives 4x weight only to wholly unowned ordinary characters")
	for id: String in FIGHTERS:
		save.grant(id, "standard")
	t.check(not bool(eco.crate_quote("standard", {"character_token": "discovery"})["ok"]), "Discovery cannot be spent on a complete roster")
	save.profile["tokens"]["char_gold"] = 0
	t.check(eco.open_crate("standard", GOLD_PAIR)["error"] == "token_missing", "unowned token cannot be spent")

func _test_pity() -> void:
	fresh(false, true)
	for i: int in 10:
		eco.open_crate("training")
	t.check(eco.pity_status()["rare"] == 10 and str(eco.crate_quote("training")["minimum"]) == "rare", "ten misses guarantee Rare on the next eligible crate")
	var rare := eco.open_crate("training")
	t.check(rare["result"]["rarity"] == "rare" and eco.pity_status()["rare"] == 0, "Rare guarantee is paid and resets Rare pity")
	save.profile["pity"] = {"rare": 10, "epic": 25}
	t.check(str(eco.crate_quote("training")["minimum"]) == "epic", "Epic pity takes priority over Rare pity")
	var epic := eco.open_crate("training")
	t.check(epic["result"]["rarity"] == "epic" and eco.pity_status()["epic"] == 0 and eco.pity_status()["rare"] == 0, "Epic reward resets both counters")
	save.profile["pity"] = {"rare": 10, "epic": 0}
	t.check(eco.crate_quote("celestial")["minimum"] == "epic", "pity never lowers the premium guarantee")
	save.profile["first_crate_opened"] = false
	save.profile["pity"] = {"rare": 0, "epic": 0}
	t.check(eco.crate_quote("training")["minimum"] == "standard", "first crate protection also applies to Training")

func _test_exclusive() -> void:
	fresh(false, true)
	for options: Dictionary in [{"character_token": "char_gold", "character": "mastergeorge"}, {"rarity_token": "rarity_gold", "rarity": "grandmaster"}]:
		t.check(eco.crate_quote("standard", options).get("error") == "token_incompatible", "no token can target " + str(options.values()[1]))
	var steady := true
	for state: Array in [[false, 0, 0], [true, 0, 0], [true, 10, 0], [true, 10, 25]]:
		save.profile["first_crate_opened"] = state[0]
		save.profile["pity"] = {"rare": state[1], "epic": state[2]}
		for crate: Dictionary in eco.crate_catalog():
			var q := eco.crate_quote(str(crate["id"]))
			var part := 0 if crate["id"] == "swat" else 1
			steady = steady and _is_share(q["rarities"], "grandmaster", part, 10000) and _is_share(q["characters"], "mastergeorge", part, 10000)
			steady = steady and (q["exclusive"].is_empty() if part == 0 else q["exclusive"]["fraction"] == "1/10000")
	t.check(steady, "Master George stays at exactly 1/10000 on first, pity and normal openings, and outside the SWAT crate only")
	save.profile["pity"] = {"rare": 4, "epic": 9}
	eco.set("wanted", "grandmaster")
	var balance := eco.coins()
	var opened := eco.open_crate("training")
	t.check(opened["result"]["char"] == "mastergeorge" and opened["result"]["rarity"] == "grandmaster" and not opened["result"]["duplicate"] and save.owned_rarities("mastergeorge") == PackedStringArray(["grandmaster"]), "Master George is only ever granted as Grandmaster")
	t.check(eco.coins() == balance - 100 and eco.pity_status()["rare"] == 0 and eco.pity_status()["epic"] == 0, "a Grandmaster result costs the crate price and resets both pity counters")
	balance = eco.coins()
	opened = eco.open_crate("training")
	t.check(opened["result"]["duplicate"] and opened["result"]["refund"] == 85 and eco.coins() == balance - 15, "a second Master George is refunded below the price")
	for rarity: String in ORDER:
		steady = steady and not save.grant("mastergeorge", rarity) and not save.grant("kyle", "grandmaster")
	t.check(steady, "no ordinary rarity for Master George and no Grandmaster for anyone else")
	eco.set("wanted", "standard")
	(eco as ForcedEconomy).broken = true
	var before := save.profile.duplicate(true)
	t.check(eco.open_crate("training").get("error") == "content" and save.profile == before, "a reward the profile cannot hold is rolled back, never refunded as a duplicate")
	fresh(true, true)
	eco.set("wanted", "grandmaster")
	eco.open_crate("celestial")
	save.equip("mastergeorge", "grandmaster")
	var reread := SaveScript.new()
	reread.dir = dir
	reread.load_profile()
	t.check(reread.owns("mastergeorge", "grandmaster") and reread.equipped() == {"char": "mastergeorge", "rarity": "grandmaster"}, "Master George survives a restart")
	reread.free()

func _test_transactions() -> void:
	fresh(false, true)
	var options := {"character_token": "char_bronze", "character": "kyle", "rarity_token": "rarity_silver", "rarity": "rare"}
	var quote := eco.crate_quote("standard", options)
	var before := save.profile.duplicate(true)
	(save as MemorySave).fail = true
	t.check(eco.open_crate("standard", options, quote["transaction_id"])["error"] == "save" and save.profile == before, "failed save restores balance, inventory, both tokens, pity and receipt")
	(save as MemorySave).fail = false
	var opened := eco.open_crate("standard", options, quote["transaction_id"])
	t.check(opened["ok"] and int(save.profile["tokens"]["char_bronze"]) == 19 and int(save.profile["tokens"]["rarity_silver"]) == 19, "successful commit consumes each selected token once")
	var committed := save.profile.duplicate(true)
	var replay := eco.open_crate("standard", options, quote["transaction_id"])
	t.check(replay["ok"] and replay["replayed"] and save.profile == committed and replay["result"] == opened["result"], "repeated confirmation returns receipt with no second transaction")
	t.check(eco.open_crate("training", options, quote["transaction_id"])["error"] == "transaction", "same receipt cannot be applied to a different crate")
	eco.open_crate("training")
	t.check(eco.open_crate("standard", options, quote["transaction_id"])["error"] == "transaction", "old sequence IDs remain rejected after later openings")
	for value: Variant in [-1, 1.5, "999999", INF, NAN, SaveScript.COIN_LIMIT + 1]:
		save.profile["coins"] = value
		t.check(eco.open_crate()["error"] == "coins", "invalid balance refused: " + str(value))
	fresh(true)
	quote = eco.crate_quote("celestial", options)
	# Rare targeting is incompatible; use two compatible targeted tokens for restart coverage.
	options["rarity"] = "epic"
	quote = eco.crate_quote("celestial", options)
	opened = eco.open_crate("celestial", options, quote["transaction_id"])
	var reread := SaveScript.new()
	reread.dir = dir
	reread.load_profile()
	t.check(reread.owns(opened["result"]["char"], opened["result"]["rarity"]) and int(reread.profile["coins"]) == eco.coins() and reread.profile["tokens"] == save.profile["tokens"] and reread.profile["pity"] == save.profile["pity"], "coins, inventory, tokens and pity are durable before reveal")
	var disk_before := save.profile.duplicate(true)
	var pending := dir + SaveScript.FILE + ".pending.%d.%d" % [OS.get_process_id(), save.get_instance_id()]
	DirAccess.make_dir_absolute(pending)
	var failed := eco.open_crate("standard")
	DirAccess.remove_absolute(pending)
	t.check(failed.get("error", "") == "save" and save.profile == disk_before, "real failed disk staging leaves all crate state unchanged")
	var after_failure := SaveScript.new()
	after_failure.dir = dir
	after_failure.load_profile()
	t.check(after_failure.profile["coins"] == disk_before["coins"] and after_failure.profile["last_crate"] == disk_before["last_crate"], "restart after a failed crate cannot recover an uncommitted reward")
	after_failure.free()
	var restarted := EconomyScript.new()
	restarted.save = reread
	var snapshot := reread.profile.duplicate(true)
	t.check(restarted.open_crate("celestial", options, quote["transaction_id"])["replayed"] and reread.profile == snapshot, "receipt replay stays read-only after restart")
	restarted.free()
	reread.free()
	# A fully owned collection cannot generate coins, on any tier or crate.
	fresh(false, true)
	for fighter: Dictionary in eco.character_table():
		for rarity: String in ORDER:
			save.grant(str(fighter["id"]), rarity)
	save.grant("mastergeorge", "grandmaster")
	var events: Array = []
	eco.coins_changed.connect(func(balance: int, delta: int) -> void: events.append([balance, delta]))
	for crate: Dictionary in eco.crate_catalog():
		for rarity: Dictionary in eco.next_crate_table(str(crate["id"])):
			eco.set("wanted", str(rarity["id"]))
			var balance := eco.coins()
			var dup := eco.open_crate(str(crate["id"]))
			t.check(bool(dup["result"]["duplicate"]) and eco.coins() < balance, "%s %s duplicate is compensated without coin profit" % [crate["id"], rarity["id"]])
	events.clear()
	eco.finish_crate()
	eco.finish_crate()
	t.check(events.size() == 1, "the last saved duplicate refund is announced once")

func _test_rewards() -> void:
	fresh(false)
	var before := eco.coins()
	var result := match_result()
	var win := eco.award_match(result)
	t.check(win["coins"] == 300 and eco.coins() == before + 300, "first daily solo win still pays 100 plus 200")
	var committed := save.profile.duplicate(true)
	t.check(eco.award_match(result)["replayed"] and save.profile == committed, "match award idempotency includes statistics and daily bonus")
	result["match_id"] = "test:team"
	result["winner"] = 1
	result["winner_team"] = 1
	t.check(eco.award_match(result)["coins"] == 100, "winning team members receive win rewards")
	result["match_id"] = "test:failed"
	before = eco.coins()
	committed = save.profile.duplicate(true)
	(save as MemorySave).fail = true
	t.check(eco.award_match(result)["reason"] == "save" and eco.coins() == before and save.profile == committed, "failed award commit rolls back statistics, coins and receipts")
	(save as MemorySave).fail = false
	for mode: String in ["training", "local"]:
		result = match_result(mode)
		result["match_id"] = mode
		t.check(eco.award_match(result)["coins"] == 0, mode + " stays unpaid")
	result = match_result("online", -1, "no_contest")
	result["match_id"] = "no_contest"
	committed = save.profile.duplicate(true)
	t.check(eco.award_match(result)["coins"] == 0 and save.profile == committed, "no contest is neither paid nor counted")
	# The file sorts its keys. After a restart the newest receipts must still be known, or a match pays twice.
	fresh(true)
	for k: int in 100:
		result = match_result()
		result["match_id"] = "net-%03d" % (999 - k) # later matches sort first
		eco.award_match(result)
	var reread := SaveScript.new()
	reread.dir = dir
	reread.load_profile()
	eco.save = reread
	result["match_id"] = "net-zzz"
	eco.award_match(result)
	before = eco.coins()
	var known := true
	for k: int in range(50, 100):
		result["match_id"] = "net-%03d" % (999 - k)
		known = known and eco.award_match(result).get("replayed", false)
	t.check(known and eco.coins() == before and reread.profile["match_awards"].size() == 100, "the oldest receipt is dropped after a restart, never a recent one")
	reread.free()
