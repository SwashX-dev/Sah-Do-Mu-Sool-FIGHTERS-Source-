extends SceneTree
## Every crate with every token combination, checked against a separate model of the rules and the 1.1.2 odds.
## The model works with whole numbers only, so "equal" means equal and not close.
## Crates do not depend on each other. Each one runs in a worker thread with its own profile and random source.
const Harness = preload("res://Tests/meta/harness.gd")
const SaveScript = preload("res://Scripts/meta/save.gd")
const EconomyScript = preload("res://Scripts/meta/economy.gd")
const ORDER := ["shattered", "cursed", "weakened", "worn", "standard", "refined", "uncommon", "enhanced", "rare", "elite", "epic", "exalted", "legendary", "ascendant", "mythical", "divine", "celestial", "ethereal", "transcendent"]
## Release 1.1.2, tickets out of 10000. Never update these numbers.
const RELEASED := {
	"training": {"shattered": 100, "cursed": 300, "weakened": 600, "worn": 1000, "standard": 5200, "uncommon": 1800, "rare": 700, "epic": 200, "legendary": 80, "mythical": 15, "celestial": 4, "transcendent": 1},
	"standard": {"shattered": 50, "cursed": 150, "weakened": 300, "worn": 500, "standard": 3000, "uncommon": 2500, "rare": 1800, "epic": 1000, "legendary": 500, "mythical": 150, "celestial": 40, "transcendent": 10},
	"emerald": {"standard": 1800, "uncommon": 4000, "rare": 2800, "epic": 1000, "legendary": 300, "mythical": 80, "celestial": 16, "transcendent": 4},
	"sapphire": {"uncommon": 2000, "rare": 4400, "epic": 2700, "legendary": 700, "mythical": 150, "celestial": 40, "transcendent": 10},
	"amethyst": {"rare": 2800, "epic": 4600, "legendary": 2100, "mythical": 400, "celestial": 80, "transcendent": 20},
	"swat": {"shattered": 50, "cursed": 150, "weakened": 300, "worn": 500, "standard": 3000, "uncommon": 2500, "rare": 1800, "epic": 1000, "legendary": 500, "mythical": 150, "celestial": 40, "transcendent": 10},
	"celestial": {"epic": 4800, "legendary": 3500, "mythical": 1300, "celestial": 340, "transcendent": 60},
}
const MULTIPLIERS := {"shattered": 0.65, "cursed": 0.75, "weakened": 0.85, "worn": 0.95, "standard": 1.0, "uncommon": 1.05, "rare": 1.1, "epic": 1.15, "legendary": 1.25, "mythical": 1.35, "celestial": 1.4, "transcendent": 1.45}
## first crate already opened, rare pity, epic pity, and the floor each one sets
const STATES := {"normal": [true, 0, 0, "shattered"], "first": [false, 0, 0, "standard"], "rare pity": [true, 10, 0, "rare"], "epic pity": [true, 10, 25, "epic"]}
const TOKENS := {"bronze": 2, "silver": 4, "gold": 8}
const OWNED := ["noel", "gavin", "kyle", "younggeorge"]
const ROLLS := 10000

class MemorySave extends SaveScript:
	func commit() -> bool:
		return true

class SeedEconomy extends EconomyScript:
	var rng := RandomNumberGenerator.new()
	func _random_below(n: int) -> int:
		return rng.randi_range(0, n - 1)

## One crate and its own services, so nothing is shared between threads except the read-only tables.
class Bench extends RefCounted:
	var save := MemorySave.new()
	var eco := SeedEconomy.new()
	func _init(random_seed: int) -> void:
		eco.rng.seed = random_seed
		eco.save = save
		set_state("normal")
		for id: String in OWNED:
			save.grant(id, "standard")
	func set_state(id: String) -> void:
		save.profile["coins"] = 900000000
		save.profile["first_crate_opened"] = STATES[id][0]
		save.profile["pity"] = {"rare": STATES[id][1], "epic": STATES[id][2]}
		for token: String in eco.token_catalog():
			save.profile["tokens"][token] = 100000
	func close() -> void:
		eco.free()
		save.free()

var t := Harness.new()
var data: Dictionary
var results: Array = []

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	data = JSON.parse_string(FileAccess.get_file_as_string("res://Data/crates.json"))
	_released()
	var crates: Array = data["crates"]
	results.resize(crates.size() * 2)
	for i: int in results.size():
		results[i] = {}
	var started := Time.get_ticks_msec()
	var group := WorkerThreadPool.add_group_task(_job, results.size(), -1, true)
	while not WorkerThreadPool.is_group_task_completed(group):
		await process_frame
	WorkerThreadPool.wait_for_group_task_completion(group)
	var masters := 0
	var eligible := 0
	var pairs := 0
	for result: Dictionary in results:
		t.check(not result.is_empty(), "worker finished")
		for row: Array in result.get("checks", []):
			t.check(row[0], row[1])
		masters += int(result.get("masters", 0))
		eligible += int(result.get("eligible", 0))
		pairs += int(result.get("pairs", 0))
	var expected := eligible / 10000.0
	t.check(eligible > 0 and absf(masters - expected) <= 5.0 * sqrt(expected), "Master George: %d in %d draws, expected %.0f (%d token pairs in all)" % [masters, eligible, expected, pairs])
	print("combinations and draws %d ms" % (Time.get_ticks_msec() - started))
	t.finish(self)

func _job(index: int) -> void:
	var crate: Dictionary = data["crates"][index / 2]
	var bench := Bench.new(200300 + index)
	results[index] = _every_combination(crate, bench) if index % 2 == 0 else _simulate(crate, bench)
	bench.close()

func sum(weights: Dictionary, from: String = "shattered") -> int:
	var out := 0
	for id: String in weights:
		if ORDER.find(id) >= ORDER.find(from):
			out += int(weights[id])
	return out

func rows_of(rows: Array) -> Dictionary:
	var out := {}
	for row: Dictionary in rows:
		out[str(row["id"])] = int(row["weight"])
	return out

## The released tiers keep their multiplier and "this or better" chance, on every floor a guarantee can set.
func _released() -> void:
	var bench := Bench.new(1)
	var eco := bench.eco
	var tiers := {}
	for row: Dictionary in eco.drop_table():
		tiers[str(row["id"])] = float(row["multiplier"])
	var ordered := true
	for i: int in range(1, ORDER.size()):
		ordered = ordered and tiers[ORDER[i]] > tiers[ORDER[i - 1]]
	for id: String in MULTIPLIERS:
		ordered = ordered and is_equal_approx(tiers[id], MULTIPLIERS[id])
	t.check(tiers.keys() == ORDER and ordered, "released multipliers unchanged, new ones strictly between, Transcendent highest at 1.45")
	for crate: String in RELEASED:
		var old: Dictionary = RELEASED[crate]
		var kept := true
		var better := true
		for state: String in STATES:
			bench.set_state(state)
			var q := eco.crate_quote(crate)
			var now := rows_of(q["rarities"])
			var total := int(q["rarities"][0]["total_weight"])
			var floor_id: String = STATES[state][3]
			if not old.has(floor_id): # a premium crate starts higher than this guarantee
				floor_id = old.keys()[0]
			var old_total := sum(old, floor_id)
			kept = kept and now["transcendent"] * old_total == int(old["transcendent"]) * total
			for id: String in old:
				if ORDER.find(id) > ORDER.find(floor_id):
					better = better and sum(now, id) * old_total == sum(old, id) * total
		t.check(kept, crate + ": Transcendent has exactly the 1.1.2 chance, also on the first crate and at both guarantees")
		t.check(better, crate + ": the chance of each released tier or better is exactly the 1.1.2 chance")
	bench.close()

## Expected tickets for one axis, written independently of economy.gd. Empty when the token must be refused.
func model(crate: Dictionary, axis: String, token: String, target: String, floor_id: String) -> Dictionary:
	var out := {}
	if axis == "character":
		for row: Dictionary in data["characters"]:
			if crate["character_pool"] == "all" or row["swat"]:
				out[row["id"]] = int(row["weight"])
	else:
		for id: String in crate["rarity_weights"]:
			if ORDER.find(id) >= ORDER.find(floor_id):
				out[id] = int(crate["rarity_weights"][id])
	var changed := 0
	for id: String in out.keys():
		var hit := false
		if token in TOKENS:
			hit = id == target
			out[id] *= TOKENS[token] if hit else 1
		elif token == "swat":
			hit = not id in ["gavin", "isaiah", "logan", "nolan"]
			out[id] *= 4 if hit else 1
		elif token == "discovery":
			hit = not id in OWNED
			out[id] *= 4 if hit else 1
		elif token == "protection":
			hit = ORDER.find(id) < ORDER.find("standard")
			if hit:
				out.erase(id)
		changed += int(hit)
	if token != "" and (changed == 0 or (changed == out.size() and token != "protection")):
		return {}
	var total := 0
	for id: String in out:
		total += out[id]
	if crate["exclusive"]:
		var lowest: String = out.keys()[0]
		for id: String in out:
			out[id] *= 9999 if axis == "character" else 10000
		if axis == "rarity":
			out[lowest] -= total
		out["mastergeorge" if axis == "character" else "grandmaster"] = total
	return out

func same(rows: Array, want: Dictionary) -> bool:
	var total := 0
	for id: String in want:
		total += int(want[id])
	var basis := 0
	var got_total := 0
	if rows.size() != want.size():
		return false
	for row: Dictionary in rows:
		basis += int(row["basis_points"])
		got_total += int(row["weight"])
		if not want.has(row["id"]) or int(row["weight"]) * total != int(want[row["id"]]) * int(row["total_weight"]):
			return false
	return basis == 10000 and got_total == int(rows[0]["total_weight"])

## [token, target] for one axis, including the ones the crate has to refuse.
func choices(crate: Dictionary, axis: String) -> Array:
	var out := [["", ""]]
	var targets: Array = ORDER + ["grandmaster"] if axis == "rarity" else data["characters"].map(func(row: Dictionary) -> String: return row["id"]) + ["noel", "mastergeorge"]
	for token: String in TOKENS:
		for id: String in targets:
			out.append([token, id])
	return out + ([["swat", ""], ["discovery", ""]] if axis == "character" else [["protection", ""]])

func options_for(character: Array, rarity: Array) -> Dictionary:
	var out := {}
	if character[0] != "":
		out["character_token"] = ("char_" if character[0] in TOKENS else "") + character[0]
		out["character"] = character[1]
	if rarity[0] != "":
		out["rarity_token"] = ("rarity_" if rarity[0] in TOKENS else "") + rarity[0]
		out["rarity"] = rarity[1]
	return out

func _every_combination(crate: Dictionary, bench: Bench) -> Dictionary:
	var out := []
	var id := str(crate["id"])
	var fighters := choices(crate, "character").map(func(c: Array) -> Array: return [c, model(crate, "character", c[0], c[1], "shattered")])
	for state: String in STATES:
		bench.set_state(state)
		var checked := 0
		var refused := 0
		var wrong := ""
		var odds := choices(crate, "rarity").map(func(c: Array) -> Array: return [c, model(crate, "rarity", c[0], c[1], STATES[state][3])])
		for r: Array in odds:
			# The full product once; the other states repeat it for one fighter token of each kind.
			for f: Array in fighters:
				if state != "normal" and not f[0][1] in ["", "younggeorge"]:
					continue
				var q := bench.eco.crate_quote(id, options_for(f[0], r[0]))
				var valid: bool = not f[1].is_empty() and not r[1].is_empty()
				if q["ok"] != valid:
					wrong = "%s %s eligibility" % [f[0], r[0]]
				elif valid and not (same(q["characters"], f[1]) and same(q["rarities"], r[1])):
					wrong = "%s %s odds" % [f[0], r[0]]
				checked += int(valid)
				refused += int(not valid)
		out.append([wrong == "", "%s, %s: %d token combinations exact and total 100%%, %d refused %s" % [id, state, checked, refused, wrong]])
	return {"checks": out}

## How unusual the counts are, in standard deviations. Rare rows are pooled, so every cell expects at least five.
static func sigma(rows: Array, seen: Dictionary) -> float:
	var cells := []
	var small := Vector2.ZERO
	for row: Dictionary in rows:
		var cell := Vector2(int(seen.get(row["id"], 0)), ROLLS * float(row["chance"]) / 100.0)
		if cell.y >= 5.0:
			cells.append(cell)
		else:
			small += cell
	if small.y >= 5.0:
		cells.append(small)
	else:
		cells[-1] += small
	var chi := 0.0
	for cell: Vector2 in cells:
		chi += (cell.x - cell.y) * (cell.x - cell.y) / cell.y
	# Wilson-Hilferty turns chi-square into a normal deviate, also with few cells.
	var k := 2.0 / (9.0 * (cells.size() - 1))
	return (pow(chi / (cells.size() - 1), 1.0 / 3.0) - (1.0 - k)) / sqrt(k)

## Real draws and one saved opening for each kind of token pair.
func _simulate(crate: Dictionary, bench: Bench) -> Dictionary:
	var id := str(crate["id"])
	var eco := bench.eco
	var save := bench.save
	var worst := -INF
	var valid := true
	var count := 0
	var masters := 0
	for f: Array in [["", ""], ["bronze", "younggeorge"], ["silver", "natalie"], ["gold", "jovanni"], ["swat", ""], ["discovery", ""]]:
		for r: Array in [["", ""], ["bronze", "transcendent"], ["silver", "ethereal"], ["gold", "exalted"], ["protection", ""]]:
			bench.set_state("normal")
			var options := options_for(f, r)
			var q := eco.crate_quote(id, options)
			if not q["ok"]:
				continue
			count += 1
			var seen := {}
			for i: int in ROLLS:
				var card := eco._roll(q["characters"], q["rarities"])
				seen[card["char"]] = int(seen.get(card["char"], 0)) + 1
				seen[card["rarity"]] = int(seen.get(card["rarity"], 0)) + 1
				valid = valid and (card["char"] == "mastergeorge") == (card["rarity"] == "grandmaster")
			masters += int(seen.get("mastergeorge", 0))
			valid = valid and (crate["exclusive"] or not seen.has("mastergeorge"))
			worst = maxf(worst, maxf(sigma(q["characters"], seen), sigma(q["rarities"], seen)))
			var before := save.profile.duplicate(true)
			var opened := eco.open_crate(id, options, q["transaction_id"])
			valid = valid and opened["ok"] and int(save.profile["crates_opened"]) == int(before["crates_opened"]) + 1
			valid = valid and eco.coins() == int(before["coins"]) - int(q["price"]) + int(opened["result"]["refund"])
			for token: String in before["tokens"]:
				var used := int(token in [options.get("character_token", ""), options.get("rarity_token", "")])
				valid = valid and int(save.profile["tokens"][token]) == int(before["tokens"][token]) - used
			save.profile = before
	return {"checks": [[valid and count > 0 and worst < 4.5, "%s: %d token pairs, %d draws each, worst deviation %.2f sigma, tokens spent once" % [id, count, ROLLS, worst]]],
		"masters": masters, "eligible": count * ROLLS if crate["exclusive"] else 0, "pairs": count}
